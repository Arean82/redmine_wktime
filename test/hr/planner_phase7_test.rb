require_relative '../wktime_test_helper'

# Phase 7: the pulse_plan leftovers — issue pins with pin-cascade conflicts, the
# per-component schedule anchor and the fixed map, quick-add subtask, relation
# delete (freed subgraph), task delete (pristine guard), the working-day
# offsets and the stretch proposals of the leveling screen.
class PlannerPhase7Test < WktimePagesTestCase
  MON = Date.new(2026, 12, 14)
  TUE = Date.new(2026, 12, 15)
  WED = Date.new(2026, 12, 16)
  FRI = Date.new(2026, 12, 18)

  setup do
    ensure_builtin_groups
    ensure_issue_fixtures
    @previous_rest_api = Setting.rest_api_enabled
    Setting.rest_api_enabled = '1'
    @admin = create_test_user('planner_p7_admin', true)
    %w[A_EMP A_ATTEND A_PLANNER].each { |p| grant_erp_permission(@admin, p) }
    @employee = create_test_user('planner_p7_emp', false)
    WkLeaveCalendar.create!(:name => 'Std 8h', :working_days => '1,2,3,4,5', :hours_per_day => 8, :active => true) unless WkLeaveCalendar.exists?(:name => 'Std 8h')
    WkPlannerCapacity.reset_cache!
    @project = Project.where(:identifier => 'hr-test-project').first
    unless EnabledModule.exists?(:project_id => @project.id, :name => 'issue_tracking')
      EnabledModule.new(:project_id => @project.id, :name => 'issue_tracking').save(:validate => false)
    end
    role = Role.where(:builtin => 0).order(:id).first
    if role.nil?
      role = Role.new(:name => 'Planner p7 role',
                      :permissions => [:view_issues, :add_issues, :edit_issues, :manage_issue_relations,
                                       :delete_issues])
      role.save(:validate => false)
    end
    unless Member.exists?(:project_id => @project.id, :user_id => @employee.id)
      Member.new(:project_id => @project.id, :user_id => @employee.id,
                 :role_ids => [role.id]).save(:validate => false)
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
    User.current = @admin
    relation
  end

  # ---------- the working-day offsets ----------

  test 'a working-day offset is signed and skips the weekend' do
    assert_equal 4, WkPlannerGantt.working_day_offset(MON, FRI, @project.id, @employee.id)
    assert_equal(-4, WkPlannerGantt.working_day_offset(FRI, MON, @project.id, @employee.id))
    assert_equal 0, WkPlannerGantt.working_day_offset(MON, MON, @project.id, @employee.id)
    # Saturday rounds forward to Monday, so Friday to Saturday is one working day
    assert_equal 1, WkPlannerGantt.working_day_offset(FRI, FRI + 1, @project.id, @employee.id)
    assert_equal FRI, WkPlannerGantt.prior_working_on_or_before(FRI + 2, @project.id, @employee.id)
  end

  # ---------- the schedule anchor and the fixed map ----------

  test 'each component of the graph is anchored on its own' do
    a1 = issue!('A1', MON, TUE)
    a2 = issue!('A2', WED, FRI)
    b1 = issue!('B1', MON + 14, MON + 15)
    before(b1)
    precedes!(a1, a2, 0)
    rows = rows_for(@project.id)
    User.current = @admin
    schedule = WkPlannerGantt.schedule(rows, WkPlannerGantt.relations(rows), MON)
    tasks = schedule[:tasks].to_h { |task| [task[:id], task] }
    assert_equal 2, schedule[:components]
    assert_equal 0, tasks[a1.id][:float_days], 'the tight component stays critical'
    assert_equal 0, tasks[b1.id][:float_days], 'the far component is not pushed by the first one'
  end

  test 'the fixed map holds a task at its given start whatever its predecessors say' do
    first = issue!('Design', MON, TUE)
    second = issue!('Build', MON + 7, MON + 9)
    precedes!(first, second, 0)
    rows = rows_for(@project.id)
    User.current = @admin
    edges = WkPlannerGantt.relations(rows)
    pinned_start = MON + 21
    schedule = WkPlannerGantt.schedule(rows, edges, MON, { second.id => pinned_start })
    task = schedule[:tasks].detect { |entry| entry[:id] == second.id }
    assert_equal pinned_start, task[:early_start]
  end

  # ---------- pins and the pin-cascade conflict ----------

  test 'a pinned successor is held and the conflict is reported' do
    first = issue!('Design', MON, TUE, :assigned_to_id => @employee.id)
    second = issue!('Build', WED, FRI, :assigned_to_id => @employee.id)
    precedes!(first, second, 0)
    Issue.where(:id => second.id).update_all(:start_date => WED, :due_date => FRI)
    rows = rows_for(@project.id)
    User.current = @admin
    edges = WkPlannerGantt.relations(rows)
    plan = WkPlannerGantt.cascade_updates(rows, edges, first.id, MON + 7, [second.id])
    assert_equal [first.id], plan[:updated].keys, 'the pinned successor is not moved'
    conflict = plan[:pin_conflicts].first
    assert_equal first.id, conflict[:predecessor]
    assert_equal second.id, conflict[:pinned_task]
    assert_equal WED, conflict[:pinned_date]
    assert_operator conflict[:required_date], :>, WED
  end

  test 'the pin endpoint toggles the pin of an issue' do
    task = issue!('Design', MON, TUE)
    post "/planner/gantt/issues/#{task.id}/pin.json", :headers => api_headers
    assert_response :success
    assert_equal true, JSON.parse(response.body)['pinned']
    assert WkPlannerIssuePin.pinned?(task.id)

    get '/planner/gantt.json', :params => { :project_id => @project.id, :start => MON.to_s, :end => FRI.to_s },
                               :headers => api_headers
    assert_response :success
    data = JSON.parse(response.body)
    assert_includes data['pinned_ids'], task.id
    row = data['rows'].detect { |entry| entry['id'] == task.id }
    assert_equal true, row['pinned']

    post "/planner/gantt/issues/#{task.id}/pin.json", :headers => api_headers
    assert_response :success
    assert_equal false, JSON.parse(response.body)['pinned']
    assert_not WkPlannerIssuePin.pinned?(task.id)
  end

  test 'moving an issue reports the pin conflict in the answer' do
    first = issue!('Design', MON, TUE, :assigned_to_id => @employee.id)
    second = issue!('Build', WED, FRI, :assigned_to_id => @employee.id)
    precedes!(first, second, 0)
    Issue.where(:id => second.id).update_all(:start_date => WED, :due_date => FRI)
    WkPlannerIssuePin.pin(Issue.find(second.id), @admin)
    post "/planner/gantt/issues/#{first.id}/move.json",
         :params => { :project_id => @project.id, :start_date => (MON + 7).to_s, :silent => '1' },
         :headers => api_headers
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 1, body['count'], 'only the moved issue changes'
    assert_equal 1, body['pin_conflicts'].size
    assert_equal second.id, body['pin_conflicts'].first['pinned_task']
    assert_equal WED, second.reload.start_date
  end

  # ---------- quick-add subtask ----------

  test 'the quick-add subtask creates a child with the parent dates and a blocks link' do
    parent = issue!('Design', MON, FRI)
    post "/planner/gantt/issues/#{parent.id}/subtasks.json",
         :params => { :subject => 'Colour pass' }, :headers => api_headers
    assert_response :created
    body = JSON.parse(response.body)
    assert_equal parent.id, body['parent_issue_id']
    assert_equal true, body['blocks_relation_added']
    User.current = @admin
    child = Issue.find(body['id'])
    assert_equal 'Colour pass', child.subject
    assert_equal parent.id, child.parent_id
    assert_equal MON, child.start_date
    assert_equal FRI, child.due_date
    User.current = @admin
    relation = IssueRelation.where(:issue_from_id => child.id, :issue_to_id => parent.id,
                                   :relation_type => 'blocks').first
    assert_not_nil relation
  end

  test 'the quick-add subtask needs a subject' do
    parent = issue!('Design', MON, FRI)
    post "/planner/gantt/issues/#{parent.id}/subtasks.json",
         :params => { :subject => '  ' }, :headers => api_headers
    assert_response :unprocessable_entity
  end

  # ---------- relation delete + freed successor ----------

  test 'removing a scheduling link frees the successor back to the earliest its predecessors allow' do
    first = issue!('Design', MON, TUE, :assigned_to_id => @employee.id)
    other = issue!('Review', MON, WED, :assigned_to_id => @employee.id)
    successor = issue!('Build', MON + 7, MON + 8, :assigned_to_id => @employee.id)
    precedes!(first, successor, 0)
    loose = precedes!(other, successor, 0)
    # the successor sits where the later predecessor (Wednesday due) pushed it
    Issue.where(:id => successor.id).update_all(:start_date => WED + 1, :due_date => FRI)
    delete "/planner/gantt/relations/#{loose.id}.json",
           :params => { :project_id => @project.id }, :headers => api_headers
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 1, body['count']
    assert_equal WED, successor.reload.start_date, 'the earlier predecessor now decides: Tuesday due -> Wednesday'
    assert_nil IssueRelation.find_by(:id => loose.id)
  end

  test 'removing a closure link touches no issue' do
    first = issue!('Design', MON, TUE)
    second = issue!('Build', WED, FRI)
    User.current = @admin
    relation = IssueRelation.create!(:issue_from => first, :issue_to => second,
                                     :relation_type => 'blocks')
    delete "/planner/gantt/relations/#{relation.id}.json",
           :params => { :project_id => @project.id }, :headers => api_headers
    assert_response :success
    assert_equal 0, JSON.parse(response.body)['count']
    assert_equal WED, second.reload.start_date
  end

  # ---------- task delete ----------

  test 'a pristine task can be deleted from the Gantt' do
    task = issue!('Scratch', MON, TUE)
    delete "/planner/gantt/issues/#{task.id}.json", :headers => api_headers
    assert_response :success
    assert_nil Issue.find_by(:id => task.id)
  end

  test 'a task with a child is refused with a conflict' do
    parent = issue!('Design', MON, TUE)
    issue!('Child', MON, TUE, :parent_id => parent.id)
    delete "/planner/gantt/issues/#{parent.id}.json", :headers => api_headers
    assert_response :conflict
    assert_not_nil Issue.find_by(:id => parent.id)
  end

  # ---------- stretch proposals ----------

  test 'an overfilled issue gets a stretch proposal with the day deltas' do
    # 20 h over two working days = 10 h/day against the 8 h capacity
    issue!('Design', MON, TUE, :assigned_to_id => @employee.id, :estimated_hours => 20)
    rows = rows_for(@project.id)
    proposals = WkPlannerGantt.stretch_proposals(rows, MON, FRI, 8.0, 'level')
    proposal = proposals.detect { |entry| entry[:subject] == 'Design' }
    assert_not_nil proposal
    assert_equal 1, proposal[:stretch_days], '20 h / 8 h = 3 working days, two are already booked'
    assert_equal 'stretch', proposal[:kind]
    assert_equal 1, proposal[:end_date_delta_days], 'one more working day: the Wednesday'
    assert_in_delta 10.0, proposal[:per_day_before], 0.01
    assert_in_delta 6.67, proposal[:per_day_after], 0.01
    assert_in_delta 0.0, proposal[:residual_over_hours], 0.01

    smooth = WkPlannerGantt.stretch_proposals(rows, MON, FRI, 8.0, 'smooth')
    assert_equal 'stretch_withheld', smooth.detect { |entry| entry[:subject] == 'Design' }[:kind]
  end

  test 'the balancing screen and its JSON carry the stretch proposals' do
    issue!('Design', MON, TUE, :assigned_to_id => @employee.id, :estimated_hours => 20)
    sign_in(@admin)
    get '/planner/balancing', :params => { :start => MON.to_s, :end => FRI.to_s,
                                           :project_id => @project.id }
    assert_response :success
    assert_includes response.body, 'id="rp-balancing-stretch"'
    assert_includes response.body, 'Design'
    get '/planner/balancing.json', :params => { :start => MON.to_s, :end => FRI.to_s,
                                                 :project_id => @project.id },
                                    :headers => api_headers
    assert_response :success
    data = JSON.parse(response.body)
    assert_equal 1, data['stretch'].size
    assert_equal 'stretch', data['stretch'].first['kind']
  end

  # ---------- the page markup of the new controls ----------

  test 'the timeline carries the pin, subtask and delete controls of a bar' do
    issue!('Design', MON, TUE, :assigned_to_id => @employee.id)
    sign_in(@admin)
    get '/planner/gantt', :params => { :project_id => @project.id, :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    body = response.body
    assert_includes body, 'id="rp-gantt-pin-form"'
    assert_includes body, 'id="rp-gantt-pin-toggle"'
    assert_includes body, 'data-pin-label="Pin"'
    assert_includes body, 'data-unpin-label="Unpin"'
    assert_includes body, 'id="rp-gantt-subtask-form"'
    assert_includes body, 'id="rp-gantt-subtask-subject"'
    assert_includes body, 'id="rp-gantt-task-delete-form"'
    assert_includes body, 'data-confirm="Delete this task? This cannot be undone."'
  end

  test 'the task list shows the pinned chip of a pinned issue' do
    task = issue!('Design', MON, TUE, :assigned_to_id => @employee.id)
    WkPlannerIssuePin.pin(task, @admin)
    sign_in(@admin)
    get '/planner/gantt', :params => { :project_id => @project.id, :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_includes response.body, 'title="Pinned"'
    assert_includes response.body, 'rp-gantt-chip rp-gantt-chip-soonest'
  end

  test 'the dependency table carries the remove-link button with its confirm' do
    first = issue!('Design', MON, TUE)
    second = issue!('Build', WED, FRI)
    precedes!(first, second, 0)
    sign_in(@admin)
    get '/planner/gantt', :params => { :project_id => @project.id, :tab => 'dependencies',
                                       :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    body = response.body
    assert_includes body, 'Remove link'
    assert_includes body, 'data-confirm="Remove this dependency link?"'
  end

  test 'the balancing stretch table carries the apply button in level mode only' do
    issue!('Design', MON, TUE, :assigned_to_id => @employee.id, :estimated_hours => 20)
    sign_in(@admin)
    get '/planner/balancing', :params => { :start => MON.to_s, :end => FRI.to_s,
                                           :project_id => @project.id }
    assert_response :success
    assert_includes response.body, 'id="rp-balancing-stretch"'
    assert_includes response.body, 'Apply stretch'

    get '/planner/balancing', :params => { :start => MON.to_s, :end => FRI.to_s,
                                           :project_id => @project.id, :mode => 'smooth' }
    assert_response :success
    assert_includes response.body, 'Withheld'
    assert_not_includes response.body, 'Apply stretch'
  end

  # ---------- applying a stretch ----------

  test 'applying a stretch moves the due date out and pushes the successors' do
    task = issue!('Design', MON, TUE, :assigned_to_id => @employee.id, :estimated_hours => 20)
    successor = issue!('Build', WED, FRI, :assigned_to_id => @employee.id)
    precedes!(task, successor, 0)
    Issue.where(:id => successor.id).update_all(:start_date => WED, :due_date => FRI)
    post '/planner/balancing/stretch.json',
         :params => { :issue_id => task.id, :silent => '1' }, :headers => api_headers
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 1, body['stretch_days']
    assert_equal 1, body['end_date_delta_days']
    assert_equal 2, body['count'], 'the stretched issue and its pushed successor'
    assert_equal WED, task.reload.due_date, '20 h over three working days'
    assert_equal MON, task.start_date, 'the start stays'
    assert_equal WED + 1, successor.reload.start_date, 'the successor follows the later due date'
  end

  test 'a stretch is refused in smooth mode and when the issue needs none' do
    task = issue!('Design', MON, TUE, :assigned_to_id => @employee.id, :estimated_hours => 20)
    post '/planner/balancing/stretch.json',
         :params => { :issue_id => task.id, :mode => 'smooth' }, :headers => api_headers
    assert_response :unprocessable_entity
    assert_equal TUE, task.reload.due_date

    small = issue!('Small', MON, TUE, :assigned_to_id => @employee.id, :estimated_hours => 8)
    post '/planner/balancing/stretch.json',
         :params => { :issue_id => small.id }, :headers => api_headers
    assert_response :unprocessable_entity
  end

  # ---------- resize (set_duration) ----------

  test 'resizing a bar moves only the due date and pushes the successors' do
    task = issue!('Design', MON, TUE, :assigned_to_id => @employee.id)
    successor = issue!('Build', WED, FRI, :assigned_to_id => @employee.id)
    precedes!(task, successor, 0)
    Issue.where(:id => successor.id).update_all(:start_date => WED, :due_date => FRI)
    post "/planner/gantt/issues/#{task.id}/duration.json",
         :params => { :project_id => @project.id, :due_date => (TUE + 3).to_s, :silent => '1' },
         :headers => api_headers
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 2, body['count']
    assert_equal MON, task.reload.start_date, 'the start stays'
    assert_equal TUE + 3, task.due_date, 'the due date moved out'
    assert_equal MON + 7, successor.reload.start_date, 'the successor follows the new due date (next working day)'
  end

  test 'a resize can be given a day delta and cannot move the due before the start' do
    task = issue!('Design', MON, TUE, :assigned_to_id => @employee.id)
    post "/planner/gantt/issues/#{task.id}/duration.json",
         :params => { :project_id => @project.id, :days => '2', :silent => '1' },
         :headers => api_headers
    assert_response :success
    assert_equal TUE + 2, task.reload.due_date
    assert_equal MON, task.start_date

    post "/planner/gantt/issues/#{task.id}/duration.json",
         :params => { :project_id => @project.id, :due_date => (MON - 1).to_s },
         :headers => api_headers
    assert_response :unprocessable_entity
    assert_equal TUE + 2, task.reload.due_date
  end

  test 'the canvas edge drag and Shift+arrow talk to the duration endpoint' do
    issue!('Design', MON, TUE, :assigned_to_id => @employee.id)
    sign_in(@admin)
    get '/planner/gantt', :params => { :project_id => @project.id, :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_includes response.body, 'Shift+arrow resizes it'
    # the bar list carries the id the keyboard handler posts with
    assert_includes response.body, 'data-issue-id='
  end

  # ---------- the dependency picker ----------

  test 'adding a precedes link through the picker moves the successor' do
    first = issue!('Design', MON, TUE, :assigned_to_id => @employee.id)
    second = issue!('Build', MON + 7, MON + 8, :assigned_to_id => @employee.id)
    post '/planner/gantt/relations.json',
         :params => { :from_id => first.id, :to_id => second.id, :relation_type => 'precedes',
                      :delay_working_days => '1', :silent => '1' },
         :headers => api_headers
    assert_response :created
    body = JSON.parse(response.body)
    assert_equal 'scheduling', body['relation']['kind']
    assert_equal first.id, body['relation']['from_id']
    # Tuesday due + 1 working day + 1 working day of delay = Thursday
    assert_equal WED + 1, second.reload.start_date
    assert_operator body['count'], :>=, 1
  end

  test 'adding a blocks link leaves the dates alone' do
    first = issue!('Design', MON, TUE, :assigned_to_id => @employee.id)
    second = issue!('Build', MON + 7, MON + 8, :assigned_to_id => @employee.id)
    post '/planner/gantt/relations.json',
         :params => { :from_id => first.id, :to_id => second.id, :relation_type => 'blocks' },
         :headers => api_headers
    assert_response :created
    assert_equal 'blocking', JSON.parse(response.body)['relation']['kind']
    assert_equal MON + 7, second.reload.start_date
  end

  test 'the picker refuses the same issue on both sides' do
    task = issue!('Design', MON, TUE)
    post '/planner/gantt/relations.json',
         :params => { :from_id => task.id, :to_id => task.id, :relation_type => 'precedes' },
         :headers => api_headers
    assert_response :unprocessable_entity
  end

  test 'the dependencies tab carries the add-link picker' do
    issue!('Design', MON, TUE)
    sign_in(@admin)
    get '/planner/gantt', :params => { :project_id => @project.id, :tab => 'dependencies',
                                       :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    body = response.body
    assert_includes body, 'id="rp-gantt-relation-form"'
    assert_includes body, 'id="rp-gantt-relation-from"'
    assert_includes body, 'id="rp-gantt-relation-to"'
    assert_includes body, 'id="rp-gantt-relation-type"'
    assert_includes body, 'id="rp-gantt-relation-add"'
  end

  # ---------- the notes drawer ----------

  test 'the gantt JSON carries the last journal notes of an issue' do
    issue!('Design', MON, TUE)
    User.current = @admin
    fresh = Issue.find_by(:subject => 'Design')
    fresh.init_journal(@admin, 'Waiting on the customer')
    fresh.save
    User.current = @admin
    get '/planner/gantt.json', :params => { :project_id => @project.id, :start => MON.to_s, :end => FRI.to_s },
                               :headers => api_headers
    assert_response :success
    row = JSON.parse(response.body)['rows'].detect { |entry| entry['subject'] == 'Design' }
    assert_equal 'Waiting on the customer', row['notes'].first['notes']
    assert_not_nil row['notes'].first['author']
  end

  test 'the timeline carries the notes drawer' do
    issue!('Design', MON, TUE)
    sign_in(@admin)
    get '/planner/gantt', :params => { :project_id => @project.id, :start => MON.to_s, :end => FRI.to_s }
    assert_response :success
    assert_includes response.body, 'id="rp-gantt-notes"'
    assert_includes response.body, 'id="rp-gantt-notes-list"'
  end

  # ---------- the issue page date form ----------

  test 'the issue panel saves both dates and cascades' do
    first = issue!('Design', MON, TUE, :assigned_to_id => @employee.id)
    second = issue!('Build', WED, FRI, :assigned_to_id => @employee.id)
    precedes!(first, second, 0)
    Issue.where(:id => second.id).update_all(:start_date => WED, :due_date => FRI)
    sign_in(@admin)
    post "/planner/gantt/issues/#{first.id}/dates",
         :params => { :project_id => @project.id, :start_date => (MON + 3).to_s,
                      :due_date => (MON + 4).to_s, :silent => '1', :return_to => 'issue' }
    assert_response :redirect
    assert_includes response.location, "/issues/#{first.id}"
    assert_equal MON + 3, first.reload.start_date
    assert_equal MON + 4, first.due_date
    assert_equal MON + 7, second.reload.start_date, 'the successor followed through the cascade'
  end

  test 'the issue panel offers the date form' do
    task = issue!('Design', MON, TUE, :estimated_hours => 8)
    User.current = @admin
    html = ApplicationController.render(:partial => 'wkplanner/issue_allocations',
                                        :assigns => { :issue => Issue.find(task.id) })
    assert_includes html, "/planner/gantt/issues/#{task.id}/dates"
    assert_includes html, 'name="start_date"'
    assert_includes html, 'name="due_date"'
    assert_includes html, 'Save dates'
  end

  test 'a date form with the due before the start is refused' do
    task = issue!('Design', MON, TUE)
    post "/planner/gantt/issues/#{task.id}/dates.json",
         :params => { :project_id => @project.id, :start_date => TUE.to_s, :due_date => MON.to_s },
         :headers => api_headers
    assert_response :unprocessable_entity
    assert_equal MON, task.reload.start_date
  end

  def before(task)
    assert_not_nil task
  end
end
