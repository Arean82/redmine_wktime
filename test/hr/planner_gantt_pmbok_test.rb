require_relative '../wktime_test_helper'

# The PMBOK-lite side of the planner Gantt: the per-project working calendar
# (weekdays, holidays, recurring month-day rules, heatmap thresholds), the
# duration reconciler, the scheduler from an anchor date, the cascade of a move
# (with Redmine's own cascade suppressed), the inline status + note and the
# project calendar editor.
class PlannerGanttPmbokTest < WktimePagesTestCase
  MON = Date.new(2026, 12, 14)
  TUE = Date.new(2026, 12, 15)
  WED = Date.new(2026, 12, 16)
  FRI = Date.new(2026, 12, 18)

  setup do
    ensure_builtin_groups
    ensure_issue_fixtures
    @previous_rest_api = Setting.rest_api_enabled
    Setting.rest_api_enabled = '1'
    @admin = create_test_user('planner_pmk_admin', true)
    %w[A_EMP A_ATTEND A_PLANNER].each { |p| grant_erp_permission(@admin, p) }
    @employee = create_test_user('planner_pmk_emp', false)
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

  def rows_for(project_id, filters = {})
    User.current = @admin
    WkPlannerGantt.rows(project_id, filters)
  end

  def precedes!(from_issue, to_issue, delay = 0)
    User.current = @admin
    relation = IssueRelation.new(:issue_from => from_issue, :issue_to => to_issue,
                                 :relation_type => 'precedes', :delay => delay)
    relation.save!
    # Redmine moves the successor on save; the tests set the dates they want
    User.current = @admin
    relation
  end

  # ---------- the per-project calendar ----------

  test 'a project calendar turns the listed weekdays and holidays into non-working days' do
    row = WkPlannerProjectCalendar.new(:project_id => @project.id)
    row.non_working_weekdays = [6, 7]
    row.holidays = ['2026-12-16']
    row.recurring_holidays = ['12-25']
    assert row.save

    calendar = WkPlannerProjectCalendar.effective(@project.id)
    assert_not_nil calendar
    assert calendar.working?(MON), 'Monday is a working day'
    assert_not calendar.working?(FRI + 1), 'Saturday is non-working'
    assert_not calendar.working?(WED), 'the listed holiday is non-working'
    assert_not calendar.working?(Date.new(2026, 12, 25)), 'the recurring rule closes the day'
    assert calendar.working?(Date.new(2027, 12, 24)), 'another year, another day'
  end

  test 'a recurring Feb 29 rule lands only on leap years' do
    assert WkPlannerProjectCalendar.valid_month_day?('02-29')
    assert_not WkPlannerProjectCalendar.valid_month_day?('02-30')
    assert_not WkPlannerProjectCalendar.valid_month_day?('13-01')
    assert_not WkPlannerProjectCalendar.valid_month_day?('12/25')
    assert_equal Date.new(2028, 2, 29), WkPlannerProjectCalendar.concrete_date('02-29', 2028)
    assert_nil WkPlannerProjectCalendar.concrete_date('02-29', 2027)

    row = WkPlannerProjectCalendar.new(:project_id => @project.id)
    row.recurring_holidays = ['02-29']
    assert row.save
    calendar = WkPlannerProjectCalendar.effective(@project.id)
    assert_not calendar.working?(Date.new(2028, 2, 29))
    assert calendar.working?(Date.new(2027, 2, 28))
  end

  test 'without a project calendar the employee calendar decides' do
    issue!('Design', MON, FRI, :assigned_to_id => @employee.id, :estimated_hours => 10)
    rows = rows_for(@project.id)
    assert_equal 5, WkPlannerGantt.duration_days(rows.first)

    row = WkPlannerProjectCalendar.new(:project_id => @project.id)
    row.non_working_weekdays = [5] # Friday off
    row.save
    WkPlannerGantt.reset_project_calendars!
    User.current = @admin
    rows = rows_for(@project.id)
    assert_equal 4, WkPlannerGantt.duration_days(rows.first), 'the Friday off shortens the span'
  end

  test 'the project calendar shifts the earliest start of a dependency link' do
    first = issue!('Design', MON, TUE)
    second = issue!('Build', WED, FRI)
    first_relation = precedes!(first, second, 0)
    row = WkPlannerProjectCalendar.new(:project_id => @project.id)
    row.non_working_weekdays = [3] # Wednesday off
    row.save
    WkPlannerGantt.reset_project_calendars!
    User.current = @admin
    edges = WkPlannerGantt.relations(rows_for(@project.id))
    edge = edges.detect { |entry| entry[:id] == first_relation.id }
    assert_equal Date.new(2026, 12, 17), edge[:earliest_start], 'Wednesday off pushes the successor to Thursday'
  end

  # ---------- the heatmap thresholds ----------

  test 'the project heatmap thresholds band the load of a day' do
    row = WkPlannerProjectCalendar.new(:project_id => @project.id)
    row.green_light_max = 4
    row.green_normal_max = 6
    row.green_ceiling = 8
    assert row.save
    calendar = WkPlannerProjectCalendar.effective(@project.id)
    assert_equal 'light', calendar.load_band(3)
    assert_equal 'normal', calendar.load_band(5)
    assert_equal 'near', calendar.load_band(7)
    assert_equal 'over', calendar.load_band(9)
  end

  test 'the heatmap follows the project thresholds when the project sets them' do
    issue!('Seven hours', MON, MON, :assigned_to_id => @employee.id, :estimated_hours => 7)
    sign_in(@admin)
    # no project calendar: the 8 h capacity of the person decides (7 h is near)
    get '/planner/gantt', :params => { :project_id => @project.id, :tab => 'workload',
                                       :pane => 'heatmap', :start => MON.to_s, :end => MON.to_s }
    assert_response :success
    assert_includes response.body, 'rp-wl-cell rp-wl-near'
    assert_not_includes response.body, 'data-band="busy"'

    row = WkPlannerProjectCalendar.new(:project_id => @project.id)
    row.green_light_max = 4
    row.green_normal_max = 6
    row.green_ceiling = 8
    assert row.save
    WkPlannerGantt.reset_project_calendars!
    get '/planner/gantt', :params => { :project_id => @project.id, :tab => 'workload',
                                       :pane => 'heatmap', :start => MON.to_s, :end => MON.to_s }
    assert_response :success
    # 7 h is over the 6 h normal threshold and under the 8 h ceiling: the project band is near
    assert_includes response.body, 'data-band="near"'
    assert_not_nil response.body.index('data-band=')

    get '/planner/gantt.json', :params => { :project_id => @project.id, :start => MON.to_s, :end => MON.to_s },
                               :headers => api_headers
    assert_response :success
    banding = JSON.parse(response.body)['banding']
    assert_equal 'project', banding['source']
    assert_equal 6, banding['thresholds']['green_normal_max']
  end

  test 'the heatmap falls back to the capacity when the project has no thresholds' do
    issue!('Seven hours', MON, MON, :assigned_to_id => @employee.id, :estimated_hours => 7)
    get '/planner/gantt.json', :params => { :project_id => @project.id, :start => MON.to_s, :end => MON.to_s },
                               :headers => api_headers
    assert_response :success
    banding = JSON.parse(response.body)['banding']
    assert_equal 'capacity', banding['source']
    assert_nil banding['thresholds']
  end

  # ---------- the duration reconciler ----------

  test 'the duration check compares the working-day hours with the estimate' do
    ok = issue!('Five days forty hours', MON, FRI, :estimated_hours => 40)
    off = issue!('Five days ten hours', MON, FRI, :estimated_hours => 10)
    missing = issue!('No estimate', MON, FRI)
    rows = rows_for(@project.id).to_h { |row| [row.id, row] }
    undated = WkPlannerGantt::Row.new(:id => 903, :subject => 'No dates', :project_id => @project.id,
                                      :estimated_hours => 8.0)

    ok_verdict = WkPlannerGantt.duration_verdict(rows[ok.id])
    assert_equal 'ok', ok_verdict[:reason]
    assert_equal 40.0, ok_verdict[:implied_hours]
    assert_not ok_verdict[:diverged]
    assert_equal 'diverged', WkPlannerGantt.duration_verdict(rows[off.id])[:reason]
    assert_equal 'no_estimate', WkPlannerGantt.duration_verdict(rows[missing.id])[:reason]
    assert_equal 'unscheduled', WkPlannerGantt.duration_verdict(undated)[:reason]
  end

  test 'an explicit tolerance keeps a small divergence quiet' do
    issue!('Five days ten hours', MON, FRI, :estimated_hours => 10)
    row = rows_for(@project.id).first
    assert_equal 'diverged', WkPlannerGantt.duration_verdict(row)[:reason]
    tolerated = WkPlannerGantt.duration_verdict(row, 8.0, 35)
    assert_equal 'ok', tolerated[:reason]
    assert_not tolerated[:diverged]
    assert_equal 35.0, tolerated[:tolerance]
  end

  # ---------- the scheduler ----------

  test 'the schedule passes the anchor through the chain and flags the zero float path' do
    first = issue!('Design', MON, TUE, :assigned_to_id => @employee.id)
    second = issue!('Build', WED, FRI, :assigned_to_id => @employee.id)
    slack = issue!('Docs', MON, TUE, :assigned_to_id => @employee.id)
    precedes!(first, second, 0)
    rows = rows_for(@project.id)
    User.current = @admin
    schedule = WkPlannerGantt.schedule(rows, WkPlannerGantt.relations(rows), MON)
    tasks = schedule[:tasks].to_h { |task| [task[:id], task] }
    assert_equal MON, schedule[:anchor]
    assert_equal MON, tasks[first.id][:early_start]
    assert_equal TUE, tasks[first.id][:early_finish]
    assert_equal WED, tasks[second.id][:early_start]
    assert_equal FRI, tasks[second.id][:early_finish]
    assert_equal 0, tasks[first.id][:float_days]
    assert_includes schedule[:critical_ids], second.id
    # the backward pass anchors each weakly connected component on its own, so
    # the unlinked task is the sole member of its component and has no float
    assert_equal 2, schedule[:components]
    assert_includes schedule[:critical_ids], slack.id
  end

  test 'an issue without dates is unscheduled and so is its successor' do
    undated = WkPlannerGantt::Row.new(:id => 901, :subject => 'Undated', :project_id => @project.id,
                                      :start_date => nil, :due_date => nil)
    successor = WkPlannerGantt::Row.new(:id => 902, :subject => 'After the undated',
                                        :project_id => @project.id,
                                        :start_date => MON, :due_date => TUE)
    edges = [{ :id => 1, :from_id => 901, :to_id => 902, :type => 'precedes', :kind => 'scheduling',
               :delay => 0, :delay_working_days => 0, :earliest_start => nil, :violated => false }]
    schedule = WkPlannerGantt.schedule([undated, successor], edges, MON)
    assert_includes schedule[:unscheduled], 901
    assert_includes schedule[:unscheduled], 902
    assert_empty schedule[:tasks]
  end

  # ---------- the cascade ----------

  test 'a move pushes the successors that would start too early and leaves the rest' do
    first = issue!('Design', MON, TUE, :assigned_to_id => @employee.id)
    second = issue!('Build', WED, FRI, :assigned_to_id => @employee.id)
    unrelated = issue!('Docs', MON, TUE, :assigned_to_id => @employee.id)
    precedes!(first, second, 0)
    rows = rows_for(@project.id)
    User.current = @admin
    edges = WkPlannerGantt.relations(rows)
    updated = WkPlannerGantt.cascade_updates(rows, edges, first.id, MON + 3)[:updated] # Thursday
    assert_equal MON + 3, updated[first.id][:start]
    assert_equal MON + 4, updated[first.id][:due], 'two working days: Thursday and Friday'
    assert_equal MON + 7, updated[second.id][:start], 'the successor moves to the next working day (Monday)'
    assert_equal MON + 9, updated[second.id][:due], 'its own three working days are kept'
    assert_nil updated[unrelated.id]
  end

  test 'a move that leaves the links satisfied pushes nobody' do
    first = issue!('Design', MON, TUE, :assigned_to_id => @employee.id)
    issue!('Build', WED, FRI, :assigned_to_id => @employee.id)
    rows = rows_for(@project.id)
    User.current = @admin
    edges = WkPlannerGantt.relations(rows)
    updated = WkPlannerGantt.cascade_updates(rows, edges, first.id, MON - 1)[:updated] # earlier: nothing to push
    assert_equal [first.id], updated.keys
  end

  # ---------- the native cascade guard ----------

  test 'the planner suppresses the native reschedule only while it writes' do
    design = issue!('Design', MON, TUE)
    successor = issue!('Follows', MON + 2, MON + 3)
    User.current = @admin
    IssueRelation.new(:issue_from => design, :issue_to => successor,
                      :relation_type => 'precedes', :delay => 0).save(:validate => false)
    User.current = @admin
    Issue.where(:id => successor.id).update_all(:start_date => MON + 2, :due_date => MON + 3)
    assert_not WkPlannerCascadeGuard.suppressed?(design.id)

    seen = []
    WkPlannerCascadeGuard.with_suppressed([design.id]) do
      seen << WkPlannerCascadeGuard.suppressed?(design.id)
      seen << WkPlannerCascadeGuard.suppressed?(successor.id)
      User.current = @admin
      moved = Issue.find(design.id)
      moved.start_date = MON + 10
      moved.due_date = MON + 11
      moved.save(:validate => false)
      seen << successor.reload.start_date
    end
    assert_equal [true, false], seen.first(2)
    assert_equal MON + 2, seen.last, 'the successor was not pushed while suppressed'
    assert_not WkPlannerCascadeGuard.suppressed?(design.id), 'the set is restored after the block'

    # outside the guard Redmine's own cascade runs again
    User.current = @admin
    loose = Issue.find(design.id)
    loose.start_date = MON + 17
    loose.due_date = MON + 18
    loose.save(:validate => false)
    assert_operator successor.reload.start_date, :>, MON + 2, 'the native cascade is back outside the guard'
  end

  # ---------- the endpoints ----------

  test 'moving an issue cascades its successors and answers the moved list' do
    first = issue!('Design', MON, TUE, :assigned_to_id => @employee.id)
    second = issue!('Build', WED, FRI, :assigned_to_id => @employee.id)
    precedes!(first, second, 0)
    Issue.where(:id => second.id).update_all(:start_date => WED, :due_date => FRI)
    post "/planner/gantt/issues/#{first.id}/move.json",
         :params => { :project_id => @project.id, :start_date => (MON + 3).to_s, :silent => '1' },
         :headers => api_headers
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 2, body['count']
    assert_equal [first.id, second.id].sort, body['moved'].map { |entry| entry['id'] }.sort
    assert_equal MON + 3, first.reload.start_date
    assert_equal MON + 7, second.reload.start_date
  end

  test 'moving an issue can be given a day delta instead of a date' do
    task = issue!('Design', MON, TUE, :assigned_to_id => @employee.id)
    post "/planner/gantt/issues/#{task.id}/move.json",
         :params => { :project_id => @project.id, :days => '2', :silent => '1' },
         :headers => api_headers
    assert_response :success
    assert_equal MON + 2, task.reload.start_date
  end

  test 'the inline status and note move the status and write the journal note' do
    task = issue!('Design', MON, TUE)
    closed = IssueStatus.where(:is_closed => false).order(:id).last
    post "/planner/gantt/issues/#{task.id}/status_note.json",
         :params => { :status_id => closed.id, :note => 'Waiting on the customer', :silent => '1' },
         :headers => api_headers
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal closed.id, body['status_id']
    assert_equal 'Waiting on the customer', body['note']
    User.current = @admin
    task = Issue.find(task.id)
    assert_equal closed.id, task.status_id
    assert_equal 'Waiting on the customer', task.journals.order(:id).last.notes
  end

  test 'the inline status needs a status or a note' do
    task = issue!('Design', MON, TUE)
    post "/planner/gantt/issues/#{task.id}/status_note.json", :params => {}, :headers => api_headers
    assert_response :unprocessable_entity
  end

  # ---------- the calendar editor ----------

  test 'the project calendar can be saved, read and cleared through the page' do
    sign_in(@admin)
    get '/planner/calendar', :params => { :project_id => @project.id }
    assert_response :success
    assert_includes response.body, 'id="rp-cal-form"'
    assert_includes response.body, 'rp-cal-inherit'

    post '/planner/calendar', :params => { :project_id => @project.id,
                                           :non_working_weekdays => ['6', '7'],
                                           :holidays => "2026-12-16\n2026-12-17",
                                           :recurring_holidays => "12-25\n02-29",
                                           :green_light_max => '4', :green_normal_max => '6',
                                           :green_ceiling => '8' }
    assert_response :redirect
    row = WkPlannerProjectCalendar.for_project(@project.id)
    assert_not_nil row
    assert_equal [6, 7], row.non_working_weekdays
    assert_equal [Date.new(2026, 12, 16), Date.new(2026, 12, 17)], row.holidays
    assert_equal ['12-25', '02-29'], row.recurring_holidays
    assert_equal 8, row.green_ceiling

    get '/planner/calendar.json', :params => { :project_id => @project.id }, :headers => api_headers
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal false, body['inherited']
    assert_equal [6, 7], body['non_working_weekdays']
    assert_equal ['12-25', '02-29'], body['recurring_holidays']
    assert_equal 4, body['thresholds']['green_light_max']

    delete '/planner/calendar.json', :params => { :project_id => @project.id }, :headers => api_headers
    assert_response :success
    assert_equal true, JSON.parse(response.body)['inherited']
    assert_nil WkPlannerProjectCalendar.for_project(@project.id)
  end

  test 'an impossible recurring rule is refused' do
    sign_in(@admin)
    post '/planner/calendar', :params => { :project_id => @project.id,
                                           :recurring_holidays => "02-30" }
    assert_response :unprocessable_entity
    assert_nil WkPlannerProjectCalendar.for_project(@project.id)
  end

  test 'a user without the planner privilege cannot edit the calendar' do
    plain = create_test_user('planner_pmk_plain', false)
    sign_in(plain)
    get '/planner/calendar'
    assert_response :forbidden
  end

  # ---------- what the screen carries ----------

  test 'the gantt JSON carries the schedule, the duration check and the calendar' do
    task = issue!('Design', MON, FRI, :assigned_to_id => @employee.id, :estimated_hours => 10)
    row = WkPlannerProjectCalendar.new(:project_id => @project.id)
    row.non_working_weekdays = [7]
    row.save
    get '/planner/gantt.json', :params => { :project_id => @project.id, :start => MON.to_s, :end => FRI.to_s },
                               :headers => api_headers
    assert_response :success
    data = JSON.parse(response.body)
    assert_equal MON.to_s, data['schedule']['anchor']
    assert_equal [task.id], data['schedule']['critical_ids']
    entry = data['rows'].detect { |item| item['id'] == task.id }
    assert_equal 'diverged', entry['duration_check']['reason']
    assert_equal 40.0, entry['duration_check']['implied_hours']
    assert_equal [7], data['calendar']['non_working_weekdays']
  end

  test 'the gantt page shows the schedule, the duration check and the status panel' do
    issue!('Design', MON, FRI, :assigned_to_id => @employee.id, :estimated_hours => 10)
    sign_in(@admin)
    get '/planner/gantt', :params => { :project_id => @project.id, :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_includes response.body, 'id="rp-gantt-status-panel"'
    # the project calendar is the fifth tab of the Gantt
    assert_includes response.body, 'tab=calendar'
    get '/planner/gantt', :params => { :project_id => @project.id, :tab => 'calendar',
                                       :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_includes response.body, 'id="rp-cal-form"'
    get '/planner/gantt', :params => { :project_id => @project.id, :tab => 'dependencies',
                                       :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_includes response.body, 'id="rp-gantt-schedule-table"'
    get '/planner/gantt', :params => { :project_id => @project.id, :tab => 'baseline',
                                       :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_includes response.body, 'id="rp-gantt-duration-table"'
    assert_includes response.body, 'Diverged'
    # the printed page: landscape Gantt without the screen chrome
    assert_includes response.body, '@media print'
    assert_includes response.body, 'size: A4 landscape'
  end

  # ---------- lowest progress ----------

  test 'the lowest progress list flags the tasks behind their schedule' do
    behind = issue!('Behind schedule', MON - 10, MON - 1,
                    :assigned_to_id => @employee.id, :done_ratio => 10)
    issue!('On track', MON + 5, MON + 14, :assigned_to_id => @employee.id, :done_ratio => 50)
    sign_in(@admin)
    get '/planner/gantt', :params => { :project_id => @project.id, :lowest => '1',
                                       :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_includes response.body, 'class="rp-gantt-chip rp-gantt-chip-lowest"'
    # the list sits on the Baseline tab next to the project progress cards
    get '/planner/gantt', :params => { :project_id => @project.id, :lowest => '1', :tab => 'baseline',
                                       :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_includes response.body, 'id="rp-gantt-lowest"'
    assert_includes response.body, 'id="rp-gantt-lowest-table"'
    get '/planner/gantt/lowest_progress.json', :params => { :project_id => @project.id },
                                               :headers => api_headers
    assert_response :success
    payload = JSON.parse(response.body)
    ids = payload['issues'].map { |entry| entry['id'] }
    assert_includes ids, behind.id
    assert payload['issues'].all? { |entry| entry['lag_days'].to_i >= 1 },
           'a lagging task is not reported as behind'
  end

  # ---------- the delay recalculation ----------

  test 'recalculating the delays corrects a stored delay to the working distance' do
    predecessor = issue!('Chain start', MON, MON + 2, :assigned_to_id => @employee.id)
    successor = issue!('Chain end', MON + 4, MON + 4, :assigned_to_id => @employee.id)
    User.current = @admin
    relation = IssueRelation.new(:issue_from => predecessor, :issue_to => successor,
                                 :relation_type => 'precedes')
    relation.save(:validate => false)
    # Redmine moves the successor on its own rule when the relation is saved: the
    # plan dates are set back, and a wrong stored delay is what the call fixes
    Issue.where(:id => successor.id).update_all(:start_date => MON + 4, :due_date => MON + 4)
    relation.update_column(:delay, 9)
    sign_in(@admin)
    post '/planner/gantt/recalculate_delays.json', :params => { :project_id => @project.id },
                                                   :headers => api_headers
    assert_response :success
    payload = JSON.parse(response.body)
    assert_equal 1, payload['count']
    assert_equal predecessor.id, payload['updated'].first['from_id']
    # the due date (MON+2) to the successor start (MON+4) is two working days, one
    # of them the day a link already adds, i.e. a one day delay
    assert_equal 1, relation.reload.delay
  end

  # The calendar editor keeps its two buttons on one row: Save submits the form
  # it is not nested in (form="rp-cal-form"), the Inherit button is the inline
  # form beside it.
  test 'the calendar editor puts Save and Inherit on one row and shows the saved calendar' do
    calendar = WkPlannerProjectCalendar.new(:project_id => @project.id)
    calendar.non_working_weekdays = [6, 7]
    calendar.holidays = ['2026-01-26']
    calendar.recurring_holidays = ['12-25']
    calendar.green_light_max = 4
    calendar.green_normal_max = 6
    calendar.green_ceiling = 8
    calendar.save!
    WkPlannerGantt.reset_project_calendars!
    sign_in(@admin)
    get '/planner/gantt', :params => { :project_id => @project.id, :tab => 'calendar',
                                       :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    actions = response.body[%r{<div class="rp-cal-actions">.*?</div>}m].to_s
    assert_includes actions, 'id="rp-cal-save"'
    assert_includes actions, 'form="rp-cal-form"'
    assert_includes actions, 'id="rp-cal-inherit-form"'
    assert_includes actions, 'id="rp-cal-inherit-btn"'
    # the saved calendar is shown, not the inherited one
    assert_includes response.body, '2026-01-26'
    assert_includes response.body, 'id="rp-cal-holidays"'
  end
end
