require_relative '../wktime_test_helper'

# Phase 6: the plan groups, the plan task details screen, the user and task
# load charts, the planner panel of the issue page and the keyboard editing of
# the Gantt bars.
class PlannerPhase6Test < WktimePagesTestCase
  MON = Date.new(2026, 12, 14)
  TUE = Date.new(2026, 12, 15)
  WED = Date.new(2026, 12, 16)
  FRI = Date.new(2026, 12, 18)

  setup do
    ensure_builtin_groups
    ensure_issue_fixtures
    @previous_rest_api = Setting.rest_api_enabled
    Setting.rest_api_enabled = '1'
    @admin = create_test_user('planner_p6_admin', true)
    %w[A_EMP A_ATTEND A_PLANNER].each { |p| grant_erp_permission(@admin, p) }
    @employee = create_test_user('planner_p6_emp', false)
    WkLeaveCalendar.create!(:name => 'Std 8h', :working_days => '1,2,3,4,5', :hours_per_day => 8, :active => true) unless WkLeaveCalendar.exists?(:name => 'Std 8h')
    WkPlannerCapacity.reset_cache!
    @project = Project.where(:identifier => 'hr-test-project').first
    unless EnabledModule.exists?(:project_id => @project.id, :name => 'issue_tracking')
      EnabledModule.new(:project_id => @project.id, :name => 'issue_tracking').save(:validate => false)
    end
    WkPlannerGantt.reset_project_calendars!
    @previous_user = User.current
    User.current = @admin
  end

  teardown do
    WkPlannerGantt.reset_project_calendars!
    User.current = @previous_user
    Setting.rest_api_enabled = @previous_rest_api
  end

  def api_headers
    { 'X-Redmine-API-Key' => @admin.api_key }
  end

  def issue!(subject, start_date, due_date, attrs = {})
    issue = Issue.new({ :project => @project, :tracker => @tracker, :author => @admin,
                        :subject => subject, :status => @issue_status, :priority => @priority,
                        :start_date => start_date, :due_date => due_date }.merge(attrs))
    save_ignoring_fts(issue)
    User.current = @admin
    issue
  end

  def book(user, title, date, from_hour, to_hour, attrs = {})
    booking = WkResourceBooking.create!({ :user_id => user.id, :item_type => 'meeting', :title => title,
                                          :start_at => Time.zone.local(date.year, date.month, date.day, from_hour, 0),
                                          :end_at => Time.zone.local(date.year, date.month, date.day, to_hour, 0),
                                          :created_by_user_id => @admin.id }.merge(attrs))
    User.current = @admin
    booking
  end

  # ---------- plan groups ----------

  test 'a plan group groups plan tasks and rolls up their hours' do
    group = WkPlanGroup.create!(:name => 'Delivery', :project_id => @project.id, :owner_id => @employee.id)
    task = WkPlanTask.create!(:name => 'Sprint 12', :project_id => @project.id, :plan_group_id => group.id)
    book(@employee, 'Sprint work', MON, 9, 12, :plan_task_id => task.id)
    assert_equal 1, group.tasks.size
    assert_in_delta 3.0, group.booked_hours, 0.01
    assert_equal 1, group.open_task_count
    assert_equal 'Delivery', task.plan_group.name
  end

  test 'the plan groups are created, listed and toggled through the API' do
    post '/planner/plan_groups.json',
         :params => { :plan_group => { :name => 'Delivery', :project_id => @project.id } },
         :headers => api_headers
    assert_response :created
    body = JSON.parse(response.body)
    assert_equal 'Delivery', body['name']
    assert_equal true, body['is_open']

    get '/planner/plan_groups.json', :headers => api_headers
    assert_response :success
    assert_equal ['Delivery'], JSON.parse(response.body)['groups'].map { |g| g['name'] }

    post "/planner/plan_groups/#{body['id']}/toggle.json", :headers => api_headers
    assert_response :success
    assert_equal false, JSON.parse(response.body)['is_open']
    assert_equal false, WkPlanGroup.find(body['id']).is_open
  end

  test 'a plan task can be created inside a group and the screen lists it' do
    group = WkPlanGroup.create!(:name => 'Delivery', :project_id => @project.id)
    post '/planner/plan_tasks.json',
         :params => { :plan_task => { :name => 'Sprint 12', :project_id => @project.id,
                                      :plan_group_id => group.id } },
         :headers => api_headers
    assert_response :created
    body = JSON.parse(response.body)
    assert_equal group.id, body['plan_group_id']
    assert_equal 'Delivery', body['plan_group']

    sign_in(@admin)
    get '/planner/plan_tasks'
    assert_response :success
    assert_includes response.body, 'id="rp-plan-groups"'
    assert_includes response.body, 'Delivery'
    assert_includes response.body, "rp-plan-group-tasks-#{group.id}"
    assert_includes response.body, 'id="rp-plan-group-form"'
    # the page takes back the focus Redmine's defaultFocus puts on the bottom form
    assert_includes response.body, "closest('.rp-cap-filters')"
  end

  test 'the empty plan task message only shows when no plan task exists at all' do
    group = WkPlanGroup.create!(:name => 'Delivery', :project_id => @project.id)
    WkPlanTask.create!(:name => 'Sprint 12', :project_id => @project.id, :plan_group_id => group.id)

    sign_in(@admin)
    get '/planner/plan_tasks'
    assert_response :success
    assert_includes response.body, 'Sprint 12'
    refute_includes response.body, 'No plan task yet.'

    WkPlanTask.delete_all
    get '/planner/plan_tasks'
    assert_includes response.body, 'No plan task yet.'
  end

  # ---------- plan task details ----------

  test 'the plan task detail screen lists the bookings and the hours per employee' do
    task = WkPlanTask.create!(:name => 'Sprint 12', :project_id => @project.id)
    book(@employee, 'Sprint work', MON, 9, 12, :plan_task_id => task.id)
    book(@admin, 'Review', TUE, 9, 10, :plan_task_id => task.id)
    sign_in(@admin)
    get "/planner/plan_tasks/#{task.id}"
    assert_response :success
    body = response.body
    assert_includes body, 'id="rp-plan-task-detail"'
    assert_includes body, 'Sprint work'
    assert_includes body, 'id="rp-plan-task-users"'
    assert_includes body, 'id="rp-plan-task-bookings"'

    get "/planner/plan_tasks/#{task.id}.json", :headers => api_headers
    assert_response :success
    data = JSON.parse(response.body)
    assert_equal 2, data['bookings'].size
    assert_in_delta 4.0, data['total_hours'], 0.01
    assert_equal 2, data['by_user'].size
  end

  test 'the plan task detail of an unknown task answers 404 as JSON' do
    get '/planner/plan_tasks/999999.json', :headers => api_headers
    assert_response :not_found
  end

  # ---------- the charts ----------

  test 'the user load chart answers the hours per employee, capacity and overloaded days' do
    book(@employee, 'Sprint work', MON, 8, 17, :project_id => @project.id) # 9 h: over the 8 h capacity
    get '/planner/users_chart.json', :params => { :start => MON.to_s, :end => FRI.to_s },
                                     :headers => api_headers
    assert_response :success
    data = JSON.parse(response.body)
    assert_equal 5, data['days'].size
    row = data['rows'].detect { |entry| entry['user_id'] == @employee.id }
    assert_not_nil row
    assert_in_delta 9.0, row['booked'], 0.01
    assert_in_delta 40.0, row['capacity'], 0.01
    assert_equal 1, row['overloaded_days']
    assert_in_delta 9.0, row['peak'], 0.01
  end

  test 'the user load chart page and its CSV render' do
    book(@employee, 'Sprint work', MON, 9, 12, :project_id => @project.id)
    sign_in(@admin)
    get '/planner/users_chart', :params => { :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_includes response.body, 'id="rp-users-chart-table"'
    assert_includes response.body, 'rp-users-bar'
    get '/planner/users_chart.csv', :params => { :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_includes response.body, 'Employee'
  end

  test 'the task load chart buckets the hours by plan task, then issue, then unassigned' do
    task = WkPlanTask.create!(:name => 'Sprint 12', :project_id => @project.id)
    issue = issue!('Dark mode polish', MON, FRI)
    book(@employee, 'On the task', MON, 9, 12, :project_id => @project.id, :plan_task_id => task.id)
    book(@employee, 'On the issue', TUE, 9, 12, :project_id => @project.id, :issue_id => issue.id)
    book(@employee, 'Loose', FRI, 9, 11, :project_id => @project.id)
    get '/planner/task_chart.json', :params => { :start => MON.to_s, :end => FRI.to_s },
                                    :headers => api_headers
    assert_response :success
    data = JSON.parse(response.body)
    kinds = data['rows'].map { |row| row['kind'] }
    assert_includes kinds, 'task'
    assert_includes kinds, 'issue'
    assert_includes kinds, 'none'
    task_row = data['rows'].detect { |row| row['kind'] == 'task' }
    assert_equal 'Sprint 12', task_row['name']
    assert_in_delta 3.0, task_row['hours'], 0.01
    assert_equal 1, task_row['bookings']
    assert_equal 1, task_row['people']
    assert_in_delta 8.0, data['total'], 0.01
  end

  test 'the task load chart page and its CSV render' do
    task = WkPlanTask.create!(:name => 'Sprint 12', :project_id => @project.id)
    book(@employee, 'On the task', MON, 9, 12, :project_id => @project.id, :plan_task_id => task.id)
    sign_in(@admin)
    get '/planner/task_chart', :params => { :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_includes response.body, 'id="rp-task-chart-table"'
    assert_includes response.body, "/planner/plan_tasks/#{task.id}"
    get '/planner/task_chart.csv', :params => { :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_includes response.body, 'Sprint 12'
  end

  test 'both charts are entries of the capacity tab strip' do
    sign_in(@admin)
    get '/planner/allocations'
    assert_response :success
    assert_includes response.body, '/planner/users_chart'
    assert_includes response.body, '/planner/task_chart'
  end

  # ---------- the issue page panel ----------

  test 'the planner panel of an issue carries the schedule facts' do
    first = issue!('Design', MON, TUE, :estimated_hours => 40)
    second = issue!('Build', MON + 7, MON + 9)
    User.current = @admin
    IssueRelation.new(:issue_from => first, :issue_to => second,
                      :relation_type => 'precedes', :delay => 0).save(:validate => false)
    User.current = @admin
    Issue.where(:id => second.id).update_all(:start_date => TUE + 1, :due_date => FRI)
    User.current = @admin
    helper = Object.new.extend(WktimeHelper)
    panel = helper.planner_issue_panel(Issue.find(first.id))
    assert_not_nil panel
    assert_equal 2, panel[:duration], 'Monday to Tuesday is two working days'
    assert_nil panel[:soonest], 'a source has no soonest start'
    assert_equal 1, panel[:links].size
    assert_equal second.id, panel[:links].first[:other_id]
    assert_equal 'precedes', panel[:links].first[:type]
  end

  test 'the planner panel flags a duration divergence and offers the soonest start' do
    first = issue!('Design', MON, FRI, :estimated_hours => 10)
    second = issue!('Build', MON, MON + 1)
    User.current = @admin
    IssueRelation.new(:issue_from => first, :issue_to => second,
                      :relation_type => 'precedes', :delay => 0).save(:validate => false)
    User.current = @admin
    Issue.where(:id => second.id).update_all(:start_date => TUE, :due_date => WED)
    User.current = @admin
    helper = Object.new.extend(WktimeHelper)
    assert_equal 'diverged', helper.planner_issue_panel(Issue.find(first.id))[:verdict][:reason]
    panel = helper.planner_issue_panel(Issue.find(second.id))
    assert_equal FRI + 3, panel[:soonest], 'the soonest start is the Monday after the Friday due date'
  end

  test 'the planner panel renders the panel markup on the issue' do
    first = issue!('Design', MON, FRI, :estimated_hours => 10)
    User.current = @admin
    html = ApplicationController.render(:partial => 'wkplanner/issue_allocations',
                                        :assigns => { :issue => Issue.find(first.id) })
    assert_includes html, 'id="wk-planner-issue-allocations"'
    assert_includes html, 'id="wk-planner-issue-panel"'
    assert_includes html, 'wk-planner-flag-diverged'
    assert_includes html, 'Open in planner Gantt'
  end

  test 'a user without the planner privilege gets no panel and sees no allocation line' do
    issue = issue!('Design', MON, TUE)
    plain = create_test_user('planner_p6_plain', false)
    User.current = plain
    assert_nil Object.new.extend(WktimeHelper).planner_issue_panel(Issue.find(issue.id))
    html = ApplicationController.render(:partial => 'wkplanner/issue_allocations',
                                        :assigns => { :issue => Issue.find(issue.id) })
    assert_not_includes html, 'wk-planner-issue-panel'
    assert_not_includes html, 'wk-planner-issue-allocations'
    User.current = @admin
  end

  test 'moving to the soonest start from the issue panel returns to the issue' do
    first = issue!('Design', MON, FRI, :assigned_to_id => @employee.id)
    second = issue!('Build', MON, MON + 1, :assigned_to_id => @employee.id)
    User.current = @admin
    IssueRelation.new(:issue_from => first, :issue_to => second,
                      :relation_type => 'precedes', :delay => 0).save(:validate => false)
    User.current = @admin
    Issue.where(:id => second.id).update_all(:start_date => TUE, :due_date => WED)
    sign_in(@admin)
    post "/planner/gantt/issues/#{second.id}/move",
         :params => { :project_id => @project.id, :start_date => (MON + 7).to_s,
                      :silent => '1', :return_to => 'issue' }
    assert_response :redirect
    assert_includes response.location, "/issues/#{second.id}"
    assert_equal MON + 7, second.reload.start_date
  end

  # ---------- the keyboard bars ----------

  test 'the timeline lists the bars as focusable entries for the keyboard' do
    issue!('Design', MON, TUE, :assigned_to_id => @employee.id)
    sign_in(@admin)
    get '/planner/gantt', :params => { :project_id => @project.id, :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    body = response.body
    assert_includes body, 'id="rp-gantt-bars"'
    assert_includes body, 'class="rp-gantt-bar-a11y" tabindex="0" role="button"'
    assert_includes body, 'aria-label='
    assert_includes body, 'data-issue-id='
  end

  test 'a keyboard move nudges the issue by the given days' do
    task = issue!('Design', MON, TUE, :assigned_to_id => @employee.id)
    post "/planner/gantt/issues/#{task.id}/move.json",
         :params => { :project_id => @project.id, :days => '7', :silent => '1' },
         :headers => api_headers
    assert_response :success
    assert_equal MON + 7, task.reload.start_date
  end
end
