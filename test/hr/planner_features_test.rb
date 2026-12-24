require_relative '../wktime_test_helper'

# The planner features lifted from redmine_resources: booking value as a share
# of the day or as hours per day, splitting a booking, booking warnings, booking
# mail, the allocated hours block on the issue page, the activity provider and
# saved views.
class PlannerFeaturesTest < WktimePagesTestCase
  setup do
    ensure_builtin_groups
    ensure_issue_fixtures
    @previous_rest_api = Setting.rest_api_enabled
    Setting.rest_api_enabled = '1'
    @admin = create_test_user('planner_feat_admin', true)
    %w[A_EMP A_ATTEND A_PLANNER].each { |p| grant_erp_permission(@admin, p) }
    WkLeaveCalendar.create!(:name => 'Std 8h', :working_days => '1,2,3,4,5', :hours_per_day => 8, :active => true) unless WkLeaveCalendar.exists?(:name => 'Std 8h')
    WkPlannerCapacity.reset_cache!
    ActionMailer::Base.deliveries.clear
  end

  teardown do
    Setting.rest_api_enabled = @previous_rest_api
  end

  def api_headers
    { 'X-Redmine-API-Key' => @admin.api_key }
  end

  def api_post_json(path, payload)
    post path, :params => payload.to_json,
              :headers => api_headers.merge('Content-Type' => 'application/json')
  end

  def api_patch_json(path, payload)
    patch path, :params => payload.to_json,
                :headers => api_headers.merge('Content-Type' => 'application/json')
  end

  def make_issue(subject, attributes = {})
    issue = Issue.new({ :project => @project, :tracker => @tracker, :author => @admin,
                        :subject => subject, :status => @issue_status,
                        :priority => @priority }.merge(attributes))
    save_ignoring_fts(issue)
    issue
  end

  # ---------- booking value ----------

  test 'a percent booking books that share of the day capacity' do
    api_post_json '/planner/items',
                  { :planner_item => { :item_type => 'meeting', :title => 'Half a day',
                                       :user_id => @admin.id, :booking_type => 'percent',
                                       :booking_value => '50',
                                       :start_datetime => '2026-12-16T09:00',
                                       :end_datetime => '2026-12-16T17:00' } }
    assert_response :created
    booking = WkResourceBooking.order(:id).last
    assert_equal 'percent', booking.booking_type
    assert_equal 50.0, booking.booking_value.to_f
    assert_equal 4.0, booking.total_hours
    assert_equal 4.0, WkPlannerCapacity.booked_hours(@admin.id, Date.new(2026, 12, 16))
  end

  test 'an hours per day booking books its value on every working day it covers' do
    api_post_json '/planner/items',
                  { :planner_item => { :item_type => 'support', :title => 'Two hours a day',
                                       :user_id => @admin.id, :booking_type => 'hours',
                                       :booking_value => '2',
                                       :start_datetime => '2026-12-16T09:00',
                                       :end_datetime => '2026-12-18T17:00' } }
    assert_response :created
    booking = WkResourceBooking.order(:id).last
    assert_equal 6.0, booking.total_hours
    assert_equal 2.0, WkPlannerCapacity.booked_hours(@admin.id, Date.new(2026, 12, 17))
  end

  test 'a booking value outside its range is refused' do
    booking = WkResourceBooking.new(:item_type => 'meeting', :title => 'Too much', :user_id => @admin.id,
                                    :start_at => Time.zone.local(2026, 12, 16, 9, 0),
                                    :end_at => Time.zone.local(2026, 12, 16, 10, 0),
                                    :booking_type => 'percent', :booking_value => 120)
    assert_not booking.valid?
    assert booking.errors[:booking_value].any?

    booking.booking_type = 'hours'
    booking.booking_value = 30
    assert_not booking.valid?

    booking.booking_type = 'hours'
    booking.booking_value = nil
    assert_not booking.valid?

    booking.booking_type = ''
    booking.booking_value = 5
    assert booking.valid?
    assert_nil booking.booking_type
    assert_nil booking.booking_value
  end

  test 'the items payload carries the booking type and value of a percent booking' do
    WkResourceBooking.create!(:item_type => 'meeting', :title => 'Quarter day', :user_id => @admin.id,
                              :start_at => Time.zone.local(2026, 12, 16, 9, 0),
                              :end_at => Time.zone.local(2026, 12, 16, 17, 0),
                              :booking_type => 'percent', :booking_value => 25,
                              :created_by_user_id => @admin.id)
    get '/planner/items', :params => { :start => '2026-12-14', :end => '2026-12-20' },
                          :headers => api_headers
    assert_response :success
    item = JSON.parse(response.body)['items'].detect { |i| i['title'] == 'Quarter day' }
    assert_not_nil item
    assert_equal 'percent', item['booking_type']
    assert_equal 25.0, item['booking_value'].to_f
    assert_equal 2.0, item['planned_hours'].to_f
  end

  test 'the planner page renders the booking value fields' do
    sign_in(@admin)
    get '/planner/grid'
    assert_response :success
    assert_includes response.body, 'id="rp-item-booking-type"'
    assert_includes response.body, 'id="rp-item-booking-value"'
    assert_includes response.body, 'plugin_assets/redmine_wktime/planner_extras'
  end

  # ---------- split ----------

  test 'a booking is split into two contiguous bookings at a date time' do
    booking = WkResourceBooking.create!(:item_type => 'meeting', :title => 'Long call', :user_id => @admin.id,
                                        :start_at => Time.zone.local(2026, 12, 16, 9, 0),
                                        :end_at => Time.zone.local(2026, 12, 16, 13, 0),
                                        :created_by_user_id => @admin.id)
    api_post_json "/planner/items/#{booking.id}/split", { :at => '2026-12-16T11:00' }
    assert_response :created
    body = JSON.parse(response.body)
    booking.reload
    assert_equal Time.zone.local(2026, 12, 16, 11, 0), booking.end_at
    second = WkResourceBooking.find(body['created']['id'])
    assert_equal Time.zone.local(2026, 12, 16, 11, 0), second.start_at
    assert_equal Time.zone.local(2026, 12, 16, 13, 0), second.end_at
    assert_equal 'Long call', second.title
    assert_equal 4.0, WkPlannerCapacity.booked_hours(@admin.id, Date.new(2026, 12, 16))
  end

  test 'splitting a percent booking shares its value between the two halves' do
    booking = WkResourceBooking.create!(:item_type => 'meeting', :title => 'Full day', :user_id => @admin.id,
                                        :start_at => Time.zone.local(2026, 12, 16, 9, 0),
                                        :end_at => Time.zone.local(2026, 12, 16, 17, 0),
                                        :booking_type => 'percent', :booking_value => 100,
                                        :created_by_user_id => @admin.id)
    api_post_json "/planner/items/#{booking.id}/split", { :at => '2026-12-16T13:00' }
    assert_response :created
    booking.reload
    assert_equal 50.0, booking.booking_value.to_f
    second = WkResourceBooking.order(:id).last
    assert_equal 50.0, second.booking_value.to_f
    assert_equal 8.0, booking.total_hours + second.total_hours
  end

  test 'a split outside the booking is refused' do
    booking = WkResourceBooking.create!(:item_type => 'meeting', :title => 'Bad split', :user_id => @admin.id,
                                        :start_at => Time.zone.local(2026, 12, 16, 9, 0),
                                        :end_at => Time.zone.local(2026, 12, 16, 11, 0),
                                        :created_by_user_id => @admin.id)
    api_post_json "/planner/items/#{booking.id}/split", { :at => '2026-12-16T12:00' }
    assert_response :unprocessable_entity
    assert_equal 1, WkResourceBooking.where(:title => 'Bad split').count
  end

  # ---------- warnings ----------

  test 'saving a booking on an overbooked closed issue returns warnings and keeps the booking' do
    issue = make_issue('Closed and overdue', :estimated_hours => 2, :due_date => Date.current - 3,
                       :status => IssueStatus.where(:is_closed => true).first ||
                                 IssueStatus.create!(:name => 'Closed', :is_closed => true))
    api_post_json '/planner/items',
                  { :planner_item => { :item_type => 'issue', :title => 'Late work',
                                       :user_id => @admin.id, :issue_id => issue.id,
                                       :start_datetime => '2026-12-16T09:00',
                                       :end_datetime => '2026-12-16T14:00' } }
    assert_response :created
    body = JSON.parse(response.body)
    warnings = body['warnings']
    assert_equal 3, warnings.size, warnings.inspect
    assert warnings.any? { |w| w.include?('closed') }, warnings.inspect
    assert warnings.any? { |w| w.include?('2') && w.include?('5') }, warnings.inspect
    assert WkResourceBooking.exists?(body['id'])
  end

  test 'a booking inside the estimate of an open issue carries no warning' do
    issue = make_issue('Healthy issue', :estimated_hours => 10, :due_date => Date.current + 5)
    api_post_json '/planner/items',
                  { :planner_item => { :item_type => 'issue', :title => 'Fine',
                                       :user_id => @admin.id, :issue_id => issue.id,
                                       :start_datetime => '2026-12-16T09:00',
                                       :end_datetime => '2026-12-16T11:00' } }
    assert_response :created
    assert_equal [], JSON.parse(response.body)['warnings']
  end

  # ---------- mail ----------

  test 'creating and moving a booking mails the booking out' do
    api_post_json '/planner/items',
                  { :planner_item => { :item_type => 'meeting', :title => 'Notify me',
                                       :user_id => @admin.id,
                                       :start_datetime => '2026-12-16T09:00',
                                       :end_datetime => '2026-12-16T10:00' } }
    assert_response :created
    id = JSON.parse(response.body)['id']
    assert_equal 1, ActionMailer::Base.deliveries.size
    mail = ActionMailer::Base.deliveries.last
    assert_includes mail.to, @admin.mail
    assert_includes mail.subject, 'Notify me'
    assert_includes mail.body.encoded, '2026-12-16'

    api_patch_json "/planner/items/#{id}", { :planner_item => { :start_datetime => '2026-12-16T11:00',
                                                                :end_datetime => '2026-12-16T12:00',
                                                                :user_id => @admin.id } }
    assert_response :ok
    assert_equal 2, ActionMailer::Base.deliveries.size

    # A save that changes nothing about the time or the person mails nothing.
    api_patch_json "/planner/items/#{id}", { :planner_item => { :title => 'Notify me',
                                                                :start_datetime => '2026-12-16T11:00',
                                                                :end_datetime => '2026-12-16T12:00',
                                                                :user_id => @admin.id } }
    assert_response :ok
    assert_equal 2, ActionMailer::Base.deliveries.size
  end

  test 'a booking saved with notify off is not mailed' do
    api_post_json '/planner/items',
                  { :planner_item => { :item_type => 'meeting', :title => 'Quiet booking',
                                       :user_id => @admin.id, :notify => '0',
                                       :start_datetime => '2026-12-16T09:00',
                                       :end_datetime => '2026-12-16T10:00' } }
    assert_response :created
    assert_equal 0, ActionMailer::Base.deliveries.size
  end

  # ---------- issue page ----------

  test 'the issue page shows the allocated hours of its planner bookings' do
    issue = make_issue('Allocated issue')
    WkResourceBooking.create!(:item_type => 'issue', :title => 'Allocated issue', :user_id => @admin.id,
                              :issue_id => issue.id,
                              :start_at => Time.zone.local(2026, 12, 16, 9, 0),
                              :end_at => Time.zone.local(2026, 12, 16, 12, 0),
                              :created_by_user_id => @admin.id)
    WkResourceBooking.create!(:item_type => 'issue', :title => 'Allocated issue', :user_id => @admin.id,
                              :issue_id => issue.id,
                              :start_at => Time.zone.local(2026, 12, 17, 9, 0),
                              :end_at => Time.zone.local(2026, 12, 17, 11, 0),
                              :created_by_user_id => @admin.id)
    User.current = @admin
    html = ApplicationController.render(:partial => 'wkplanner/issue_allocations',
                                        :assigns => { :issue => issue })
    assert_includes html, 'id="wk-planner-issue-allocations"'
    assert_includes html, 'Allocated: 5 h (2 booking(s))'

    # The block sits on the issue page: the hook is registered on the details
    # bottom of the issue show page.
    hook_source = File.read(File.expand_path('../../lib/load_patch/wktime_hook.rb', __dir__))
    assert_includes hook_source, "render_on :view_issues_show_details_bottom, :partial => 'wkplanner/issue_allocations'"

    # Without a planner privilege the block is not rendered.
    User.current = create_test_user('planner_feat_noplanner', false)
    html = ApplicationController.render(:partial => 'wkplanner/issue_allocations',
                                        :assigns => { :issue => issue })
    assert_not_includes html, 'wk-planner-issue-allocations'
  end

  # ---------- activity provider ----------

  test 'a planner booking is an activity of its project' do
    booking = WkResourceBooking.create!(:item_type => 'meeting', :title => 'Activity booking',
                                        :user_id => @admin.id, :project_id => @project.id,
                                        :start_at => Time.zone.local(2026, 12, 16, 9, 0),
                                        :end_at => Time.zone.local(2026, 12, 16, 10, 0),
                                        :created_by_user_id => @admin.id)
    events = WkResourceBooking.find_events('wk_planner_bookings', @admin,
                                           Time.current - 1.day, Time.current + 1.day, {})
    assert events.any? { |event| event.id == booking.id }
    assert_equal 'Activity booking', booking.event_title
    assert_equal 'wkplanner', booking.event_url[:controller]
    assert_equal '2026-12-16', booking.event_url[:date]

    outsider = create_test_user('planner_feat_outsider', false)
    assert_equal [], WkResourceBooking.find_events('wk_planner_bookings', outsider,
                                                   Time.current - 1.day, Time.current + 1.day, {})
  end

  # ---------- saved views ----------

  test 'a planner view is saved, listed and deleted' do
    api_post_json '/planner/queries',
                  { :planner_query => { :name => 'My week', :view => 'week', :scope => 'me',
                                        :metric => 'availability',
                                        :filters => { :project_id => @project.id, :q => 'dark' } } }
    assert_response :created
    created = JSON.parse(response.body)
    assert_equal 'My week', created['name']
    assert_equal 'dark', created['filters']['q']
    assert_equal @project.id.to_s, created['filters']['project_id'].to_s
    assert_includes created['url'], '/planner/grid?'
    assert_includes created['url'], 'view=week'

    get '/planner/queries', :headers => api_headers
    assert_response :success
    assert JSON.parse(response.body)['queries'].any? { |q| q['id'] == created['id'] }

    delete "/planner/queries/#{created['id']}", :headers => api_headers
    assert_response :success
    assert_nil WkPlannerQuery.find_by(:id => created['id'])
  end

  test 'a public view is offered to others and cannot be made by everybody' do
    other = create_test_user('planner_feat_other', false)
    grant_erp_permission(other, 'A_EMP')
    query = WkPlannerQuery.create!(:name => 'Team view', :user_id => other.id, :is_public => true,
                                   :view => 'month', :filters => { 'project_id' => @project.id }.to_json)
    get '/planner/queries', :headers => api_headers
    assert_response :success
    assert JSON.parse(response.body)['queries'].any? { |q| q['id'] == query.id }

    # Somebody else's view is not theirs to delete.
    delete "/planner/queries/#{query.id}", :headers => api_headers
    assert_response :forbidden
    assert WkPlannerQuery.exists?(query.id)

    api_post_json '/planner/queries', { :planner_query => { :name => '  ' } }
    assert_response :unprocessable_entity
  end

  test 'the planner page lists the saved views' do
    WkPlannerQuery.create!(:name => 'Sprint week', :user_id => @admin.id, :view => 'week')
    sign_in(@admin)
    get '/planner/grid'
    assert_response :success
    assert_includes response.body, 'id="rp-saved-view-select"'
    assert_includes response.body, 'Sprint week'
    assert_includes response.body, 'id="rp-save-view"'
  end
end
