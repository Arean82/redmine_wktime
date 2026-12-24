require_relative '../wktime_test_helper'

# Phase 4 of the planner Gantt: the dependency graph (scheduling and blocking
# links, working-day delays, DAG check), the critical path, the baseline drift,
# the delayed flags, the project progress, the inline add-task, the project drag
# with the mail silencer and the resource graph strip.
class PlannerGanttAdvancedTest < WktimePagesTestCase
  MON = Date.new(2026, 12, 14)
  TUE = Date.new(2026, 12, 15)
  WED = Date.new(2026, 12, 16)
  FRI = Date.new(2026, 12, 18)

  setup do
    ensure_builtin_groups
    ensure_issue_fixtures
    @previous_rest_api = Setting.rest_api_enabled
    Setting.rest_api_enabled = '1'
    @admin = create_test_user('planner_g4_admin', true)
    %w[A_EMP A_ATTEND A_PLANNER].each { |p| grant_erp_permission(@admin, p) }
    @employee = create_test_user('planner_g4_emp', false)
    @colleague = create_test_user('planner_g4_col', false)
    WkLeaveCalendar.create!(:name => 'Std 8h', :working_days => '1,2,3,4,5', :hours_per_day => 8, :active => true) unless WkLeaveCalendar.exists?(:name => 'Std 8h')
    WkPlannerCapacity.reset_cache!
    @project = Project.where(:identifier => 'hr-test-project').first
    unless EnabledModule.exists?(:project_id => @project.id, :name => 'issue_tracking')
      EnabledModule.new(:project_id => @project.id, :name => 'issue_tracking').save(:validate => false)
    end
    # the inline add-task assigns the issue, which needs a member of the project
    # holding a role that may see issues
    role = Role.where(:builtin => 0).order(:id).first
    if role.nil?
      role = Role.new(:name => 'Planner test role',
                      :permissions => [:view_issues, :add_issues, :edit_issues])
      role.save(:validate => false)
    end
    unless Member.exists?(:project_id => @project.id, :user_id => @employee.id)
      Member.new(:project_id => @project.id, :user_id => @employee.id,
                 :role_ids => [role.id]).save(:validate => false)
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

  def issue!(subject, start_date, due_date, attrs = {})
    issue = Issue.new({ :project => @project, :tracker => @tracker, :author => @admin,
                        :subject => subject, :status => @issue_status, :priority => @priority,
                        :start_date => start_date, :due_date => due_date }.merge(attrs))
    save_ignoring_fts(issue)
    User.current = @admin
    issue
  end

  def rows_for(project_id, filters = {})
    User.current = @admin
    WkPlannerGantt.rows(project_id, filters)
  end

  def precedes!(from_issue, to_issue, delay = nil)
    User.current = @admin
    relation = IssueRelation.new(:issue_from => from_issue, :issue_to => to_issue,
                                 :relation_type => 'precedes', :delay => delay)
    relation.save!
    User.current = @admin
    relation
  end

  # ---------- 4.1 dependency graph ----------

  test 'the graph lists precedes as scheduling and blocks as blocking links' do
    first = issue!('Design', MON, TUE)
    second = issue!('Build', WED, FRI)
    third = issue!('Ship', WED, FRI)
    precedes!(first, second)
    User.current = @admin
    IssueRelation.create!(:issue_from => third, :issue_to => first, :relation_type => 'blocks')

    edges = WkPlannerGantt.relations(rows_for(@project.id, :leaf_only => '0'))
    scheduling = edges.detect { |edge| edge[:kind] == 'scheduling' }
    blocking = edges.detect { |edge| edge[:kind] == 'blocking' }
    assert_equal first.id, scheduling[:from_id]
    assert_equal second.id, scheduling[:to_id]
    assert_equal 'precedes', scheduling[:type]
    assert_equal third.id, blocking[:from_id]
    assert_equal first.id, blocking[:to_id]
    assert_equal 'blocks', blocking[:type]
  end

  test 'a successor starting before the due date of its predecessor is a violated link' do
    first = issue!('Design', MON, FRI)
    second = issue!('Build', TUE, FRI)
    precedes!(first, second)
    # Redmine moves the successor to the soonest start on save; the violation
    # is a plan whose dates were set before the link, so the dates are put back.
    Issue.where(:id => second.id).update_all(:start_date => TUE, :due_date => FRI)
    User.current = @admin
    edges = WkPlannerGantt.relations(rows_for(@project.id))
    edge = edges.detect { |entry| entry[:kind] == 'scheduling' }
    assert edge[:violated], 'the link should be violated'
    assert_equal FRI + 3, edge[:earliest_start] # the Monday after the Friday due date

    Issue.where(:id => second.id).update_all(:start_date => MON + 7, :due_date => MON + 11)
    User.current = @admin
    edges = WkPlannerGantt.relations(rows_for(@project.id))
    assert_not edges.detect { |entry| entry[:kind] == 'scheduling' }[:violated]
  end

  test 'the graph reports a cycle instead of pretending the order' do
    first = issue!('Design', MON, TUE)
    second = issue!('Build', WED, FRI)
    edges = [{ :from_id => first.id, :to_id => second.id, :kind => 'scheduling' },
             { :from_id => second.id, :to_id => first.id, :kind => 'scheduling' }]
    assert_not WkPlannerGantt.cycle_free?(edges)
    assert_nil WkPlannerGantt.topological_order(rows_for(@project.id), edges)
    assert WkPlannerGantt.cycle_free?([edges.first])
  end

  # ---------- 4.2 critical path ----------

  test 'the critical path is the zero float chain of the scheduling links' do
    first = issue!('Design', MON, TUE)
    second = issue!('Build', WED, FRI)
    slack = issue!('Docs', MON, TUE)
    precedes!(first, second)
    rows = rows_for(@project.id)
    User.current = @admin
    path = WkPlannerGantt.critical_path(rows, WkPlannerGantt.relations(rows))
    by_id = path[:issues].to_h { |entry| [entry[:id], entry] }
    assert by_id[first.id][:critical], 'the predecessor drives the path'
    assert by_id[second.id][:critical], 'the successor closes the path'
    assert_equal 0, by_id[first.id][:float_days]
    assert_not by_id[slack.id][:critical]
    assert_operator by_id[slack.id][:float_days], :>, 0
    assert_includes path[:critical_ids], second.id
  end

  test 'the critical path page marks the chain and the JSON carries the floats' do
    first = issue!('Design', MON, TUE)
    second = issue!('Build', WED, FRI)
    precedes!(first, second)
    sign_in(@admin)
    get '/planner/gantt', :params => { :project_id => @project.id, :critical => '1',
                                       :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    body = response.body
    assert_includes body, 'rp-gantt-chip-critical'
    assert_includes body, 'Design'
    # the critical path tables sit on the dependencies tab
    get '/planner/gantt', :params => { :project_id => @project.id, :critical => '1', :tab => 'dependencies',
                                       :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_includes response.body, 'id="rp-gantt-critical-table"'
    assert_includes response.body, 'id="rp-gantt-relations"'

    get '/planner/gantt.json', :params => { :project_id => @project.id, :critical => '1',
                                             :start => MON.to_s, :end => FRI.to_s },
                               :headers => api_headers
    assert_response :success
    data = JSON.parse(response.body)
    assert data['critical']
    assert_includes data['critical_path']['critical_ids'], second.id
    row = data['rows'].detect { |entry| entry['id'] == second.id }
    assert row['critical']
    assert_equal 0, row['float_days']
  end

  test 'the critical path setting makes it the default of the screen' do
    first = issue!('Design', MON, TUE)
    second = issue!('Build', WED, FRI)
    precedes!(first, second)
    previous = Setting.plugin_redmine_wktime
    Setting.plugin_redmine_wktime = (previous || {}).merge('wktime_gantt_critical_path' => '1')
    begin
      sign_in(@admin)
      get '/planner/gantt', :params => { :project_id => @project.id, :tab => 'dependencies',
                                         :start => MON.to_s, :end => FRI.to_s }
      assert_response :success
      assert_includes response.body, 'id="rp-gantt-critical-table"'
      get '/planner/gantt.json', :params => { :project_id => @project.id,
                                              :start => MON.to_s, :end => FRI.to_s },
                                 :headers => api_headers
      assert_response :success
      assert JSON.parse(response.body)['critical']
    ensure
      Setting.plugin_redmine_wktime = previous
    end
  end

  # ---------- 4.3 baseline + drift ----------

  test 'capturing a baseline snaps the dates and the drift is signed' do
    task = issue!('Design', MON, TUE)
    rows = rows_for(@project.id)
    captured = WkGanttBaseline.capture(rows, @project.id, @admin, 'Sprint 1')
    assert_equal 1, captured.size
    assert_equal 'Sprint 1', captured.first.label

    Issue.where(:id => task.id).update_all(:due_date => TUE + 3, :start_date => MON + 1)
    User.current = @admin
    rows = rows_for(@project.id)
    drift = WkGanttBaseline.drift(rows, WkGanttBaseline.latest(@project.id))
    entry = drift[task.id]
    assert_equal 1, entry[:start_drift_days]
    assert_equal 3, entry[:due_drift_days]
    assert_equal TUE, entry[:due_date].to_date

    # a second capture replaces the first one, one snapshot per project
    WkGanttBaseline.capture(rows_for(@project.id), @project.id, @admin)
    assert_equal 1, WkGanttBaseline.where(:issue_id => task.id).count
  end

  test 'the baseline can be captured through the page and the drift shows on it' do
    issue!('Design', MON, TUE)
    sign_in(@admin)
    post '/planner/gantt/baseline', :params => { :project_id => @project.id, :label => 'Baseline A',
                                                 :start => MON.to_s, :end => FRI.to_s }
    assert_response :redirect
    assert_equal 1, WkGanttBaseline.where(:project_id => @project.id).count
    get '/planner/gantt', :params => { :project_id => @project.id, :baseline => '1', :tab => 'baseline',
                                       :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_includes response.body, 'id="rp-gantt-baseline-table"'
    assert_includes response.body, 'Baseline A'
  end

  # ---------- 4.4 delay in working days + reschedule ----------

  test 'a relation delay is carried in working days' do
    first = issue!('Design', MON, TUE, :assigned_to_id => @employee.id)
    second = issue!('Build', WED, FRI, :assigned_to_id => @employee.id)
    # a Tuesday due with a 3 calendar day delay reaches the Monday after
    relation = precedes!(first, second, 3)
    edges = WkPlannerGantt.relations(rows_for(@project.id))
    edge = edges.detect { |entry| entry[:id] == relation.id }
    assert_equal 3, edge[:delay]
    assert_equal 3, edge[:delay_working_days]
    assert_equal MON + 7, edge[:earliest_start]
    # three working days after a Friday due is the Wednesday after, five
    # calendar days on
    assert_equal 5, WkPlannerGantt.calendar_delay_for(@employee.id, FRI, 3)
  end

  test 'saving a working-day delay moves the successor and the JSON answers both dates' do
    first = issue!('Design', MON, TUE, :assigned_to_id => @employee.id)
    second = issue!('Build', WED, FRI, :assigned_to_id => @employee.id)
    relation = precedes!(first, second, 0)
    post "/planner/gantt/relations/#{relation.id}.json",
         :params => { :delay_working_days => '2', :project_id => @project.id },
         :headers => api_headers
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 2, body['relation']['delay_working_days']
    # Tuesday due + 1 working day + 2 working days of delay = Friday
    assert_equal FRI.to_s, body['successor']['start']
    assert_equal 2, relation.reload.delay
  end

  test 'rescheduling a project moves the breaking successors to their soonest start' do
    first = issue!('Design', MON, FRI)
    second = issue!('Build', TUE, TUE + 1)
    precedes!(first, second, 0)
    # the relation save moves the successor; the plan that breaks it has the
    # successor back on its old dates
    Issue.where(:id => second.id).update_all(:start_date => TUE, :due_date => TUE + 1)
    post '/planner/gantt/reschedule.json', :params => { :project_id => @project.id },
                                           :headers => api_headers
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 1, body['count']
    moved = body['moved'].first
    assert_equal second.id, moved['id']
    assert_equal MON + 7, Date.parse(moved['to'].to_s)
    assert_equal 1, second.reload.start_date.to_date.cwday # Monday
    assert_equal (second.due_date.to_date - second.start_date.to_date).to_i, 1
  end

  # ---------- 4.5 delayed flags, soonest start, project progress ----------

  test 'a past due unfinished issue is delayed and its project counts it' do
    late = issue!('Late work', MON, TUE)
    done = issue!('Finished', MON, TUE, :done_ratio => 100)
    rows = rows_for(@project.id)
    delayed = WkPlannerGantt.delayed_issues(rows, FRI)
    assert_includes delayed, late.id
    assert_not_includes delayed, done.id
    projects = WkPlannerGantt.delayed_projects(rows, FRI)
    assert_equal 1, projects.size
    assert_equal 1, projects.first[:count]
    assert_equal TUE, projects.first[:earliest_due]
  end

  test 'the soonest start is where an issue could start once its predecessors are honoured' do
    first = issue!('Design', MON, FRI)
    second = issue!('Build', TUE, TUE + 1)
    precedes!(first, second, 0)
    rows = rows_for(@project.id)
    soonest = WkPlannerGantt.soonest_start(rows, WkPlannerGantt.relations(rows))
    assert_equal MON + 7, soonest[second.id]
    assert_nil soonest[first.id]
  end

  test 'the project progress is weighted by the estimate and names the lagging issues' do
    issue!('Big', MON, FRI, :estimated_hours => 30, :done_ratio => 100)
    issue!('Small', MON, FRI, :estimated_hours => 10, :done_ratio => 0)
    progress = WkPlannerGantt.project_progress(rows_for(@project.id), 1)
    entry = progress.detect { |row| row[:project_id] == @project.id }
    assert_equal 75, entry[:done_ratio]
    assert_equal 1, entry[:lowest].size
    assert_equal 'Small', entry[:lowest].first[:subject]
  end

  test 'the gantt page flags the delayed issues and shows the project progress' do
    issue!('Late work', MON, TUE)
    sign_in(@admin)
    get '/planner/gantt', :params => { :project_id => @project.id, :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_includes response.body, 'rp-gantt-chip-delayed'
    get '/planner/gantt', :params => { :project_id => @project.id, :tab => 'baseline',
                                       :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    body = response.body
    assert_includes body, 'id="rp-gantt-delayed"'
    assert_includes body, 'id="rp-gantt-progress"'
    assert_includes body, 'Delayed'
  end

  # ---------- 4.6 inline add-task, drag project row, sort ----------

  test 'the inline add-task creates the issue of the project' do
    post '/planner/gantt/issues.json',
         :params => { :project_id => @project.id, :subject => 'Inline task',
                      :start_date => MON.to_s, :due_date => FRI.to_s,
                      :assigned_to_id => @employee.id, :estimated_hours => '6' },
         :headers => api_headers
    assert_response :created
    body = JSON.parse(response.body)
    assert_not_nil body['row']
    assert_equal 'Inline task', body['row']['subject']
    assert_equal 6.0, body['row']['estimated_hours']
    # a request leaves User.current blank in the test process; the estimate
    # reads through the issue permission, so the session user is put back
    User.current = @admin
    issue = Issue.find(body['id'])
    assert_equal 'Inline task', issue.subject
    assert_equal MON, issue.start_date
    assert_equal @employee.id, issue.assigned_to_id
    assert_equal 6.0, issue.estimated_hours
  end

  test 'the inline add-task form is on the page' do
    issue!('Design', MON, TUE)
    sign_in(@admin)
    get '/planner/gantt', :params => { :project_id => @project.id }
    assert_response :success
    assert_includes response.body, 'id="rp-gantt-add-form"'
    assert_includes response.body, 'id="rp-gantt-add-subject"'
  end

  test 'dragging a project row shifts every issue of the project' do
    first = issue!('Design', MON, TUE)
    second = issue!('Build', WED, FRI)
    post '/planner/gantt/drag.json', :params => { :project_id => @project.id, :days => '2' },
                                     :headers => api_headers
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 2, body['days']
    assert_equal 2, body['count']
    assert_equal MON + 2, first.reload.start_date
    assert_equal FRI + 2, second.reload.due_date
  end

  test 'the mail silencer keeps the moved issues quiet' do
    task = issue!('Design', MON, TUE)
    assert task.notify?
    post '/planner/gantt/drag.json',
         :params => { :project_id => @project.id, :days => '1', :silent => '1' },
         :headers => api_headers
    assert_response :success
    assert_equal true, JSON.parse(response.body)['silent']
    assert_equal TUE + 1, task.reload.due_date
  end

  test 'the task list sorts by the requested key' do
    late = issue!('Zeta', WED, FRI, :done_ratio => 10)
    early = issue!('Alpha', MON, TUE, :done_ratio => 90)
    rows = rows_for(@project.id)
    by_start = WkPlannerGantt.sort_rows(rows, 'start')
    assert_equal [early.id, late.id], by_start.map(&:id)
    by_done = WkPlannerGantt.sort_rows(rows, 'done')
    assert_equal [early.id, late.id], by_done.map(&:id)
    by_subject = WkPlannerGantt.sort_rows(rows, 'subject')
    assert_equal ['Alpha', 'Zeta'], by_subject.map(&:subject)
    assert_equal [early.id, late.id], WkPlannerGantt.sort_rows(rows, 'due').map(&:id)
  end

  # ---------- 4.7 the tools bar ----------

  test 'the tools bar carries the sort, the toggles and the silencer' do
    issue!('Design', MON, TUE)
    sign_in(@admin)
    get '/planner/gantt', :params => { :project_id => @project.id, :sort => 'due', :silent => '1',
                                       :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    body = response.body
    assert_includes body, 'id="rp-gantt-tools"'
    assert_includes body, 'name="sort"'
    assert_includes body, 'name="delays"'
    assert_includes body, 'id="rp-gantt-add-form"'
    assert_includes response.body, 'checked="checked"'
    # the critical path toggle and the reschedule sit on the dependencies tab
    get '/planner/gantt', :params => { :project_id => @project.id, :tab => 'dependencies',
                                       :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_includes response.body, 'id="rp-gantt-dep-tools"'
    assert_includes response.body, 'name="critical"'
    assert_includes response.body, 'id="rp-gantt-reschedule"'
    # the baseline capture sits on the baseline tab
    get '/planner/gantt', :params => { :project_id => @project.id, :tab => 'baseline',
                                       :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_includes response.body, 'id="rp-gantt-baseline-capture"'
    assert_includes response.body, 'id="rp-gantt-baseline-label"'
    get '/planner/gantt.json', :params => { :project_id => @project.id, :sort => 'due', :silent => '1',
                                            :start => MON.to_s, :end => FRI.to_s },
                               :headers => api_headers
    assert_response :success
    data = JSON.parse(response.body)
    assert_equal 'due', data['sort']
    assert data['silent_mail']
  end

  # ---------- 4.8 resource graph strip ----------

  test 'the resource graph strip carries the daily load of every person' do
    issue!('Design', MON, MON, :assigned_to_id => @employee.id, :estimated_hours => 6)
    rows = rows_for(@project.id)
    graph = WkPlannerGantt.resource_graph(rows, MON, MON)
    entry = graph[:users].detect { |user| user[:user_id] == @employee.id }
    assert_equal [6.0], entry[:load]
    assert_equal 6.0, entry[:peak]
    assert_equal 0, entry[:overloaded_days]
    assert_equal [MON.to_s], graph[:days].map(&:to_s)

    sign_in(@admin)
    get '/planner/gantt', :params => { :project_id => @project.id, :tab => 'workload',
                                       :start => MON.to_s, :end => MON.to_s }
    assert_response :success
    assert_includes response.body, 'id="rp-gantt-resource-graph"'
    assert_includes response.body, 'rp-rg-bar'
  end
end
