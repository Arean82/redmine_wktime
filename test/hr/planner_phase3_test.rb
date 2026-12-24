require_relative '../wktime_test_helper'

# Phase 3 of the planner: pin a booking, levelling modes with reasons, booking
# requests (request -> approve/reject), the change guard on an approved booking,
# plan tasks and the keyboard/ARIA hooks of the grid chips.
class PlannerPhase3Test < WktimePagesTestCase
  MON = Date.new(2026, 12, 14)
  TUE = Date.new(2026, 12, 15)
  WED = Date.new(2026, 12, 16)

  setup do
    ensure_builtin_groups
    ensure_issue_fixtures
    @previous_rest_api = Setting.rest_api_enabled
    Setting.rest_api_enabled = '1'
    @admin = create_test_user('planner_p3_admin', true)
    %w[A_EMP A_ATTEND A_PLANNER].each { |p| grant_erp_permission(@admin, p) }
    @employee = create_test_user('planner_p3_emp', false)
    @colleague = create_test_user('planner_p3_col', false)
    @plain = create_test_user('planner_p3_plain', false)
    grant_erp_permission(@plain, 'A_EMP')
    WkLeaveCalendar.create!(:name => 'Std 8h', :working_days => '1,2,3,4,5', :hours_per_day => 8, :active => true) unless WkLeaveCalendar.exists?(:name => 'Std 8h')
    WkPlannerCapacity.reset_cache!
    @project = Project.where(:identifier => 'hr-test-project').first
    @previous_user = User.current
    User.current = @admin
  end

  teardown do
    User.current = @previous_user
    Setting.rest_api_enabled = @previous_rest_api
  end

  def api_headers
    { 'X-Redmine-API-Key' => @admin.api_key }
  end

  def book(user, title, date, from_hour, to_hour, attrs = {})
    booking = WkResourceBooking.create!({ :user_id => user.id, :item_type => 'meeting', :title => title,
                                          :start_at => Time.zone.local(date.year, date.month, date.day, from_hour, 0),
                                          :end_at => Time.zone.local(date.year, date.month, date.day, to_hour, 0),
                                          :created_by_user_id => @admin.id }.merge(attrs))
    User.current = @admin
    booking
  end

  def overbook(user, date = WED)
    book(user, 'Morning block', date, 9, 14)   # 5 h
    book(user, 'Afternoon block', date, 14, 18) # 4 h -> 9 h over 8 h
  end

  # ---------- pin a booking ----------

  test 'a pinned booking is left out of the balancing suggestions' do
    overbook(@employee)
    plan = WkPlannerCapacity.balancing_plan(WED, WED, :user_ids => [@employee.id, @colleague.id])
    assert plan[:suggestions].any?, 'expected a suggestion for the overbooked day'

    WkResourceBooking.where(:user_id => @employee.id).update_all(:pinned => true)
    WkPlannerCapacity.reset_cache!
    pinned = WkPlannerCapacity.balancing_plan(WED, WED, :user_ids => [@employee.id, @colleague.id])
    assert_empty pinned[:suggestions]
    assert pinned[:unresolved].any? { |row| row[:reason] == :pinned }
  end

  test 'balancing apply refuses to move a pinned booking' do
    booking = book(@employee, 'Pinned block', WED, 9, 14, :pinned => true)
    overbook(@employee)
    sign_in(@admin)
    post '/planner/balancing/apply', :params => { :booking_id => booking.id, :kind => 'delay',
                                                  :to_date => TUE.to_s, :hours => 5,
                                                  :start => WED.to_s, :end => WED.to_s }
    assert_response :redirect
    booking.reload
    assert_equal WED, booking.start_at.to_date
    assert_equal 'Pinned block', booking.title
  end

  test 'moving a pinned booking is refused until it is unpinned' do
    booking = book(@employee, 'Pinned block', WED, 9, 10, :pinned => true)
    patch "/planner/items/#{booking.id}",
          :params => { :planner_item => { :start_datetime => '2026-12-16T11:00',
                                          :end_datetime => '2026-12-16T12:00',
                                          :user_id => @employee.id } }.to_json,
          :headers => api_headers.merge('Content-Type' => 'application/json')
    assert_response :unprocessable_entity
    assert_includes JSON.parse(response.body)['errors'].join(' '), 'pinned'
    assert_equal 9, booking.reload.start_at.hour

    patch "/planner/items/#{booking.id}",
          :params => { :planner_item => { :start_datetime => '2026-12-16T11:00',
                                          :end_datetime => '2026-12-16T12:00',
                                          :user_id => @employee.id, :unpin => '1' } }.to_json,
          :headers => api_headers.merge('Content-Type' => 'application/json')
    assert_response :ok
    assert_equal 11, booking.reload.start_at.hour
  end

  test 'a booking is pinned through the items endpoint and the items payload carries the flag' do
    post '/planner/items',
         :params => { :planner_item => { :item_type => 'meeting', :title => 'Pin me',
                                         :user_id => @employee.id, :pinned => '1',
                                         :start_datetime => '2026-12-16T09:00',
                                         :end_datetime => '2026-12-16T10:00' } }.to_json,
         :headers => api_headers.merge('Content-Type' => 'application/json')
    assert_response :created
    assert_equal true, JSON.parse(response.body)['pinned']
    assert WkResourceBooking.order(:id).last.pinned?

    get '/planner/items', :params => { :start => MON.to_s, :end => (MON + 6).to_s }, :headers => api_headers
    assert_response :success
    item = JSON.parse(response.body)['items'].detect { |row| row['title'] == 'Pin me' }
    assert_equal true, item['pinned']
  end

  test 'the grid marks a pinned booking' do
    book(@employee, 'Pinned block', WED, 9, 10, :pinned => true)
    sign_in(@admin)
    get '/planner/grid', :params => { :date => WED.to_s, :view => 'week' }
    assert_response :success
    assert_includes response.body, 'rp-pinned'
    assert_includes response.body, 'id="rp-item-pinned"'
  end

  # ---------- levelling modes ----------

  test 'smooth mode only reassigns, levelling mode also delays, and a dead end carries a reason' do
    overbook(@employee)
    level = WkPlannerCapacity.balancing_plan(WED, WED, :user_ids => [@employee.id, @colleague.id], :mode => 'level')
    assert level[:suggestions].any? { |s| s[:kind] == 'reassign' }

    smooth = WkPlannerCapacity.balancing_plan(WED, WED, :user_ids => [@employee.id, @colleague.id], :mode => 'smooth')
    assert smooth[:suggestions].all? { |s| s[:kind] == 'reassign' }

    # Nobody else has room and the only person over capacity is pinned: the day
    # comes back unresolved with its reason.
    @colleague.wk_user.update_column(:fte, 0.0)
    WkPlannerCapacity.reset_cache!
    WkResourceBooking.where(:user_id => @employee.id).update_all(:pinned => true)
    none = WkPlannerCapacity.balancing_plan(WED, WED, :user_ids => [@employee.id, @colleague.id], :mode => 'smooth')
    assert_empty none[:suggestions]
    assert_equal :pinned, none[:unresolved].first[:reason]
  end

  test 'the balancing page offers the mode switch and lists the unresolved day with its reason' do
    overbook(@employee)
    sign_in(@admin)
    get '/planner/balancing', :params => { :start => WED.to_s, :end => WED.to_s, :mode => 'smooth' }
    assert_response :success
    assert_includes response.body, 'id="rp-balancing-modes"'
    assert_includes response.body, 'Smoothing (reassign only)'

    get '/planner/balancing.json', :params => { :start => WED.to_s, :end => WED.to_s, :mode => 'smooth' },
                                   :headers => api_headers
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 'smooth', body['mode']
    assert body.key?('unresolved')
  end

  # ---------- booking requests ----------

  test 'a booking request is created, approved and becomes a locked booking' do
    post '/planner/requests.json',
         :params => { :planner_request => { :title => 'Workshop', :user_id => @employee.id,
                                            :item_type => 'meeting', :start_datetime => '2026-12-16T09:00',
                                            :end_datetime => '2026-12-16T12:00', :note => 'Needs a room' } }.to_json,
         :headers => api_headers.merge('Content-Type' => 'application/json')
    assert_response :created
    row = JSON.parse(response.body)
    assert_equal 'S', row['status']
    assert_equal @admin.id, row['requester_id']

    get '/planner/requests.json', :headers => api_headers
    assert_response :success
    assert JSON.parse(response.body)['approvals'].any? { |r| r['id'] == row['id'] }

    post "/planner/requests/#{row['id']}/approve.json", :params => { :decision => 'approve',
                                                                :comments => 'ok' }.to_json,
                                                     :headers => api_headers.merge('Content-Type' => 'application/json')
    assert_response :success
    approved = JSON.parse(response.body)
    assert_equal 'A', approved['status']
    assert_equal @admin.id, approved['approver_id']

    booking = WkResourceBooking.find_by(:request_id => row['id'])
    assert_not_nil booking
    assert_equal 'Workshop', booking.title
    assert_equal @employee.id, booking.user_id
    assert_equal 3.0, booking.total_hours
  end

  test 'a booking request can be rejected and creates no booking' do
    row = WkPlannerRequest.create!(:title => 'Nope', :requester_id => @employee.id, :user_id => @employee.id,
                                   :item_type => 'meeting', :start_at => Time.zone.local(2026, 12, 16, 9, 0),
                                   :end_at => Time.zone.local(2026, 12, 16, 10, 0), :status => 'S')
    post "/planner/requests/#{row.id}/reject.json", :params => { :decision => 'reject', :comments => 'busy' }.to_json,
                                               :headers => api_headers.merge('Content-Type' => 'application/json')
    assert_response :success
    assert_equal 'R', row.reload.status
    assert_equal 0, WkResourceBooking.where(:request_id => row.id).count
  end

  test 'a user without a planner privilege cannot decide a request' do
    outsider = create_test_user('planner_p3_outsider', false)
    row = WkPlannerRequest.create!(:title => 'Mine', :requester_id => @employee.id, :user_id => @employee.id,
                                   :item_type => 'meeting', :start_at => Time.zone.local(2026, 12, 16, 9, 0),
                                   :end_at => Time.zone.local(2026, 12, 16, 10, 0), :status => 'S')
    post "/planner/requests/#{row.id}/approve.json", :params => { :decision => 'approve' }.to_json,
                                                     :headers => { 'X-Redmine-API-Key' => outsider.api_key,
                                                                   'Content-Type' => 'application/json' }
    assert_response :forbidden
    assert_equal 'S', row.reload.status
  end

  test 'an approved booking is locked to a user without the planner privilege' do
    row = WkPlannerRequest.create!(:title => 'Locked', :requester_id => @employee.id, :user_id => @employee.id,
                                   :item_type => 'meeting', :start_at => Time.zone.local(2026, 12, 16, 9, 0),
                                   :end_at => Time.zone.local(2026, 12, 16, 10, 0), :status => 'S')
    post "/planner/requests/#{row.id}/approve.json", :params => { :decision => 'approve' }.to_json,
                                                :headers => api_headers.merge('Content-Type' => 'application/json')
    assert_response :success
    booking = WkResourceBooking.find_by(:request_id => row.id)

    # The employee cannot move the booking that was approved for them.
    patch "/planner/items/#{booking.id}",
          :params => { :planner_item => { :start_datetime => '2026-12-16T11:00',
                                          :end_datetime => '2026-12-16T12:00',
                                          :user_id => @employee.id } }.to_json,
          :headers => { 'X-Redmine-API-Key' => @employee.api_key, 'Content-Type' => 'application/json' }
    assert_includes [403, 422], response.status
    assert_equal 9, booking.reload.start_at.hour

    # A planner manager may.
    patch "/planner/items/#{booking.id}",
          :params => { :planner_item => { :start_datetime => '2026-12-16T11:00',
                                          :end_datetime => '2026-12-16T12:00',
                                          :user_id => @employee.id } }.to_json,
          :headers => api_headers.merge('Content-Type' => 'application/json')
    assert_response :ok
    assert_equal 11, booking.reload.start_at.hour
  end

  test 'the requests screen offers the form, my requests and the approvals' do
    WkPlannerRequest.create!(:title => 'Pending booking', :requester_id => @employee.id, :user_id => @employee.id,
                             :item_type => 'meeting', :start_at => Time.zone.local(2026, 12, 16, 9, 0),
                             :end_at => Time.zone.local(2026, 12, 16, 10, 0), :status => 'S')
    sign_in(@admin)
    get '/planner/requests'
    assert_response :success
    assert_includes response.body, 'Pending booking'
    assert_includes response.body, 'id="rp-request-approvals"'
    assert_includes response.body, 'Request a booking'
  end

  # ---------- plan tasks ----------

  test 'plan tasks are created, listed, toggled and carried by a booking' do
    post '/planner/plan_tasks.json', :params => { :plan_task => { :name => 'Warehouse rollout',
                                                             :project_id => @project.id,
                                                             :owner_id => @employee.id } }.to_json,
                                 :headers => api_headers.merge('Content-Type' => 'application/json')
    assert_response :created
    task = JSON.parse(response.body)
    assert_equal 'Warehouse rollout', task['name']
    assert_equal true, task['is_open']

    post '/planner/items',
         :params => { :planner_item => { :item_type => 'issue', :title => 'Rollout work',
                                         :user_id => @employee.id, :plan_task_id => task['id'],
                                         :start_datetime => '2026-12-16T09:00',
                                         :end_datetime => '2026-12-16T11:00' } }.to_json,
         :headers => api_headers.merge('Content-Type' => 'application/json')
    assert_response :created
    assert_equal task['id'], JSON.parse(response.body)['plan_task_id']

    get '/planner/plan_tasks.json', :headers => api_headers
    assert_response :success
    listed = JSON.parse(response.body)['tasks'].detect { |t| t['id'] == task['id'] }
    assert_in_delta 2.0, listed['booked_hours'], 0.01

    post "/planner/plan_tasks/#{task['id']}/toggle.json", :headers => api_headers
    assert_response :success
    assert_equal false, JSON.parse(response.body)['is_open']

    sign_in(@admin)
    get '/planner/plan_tasks'
    assert_response :success
    assert_includes response.body, 'Warehouse rollout'
    assert_includes response.body, 'id="rp-plan-tasks"'
  end

  # ---------- keyboard + ARIA ----------

  test 'the grid chips are keyboard operable buttons' do
    book(@employee, 'Accessible chip', WED, 9, 10)
    sign_in(@admin)
    get '/planner/grid', :params => { :date => WED.to_s, :view => 'week' }
    assert_response :success
    chip = response.body[/<div class="rp-item[^"]*"[^>]*aria-label="Accessible chip"[^>]*>/].to_s
    assert chip.present?, 'no chip with an aria-label'
    assert_includes chip, 'tabindex="0"'
    assert_includes chip, 'role="button"'

    js = File.read(File.expand_path('../../assets/javascripts/planner.js', __dir__))
    assert_includes js, "el.setAttribute('role', 'button')"
    assert_includes js, 'ArrowRight'
  end
end
