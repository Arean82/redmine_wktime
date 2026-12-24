require_relative '../wktime_test_helper'

# The Resource Planner over the API: the grid, the capacity, forecast,
# balancing and dashboard figures, the booking write calls and the planner
# leave screens. JSON, API key auth, the same permission gate as the HTML pages.
class PlannerApiTest < WktimePagesTestCase
  setup do
    ensure_builtin_groups
    ensure_issue_fixtures
    @previous_rest_api = Setting.rest_api_enabled
    Setting.rest_api_enabled = '1'
    @admin = create_test_user('planner_api_admin', true)
    %w[A_EMP A_ATTEND A_PLANNER].each { |p| grant_erp_permission(@admin, p) }
    WkLeaveCalendar.create!(:name => 'Std 8h', :working_days => '1,2,3,4,5', :hours_per_day => 8, :active => true) unless WkLeaveCalendar.exists?(:name => 'Std 8h')
    WkPlannerCapacity.reset_cache!
  end

  teardown do
    Setting.rest_api_enabled = @previous_rest_api
  end

  def api_get(path, params = nil)
    headers = { 'X-Redmine-API-Key' => @admin.api_key }
    params ? get(path, :params => params, :headers => headers) : get(path, :headers => headers)
  end

  def api_post(path, payload)
    post path, :params => payload.to_json,
              :headers => { 'X-Redmine-API-Key' => @admin.api_key, 'Content-Type' => 'application/json' }
  end

  test 'the grid is served as JSON with its users, entries and per day figures' do
    booking = WkResourceBooking.create!(:item_type => 'meeting', :title => 'API booking', :user_id => @admin.id,
                                       :start_at => Time.zone.local(2026, 12, 16, 9, 0),
                                       :end_at => Time.zone.local(2026, 12, 16, 12, 0),
                                       :created_by_user_id => @admin.id)
    api_get '/wkplanner/grid.json', :date => '2026-12-16', :view => 'week'
    assert_response :success
    assert_equal 'application/json', response.media_type
    body = JSON.parse(response.body)
    assert_equal '2026-12-14', body['from']
    assert_equal '2026-12-20', body['to']
    assert_equal 'week', body['view']
    assert body['users'].any? { |u| u['id'] == @admin.id }
    assert body['entries'].any? { |e| e['title'] == 'API booking' }
    day = body['grid'][@admin.id.to_s]['2026-12-16']
    assert_equal 3.0, day['booked'].to_f
    assert day['capacity'].to_f > 0
    assert day['band'].present?
  end

  test 'the capacity and forecast figures are served as JSON' do
    api_get '/wkplanner/capacity.json', :start => '2026-12-01', :end => '2026-12-31'
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal '2026-12-01', body['from']
    assert body['summary'].key?('available')
    row = body['rows'].detect { |r| r['user_id'] == @admin.id }
    assert_not_nil row
    assert row.key?('utilization')

    api_get '/wkplanner/forecast.json', :date => '2026-12-18'
    assert_response :success
    forecast = JSON.parse(response.body)
    assert_equal 4, forecast['windows'].size
    assert forecast['windows'].all? { |w| w.key?('utilization') }
  end

  test 'the balancing and dashboard figures are served as JSON' do
    api_get '/wkplanner/balancing.json', :start => '2026-12-14', :end => '2026-12-20'
    assert_response :success
    balancing = JSON.parse(response.body)
    assert balancing['suggestions'].is_a?(Array)

    api_get '/wkplanner/dashboard.json', :start => '2026-12-01', :end => '2026-12-31'
    assert_response :success
    dashboard = JSON.parse(response.body)
    assert dashboard['widgets'].is_a?(Array)
    assert dashboard['data'].is_a?(Hash)
  end

  test 'a booking is created and deleted over the API' do
    api_post '/wkplanner/bookings.json',
             :booking => { :item_type => 'meeting', :title => 'API created', :user_id => @admin.id,
                           :start_at => '2026-12-17T09:00', :end_at => '2026-12-17T11:00' }
    assert_response :created
    body = JSON.parse(response.body)
    assert_equal 'API created', body['title']
    booking = WkResourceBooking.find_by(:id => body['id'])
    assert_not_nil booking

    delete "/wkplanner/bookings/#{booking.id}.json", :headers => { 'X-Redmine-API-Key' => @admin.api_key }
    assert_response :success
    assert_nil WkResourceBooking.find_by(:id => booking.id)
  end

  test 'a booking that overlaps another is refused with 409 unless overriding' do
    WkResourceBooking.create!(:item_type => 'meeting', :title => 'Existing', :user_id => @admin.id,
                              :start_at => Time.zone.local(2026, 12, 18, 9, 0),
                              :end_at => Time.zone.local(2026, 12, 18, 12, 0),
                              :created_by_user_id => @admin.id)
    api_post '/wkplanner/bookings.json',
             :booking => { :item_type => 'meeting', :title => 'Clash', :user_id => @admin.id,
                           :start_at => '2026-12-18T10:00', :end_at => '2026-12-18T11:00' }
    assert_response :conflict
    assert JSON.parse(response.body)['conflicts'].any?
  end

  test 'the scrap JS item endpoint creates and deletes a booking' do
    api_post '/planner/items',
             { :planner_item => { :item_type => 'meeting', :title => 'Scrap JS item',
                                           :user_id => @admin.id, :start_datetime => '2026-12-23T09:00',
                                           :end_datetime => '2026-12-23T10:00', :description => 'probe' } }
    assert_response :created
    booking = WkResourceBooking.order(:id).last
    assert_equal 'Scrap JS item', booking.title
    assert_equal 9, booking.start_at.hour
    delete "/planner/items/#{booking.id}", :headers => { 'X-Redmine-API-Key' => @admin.api_key }
    assert_response :success
    assert_not WkResourceBooking.exists?(booking.id)
  end

  test 'the scrap JS item endpoint refuses an overlapping booking with 409 unless overriding' do
    WkResourceBooking.create!(:item_type => 'meeting', :title => 'Existing', :user_id => @admin.id,
                              :start_at => Time.zone.local(2026, 12, 18, 9, 0),
                              :end_at => Time.zone.local(2026, 12, 18, 12, 0),
                              :created_by_user_id => @admin.id)
    payload = { :planner_item => { :item_type => 'meeting', :title => 'Clash', :user_id => @admin.id,
                                             :start_datetime => '2026-12-18T10:00',
                                             :end_datetime => '2026-12-18T11:00' } }
    api_post '/planner/items', payload
    assert_response :conflict
    assert JSON.parse(response.body)['conflicts'].any?

    payload[:planner_item][:override_conflict] = '1'
    api_post '/planner/items', payload
    assert_response :created
  end

  test 'deleting a recurring booking with scope=series removes the whole series' do
    api_post '/planner/items',
             { :planner_item => { :item_type => 'meeting', :title => 'Weekly sync',
                                           :user_id => @admin.id,
                                           :start_datetime => '2026-12-14T09:00',
                                           :end_datetime => '2026-12-14T10:00' },
               :recurrence => { :frequency => 'daily', :interval => 1, :count => 3 } }
    assert_response :created
    assert_equal 3, WkResourceBooking.where(:title => 'Weekly sync').count
    first = WkResourceBooking.where(:title => 'Weekly sync').order(:start_at).first
    assert first.series_id.present?
    delete "/planner/items/#{first.id}?scope=series",
           :headers => { 'X-Redmine-API-Key' => @admin.api_key }
    assert_response :success
    assert_equal 0, WkResourceBooking.where(:title => 'Weekly sync').count
  end

  test 'the items payload carries spent hours per issue' do
    api_get '/planner/items', :start => '2026-12-21', :end => '2026-12-27', :view => 'week'
    assert_response :success
    items = JSON.parse(response.body)['items']
    assert items.all? { |item| item.key?('spent_hours') }
  end

  test 'the scrap JS item endpoint moves a booking with PATCH' do
    booking = WkResourceBooking.create!(:item_type => 'meeting', :title => 'Drag me', :user_id => @admin.id,
                                        :start_at => Time.zone.local(2026, 12, 21, 9, 0),
                                        :end_at => Time.zone.local(2026, 12, 21, 10, 0),
                                        :created_by_user_id => @admin.id)
    patch "/planner/items/#{booking.id}",
          :params => { :planner_item => { :start_datetime => '2026-12-22T09:00',
                                                    :end_datetime => '2026-12-22T11:00',
                                                    :user_id => @admin.id } }.to_json,
          :headers => { 'X-Redmine-API-Key' => @admin.api_key, 'Content-Type' => 'application/json' }
    assert_response :ok
    booking.reload
    assert_equal Date.new(2026, 12, 22), booking.start_at.to_date
    assert_equal 11, booking.end_at.hour
  end

  test 'the dashboard widgets are added, moved and removed over the API' do
    WkPlannerDashboardWidget.where(:user_id => @admin.id).delete_all
    api_get '/wkplanner/dashboard.json', :start => '2026-12-01', :end => '2026-12-31'
    assert_response :success
    keys = JSON.parse(response.body)['widgets']
    assert keys.size >= 2, "expected the default widgets, got #{keys.inspect}"
    removed = keys.last

    delete "/wkplanner/dashboard/widgets/#{removed}.json",
           :headers => { 'X-Redmine-API-Key' => @admin.api_key }
    assert_response :success
    after_remove = JSON.parse(response.body)['widgets']
    assert_not_includes after_remove, removed

    api_post '/wkplanner/dashboard/widgets.json', :widget_key => removed
    assert_response :success
    assert_includes JSON.parse(response.body)['widgets'], removed

    first = after_remove.first
    api_post "/wkplanner/dashboard/widgets/#{first}/move.json", :direction => 'down'
    assert_response :success
    assert_equal first, JSON.parse(response.body)['widgets'][1]

    api_post '/wkplanner/dashboard/widgets.json', :widget_key => 'not_a_widget'
    assert_response :unprocessable_entity
  end

  # The plugin's REST catalogue (lib/erpmine_mcp_hook.rb) lists every planner JSON
  # endpoint an API client can call; a new endpoint has to be added there too.
  test 'every planner JSON endpoint is registered in the REST catalogue' do
    require File.expand_path('../../lib/erpmine_mcp_hook', __dir__)
    paths = ErpmineMcpHook::ENDPOINTS.map { |row| row[2] }
    %w[/planner/landing.json /wkplanner/grid.json /planner/items.json /planner/items/:id/split.json
       /planner/issues.json /wkplanner/capacity.json /wkplanner/forecast.json /wkplanner/balancing.json
       /wkplanner/dashboard.json /wkplanner/dashboard/widgets.json
       /wkplanner/dashboard/widgets/:widget_key/move.json /wkplanner/bookings.json
       /planner/gantt.json /planner/gantt/capacity.json /planner/allocations.json /planner/issues_chart.json
       /planner/utilization.json /planner/ghosts.json /planner/queries.json /planner/leave.json
       /planner/leave/approvals.json /planner/leave/new.json /planner/leave/:id/approve.json
       /planner/leave/:id/reject.json /planner/requests.json /planner/requests/:id/approve.json
       /planner/requests/:id/reject.json /planner/plan_tasks.json
       /planner/plan_tasks/:id/toggle.json /planner/gantt/relations/:id.json
       /planner/gantt/baseline.json /planner/gantt/reschedule.json /planner/gantt/issues.json
       /planner/gantt/drag.json /planner/calendar.json /planner/gantt/issues/:id/move.json
       /planner/gantt/issues/:id/status_note.json /planner/plan_groups.json
       /planner/plan_groups/:id/toggle.json /planner/plan_tasks/:id.json
       /planner/users_chart.json /planner/task_chart.json /planner/gantt/issues/:id/pin.json
       /planner/gantt/issues/:id/subtasks.json /planner/gantt/relations/:id.json
       /planner/gantt/issues/:id.json /planner/balancing/stretch.json
       /planner/gantt/issues/:id/duration.json /planner/gantt/issues/:id/dates.json
       /planner/gantt/relations.json].each do |path|
      assert_includes paths, path
    end
  end

  test 'the planner leave screens answer JSON and a request can be created and approved' do
    leave_type = create_leave_type_issue('Vacation')
    monday = Date.current + 7
    monday += 1 until monday.cwday == 1
    api_get '/planner/leave/new.json'
    assert_response :success
    assert JSON.parse(response.body)['leave_types'].is_a?(Array)

    api_post '/planner/leave.json',
             :planner_leave_request => { :leave_type => leave_type.id,
                                                  :start_date => monday.to_s,
                                                  :end_date => (monday + 1).to_s,
                                                  :reason => 'Family event' }
    assert_response :created
    created = JSON.parse(response.body)
    assert_equal 'S', created['status']
    assert_equal 2, created['days']

    api_get '/planner/leave.json'
    assert_response :success
    assert JSON.parse(response.body)['leave_requests'].any? { |r| r['id'] == created['id'] }

    api_get '/planner/leave/approvals.json'
    assert_response :success
    assert JSON.parse(response.body)['leave_requests'].any? { |r| r['id'] == created['id'] }

    api_post "/planner/leave/#{created['id']}/approve.json", :comments => 'Approved'
    assert_response :success
    assert_equal 'A', WkLeaveReq.find(created['id']).status
  end
end
