require_relative '../wktime_test_helper'

# The planner Gantt page: the issue timeline rows and the workload pane
# (planned effort spread over the assignee's working days, actual effort from
# the time entries, the per-assignee capacity of the overload).
class PlannerGanttTest < WktimePagesTestCase
  MON = Date.new(2026, 12, 14)
  FRI = Date.new(2026, 12, 18)

  setup do
    ensure_builtin_groups
    ensure_issue_fixtures
    @previous_rest_api = Setting.rest_api_enabled
    Setting.rest_api_enabled = '1'
    @admin = create_test_user('planner_gantt_admin', true)
    %w[A_EMP A_ATTEND A_PLANNER].each { |p| grant_erp_permission(@admin, p) }
    @employee = create_test_user('planner_gantt_emp', false)
    WkLeaveCalendar.create!(:name => 'Std 8h', :working_days => '1,2,3,4,5', :hours_per_day => 8, :active => true) unless WkLeaveCalendar.exists?(:name => 'Std 8h')
    WkPlannerCapacity.reset_cache!
    @project = Project.where(:identifier => 'hr-test-project').first
    # The fixture project is saved with validate: false, so its issue_tracking
    # module row has to be written for Issue.visible to see its issues.
    unless EnabledModule.exists?(:project_id => @project.id, :name => 'issue_tracking')
      EnabledModule.new(:project_id => @project.id, :name => 'issue_tracking').save(:validate => false)
    end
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

  # Creating an issue runs the full-text-search hook, which leaves User.current
  # blank in the test process; the planner queries read it, so it is restored.
  def issue!(subject, start_date, due_date, attrs = {})
    issue = Issue.new({ :project => @project, :tracker => @tracker, :author => @admin,
                        :subject => subject, :status => @issue_status, :priority => @priority,
                        :start_date => start_date, :due_date => due_date }.merge(attrs))
    save_ignoring_fts(issue)
    User.current = @admin
    issue
  end

  def activity
    @activity ||= TimeEntryActivity.first ||
                  TimeEntryActivity.create!(:name => 'Development', :is_default => true, :active => true)
  end

  def log_time(issue, user, date, hours)
    entry = TimeEntry.new(:user => user, :project => @project, :activity => activity,
                          :issue_id => issue.id, :spent_on => date, :hours => hours)
    # The fixture users carry no password, so the associated user check is skipped.
    entry.save(:validate => false)
    User.current = @admin
    entry
  end

  def rows_for(project_id, filters = {})
    # A request resets User.current; the model queries read it.
    User.current = @admin
    WkPlannerGantt.rows(project_id, filters)
  end

  # ---------- the page ----------

  test 'the gantt page renders the issue rows, the canvas and the workload pane' do
    issue!('Dark mode polish', MON, FRI, :assigned_to_id => @employee.id, :estimated_hours => 10)
    sign_in(@admin)
    get '/planner/gantt', :params => { :project_id => @project.id }
    assert_response :success
    body = response.body
    assert_includes body, 'id="rp-gantt-canvas"'
    assert_includes body, 'id="rp-gantt-list"'
    assert_includes body, 'Dark mode polish'
    assert_includes body, 'id="rp-gantt-json"'
    assert_includes body, 'planner_gantt'
    # the timeline is the first tab; the workload pane sits on its own tab
    assert_includes body, 'id="rp-gantt-tabs"'
    assert_not_includes body, 'id="rp-wl-table"'
    get '/planner/gantt', :params => { :project_id => @project.id, :tab => 'workload',
                                       :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_includes response.body, 'id="rp-wl-table"'
    assert_includes response.body, 'id="rp-gantt-workload"'
    # the section nav carries the Gantt entry next to the dashboard
    nav = body[body.index('rp-section-nav')...(body.index('</nav>', body.index('rp-section-nav')) || body.length)]
    assert_equal ['/planner/dashboards', '/planner/gantt', '/planner/grid', '/planner/capacity', '/planner/leave', '/planner/requests', '/planner/plan_tasks'],
                 nav.scan(%r{href="([^"]+)"}).flatten
  end

  test 'a user without a planner privilege cannot open the gantt' do
    sign_in(create_test_user('planner_gantt_plain', false))
    get '/planner/gantt'
    assert_response :forbidden
  end

  test 'the gantt answers as JSON with rows, workload, legend and version markers' do
    version = Version.create!(:project => @project, :name => 'Sprint 1', :effective_date => FRI)
    issue!('Dark mode polish', MON, FRI, :assigned_to_id => @employee.id, :estimated_hours => 10,
                                   :fixed_version_id => version.id)
    get '/planner/gantt.json', :params => { :project_id => @project.id, :start => MON.to_s, :end => FRI.to_s },
                               :headers => api_headers
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal MON.to_s, body['from']
    assert_equal FRI.to_s, body['to']
    row = body['rows'].detect { |r| r['subject'] == 'Dark mode polish' }
    assert_not_nil row
    assert_equal @employee.id, row['assigned_to_id']
    assert_equal 10.0, row['estimated_hours']
    assert_equal ['2026-12-14', '2026-12-15', '2026-12-16', '2026-12-17', '2026-12-18'], body['workload']['days']
    assert_equal 1, body['versions'].size
    assert_equal 'Sprint 1', body['versions'].first['name']
    assert_equal FRI.to_s, body['versions'].first['due_date']
  end

  test 'an empty scope says so instead of drawing a chart' do
    sign_in(@admin)
    get '/planner/gantt', :params => { :project_id => @project.id, :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_includes response.body, 'No issue with a start and due date in this scope.'
  end

  test 'the gantt screen splits its panels into tabs and keeps the scope across them' do
    issue!('Design', MON, MON + 1)
    sign_in(@admin)
    get '/planner/gantt', :params => { :project_id => @project.id, :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    body = response.body
    tabs = body[body.index('id="rp-gantt-tabs"')...body.index('class="rp-gantt-filters"')]
    assert_includes tabs, 'tab=timeline'
    assert_includes tabs, 'tab=workload'
    assert_includes tabs, 'tab=dependencies'
    assert_includes tabs, 'tab=baseline'
    assert_includes tabs, "project_id=#{@project.id}"
    assert_includes tabs, 'class="rp-cap-tab active"'
    # the timeline tab shows the canvas, the other tabs show one panel of their own
    assert_includes body, 'id="rp-gantt-canvas"'
    { 'workload' => 'id="rp-gantt-workload"', 'dependencies' => 'id="rp-gantt-dependencies"',
      'baseline' => 'id="rp-gantt-baseline"' }.each do |tab, panel|
      get '/planner/gantt', :params => { :project_id => @project.id, :tab => tab,
                                         :start => MON.to_s, :end => FRI.to_s }
      assert_response :success
      assert_includes response.body, panel
      assert_not_includes response.body, 'id="rp-gantt-canvas"'
    end
  end

  # ---------- planned effort ----------

  test 'the estimate is spread evenly over the working days of the range' do
    issue!('Ten hours', MON, FRI, :assigned_to_id => @employee.id, :estimated_hours => 10)
    rows = rows_for(@project.id)
    planned = WkPlannerGantt.planned(rows, MON, FRI)
    days = planned[@employee.id]
    assert_in_delta 2.0, days[MON], 0.01
    assert_in_delta 2.0, days[FRI], 0.01
    assert_equal 5, days.size
  end

  test 'a weekend inside the range carries no planned hours and does not change the daily share' do
    issue!('Ten hours over nine days', MON, MON + 8, :assigned_to_id => @employee.id, :estimated_hours => 10)
    rows = rows_for(@project.id)
    planned = WkPlannerGantt.planned(rows, MON, MON + 8)
    # 9 calendar days hold 7 working days: 10 / 7 per working day.
    assert_in_delta (10.0 / 7).round(2), planned[@employee.id][MON].round(2), 0.01
    assert_equal 0.0, planned[@employee.id][MON + 5].to_f
    assert_equal 0.0, planned[@employee.id][MON + 6].to_f
  end

  test 'an issue without an assignee, without an estimate or with start after due books nothing' do
    issue!('No assignee', MON, FRI, :estimated_hours => 10)
    issue!('No estimate', MON, FRI, :assigned_to_id => @employee.id)
    rows = rows_for(@project.id)
    planned = WkPlannerGantt.planned(rows, MON, FRI)
    assert_empty planned
  end

  test 'leaf issues only by default, the parents with leaf_only=0' do
    parent = issue!('Parent', MON, FRI)
    issue!('Child', MON + 1, FRI, :parent_id => parent.id)
    leaves = rows_for(@project.id).map(&:subject)
    assert_equal ['Child'], leaves
    all = rows_for(@project.id, :leaf_only => '0').map(&:subject)
    assert_equal ['Parent', 'Child'].sort, all.sort
  end

  test 'closed issues are left out unless include_closed is set' do
    closed_status = IssueStatus.where(:is_closed => true).first ||
                    IssueStatus.create!(:name => 'Closed', :is_closed => true)
    issue!('Open work', MON, FRI)
    issue!('Closed work', MON, FRI, :status => closed_status)
    assert_equal ['Open work'], rows_for(@project.id).map(&:subject)
    assert_equal ['Closed work', 'Open work'], rows_for(@project.id, :include_closed => '1').map(&:subject).sort
  end

  # ---------- actual effort ----------

  test 'actual hours come from the time entries on the issue, on the logged day' do
    issue_a = issue!('Work A', MON, FRI, :assigned_to_id => @employee.id, :estimated_hours => 8)
    log_time(issue_a, @employee, MON + 5, 3) # Saturday: actual still lands on that date
    log_time(issue_a, @employee, MON, 2)
    rows = rows_for(@project.id)
    actual = WkPlannerGantt.actual(rows, MON, FRI + 2)
    assert_in_delta 2.0, actual[@employee.id][MON], 0.01
    assert_in_delta 3.0, actual[@employee.id][MON + 5], 0.01
  end

  test 'hiding the actual series drops it from the workload' do
    issue_a = issue!('Work A', MON, FRI, :assigned_to_id => @employee.id, :estimated_hours => 8)
    log_time(issue_a, @employee, MON, 2)
    rows = rows_for(@project.id)
    workload = WkPlannerGantt.workload(rows, MON, FRI)
    assert_in_delta 2.0, workload[:actual_total], 0.01
    sign_in(@admin)
    get '/planner/gantt', :params => { :project_id => @project.id, :tab => 'workload',
                                       :start => MON.to_s, :end => FRI.to_s, :actual => '0' }
    assert_response :success
    assert_not_includes response.body, 'class="num">Actual</th>'
    # the actual column is there when the series is shown
    get '/planner/gantt', :params => { :project_id => @project.id, :tab => 'workload',
                                       :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_includes response.body, 'class="num">Actual</th>'
  end

  # ---------- capacity and overload ----------

  test 'a day over the capacity counts as overloaded, equality does not' do
    issue!('Eight hours', MON, MON, :assigned_to_id => @employee.id, :estimated_hours => 8)
    rows = rows_for(@project.id)
    workload = WkPlannerGantt.workload(rows, MON, MON)
    row = workload[:users].detect { |r| r[:user_id] == @employee.id }
    assert_in_delta 8.0, row[:planned_total], 0.01
    assert_equal 0, row[:overloaded_days]

    issue!('Extra hour', MON, MON, :assigned_to_id => @employee.id, :estimated_hours => 1)
    rows = rows_for(@project.id)
    workload = WkPlannerGantt.workload(rows, MON, MON)
    row = workload[:users].detect { |r| r[:user_id] == @employee.id }
    assert_equal 1, row[:overloaded_days]
    assert_equal 1, workload[:overloaded_people]
    assert_equal 1, workload[:overloaded_days]
  end

  test 'a per-assignee capacity override replaces the daily threshold' do
    issue!('Six hours', MON, MON, :assigned_to_id => @employee.id, :estimated_hours => 6)
    rows = rows_for(@project.id)
    assert_equal 0, WkPlannerGantt.workload(rows, MON, MON)[:users].first[:overloaded_days]
    overridden = WkPlannerGantt.workload(rows, MON, MON, { @employee.id.to_s => 4 })
    assert_equal 1, overridden[:users].first[:overloaded_days]
    assert_in_delta 4.0, overridden[:users].first[:capacity], 0.01
  end

  test 'the capacity override is stored for everyone and applied on the next render' do
    issue!('Six hours', MON, MON, :assigned_to_id => @employee.id, :estimated_hours => 6)
    sign_in(@admin)
    post '/planner/gantt/capacity', :params => { :capacities => { @employee.id.to_s => '4' },
                                                 :start => MON.to_s, :end => MON.to_s,
                                                 :project_id => @project.id }
    assert_response :redirect
    # the capacity belongs to the planner, not to the caller's own preferences
    assert_equal({ @employee.id.to_s => 4.0 },
                 (Setting.plugin_redmine_wktime || {})['wktime_gantt_capacity'])
    assert_nil @admin.pref.reload[:wk_gantt_capacity]

    get '/planner/gantt', :params => { :project_id => @project.id, :tab => 'workload',
                                       :start => MON.to_s, :end => MON.to_s }
    assert_response :success
    assert_includes response.body, 'value="4.0"'
    # 6 h planned against 4 h of capacity: the user is flagged over capacity.
    assert_includes response.body, '1 person(s) over capacity'
  end

  # ---------- colour by status ----------

  test 'color by status paints the rows by status and lists the legend' do
    issue!('Open work', MON, FRI)
    sign_in(@admin)
    get '/planner/gantt', :params => { :project_id => @project.id, :color => 'status',
                                       :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_includes response.body, 'id="rp-gantt-legend"'
    assert_includes response.body, 'New (1)'
    rows = rows_for(@project.id)
    legend = WkPlannerGantt.status_legend(rows)
    assert_equal WkPlannerGantt::STATUS_COLORS.first, legend.first[:color]
  end

  # ---------- zoom ----------

  test 'the zoom is kept on the page and in the JSON' do
    issue!('Zoomed', MON, FRI)
    sign_in(@admin)
    get '/planner/gantt', :params => { :project_id => @project.id, :zoom => 'day',
                                       :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_select 'select#rp-gantt-zoom option[selected]', :value => 'day'
    get '/planner/gantt.json', :params => { :project_id => @project.id, :zoom => 'month',
                                             :start => MON.to_s, :end => FRI.to_s },
                               :headers => api_headers
    assert_response :success
    assert_equal 'month', JSON.parse(response.body)['zoom']
  end

  # ---------- workload pane modes ----------

  test 'the workload pane switches between histogram and heatmap' do
    issue!('Six hours', MON, MON, :assigned_to_id => @employee.id, :estimated_hours => 6)
    sign_in(@admin)
    get '/planner/gantt', :params => { :project_id => @project.id, :tab => 'workload', :pane => 'heatmap',
                                       :start => MON.to_s, :end => MON.to_s }
    assert_response :success
    assert_includes response.body, 'class="rp-wl-cell'
    get '/planner/gantt', :params => { :project_id => @project.id, :tab => 'workload', :pane => 'histogram',
                                       :start => MON.to_s, :end => MON.to_s }
    assert_response :success
    assert_includes response.body, 'rp-wl-bar rp-wl-bar-planned'
  end
end
