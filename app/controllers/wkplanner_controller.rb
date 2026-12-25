class WkplannerController < WkbaseController
  menu_item :wkattendance
  include WktimeHelper
  include WkleaverequestHelper
  include WksurveyHelper

  VIEWS = %w[day week month].freeze
  SCOPES = %w[all me].freeze
  METRICS = %w[availability spent].freeze
  # The pages the planner's entry URL can open on. Dashboard is the default.
  LANDINGS = %w[dashboard planner capacity leave].freeze
  # The task list sort keys of the Gantt.
  GANTT_SORTS = %w[start due done subject].freeze
  # The tabs of the Gantt screen.
  GANTT_TABS = %w[timeline workload dependencies baseline calendar].freeze

  before_action :require_login
  before_action :check_planner_perm

  # The planner memoises the work calendars, the leave calendars, the working
  # days and the FTE of the process (WkPlannerCapacity) so a screen that walks a
  # range of dates does not query per person and day. A write that changes any
  # of them drops the memo for the next request.
  after_action :reset_planner_caches, :only => [:planner_calendar, :booking_save, :booking_destroy,
                                                :planner_items, :planner_item_split, :balancing_apply,
                                                :planner_request_decide, :leave_create, :leave_approve,
                                                :leave_reject]

  # The scrap planner pages are plain Redmine pages (#main.nosidebar):
  # no ERPmine shell, no aside menu.
  layout :planner_layout

  # The planner answers JSON as well: the grid, the capacity, forecast,
  # balancing and dashboard figures, and the booking and leave write calls.
  accept_api_auth :landing, :landing_save, :gantt, :gantt_capacity,
                  :users_chart, :task_chart,
                  :gantt_relation_save, :gantt_baseline, :gantt_reschedule,
                  :gantt_issue_add, :gantt_drag, :gantt_issue_move,
                  :gantt_issue_status, :planner_calendar,
                  :allocations, :issues_chart, :utilization, :ghosts,
                  :planner_requests, :planner_request_decide, :plan_tasks, :plan_task_toggle,
                  :plan_groups, :plan_group_toggle, :plan_task_detail,
                  :gantt_issue_pin, :gantt_subtask_add, :gantt_relation_delete, :gantt_issue_delete,
                  :gantt_issue_duration, :gantt_issue_dates, :gantt_relation_create,
                  :balancing_stretch, :balancing_apply,
                  :index, :capacity, :forecast, :balancing, :dashboard,
                  :planner_items, :planner_item_split, :planner_issues,
                  :planner_queries, :planner_query_destroy,
                  :booking_save, :booking_destroy,
                  :widget_add, :widget_remove, :widget_move,
                  :leave, :leave_approvals, :leave_new, :leave_create, :leave_approve, :leave_reject

  # The planner entry URL (/planner, /wkplanner) opens the landing page: the
  # Dashboard unless the user picked another one (or the plugin setting does).
  def landing
    redirect_to planner_landing_path
  end

  # Stores the landing page the planner opens on for the current user.
  def landing_save
    key = params[:landing].to_s
    key = 'dashboard' unless LANDINGS.include?(key)
    pref = User.current.pref
    pref[:wk_planner_landing] = key
    pref.save
    return render(:json => { :landing => key, :path => planner_landing_path(key) }) if api_request?
    redirect_to planner_landing_path(key)
  end

  # Gantt: the issue timeline of the selected project with the workload pane
  # (planned hours by assignee, actual hours by the user who logged them) and
  # the scheduling side: the dependency graph, the critical path, the baseline
  # drift, the delayed issues and the resource graph strip.
  def gantt
    @project_id = params[:project_id].presence
    @user_id = params[:user_id].presence
    @leaf_only = params[:leaf_only].to_s != '0'
    @include_closed = params[:include_closed].to_s == '1'
    @show_actual = params[:actual].to_s != '0'
    @zoom = %w[day week month].include?(params[:zoom].to_s) ? params[:zoom].to_s : 'week'
    @color_by_status = params[:color].to_s == 'status'
    @pane_mode = params[:pane].to_s == 'heatmap' ? 'heatmap' : 'histogram'
    @tab = GANTT_TABS.include?(params[:tab].to_s) ? params[:tab].to_s : 'timeline'
    @sort = GANTT_SORTS.include?(params[:sort].to_s) ? params[:sort].to_s : 'start'
    @critical = gantt_flag(:critical, 'critical_path')
    @show_delays = params[:delays].to_s != '0'
    @show_baseline = params[:baseline].to_s != '0'
    @show_resource_graph = params[:resource_graph].to_s != '0'
    @silent_mail = gantt_flag(:silent, 'mail_silencer')
    @projects = Project.active.order(:name).to_a
    @project_name = @project_id.present? ? @projects.detect { |project| project.id == @project_id.to_i }&.name : nil
    @users = visible_planner_users
    @user_names = @users.map { |user| [user.id, user.name] }.to_h
    @rows = WkPlannerGantt.sort_rows(WkPlannerGantt.rows(@project_id, :user_id => @user_id,
                                                                     :leaf_only => @leaf_only,
                                                                     :include_closed => @include_closed), @sort)
    @rows_truncated = WkPlannerGantt.rows_truncated?
    @row_ids = @rows.map(&:id)
    # The graph the plan is computed on is the row set the write calls work on
    # (every assignee, parents and closed issues included), so a dependency that
    # reaches outside the current filter still constrains the visible rows and
    # the cascade, the critical path and the schedule all speak about the same
    # graph. The tables below show only the rows the screen selected.
    @graph_rows = WkPlannerGantt.rows(@project_id, :leaf_only => '0', :include_closed => '1')
    @calendar = WkPlannerProjectCalendar.for_project(@project_id)
    @calendar_thresholds = @calendar.nil? ? nil : @calendar.thresholds
    @from, @to = gantt_range
    @workload = WkPlannerGantt.workload(@rows, @from, @to, planner_capacity_thresholds, @calendar&.green_ceiling)
    @legend = WkPlannerGantt.status_legend(@rows)
    @versions = WkPlannerGantt.version_markers(@rows, @from, @to)
    @relations = WkPlannerGantt.relations(@graph_rows)
    @cycle = !WkPlannerGantt.cycle_free?(@relations)
    @critical_path = WkPlannerGantt.critical_path(@graph_rows, @relations)
    @soonest = WkPlannerGantt.soonest_start(@graph_rows, @relations)
    @drift = WkGanttBaseline.drift(@rows, WkGanttBaseline.latest(@project_id))
    @baseline_label = @drift.values.map { |entry| entry[:label] }.compact.first
    @delayed = WkPlannerGantt.delayed_issues(@rows)
    @delayed_projects = WkPlannerGantt.delayed_projects(@rows)
    @progress = WkPlannerGantt.project_progress(@rows)
    @resource_graph = WkPlannerGantt.resource_graph(@rows, @from, @to, planner_capacity_thresholds,
                                                    @calendar&.green_ceiling)
    @pinned_ids = WkPlannerIssuePin.pinned_ids(@project_id)
    # the delete guard of the status panel: only a pristine task (no children,
    # no journal besides its creation one) may be deleted
    @child_counts = @row_ids.any? ? Issue.where(:parent_id => @row_ids).group(:parent_id).count : {}
    @journal_counts = @row_ids.any? ? Journal.where(:journalized_type => 'Issue', :journalized_id => @row_ids)
                                            .group(:journalized_id).count : {}
    fixed = @graph_rows.select { |row| @pinned_ids.include?(row.id) && row.start_date.present? }
                       .to_h { |row| [row.id, row.start_date.to_date] }
    @schedule = WkPlannerGantt.schedule(@graph_rows, @relations, nil, fixed)
    @verdicts = @rows.to_h do |row|
      [row.id, WkPlannerGantt.duration_verdict(row, WkPlannerGantt::DEFAULT_THRESHOLD, gantt_tolerance)]
    end
    respond_to do |format|
      format.html
      format.json { render :json => gantt_json }
    end
  end

  # The dependency link of the Gantt: the delay of a precedes link in working
  # days. The successor is moved to its new earliest start (the way Redmine
  # moves it when a relation is saved); silent=1 leaves the mail alone.
  def gantt_relation_save
    link = IssueRelation.find_by(:id => params[:id])
    if link.nil?
      render :json => { :error => l(:notice_not_found) }, :status => :not_found
      return
    end
    unless User.current.allowed_to?(:edit_issues, link.issue_from.project)
      render :json => { :error => l(:notice_not_authorized) }, :status => :forbidden
      return
    end
    working = params[:delay_working_days].to_i
    working = 0 if working < 0
    due = link.issue_from.due_date || link.issue_from.start_date
    link.delay = WkPlannerGantt.calendar_delay_for(link.issue_to.assigned_to_id || link.issue_from.assigned_to_id,
                                                   due, working)
    link.issue_to.notify = false if params[:silent].to_s == '1'
    # Redmine's own relation save reschedules the successor on its calendar-blind
    # rule; the planner moves it (and the chain behind it) on the project
    # calendar just below.
    saved = WkPlannerCascadeGuard.with_suppressed([link.issue_from_id, link.issue_to_id]) { link.save }
    unless saved
      render :json => { :errors => link.errors.full_messages }, :status => :unprocessable_entity
      return
    end
    if link.relation_type.to_s == IssueRelation::TYPE_PRECEDES
      gantt_push_successor_of(link, working, params[:silent].to_s == '1')
    end
    rows = gantt_rows(params[:project_id])
    edge = WkPlannerGantt.relations(rows).detect { |entry| entry[:id] == link.id }
    respond_to do |format|
      format.json { render :json => { :relation => edge.nil? ? nil : gantt_relation_json(edge),
                                      :successor => gantt_issue_dates_json(link.issue_to.reload) } }
      format.html { redirect_to gantt_back_path }
    end
  end

  # The baseline snapshot of the Gantt: captures the current dates, estimate and
  # progress of the rows, so the timeline can show the signed drift.
  def gantt_baseline
    rows = gantt_rows(params[:project_id])
    if rows.empty?
      render :json => { :error => l(:label_wk_planner_gantt_no_issues) }, :status => :unprocessable_entity
      return
    end
    unless gantt_can_edit?(rows)
      render :json => { :error => l(:notice_not_authorized) }, :status => :forbidden
      return
    end
    captured = WkGanttBaseline.capture(rows, params[:project_id].presence, User.current, params[:label])
    drift = WkGanttBaseline.drift(rows, captured.to_h { |row| [row.issue_id, row] })
    respond_to do |format|
      format.json { render :json => { :count => captured.size,
                                      :captured_at => captured.first.captured_at,
                                      :label => captured.first.label, :baseline => drift } }
      format.html { redirect_to gantt_back_path }
    end
  end

  # Reschedules the project: every issue that breaks a dependency (a predecessor
  # finishing too late for its successor) is moved to its soonest start, the
  # working-day delay of the link included. Only the dates move.
  def gantt_reschedule
    rows = gantt_rows(params[:project_id])
    edges = WkPlannerGantt.relations(rows)
    soonest = WkPlannerGantt.soonest_start(rows, edges)
    silent = params[:silent].to_s == '1'
    pinned = WkPlannerIssuePin.pinned_ids(params[:project_id].presence)
    updated = {}
    held = []
    rows.each do |row|
      target = soonest[row.id]
      next if target.nil? || target <= row.start_date.to_date
      if pinned.include?(row.id)
        held << row.id
        next
      end
      # the working-day duration is kept, the way a single move keeps it
      due = WkPlannerGantt.advance_working_days(row.assigned_to_id, target,
                                                WkPlannerGantt.duration_days(row) - 1, row.project_id)
      updated[row.id] = { :start => target, :due => due }
    end
    applied = apply_planner_dates(updated, silent)
    return render_planner_denied(applied[:denied]) if applied[:denied].any?
    moved = applied[:moved]
    WkPlannerAudit.record('project_rescheduled', :project_id => params[:project_id].presence,
                                                 :moved => moved.size, :pinned_held => held.size)
    respond_to do |format|
      format.json { render :json => { :moved => moved, :count => moved.size, :silent => silent,
                                      :pinned => held } }
      format.html { redirect_to gantt_back_path }
    end
  end

  # The inline add-task of the Gantt: a new issue of the project with the dates
  # typed into the task list.
  def gantt_issue_add
    project = Project.find_by(:id => params[:project_id])
    if project.nil?
      render :json => { :error => l(:notice_not_found) }, :status => :not_found
      return
    end
    unless User.current.allowed_to?(:add_issues, project)
      render :json => { :error => l(:notice_not_authorized) }, :status => :forbidden
      return
    end
    tracker = Tracker.find_by(:id => params[:tracker_id]) || project.trackers.order(:id).first
    issue = Issue.new(:project => project, :tracker => tracker, :author => User.current,
                      :subject => params[:subject].to_s.strip,
                      :status => IssueStatus.where(:is_closed => false).order(:id).first,
                      :priority => IssuePriority.where(:is_default => true).first || IssuePriority.order(:id).first,
                      :start_date => parse_date(params[:start_date]),
                      :due_date => parse_date(params[:due_date]),
                      :assigned_to_id => params[:assigned_to_id].presence,
                      :estimated_hours => params[:estimated_hours].presence)
    unless issue.valid?
      render :json => { :errors => issue.errors.full_messages }, :status => :unprocessable_entity
      return
    end
    issue.save
    rows = gantt_rows(project.id)
    row = rows.detect { |entry| entry.id == issue.id }
    respond_to do |format|
      format.json do
        render :json => { :id => issue.id, :subject => issue.subject,
                          :row => row.nil? ? nil : gantt_row_json(row) }, :status => :created
      end
      format.html { redirect_to gantt_back_path }
    end
  end

  # Moving one issue of the Gantt with the cascade: the issue keeps its working-day
  # duration from the new start, every successor that would start before its
  # earliest start (the project calendar of the predecessor plus the link delay)
  # is pushed too. Redmine's own cascade is suppressed while the planner writes
  # the dates, so the calendar-aware dates stand.
  def gantt_issue_move
    project_id = params[:project_id].presence
    rows = gantt_rows(project_id)
    row = rows.detect { |entry| entry.id == params[:id].to_i }
    if row.nil?
      render :json => { :error => l(:notice_not_found) }, :status => :not_found
      return
    end
    issue = Issue.find_by(:id => row.id)
    unless issue.present? && User.current.allowed_to?(:edit_issues, issue.project)
      render :json => { :error => l(:notice_not_authorized) }, :status => :forbidden
      return
    end
    start_date = parse_date(params[:start_date]) || gantt_shifted_date(row.start_date, params[:days], row)
    # a start date never lands on a non-working day of the row's calendar
    start_date = WkPlannerGantt.next_working_on_or_after(start_date, row.project_id, row.assigned_to_id) if start_date
    if start_date.nil?
      render :json => { :errors => [l(:label_wk_planner_gantt_start_date_missing)] },
             :status => :unprocessable_entity
      return
    end
    edges = WkPlannerGantt.relations(rows)
    pinned = WkPlannerIssuePin.pinned_ids(project_id)
    plan = WkPlannerGantt.cascade_updates(rows, edges, row.id, start_date, pinned)
    updated = plan[:updated]
    conflicts = plan[:pin_conflicts]
    silent = params[:silent].to_s == '1' || gantt_setting('mail_silencer')
    applied = apply_planner_dates(updated, silent)
    return render_planner_denied(applied[:denied]) if applied[:denied].any?
    moved = applied[:moved]
    WkPlannerAudit.record('issue_moved', :project_id => project_id.presence || row.project_id, :issue_id => row.id,
                                          :from => row.start_date, :to => start_date,
                                          :moved => moved.size, :pin_conflicts => conflicts.size)
    WkPlannerAudit.record('pin_cascade_conflict', :project_id => project_id.presence || row.project_id,
                                                   :issue_id => row.id, :conflicts => conflicts.size) if conflicts.any?
    respond_to do |format|
      format.json do
        render :json => { :moved => moved, :count => moved.size, :silent => silent,
                          :pin_conflicts => conflicts.map { |conflict|
                            { :predecessor => conflict[:predecessor],
                              :pinned_task => conflict[:pinned_task],
                              :required_date => conflict[:required_date],
                              :pinned_date => conflict[:pinned_date] }
                          } }
      end
      format.html do
        redirect_to(params[:return_to].to_s == 'issue' ? "/issues/#{row.id}" : gantt_back_path)
      end
    end
  end

  # Pins or unpins an issue of the Gantt: a pinned issue is held at its saved
  # dates by the cascade, its successors move around it.
  def gantt_issue_pin
    issue = Issue.find_by(:id => params[:id])
    if issue.nil?
      render :json => { :error => l(:notice_not_found) }, :status => :not_found
      return
    end
    unless User.current.allowed_to?(:edit_issues, issue.project)
      render :json => { :error => l(:notice_not_authorized) }, :status => :forbidden
      return
    end
    pinned = WkPlannerIssuePin.toggle(issue, User.current)
    WkPlannerAudit.record('issue_pin_toggled', :project_id => issue.project_id, :issue_id => issue.id,
                                               :pinned => pinned)
    respond_to do |format|
      format.json { render :json => { :id => issue.id, :pinned => pinned } }
      format.html { redirect_to gantt_back_path }
    end
  end

  # The quick-add subtask of the Gantt: a child of the source issue that
  # inherits the source's dates (so the parent envelope keeps its span) and, as
  # a best effort, blocks the parent. The project comes from the loaded source
  # issue, never from the request.
  def gantt_subtask_add
    source = Issue.visible(User.current).find_by(:id => params[:id])
    if source.nil?
      render :json => { :error => l(:notice_not_found) }, :status => :not_found
      return
    end
    project = source.project
    unless User.current.allowed_to?(:add_issues, project)
      render :json => { :error => l(:notice_not_authorized) }, :status => :forbidden
      return
    end
    subject = params[:subject].to_s.strip
    if subject.empty?
      render :json => { :errors => [l(:label_wk_planner_gantt_subtask_subject)] },
             :status => :unprocessable_entity
      return
    end
    tracker = project.trackers.order(:id).first
    if tracker.nil?
      render :json => { :errors => [l(:label_wk_planner_gantt_no_tracker)] }, :status => :unprocessable_entity
      return
    end
    child = Issue.new(:project => project, :tracker => tracker, :author => User.current,
                      :subject => subject, :parent_id => source.id,
                      :start_date => source.start_date, :due_date => source.due_date,
                      :status => IssueStatus.where(:is_closed => false).order(:id).first,
                      :priority => IssuePriority.where(:is_default => true).first || IssuePriority.order(:id).first)
    unless child.valid?
      render :json => { :errors => child.errors.full_messages }, :status => :unprocessable_entity
      return
    end
    child.save
    relation_added = add_subtask_blocks_relation(child, source)
    WkPlannerAudit.record('subtask_added', :parent_issue_id => source.id, :issue_id => child.id,
                                           :blocks_relation_added => relation_added)
    respond_to do |format|
      format.json do
        render :json => { :id => child.id, :subject => child.subject, :parent_issue_id => source.id,
                          :blocks_relation_added => relation_added }, :status => :created
      end
      format.html { redirect_to gantt_back_path }
    end
  end

  # Removes a dependency link of the Gantt. A scheduling link (precedes/follows)
  # frees its successor: the successor (and the successors behind it) move back
  # to the earliest day the remaining predecessors allow. A closure link
  # (blocks/blocked) is removed only - no issue is touched.
  def gantt_relation_delete
    link = IssueRelation.find_by(:id => params[:id])
    if link.nil?
      render :json => { :error => l(:notice_not_found) }, :status => :not_found
      return
    end
    project = link.issue_from.project
    unless User.current.allowed_to?(:manage_issue_relations, project)
      render :json => { :error => l(:notice_not_unauthorized) }, :status => :forbidden
      return
    end
    kind = link.relation_type.to_s
    scheduling = kind == IssueRelation::TYPE_PRECEDES || kind == IssueRelation::TYPE_FOLLOWS
    successor_id = kind == IssueRelation::TYPE_PRECEDES ? link.issue_to_id : link.issue_from_id
    link.destroy
    freed = scheduling ? gantt_free_successor(project.id, successor_id) : []
    WkPlannerAudit.record('relation_deleted', :project_id => project.id, :relation_id => params[:id],
                                              :relation_type => kind, :freed => freed.size)
    respond_to do |format|
      format.json do
        render :json => { :deleted => true, :relation_id => params[:id].to_i,
                          :relation_type => kind, :freed => freed, :count => freed.size }
      end
      format.html { redirect_to gantt_back_path }
    end
  end

  # Deletes a task of the Gantt. Only a pristine issue (no children, no journal
  # besides its creation one) may go, so a task with history is refused.
  def gantt_issue_delete
    issue = Issue.visible(User.current).find_by(:id => params[:id])
    if issue.nil?
      render_planner_error({ :error => l(:notice_not_found) }, :not_found)
      return
    end
    unless User.current.allowed_to?(:edit_issues, issue.project)
      render_planner_error({ :error => l(:notice_not_unauthorized) }, :forbidden)
      return
    end
    children = Issue.where(:parent_id => issue.id).count
    journals = Journal.where(:journalized_type => 'Issue', :journalized_id => issue.id).count
    if children > 0 || journals > 1
      # the panel offers Delete only for a pristine task; the refusal is still
      # answered on both channels - JSON for the API, a flash for the page
      render_planner_error({ :error => l(:label_wk_planner_gantt_task_not_pristine),
                             :children => children, :journals => journals }, :conflict)
      return
    end
    issue_id = issue.id
    issue.destroy
    WkPlannerIssuePin.unpin(issue_id)
    WkPlannerAudit.record('task_deleted', :issue_id => issue_id)
    respond_to do |format|
      format.json { render :json => { :deleted => true, :id => issue_id } }
      format.html do
        flash[:notice] = l(:notice_successful_delete)
        redirect_to gantt_back_path
      end
    end
  end

  # After a scheduling link is added, the successor is moved to the earliest
  # start the link allows on the project calendar (the working-day delay of the
  # picker included); the pins are respected, the successors behind it follow.
  def gantt_push_successor_of(relation, delay_working_days, silent)
    predecessor = relation.relation_type.to_s == IssueRelation::TYPE_PRECEDES ? relation.issue_from : relation.issue_to
    successor = relation.relation_type.to_s == IssueRelation::TYPE_PRECEDES ? relation.issue_to : relation.issue_from
    return [] if predecessor.nil? || successor.nil?
    due = predecessor.due_date || predecessor.start_date
    return [] if due.blank?
    rows = gantt_rows(successor.project_id)
    row = rows.detect { |entry| entry.id == successor.id }
    return [] if row.nil? || row.start_date.blank?
    # a pin holds the issue: the automatic push leaves it where it is
    return [] if WkPlannerIssuePin.pinned_ids(successor.project_id).include?(successor.id)
    user_id = successor.assigned_to_id || predecessor.assigned_to_id
    earliest = WkPlannerGantt.earliest_start(user_id, due, delay_working_days.to_i, successor.project_id)
    return [] if earliest.nil?
    edges = WkPlannerGantt.relations(rows)
    plan = WkPlannerGantt.cascade_updates(rows, edges, row.id, earliest,
                                          WkPlannerIssuePin.pinned_ids(successor.project_id))
    apply_planner_dates(plan[:updated], silent)[:moved]
  end

  def gantt_relation_edge(relation)
    rows = gantt_rows(relation.issue_from.project_id)
    edge = WkPlannerGantt.relations(rows).detect { |entry| entry[:id] == relation.id }
    edge.nil? ? { :id => relation.id, :from_id => relation.issue_from_id,
                  :to_id => relation.issue_to_id, :type => relation.relation_type.to_s,
                  :kind => %w[precedes follows].include?(relation.relation_type.to_s) ? 'scheduling' : 'blocking' }
              : gantt_relation_json(edge)
  end

  # The best-effort blocks relation of a quick-add subtask: the child blocks the
  # parent. Needs the relation permission; a failure never undoes the child.
  def add_subtask_blocks_relation(child, parent)
    return false unless User.current.allowed_to?(:manage_issue_relations, parent.project)
    relation = IssueRelation.new(:issue_from => child, :issue_to => parent,
                                 :relation_type => IssueRelation::TYPE_BLOCKS)
    return false unless relation.valid?
    relation.save
    true
  rescue StandardError
    false
  end

  # The successor a removed scheduling link left free: its earliest start is now
  # the latest of its remaining predecessors' earliest starts (or its old start
  # when none is left, so nothing is pulled earlier than the plan had it). Only
  # a successor that moved LATER than that is moved back, together with the
  # successors behind it.
  def gantt_free_successor(project_id, successor_id)
    rows = gantt_rows(project_id)
    row = rows.detect { |entry| entry.id == successor_id }
    return [] if row.nil? || row.start_date.blank?
    # a pin holds the issue: removing a link never pulls a pinned one earlier
    return [] if WkPlannerIssuePin.pinned_ids(project_id).include?(row.id)
    edges = WkPlannerGantt.relations(rows)
    constraints = edges.select { |edge| edge[:kind] == 'scheduling' && edge[:to_id] == row.id }.map do |edge|
      predecessor = rows.detect { |entry| entry.id == edge[:from_id] }
      next nil if predecessor.nil? || predecessor.due_date.blank?
      WkPlannerGantt.earliest_start(row.assigned_to_id || predecessor.assigned_to_id, predecessor.due_date,
                                    edge[:delay_working_days], row.project_id)
    end.compact
    return [] if constraints.empty?
    earliest = constraints.max
    return [] if row.start_date.to_date <= earliest
    plan = WkPlannerGantt.cascade_updates(rows, edges, row.id, earliest,
                                          WkPlannerIssuePin.pinned_ids(project_id))
    apply_planner_dates(plan[:updated], true)[:moved]
  end

  # Resizes a Gantt bar: only the due date moves (the start and the estimate
  # stay), the successors that would start too early follow through the cascade.
  # This is the write of the canvas edge drag and of Shift+Arrow on a bar.
  def gantt_issue_duration
    project_id = params[:project_id].presence
    rows = gantt_rows(project_id)
    row = rows.detect { |entry| entry.id == params[:id].to_i }
    if row.nil?
      render :json => { :error => l(:notice_not_found) }, :status => :not_found
      return
    end
    issue = Issue.find_by(:id => row.id)
    unless issue.present? && User.current.allowed_to?(:edit_issues, issue.project)
      render :json => { :error => l(:notice_not_authorized) }, :status => :forbidden
      return
    end
    new_due = parse_date(params[:due_date]) || gantt_shifted_date(row.due_date, params[:days], row)
    # a due date never lands on a non-working day of the row's calendar
    new_due = WkPlannerGantt.prior_working_on_or_before(new_due, row.project_id, row.assigned_to_id) if new_due
    if new_due.nil? || row.start_date.blank?
      render :json => { :errors => [l(:label_wk_planner_gantt_due_date_missing)] },
             :status => :unprocessable_entity
      return
    end
    if new_due.to_date < row.start_date.to_date
      render :json => { :errors => [l(:label_wk_planner_gantt_due_before_start)] },
             :status => :unprocessable_entity
      return
    end
    edges = WkPlannerGantt.relations(rows)
    pinned = WkPlannerIssuePin.pinned_ids(project_id)
    plan = WkPlannerGantt.cascade_updates(rows, edges, row.id, row.start_date, pinned, new_due)
    updated = plan[:updated]
    conflicts = plan[:pin_conflicts]
    silent = params[:silent].to_s == '1' || gantt_setting('mail_silencer')
    applied = apply_planner_dates(updated, silent)
    return render_planner_denied(applied[:denied]) if applied[:denied].any?
    moved = applied[:moved]
    WkPlannerAudit.record('duration_changed', :project_id => project_id.presence || row.project_id, :issue_id => row.id,
                                             :from => row.due_date, :to => new_due,
                                             :moved => moved.size)
    WkPlannerAudit.record('pin_cascade_conflict', :project_id => project_id.presence || row.project_id,
                                                   :issue_id => row.id, :conflicts => conflicts.size) if conflicts.any?
    respond_to do |format|
      format.json do
        render :json => { :moved => moved, :count => moved.size, :silent => silent,
                          :due_date => new_due,
                          :end_date_delta_days => (new_due.to_date - row.due_date.to_date).to_i,
                          :pin_conflicts => conflicts.map { |conflict|
                            { :predecessor => conflict[:predecessor],
                              :pinned_task => conflict[:pinned_task],
                              :required_date => conflict[:required_date],
                              :pinned_date => conflict[:pinned_date] }
                          } }
      end
      format.html do
        redirect_to(params[:return_to].to_s == 'issue' ? "/issues/#{row.id}" : gantt_back_path)
      end
    end
  end

  # Sets both dates of an issue (the date form of the issue page panel): the
  # start and the due date move together, the successors follow through the
  # cascade.
  def gantt_issue_dates
    project_id = params[:project_id].presence
    rows = params[:project_id].present? ? gantt_rows(project_id) : WkPlannerGantt.rows(nil, :leaf_only => '0', :include_closed => '1')
    row = rows.detect { |entry| entry.id == params[:id].to_i }
    if row.nil?
      render :json => { :error => l(:notice_not_found) }, :status => :not_found
      return
    end
    issue = Issue.find_by(:id => row.id)
    unless issue.present? && User.current.allowed_to?(:edit_issues, issue.project)
      render :json => { :error => l(:notice_not_authorized) }, :status => :forbidden
      return
    end
    start_date = parse_date(params[:start_date]) || row.start_date
    due_date = parse_date(params[:due_date]) || row.due_date
    if start_date.nil? || due_date.nil? || due_date.to_date < start_date.to_date
      render :json => { :errors => [l(:label_wk_planner_gantt_due_before_start)] },
             :status => :unprocessable_entity
      return
    end
    edges = WkPlannerGantt.relations(rows)
    pinned = WkPlannerIssuePin.pinned_ids(row.project_id)
    plan = WkPlannerGantt.cascade_updates(rows, edges, row.id, start_date, pinned, due_date)
    applied = apply_planner_dates(plan[:updated], params[:silent].to_s == '1')
    return render_planner_denied(applied[:denied]) if applied[:denied].any?
    moved = applied[:moved]
    WkPlannerAudit.record('dates_changed', :project_id => row.project_id, :issue_id => row.id,
                                          :start => start_date, :due => due_date, :moved => moved.size)
    respond_to do |format|
      format.json { render :json => { :moved => moved, :count => moved.size,
                                      :start_date => start_date, :due_date => due_date } }
      format.html do
        redirect_to(params[:return_to].to_s == 'issue' ? "/issues/#{row.id}" : gantt_back_path)
      end
    end
  end

  # Adds a dependency link from the Gantt picker: a precedes/follows link drives
  # the dates (the successor moves to the earliest start the link allows, on the
  # project calendar, the pins respected), a blocks/blocked link only warns.
  def gantt_relation_create
    from_issue = Issue.visible(User.current).find_by(:id => params[:from_id])
    to_issue = Issue.visible(User.current).find_by(:id => params[:to_id])
    if from_issue.nil? || to_issue.nil?
      render :json => { :error => l(:notice_not_found) }, :status => :not_found
      return
    end
    if from_issue.id == to_issue.id
      render :json => { :errors => [l(:label_wk_planner_gantt_relation_same_issue)] },
             :status => :unprocessable_entity
      return
    end
    unless User.current.allowed_to?(:manage_issue_relations, from_issue.project) &&
           User.current.allowed_to?(:manage_issue_relations, to_issue.project)
      render :json => { :error => l(:notice_not_unauthorized) }, :status => :forbidden
      return
    end
    type = %w[precedes follows blocks blocked].include?(params[:relation_type].to_s) ?
           params[:relation_type].to_s : 'precedes'
    scheduler = type == 'precedes' || type == 'follows'
    delay_working = params[:delay_working_days].to_i
    delay_working = 0 if delay_working < 0
    relation = IssueRelation.new(:issue_from => from_issue, :issue_to => to_issue,
                                 :relation_type => type)
    if scheduler
      predecessor = type == 'precedes' ? from_issue : to_issue
      successor = type == 'precedes' ? to_issue : from_issue
      project_id = successor.project_id
      rows = gantt_rows(project_id)
      row = rows.detect { |entry| entry.id == successor.id }
      due = predecessor.due_date || predecessor.start_date
      if row.present? && due.present?
        # the pair is stored in the precedes direction (Redmine reverses a
        # follows link on save anyway, and reversing it after the endpoints
        # were already ordered would store the dependency upside down)
        relation.issue_from = predecessor
        relation.issue_to = successor
        relation.relation_type = IssueRelation::TYPE_PRECEDES
        # the relation stores a calendar delay; the earliest start is computed in
        # working days on the calendar of the successor's project, so the picked
        # working-day delay is converted to the calendar days the relation holds
        relation.delay = WkPlannerGantt.calendar_delay_for(successor.assigned_to_id || predecessor.assigned_to_id,
                                                           due, delay_working, project_id)
      end
    end
    unless relation.valid?
      render :json => { :errors => relation.errors.full_messages }, :status => :unprocessable_entity
      return
    end
    # Redmine's own relation save would reschedule the successor on its
    # calendar-blind rule; the planner writes the dates itself below.
    saved = WkPlannerCascadeGuard.with_suppressed([from_issue.id, to_issue.id]) { relation.save }
    unless saved
      render :json => { :errors => relation.errors.full_messages }, :status => :unprocessable_entity
      return
    end
    moved = []
    if scheduler
      moved = gantt_push_successor_of(relation, delay_working, params[:silent].to_s == '1')
    end
    WkPlannerAudit.record('relation_added', :relation_id => relation.id, :relation_type => type,
                                            :from_id => from_issue.id, :to_id => to_issue.id,
                                            :delay_working_days => delay_working, :moved => moved.size)
    respond_to do |format|
      format.json do
        edge = gantt_relation_edge(relation)
        render :json => { :relation => edge, :moved => moved, :count => moved.size },
               :status => :created
      end
      format.html { redirect_to gantt_back_path }
    end
  end

  # The inline status + note of a Gantt bar: the issue moves to the status and a
  # journal note is written (no mail with silent=1).
  def gantt_issue_status
    issue = Issue.find_by(:id => params[:id])
    if issue.nil?
      render :json => { :error => l(:notice_not_found) }, :status => :not_found
      return
    end
    unless User.current.allowed_to?(:edit_issues, issue.project)
      render :json => { :error => l(:notice_not_authorized) }, :status => :forbidden
      return
    end
    status = IssueStatus.find_by(:id => params[:status_id])
    note = params[:note].to_s.strip
    if status.nil? && note.empty?
      render :json => { :errors => [l(:label_wk_planner_gantt_status_or_note)] },
             :status => :unprocessable_entity
      return
    end
    journal = issue.init_journal(User.current, note.presence)
    issue.status = status if status.present?
    issue.notify = false if params[:silent].to_s == '1'
    unless issue.save
      render :json => { :errors => issue.errors.full_messages }, :status => :unprocessable_entity
      return
    end
    WkPlannerAudit.record('status_noted', :issue_id => issue.id, :status_id => status&.id,
                                         :status => issue.status&.name, :noted => note.present?)
    respond_to do |format|
      format.json do
        render :json => { :id => issue.id, :status_id => issue.status_id,
                          :status => issue.status&.name, :journal_id => journal&.id,
                          :note => note }
      end
      format.html { redirect_to gantt_back_path }
    end
  end

  # The per-project working calendar of the Gantt and the three heatmap
  # thresholds: the days the project does not work (ISO 1=Monday .. 7=Sunday),
  # its holidays and its recurring month-day holidays ("MM-DD"). GET answers the
  # calendar (JSON) or the editor page; POST saves it; DELETE makes the project
  # inherit the global (employee) calendar again.
  def planner_calendar
    @projects = Project.active.order(:name).to_a
    @project_id = params[:project_id].presence
    if request.get?
      @calendar = WkPlannerProjectCalendar.for_project(@project_id)
      respond_to do |format|
        format.html { render :planner_calendar }
        format.json { render :json => planner_calendar_json(@project_id, @calendar) }
      end
      return
    end
    unless planner_calendar_allowed?(@project_id)
      render :json => { :error => l(:notice_not_authorized) }, :status => :forbidden
      return
    end
    if request.delete?
      row = WkPlannerProjectCalendar.for_project(@project_id)
      row&.destroy
      WkPlannerGantt.reset_project_calendars!
      WkPlannerAudit.record('calendar_inherited', :project_id => @project_id)
      respond_to do |format|
        format.json { render :json => planner_calendar_json(@project_id, nil) }
        format.html { redirect_to planner_calendar_return_path(@project_id) }
      end
      return
    end

    attrs = planner_calendar_params
    invalid = attrs[:recurring_holidays].reject { |rule| WkPlannerProjectCalendar.valid_month_day?(rule) }
    if invalid.any?
      render :json => { :errors => [format(l(:label_wk_planner_calendar_invalid_rule), :rule => invalid.join(', '))] },
             :status => :unprocessable_entity
      return
    end
    row = WkPlannerProjectCalendar.for_project(@project_id) ||
          WkPlannerProjectCalendar.new(:project_id => @project_id.to_i)
    row.non_working_weekdays = attrs[:non_working_weekdays]
    row.holidays = attrs[:holidays]
    row.recurring_holidays = attrs[:recurring_holidays]
    row.green_light_max = attrs[:green_light_max]
    row.green_normal_max = attrs[:green_normal_max]
    row.green_ceiling = attrs[:green_ceiling]
    row.updated_by_id = User.current.id
    unless row.save
      render :json => { :errors => row.errors.full_messages }, :status => :unprocessable_entity
      return
    end
    WkPlannerGantt.reset_project_calendars!
    WkPlannerAudit.record('calendar_saved', :project_id => @project_id,
                                            :weekdays => row.non_working_weekdays.size,
                                            :holidays => row.holidays.size,
                                            :recurring => row.recurring_holidays.size)
    respond_to do |format|
      format.json { render :json => planner_calendar_json(@project_id, row) }
      format.html { redirect_to planner_calendar_return_path(@project_id) }
    end
  end

  # Where the calendar editor goes back to: the Gantt calendar tab when it was
  # opened from there, else the standalone editor page.
  def planner_calendar_return_path(project_id)
    if params[:return_tab].to_s == 'calendar'
      query = { :tab => 'calendar', :project_id => project_id.presence }.compact
      "/planner/gantt?#{query.to_query}"
    else
      planner_calendar_path(project_id)
    end
  end

  def planner_calendar_json(project_id, row)
    base = { :project_id => project_id.to_s }
    return base.merge(:inherited => true, :non_working_weekdays => [], :holidays => [],
                      :recurring_holidays => [], :thresholds => {}) if row.nil?
    base.merge(:inherited => false, :non_working_weekdays => row.non_working_weekdays,
               :holidays => row.holidays.map(&:to_s), :recurring_holidays => row.recurring_holidays,
               :thresholds => row.thresholds)
  end
  helper_method :planner_calendar_json

  # The calendar editor params: the weekday checkboxes, the two text areas (one
  # date or rule per line) and the three thresholds.
  def planner_calendar_params
    source = params[:calendar].respond_to?(:to_unsafe_h) ? params[:calendar].to_unsafe_h : {}
    source = params.to_unsafe_h if source.empty?
    weekdays = Array(source[:non_working_weekdays] || source['non_working_weekdays'])
               .reject { |value| value.to_s.strip.empty? }.map { |value| value.to_i }
    holidays = split_calendar_lines(source[:holidays] || source['holidays'])
    recurring = split_calendar_lines(source[:recurring_holidays] || source['recurring_holidays'])
                .map { |rule| normalise_month_day(rule) }
    { :non_working_weekdays => weekdays, :holidays => holidays, :recurring_holidays => recurring.compact,
      :green_light_max => calendar_int(source[:green_light_max] || source['green_light_max']),
      :green_normal_max => calendar_int(source[:green_normal_max] || source['green_normal_max']),
      :green_ceiling => calendar_int(source[:green_ceiling] || source['green_ceiling']) }
  end

  def split_calendar_lines(value)
    list = value.is_a?(Array) ? value : value.to_s.split("
")
    list.map { |entry| entry.to_s.strip }.reject(&:empty?)
  end

  # "3-5" / "03-05" both become "03-05"; a malformed rule is kept as is so the
  # validation reports it.
  def normalise_month_day(text)
    month, day = WkPlannerProjectCalendar.split_month_day(text.to_s.strip)
    return text.to_s if month.nil? || day.nil?
    format('%02d-%02d', month, day)
  end

  def calendar_int(value)
    text = value.to_s.strip
    return nil if text.empty?
    number = text.to_i
    number > 0 ? number : nil
  end

  # Editing the calendar of a project needs the planner-manage privilege.
  def planner_calendar_allowed?(project_id)
    return false unless canManagePlannerBookings
    project_id.present? && Project.active.exists?(:id => project_id.to_i)
  end

  # The dates of a cascade, written in one go. The write is ATOMIC: when any
  # issue of the plan cannot be edited by the caller, or has vanished, nothing
  # is written at all and the ids are reported back as denied - a cascade is
  # never left half applied.
  def apply_planner_dates(updated, silent)
    moved = []
    ids = updated.keys
    issues = Issue.where(:id => ids).index_by(&:id)
    denied = ids.reject do |issue_id|
      issue = issues[issue_id]
      issue.present? && User.current.allowed_to?(:edit_issues, issue.project)
    end
    return { :moved => moved, :denied => denied } if denied.any?
    WkPlannerCascadeGuard.with_suppressed(ids) do
      updated.each do |issue_id, dates|
        issue = issues[issue_id]
        from = issue.start_date
        issue.init_journal(User.current)
        issue.notify = false if silent
        issue.start_date = dates[:start]
        issue.due_date = dates[:due]
        next unless issue.save(:validate => false)
        moved << { :id => issue.id, :from => from, :to => issue.start_date, :due => issue.due_date }
      end
    end
    { :moved => moved, :denied => [] }
  end

  # An error of a Gantt write on both channels: the JSON body for the API and a
  # flash + redirect for the page form (never raw JSON in the browser).
  def render_planner_error(payload, status)
    respond_to do |format|
      format.json { render :json => payload, :status => status }
      format.html do
        flash[:error] = payload[:error]
        redirect_to gantt_back_path
      end
    end
  end

  # The answer of a write the caller may not perform: the cascade is atomic, so
  # nothing was saved.
  def render_planner_denied(denied)
    respond_to do |format|
      format.json do
        render :json => { :error => l(:notice_not_authorized), :denied => denied },
               :status => :forbidden
      end
      format.html do
        flash[:error] = l(:notice_not_authorized)
        redirect_to gantt_back_path
      end
    end
  end

  # Dragging a project row of the Gantt: every issue of the project moves by the
  # same number of calendar days. silent=1 (or the plugin setting) keeps the
  # mail of the moved issues quiet.
  def gantt_drag
    project = Project.find_by(:id => params[:project_id])
    if project.nil?
      render :json => { :error => l(:notice_not_found) }, :status => :not_found
      return
    end
    unless User.current.allowed_to?(:edit_issues, project)
      render :json => { :error => l(:notice_not_authorized) }, :status => :forbidden
      return
    end
    days = params[:days].to_i
    if days.zero?
      render :json => { :moved => [], :count => 0, :days => 0 }, :status => :ok
      return
    end
    silent = params[:silent].to_s == '1' || gantt_setting('mail_silencer')
    pinned = WkPlannerIssuePin.pinned_ids(project.id)
    moved = []
    held = []
    WkPlannerGantt.rows(project.id, :leaf_only => '0', :include_closed => '1').each do |row|
      issue = Issue.find_by(:id => row.id)
      next if issue.nil? || issue.start_date.blank? || issue.due_date.blank?
      # a pin holds the issue: the whole-project pull leaves it where it is
      if pinned.include?(row.id)
        held << row.id
        next
      end
      issue.init_journal(User.current)
      issue.notify = false if silent
      issue.start_date = issue.start_date.to_date + days
      issue.due_date = issue.due_date.to_date + days
      next unless issue.save(:validate => false)
      moved << { :id => issue.id, :start => issue.start_date, :due => issue.due_date }
    end
    WkPlannerAudit.record('project_dragged', :project_id => project.id, :days => days,
                                             :moved => moved.size, :pinned_held => held.size)
    respond_to do |format|
      format.json { render :json => { :moved => moved, :count => moved.size, :days => days,
                                      :silent => silent, :pinned => held } }
      format.html { redirect_to gantt_back_path }
    end
  end

  def reset_planner_caches
    WkPlannerCapacity.reset_cache!
    WkPlannerGantt.reset_project_calendars!
  end

  # The per-assignee daily capacity of the workload pane: "capacities[<user_id>]"
  # in hours; a blank value removes it. It is org data, so it lives in the plugin
  # settings (shared by every planner user), not in the caller's preferences,
  # and only a planner manager may change it.
  def gantt_capacity
    unless canManagePlannerBookings
      if api_request?
        render :json => { :error => l(:notice_not_authorized) }, :status => :forbidden
      else
        flash[:error] = l(:notice_not_authorized)
        redirect_to gantt_back_path
      end
      return
    end
    capacities = planner_capacity_thresholds
    given = params[:capacities]
    given = given.to_unsafe_h if given.respond_to?(:to_unsafe_h)
    (given.respond_to?(:to_h) ? given.to_h : {}).each do |user_id, hours|
      text = hours.to_s.strip
      if text.empty? || text.to_f <= 0
        capacities.delete(user_id.to_s)
      else
        capacities[user_id.to_s] = text.to_f.round(2)
      end
    end
    Setting.plugin_redmine_wktime = (Setting.plugin_redmine_wktime || {}).merge('wktime_gantt_capacity' => capacities)
    WkPlannerAudit.record('gantt_capacity_saved', :capacities => capacities.size)
    return render(:json => { :capacities => capacities }) if api_request?
    redirect_to action: 'gantt', project_id: params[:project_id].presence,
                                user_id: params[:user_id].presence,
                                zoom: params[:zoom].presence, pane: params[:pane].presence
  end

  def index
    load_planner
    respond_to do |format|
      format.html
      format.csv { send_planner_csv(grid_csv, "planner_#{@from}_#{@to}") }
      format.json { render :json => planner_grid_json }
    end
  end

  # Creates or updates a booking. A conflict with another booking or with the
  # day capacity is shown again with an "Override and save" button instead of
  # being written.
  def booking_save
    attrs = params[:booking].is_a?(ActionController::Parameters) ? params[:booking].to_unsafe_h : {}
    attrs = scrap_booking_attrs.merge(attrs) if attrs.empty?
    target_user = User.find_by(:id => attrs[:user_id].presence || User.current.id)
    if target_user.nil? || !can_book_for?(target_user)
      if api_request?
        render :json => { :error => l(:notice_not_authorized) }, :status => :forbidden
      else
        flash[:error] = l(:notice_not_authorized)
        redirect_to '/planner/grid'
      end
      return
    end
    booking = params[:id].present? ? WkResourceBooking.find_by(:id => params[:id]) : WkResourceBooking.new
    if booking.nil? || (params[:id].present? && !can_book_for?(booking.user))
      render_403
      return
    end
    if booking.persisted? && booking.locked_for?
      flash[:error] = l(:error_wk_planner_booking_locked)
      redirect_to planner_grid_path
      return
    end
    apply_booking_attrs(booking, attrs, target_user)
    daily = params[:id].present? ? [] : daily_rows
    if daily.any?
      booking.start_at = daily.first[:start_at]
      booking.end_at = daily.first[:end_at]
    end

    conflicts = booking.valid? ? WkPlannerCapacity.conflicts_for(booking) : []
    if conflicts.any? && params[:override_conflict].to_s != '1'
      if api_request?
        render :json => { :error => l(:label_wk_planner_conflict), :conflicts => conflicts }, :status => :conflict
        return
      end
      @conflict_booking = booking
      @conflicts = conflicts
      load_planner
      render :index
      return
    end

    if booking.save
      series = params[:id].present? ? [] : create_daily_bookings(booking, daily)
      series += create_recurring_bookings(booking) if series.empty? && params[:id].blank?
      flash[:notice] = l(:notice_successful_update)
      if api_request?
        render :json => booking_json(booking).merge(:series => series.map { |b| booking_json(b) }), :status => :created
      else
        redirect_to planner_grid_path(:date => booking.start_at.to_date.to_s)
      end
    else
      @conflict_booking = booking
      @conflicts = []
      @booking_errors = booking.errors.full_messages
      if api_request?
        render :json => { :errors => booking.errors.full_messages }, :status => :unprocessable_entity
        return
      end
      load_planner
      render :index
    end
  end

  # Capacity Planning: KPI totals and the per-employee table for a date range.
  def capacity
    @from, @to = range_bounds
    load_scope
    @summary = WkPlannerCapacity.summary(@from, @to, @filters)
    @rows = @summary[:rows].map { |row| row.merge(:user => @user_names[row[:user_id]]) }
    respond_to do |format|
      format.html
      format.csv { send_planner_csv(capacity_csv, "capacity_#{@from}_#{@to}") }
      format.json do
        render :json => { :from => @from, :to => @to,
                          :summary => @summary.except(:rows),
                          :rows => @summary[:rows].map { |row| row.merge(:user => @user_names[row[:user_id]]) } }
      end
    end
  end

  # Forecast: 30 / 60 / 90 / 180 day cards plus the per-employee monthly table.
  def forecast
    @date = parse_date(params[:from]) || parse_date(params[:date]) || Date.current
    load_scope
    @windows = [30, 60, 90, 180].map { |days| WkPlannerCapacity.interval_summary(@date, days, @filters) }
    @months = (0..2).map { |offset| base = @date.beginning_of_month >> offset; [base.year, base.month] }
    @monthly = WkPlannerCapacity.monthly_percent(@months, @filters)
    ninety_from = @date
    ninety_to = @date + 89
    list = WkPlannerCapacity.entries(ninety_from, ninety_to, @filters)
    @shortage = {}
    @users.each do |user|
      row = WkPlannerCapacity.capacity_row(user.id, ninety_from, ninety_to, list)
      @shortage[user.id] = row[:shortage_days]
    end
    respond_to do |format|
      format.html
      format.csv { send_planner_csv(forecast_csv, "forecast_#{@date}") }
      format.json do
        render :json => { :date => @date, :windows => @windows,
                          :months => @months.map { |y, m| { :year => y, :month => m } },
                          :monthly => @monthly, :shortage_days => @shortage }
      end
    end
  end

  # Balancing: advisory suggestions for the overbooked people of the range.
  # level mode reassigns or delays, smooth mode only reassigns; a day nothing can
  # be proposed for is listed with its reason.
  def balancing
    @from, @to = range_bounds
    load_scope
    @mode = params[:mode].to_s == 'smooth' ? 'smooth' : 'level'
    plan = WkPlannerCapacity.balancing_plan(@from, @to, @filters, @mode)
    @suggestions = plan[:suggestions]
    @unresolved = plan[:unresolved]
    @can_apply = canManagePlannerBookings
    gantt_rows = WkPlannerGantt.rows(@project_id, :user_id => @user_id, :leaf_only => '0',
                                                  :include_closed => '0')
    @stretch = WkPlannerGantt.stretch_proposals(gantt_rows, @from, @to,
                                                WkPlannerGantt::DEFAULT_THRESHOLD, @mode)
    respond_to do |format|
      format.html
      format.csv { send_planner_csv(balancing_csv, "balancing_#{@from}_#{@to}") }
      format.json do
        render :json => { :from => @from, :to => @to, :mode => @mode, :can_apply => @can_apply,
                          :suggestions => @suggestions.map { |s|
                            s.merge(:employee => @user_names[s[:user_id]].to_s)
                          },
                          :unresolved => @unresolved.map { |u|
                            u.merge(:employee => @user_names[u[:user_id]].to_s)
                          },
                          :stretch => (@stretch || []).map { |entry|
                            entry.merge(:employee => @user_names[entry[:user_id]].to_s)
                          } }
      end
    end
  end

  # Applies a stretch proposal of the leveling screen: the issue keeps its start
  # and its estimate and its due date moves out by the working days the stretch
  # asks for (the estimate then spreads over more days); the successors that
  # would start too early follow through the cascade. Smoothing holds the end
  # date, so a stretch is refused in smooth mode.
  def balancing_stretch
    issue = Issue.visible(User.current).find_by(:id => params[:issue_id])
    if issue.nil?
      render :json => { :error => l(:notice_not_found) }, :status => :not_found
      return
    end
    unless User.current.allowed_to?(:edit_issues, issue.project)
      render :json => { :error => l(:notice_not_authorized) }, :status => :forbidden
      return
    end
    mode = params[:mode].to_s == 'smooth' ? 'smooth' : 'level'
    if mode == 'smooth'
      render :json => { :error => l(:label_wk_planner_stretch_withheld) }, :status => :unprocessable_entity
      return
    end
    rows = gantt_rows(issue.project_id)
    row = rows.detect { |entry| entry.id == issue.id }
    if row.nil? || row.start_date.blank? || row.due_date.blank?
      render :json => { :error => l(:label_wk_planner_gantt_no_issues) }, :status => :unprocessable_entity
      return
    end
    capacity = WkPlannerGantt::DEFAULT_THRESHOLD
    span = WkPlannerGantt.duration_days(row)
    ceil_days = (row.estimated_hours.to_f / capacity).ceil
    added = ceil_days - span
    if added <= 0
      render :json => { :error => l(:label_wk_planner_stretch_not_needed) }, :status => :unprocessable_entity
      return
    end
    new_due = WkPlannerGantt.add_working_days(row.assigned_to_id, row.due_date.to_date, added, row.project_id)
    edges = WkPlannerGantt.relations(rows)
    plan = WkPlannerGantt.cascade_updates(rows, edges, row.id, row.start_date, [], new_due)
    applied = apply_planner_dates(plan[:updated], params[:silent].to_s == '1')
    return render_planner_denied(applied[:denied]) if applied[:denied].any?
    moved = applied[:moved]
    WkPlannerAudit.record('stretch_applied', :project_id => issue.project_id, :issue_id => issue.id,
                                            :stretch_days => added, :due => new_due, :moved => moved.size)
    respond_to do |format|
      format.json do
        render :json => { :issue_id => issue.id, :stretch_days => added,
                          :end_date_delta_days => (new_due - row.due_date.to_date).to_i,
                          :moved => moved, :count => moved.size }
      end
      format.html do
        redirect_to action: 'balancing', start: params[:start].presence, end: params[:end].presence,
                                    project_id: params[:project_id].presence,
                                    group_id: params[:group_id].presence,
                                    user_id: params[:user_id].presence, mode: params[:mode].presence
      end
    end
  end

  # Applies one balancing suggestion: reassign the booking to a colleague or
  # move it to a later day. Only persisted bookings can be changed.
  def balancing_apply
    booking = WkResourceBooking.find_by(:id => params[:booking_id])
    if booking.nil? || !can_book_for?(booking.user)
      if api_request?
        render :json => { :applied => false, :error => l(:notice_not_authorized) }, :status => :forbidden
      else
        render_403
      end
      return
    end
    if booking.pinned?
      if api_request?
        render :json => { :applied => false, :error => l(:error_wk_planner_booking_pinned) },
               :status => :unprocessable_entity
      else
        flash[:error] = l(:error_wk_planner_booking_pinned)
        redirect_to action: 'balancing', start: params[:start].presence, end: params[:end].presence,
                                    project_id: params[:project_id].presence, group_id: params[:group_id].presence,
                                    user_id: params[:user_id].presence, mode: params[:mode].presence
      end
      return
    end
    kind = params[:kind].to_s
    moved = false
    hours = params[:hours].to_f
    if hours <= 0 && kind == 'reassign' && booking.start_at.present? && booking.end_at.present?
      hours = ((booking.end_at - booking.start_at) / 3600.0).round(2)
    end
    day = parse_date(params[:date]) || booking.start_at.to_date
    if kind == 'reassign'
      target = User.active.find_by(:id => params[:to_user_id])
      if target.nil?
        flash[:error] = l(:error_wk_planner_balancing_failed)
      elsif !planner_day_has_room?(target.id, day, hours)
        flash[:error] = l(:error_wk_planner_target_full, :name => target.name, :date => day.to_s)
      else
        booking.user_id = target.id
        moved = true
      end
    elsif kind == 'delay'
      new_date = parse_date(params[:to_date])
      if new_date.nil?
        flash[:error] = l(:error_wk_planner_balancing_failed)
      elsif !planner_day_has_room?(booking.user_id, new_date, hours)
        flash[:error] = l(:error_wk_planner_target_full, :name => booking.user.name, :date => new_date.to_s)
      else
        shift = (new_date - booking.start_at.to_date).to_i
        booking.start_at = booking.start_at + shift.days
        booking.end_at = booking.end_at + shift.days
        moved = true
      end
    end
    if moved && booking.save
      flash[:notice] = l(:notice_successful_update)
    elsif flash[:error].blank?
      flash[:error] = l(:error_wk_planner_balancing_failed)
    end
    respond_to do |format|
      format.html do
        redirect_to action: 'balancing', start: params[:start].presence, end: params[:end].presence,
                                    project_id: params[:project_id].presence, group_id: params[:group_id].presence,
                                    user_id: params[:user_id].presence
      end
      format.json do
        if moved
          render :json => { :applied => true, :kind => kind, :booking => booking_json(booking) }
        else
          render :json => { :applied => false, :error => flash[:error] },
                 :status => :unprocessable_entity
        end
      end
    end
  end

  # Allocation table: the hours each employee books on each project of the range,
  # one column per project (bookings with a project and the workforce
  # allocations, which are project entries of their own).
  def allocations
    @from, @to = range_bounds
    load_scope
    @table = WkPlannerCapacity.allocation_table(@from, @to, @filters)
    @rows = @table[:rows].map { |row| row.merge(:user => @user_names[row[:user_id]]) }
    respond_to do |format|
      format.html
      format.csv { send_planner_csv(allocations_csv, "allocations_#{@from}_#{@to}") }
      format.json do
        render :json => { :from => @from, :to => @to, :projects => @table[:projects],
                          :rows => @rows.map { |row| row.except(:user) },
                          :columns_total => @table[:columns_total], :total => @table[:total] }
      end
    end
  end

  # Issue chart: the hours the range books per issue, against the issue estimate.
  def issues_chart
    @from, @to = range_bounds
    load_scope
    @load = WkPlannerCapacity.issue_load(@from, @to, @filters)
    @rows = @load[:rows].map do |row|
      row.merge(:subject => row[:subject].to_s, :estimate_percent =>
        (row[:estimated] > 0 ? (row[:booked] / row[:estimated] * 100.0).round(1) : nil))
    end
    respond_to do |format|
      format.html
      format.csv { send_planner_csv(issues_chart_csv, "issues_chart_#{@from}_#{@to}") }
      format.json do
        render :json => { :from => @from, :to => @to, :issues => @load[:issues],
                          :total => @load[:total], :estimated => @load[:estimated],
                          :max => @load[:max], :rows => @rows }
      end
    end
  end

  # Utilization report: the utilisation of each calendar week of the range, per
  # employee, plus the range total.
  def utilization
    @from, @to = range_bounds
    load_scope
    @report = WkPlannerCapacity.utilization_report(@from, @to, @filters)
    @rows = @report[:rows].map { |row| row.merge(:user => @user_names[row[:user_id]]) }
    respond_to do |format|
      format.html
      format.csv { send_planner_csv(utilization_csv, "utilization_#{@from}_#{@to}") }
      format.json do
        render :json => { :from => @from, :to => @to,
                          :columns => @report[:columns], :rows => @rows.map { |row| row.except(:user) },
                          :available => @report[:available], :planned => @report[:planned],
                          :utilization => @report[:utilization], :users => @report[:users] }
      end
    end
  end

  # User load chart: the booked hours of every employee day by day, the capacity
  # of their working days, the peak and the days over the capacity.
  def users_chart
    @from, @to = range_bounds
    load_scope
    @chart = WkPlannerCapacity.user_load_chart(@from, @to, @filters)
    @rows = @chart[:rows].map { |row| row.merge(:user => @user_names[row[:user_id]]) }
    respond_to do |format|
      format.html
      format.csv { send_planner_csv(users_chart_csv, "users_chart_#{@from}_#{@to}") }
      format.json do
        render :json => { :from => @from, :to => @to, :days => @chart[:days].map(&:to_s),
                          :rows => @rows.map { |row| row.except(:user) },
                          :max => @chart[:max], :booked => @chart[:booked],
                          :capacity => @chart[:capacity], :users => @chart[:users] }
      end
    end
  end

  # Task load chart: the booked hours per plan task of the range (per issue when
  # the booking carries no plan task, else unassigned).
  def task_chart
    @from, @to = range_bounds
    load_scope
    @chart = WkPlannerCapacity.task_load_report(@from, @to, @filters)
    @rows = @chart[:rows]
    respond_to do |format|
      format.html
      format.csv { send_planner_csv(task_chart_csv, "task_chart_#{@from}_#{@to}") }
      format.json do
        render :json => { :from => @from, :to => @to, :rows => @rows,
                          :count => @chart[:count], :total => @chart[:total], :max => @chart[:max] }
      end
    end
  end

  # Ghost bookings: the placeholders of the range — bookings with neither an
  # issue nor a project.
  def ghosts
    @from, @to = range_bounds
    load_scope
    @ghosts = WkPlannerCapacity.ghost_bookings(@from, @to, @filters)
    @rows = @ghosts[:rows].map { |row| row.merge(:user => @user_names[row[:user_id]]) }
    respond_to do |format|
      format.html
      format.csv { send_planner_csv(ghosts_csv, "ghost_bookings_#{@from}_#{@to}") }
      format.json do
        render :json => { :from => @from, :to => @to, :count => @ghosts[:count],
                          :total => @ghosts[:total], :rows => @rows.map { |row| row.except(:user) } }
      end
    end
  end

  # Booking requests: the caller's own (as requester or as the employee) and, for
  # a planner manager, the pending ones to approve or reject.
  def planner_requests
    if request.get?
      mine = WkPlannerRequest.ordered.where(:requester_id => User.current.id)
                             .or(WkPlannerRequest.ordered.where(:user_id => User.current.id)).to_a
      approvals = canManagePlannerBookings ? WkPlannerRequest.ordered.pending.to_a : []
      @requests = mine
      @approvals = approvals
      @users = visible_planner_users
      @projects = Project.active.order(:name).to_a
      respond_to do |format|
        format.html { render :requests }
        format.json do
          render :json => { :requests => @requests.map { |r| planner_request_json(r) },
                            :approvals => @approvals.map { |r| planner_request_json(r) } }
        end
      end
      return
    end

    attrs = params[:planner_request].is_a?(ActionController::Parameters) ? params[:planner_request].to_unsafe_h : {}
    attrs = planner_request_params if attrs.empty?
    row = WkPlannerRequest.new(:requester_id => User.current.id, :status => 'S')
    row.title = attrs[:title].to_s.strip
    row.user_id = attrs[:user_id].presence || User.current.id
    row.item_type = WkResourceBooking::ITEM_TYPES.include?(attrs[:item_type].to_s) ? attrs[:item_type].to_s : 'meeting'
    row.project_id = attrs[:project_id].presence
    row.issue_id = attrs[:issue_id].presence
    row.start_at = parse_time(attrs[:start_datetime] || attrs[:start_at])
    row.end_at = parse_time(attrs[:end_datetime] || attrs[:end_at])
    row.note = attrs[:note]
    if row.title.empty? && row.issue_id.present?
      row.title = Issue.where(:id => row.issue_id).pluck(:subject).first.to_s
    end
    unless row.valid?
      render :json => { :errors => row.errors.full_messages }, :status => :unprocessable_entity
      return
    end
    row.save
    respond_to do |format|
      format.json { render :json => planner_request_json(row), :status => :created }
      format.html { redirect_to action: 'planner_requests' }
    end
  end

  # Approves or rejects a booking request. Approving creates the booking (the
  # conflict check applies) and locks it: only a planner manager may change it.
  def planner_request_decide
    row = WkPlannerRequest.find_by(:id => params[:id])
    if row.nil?
      render :json => { :error => l(:notice_not_found) }, :status => :not_found
      return
    end
    unless canManagePlannerBookings || row.user.parent_id == User.current.id
      render :json => { :error => l(:notice_not_authorized) }, :status => :forbidden
      return
    end
    if row.pending? && params[:decision].to_s == 'approve'
      booking = WkResourceBooking.new(:user_id => row.user_id, :item_type => row.item_type,
                                      :title => row.title, :project_id => row.project_id,
                                      :issue_id => row.issue_id, :start_at => row.start_at,
                                      :end_at => row.end_at, :note => row.note,
                                      :created_by_user_id => row.requester_id, :request_id => row.id)
      conflicts = booking.valid? ? WkPlannerCapacity.conflicts_for(booking) : []
      override = params[:override_conflict].presence || (params[:planner_request] || {})[:override_conflict]
      if conflicts.any? && override.to_s != '1'
        render :json => { :error => l(:label_wk_planner_conflict), :conflicts => conflicts }, :status => :conflict
        return
      end
      if booking.save
        row.update(:status => 'A', :approver_id => User.current.id, :decided_at => Time.current,
                   :decision_note => params[:comments].to_s.presence)
        notify_planner_booking_change(booking)
      else
        render :json => { :errors => booking.errors.full_messages }, :status => :unprocessable_entity
        return
      end
    elsif row.pending?
      row.update(:status => 'R', :approver_id => User.current.id, :decided_at => Time.current,
                 :decision_note => params[:comments].to_s.presence)
    end
    respond_to do |format|
      format.json { render :json => planner_request_json(row.reload) }
      format.html { redirect_to action: 'planner_requests' }
    end
  end

  # Plan tasks: the named work items a planner booking can point at.
  def plan_tasks
    if request.get?
      @tasks = WkPlanTask.ordered.to_a
      @groups = WkPlanGroup.ordered.to_a
      @ungrouped = @tasks.select { |task| task.plan_group_id.nil? }
      @projects = Project.active.order(:name).to_a
      @users = visible_planner_users
      respond_to do |format|
        format.html { render :plan_tasks }
        format.json { render :json => { :tasks => @tasks.map { |task| plan_task_json(task) } } }
      end
      return
    end
    attrs = params[:plan_task].is_a?(ActionController::Parameters) ? params[:plan_task].to_unsafe_h : {}
    if attrs.empty?
      attrs = { :name => params[:name], :project_id => params[:project_id], :owner_id => params[:owner_id],
                :plan_group_id => params[:plan_group_id] }
    end
    task = WkPlanTask.new(:name => attrs[:name].to_s.strip,
                          :project_id => attrs[:project_id].presence,
                          :owner_id => attrs[:owner_id].presence,
                          :plan_group_id => attrs[:plan_group_id].presence,
                          :created_by_id => User.current.id)
    unless task.valid?
      render :json => { :errors => task.errors.full_messages }, :status => :unprocessable_entity
      return
    end
    task.save
    respond_to do |format|
      format.json { render :json => plan_task_json(task), :status => :created }
      format.html { redirect_to action: 'plan_tasks' }
    end
  end

  # Plan groups: the named groups the plan tasks are organised in.
  def plan_groups
    if request.get?
      @groups = WkPlanGroup.ordered.to_a
      @projects = Project.active.order(:name).to_a
      @users = visible_planner_users
      respond_to do |format|
        format.html { redirect_to action: 'plan_tasks' }
        format.json { render :json => { :groups => @groups.map { |group| plan_group_json(group) } } }
      end
      return
    end
    attrs = params[:plan_group].is_a?(ActionController::Parameters) ? params[:plan_group].to_unsafe_h : {}
    if attrs.empty?
      attrs = { :name => params[:name], :project_id => params[:project_id],
                :owner_id => params[:owner_id], :position => params[:position] }
    end
    group = WkPlanGroup.new(:name => attrs[:name].to_s.strip,
                            :project_id => attrs[:project_id].presence,
                            :owner_id => attrs[:owner_id].presence,
                            :position => attrs[:position].to_i > 0 ? attrs[:position].to_i : 1,
                            :created_by_id => User.current.id)
    unless group.valid?
      render :json => { :errors => group.errors.full_messages }, :status => :unprocessable_entity
      return
    end
    group.save
    WkPlannerAudit.record('plan_group_created', :project_id => group.project_id, :group_id => group.id)
    respond_to do |format|
      format.json { render :json => plan_group_json(group), :status => :created }
      format.html { redirect_to action: 'plan_tasks' }
    end
  end

  # Opens or closes a plan group.
  def plan_group_toggle
    group = WkPlanGroup.find_by(:id => params[:id])
    if group.nil?
      render :json => { :error => l(:notice_not_found) }, :status => :not_found
      return
    end
    group.update(:is_open => !group.is_open)
    respond_to do |format|
      format.json { render :json => plan_group_json(group) }
      format.html { redirect_to action: 'plan_tasks' }
    end
  end

  # The details of one plan task: the bookings that point at it, the requests
  # behind them and the hours booked per employee.
  def plan_task_detail
    task = WkPlanTask.find_by(:id => params[:id])
    if task.nil?
      respond_to do |format|
        format.html { redirect_to action: 'plan_tasks' }
        format.json { render :json => { :error => l(:notice_not_found) }, :status => :not_found }
      end
      return
    end
    @task = task
    @bookings = task.bookings.sort_by { |booking| [booking.start_at.to_s, booking.id] }
    request_ids = @bookings.map(&:request_id).compact.uniq
    @requests = request_ids.any? ? WkPlannerRequest.where(:id => request_ids).order(:id).to_a : []
    @by_user = @bookings.group_by(&:user_id).map do |user_id, list|
      user = User.find_by(:id => user_id)
      { :user_id => user_id, :name => user.nil? ? '' : user.name,
        :hours => list.sum { |booking| booking.total_hours }.round(2), :bookings => list.size }
    end.sort_by { |entry| [-entry[:hours], entry[:name]] }
    @total_hours = @bookings.sum { |booking| booking.total_hours }.round(2)
    respond_to do |format|
      format.html { render :plan_task_detail }
      format.json do
        render :json => plan_task_json(task).merge(
          :bookings => @bookings.map { |booking| booking_json(booking) },
          :requests => @requests.map { |request| planner_request_json(request) },
          :by_user => @by_user, :total_hours => @total_hours
        )
      end
    end
  end

  # Opens or closes a plan task.
  def plan_task_toggle
    task = WkPlanTask.find_by(:id => params[:id])
    if task.nil?
      render :json => { :error => l(:notice_not_found) }, :status => :not_found
      return
    end
    task.update(:is_open => !task.is_open)
    respond_to do |format|
      format.json { render :json => plan_task_json(task) }
      format.html { redirect_to action: 'plan_tasks' }
    end
  end

  # Dashboard: the widgets the current user has chosen (or the defaults).
  def dashboard
    @from, @to = range_bounds
    load_scope
    @widget_keys = WkPlannerDashboardWidget.for_user(User.current.id)
    @available_widgets = WkPlannerDashboardWidget::WIDGET_KEYS - @widget_keys
    @widget_data = build_widget_data(@widget_keys)
    respond_to do |format|
      format.html
      format.csv { send_planner_csv(dashboard_csv, "planner_dashboard_#{@from}_#{@to}") }
      format.json do
        render :json => { :from => @from, :to => @to, :widgets => @widget_keys,
                          :available_widgets => @available_widgets, :data => @widget_data }
      end
    end
  end

  # Adds a widget to the current user's dashboard.
  def widget_add
    key = (params[:widget_key] || params[:widget_type]).to_s
    if WkPlannerDashboardWidget::WIDGET_KEYS.include?(key)
      keys = WkPlannerDashboardWidget.for_user(User.current.id)
      keys << key unless keys.include?(key)
      WkPlannerDashboardWidget.replace_for(User.current.id, keys)
      flash[:notice] = l(:notice_successful_update)
    else
      flash[:error] = l(:error_wk_planner_widget_unknown)
      if api_request?
        render :json => { :error => l(:error_wk_planner_widget_unknown) }, :status => :unprocessable_entity
        return
      end
    end
    return render(:json => { :widgets => WkPlannerDashboardWidget.for_user(User.current.id) }) if api_request?
    redirect_to_dashboard
  end

  # Removes a widget from the current user's dashboard. The last widget is
  # kept: an empty selection would fall back to the default widgets again.
  def widget_remove
    keys = WkPlannerDashboardWidget.for_user(User.current.id)
    if keys.size <= 1
      flash[:error] = l(:error_wk_planner_widget_last)
      if api_request?
        render :json => { :error => l(:error_wk_planner_widget_last) }, :status => :unprocessable_entity
        return
      end
    else
      WkPlannerDashboardWidget.replace_for(User.current.id, keys - [widget_key_for(keys, params[:widget_key])])
      flash[:notice] = l(:notice_successful_update)
    end
    return render(:json => { :widgets => WkPlannerDashboardWidget.for_user(User.current.id) }) if api_request?
    redirect_to_dashboard
  end

  # Moves a widget one slot up or down.
  def widget_move
    keys = WkPlannerDashboardWidget.for_user(User.current.id)
    index = keys.index(widget_key_for(keys, params[:widget_key]))
    if index.present?
      target = params[:direction].to_s == 'up' ? index - 1 : index + 1
      if target >= 0 && target < keys.size
        keys[index], keys[target] = keys[target], keys[index]
        WkPlannerDashboardWidget.replace_for(User.current.id, keys)
      end
    end
    return render(:json => { :widgets => WkPlannerDashboardWidget.for_user(User.current.id) }) if api_request?
    redirect_to_dashboard
  end

  # The scrap addresses widgets by their position in the list; a key is still
  # accepted so the JSON API keeps working.
  def widget_key_for(keys, value)
    text = value.to_s
    return keys[text.to_i] if text.present? && text.to_i.to_s == text
    text
  end

  def booking_destroy
    booking = WkResourceBooking.find_by(:id => params[:id])
    if booking.nil? || !can_book_for?(booking.user)
      render_403
      return
    end
    booking.destroy
    flash[:notice] = l(:notice_successful_delete)
    if api_request?
      render :json => { :status => 'deleted', :id => booking.id }
    else
      redirect_to planner_grid_path
    end
  end

  # The five leave types the scrap's Request Leave form offers, in its order.
  PLANNER_LEAVE_TYPE_NAMES = ['Vacation', 'Sick', 'Personal', 'Unpaid', 'Other'].freeze

  # Leave: the signed in user's own requests.
  def leave
    @leave_requests = WkLeaveReq.get_all.leaveReqUser.order('wk_leave_reqs.start_date DESC').to_a
    respond_to do |format|
      format.html
      format.json { render :json => { :leave_requests => @leave_requests.map { |r| leave_json(r) } } }
    end
  end

  # Leave Approvals: the requests waiting for a decision.
  def leave_approvals
    base = WkLeaveReq.get_all.leaveReqStatus('S')
    if validateERPPermission('A_ATTEND')
      @approval_entries = base.order('wk_leave_reqs.start_date ASC').to_a
    else
      supervised_ids = User.where(:parent_id => User.current.id).pluck(:id)
      @approval_entries = base.where(:user_id => supervised_ids).order('wk_leave_reqs.start_date ASC').to_a
    end
    respond_to do |format|
      format.html
      format.json do
        render :json => { :leave_requests => @approval_entries.map { |r|
          leave_json(r).merge(:user => { :id => r.user_id, :name => r.user_name },
                              :already_booked_hours => leave_conflict_hours(r))
        } }
      end
    end
  end

  def leave_new
    @leave_types = planner_leave_types
    @leave_type_id = params[:leave_type].presence
    @start_date = parse_date(params[:start_date]) || Date.current
    @end_date = parse_date(params[:end_date]) || @start_date
    @reason = params[:reason].to_s
    @errors = []
    respond_to do |format|
      format.html
      format.json do
        render :json => { :leave_types => @leave_types.map { |label, id| { :name => label, :id => id } } }
      end
    end
  end

  def leave_create
    attrs = params[:planner_leave_request]
    attrs = attrs.respond_to?(:to_unsafe_h) ? attrs.to_unsafe_h : {}
    entry = WkLeaveReq.new(:user_id => User.current.id,
                           :leave_type_id => attrs['leave_type'].presence,
                           :start_date => parse_date(attrs['start_date']),
                           :end_date => parse_date(attrs['end_date']),
                           :leave_reasons => attrs['reason'].to_s.presence)
    errors = []
    errors.concat(WkLeaveRule.violations(entry)) if entry.start_date.present? && entry.end_date.present?
    errors.concat(entry.errors.full_messages) unless entry.valid?
    if errors.any?
      if api_request?
        render :json => { :errors => errors }, :status => :unprocessable_entity
        return
      end
      @leave_types = planner_leave_types
      @leave_type_id = entry.leave_type_id
      @start_date = entry.start_date
      @end_date = entry.end_date
      @reason = entry.leave_reasons.to_s
      @errors = errors
      render :leave_new
      return
    end
    entry.save
    entry.wkstatus.create!(:status_for_type => 'WkLeaveReq', :status => 'S',
                           :status_date => Time.current, :status_by_id => User.current.id)
    WkLeaveApprovalEngine.start(entry)
    flash[:notice] = l(:notice_successful_create)
    if api_request?
      render :json => leave_json(entry), :status => :created
    else
      redirect_to action: 'leave'
    end
  end

  def leave_approve
    decide_leave_request(params[:id], 'A')
  end

  def leave_reject
    decide_leave_request(params[:id], 'R')
  end

  # The scrap JS endpoints. Its grid asks data-items-url for {items, users,
  # workload, spent, settings} and data-issues-url for {issues: [{id, label}]}.
  def planner_items
    if request.get?
      load_planner
      render :json => {
        :items => planner_items_json,
        :users => @users.map { |u| { :id => u.id, :name => u.name } },
        :workload => planner_workload_json,
        :spent => planner_spent_json,
        :settings => { :daily_capacity_hours => WkPlannerCapacity::DEFAULT_HOURS_PER_DAY }
      }
      return
    end
    scrap = planner_item_payload
    if request.delete?
      booking = WkResourceBooking.find_by(:id => params[:id].presence || scrap[:id])
      if booking.nil? || !can_book_for?(booking.user)
        render :json => { :error => l(:notice_not_authorized) }, :status => :forbidden
        return
      end
      if booking.locked_for?
        render :json => { :errors => [l(:error_wk_planner_booking_locked)] }, :status => :unprocessable_entity
        return
      end
      scope = params[:scope].to_s
      deleted = [booking.id]
      if %w[series future].include?(scope) && booking.series_id.present?
        series = WkResourceBooking.where(:series_id => booking.series_id)
        series = series.where('start_at >= ?', booking.start_at) if scope == 'future'
        ids = series.pluck(:id)
        series.destroy_all
        deleted = ids
      else
        booking.destroy
      end
      render :json => { :status => 'deleted', :id => booking.id, :deleted_ids => deleted }
      return
    end
    booking = WkResourceBooking.find_by(:id => params[:id].presence || scrap[:id]) || (scrap[:id].present? ? nil : WkResourceBooking.new)
    if booking.nil?
      render :json => { :error => l(:notice_not_authorized) }, :status => :forbidden
      return
    end
    if booking.persisted? && booking.locked_for?
      render :json => { :errors => [l(:error_wk_planner_booking_locked)] }, :status => :unprocessable_entity
      return
    end
    target = User.find_by(:id => scrap[:user_id].presence || User.current.id)
    if target.nil? || !can_book_for?(target)
      render :json => { :error => l(:notice_not_authorized) }, :status => :forbidden
      return
    end
    booking.item_type = scrap[:item_type] if WkResourceBooking::ITEM_TYPES.include?(scrap[:item_type].to_s)
    booking.title = scrap[:title].to_s.strip if scrap.key?(:title)
    booking.user_id = target.id
    booking.project_id = scrap[:project_id] if scrap.key?(:project_id)
    booking.issue_id = scrap[:issue_id] if scrap.key?(:issue_id)
    booking.note = scrap[:description] if scrap.key?(:description)
    booking.start_at = parse_time(scrap[:start_datetime]) if scrap[:start_datetime].present?
    booking.end_at = parse_time(scrap[:end_datetime]) if scrap[:end_datetime].present?
    if scrap.key?(:booking_type) || scrap.key?(:booking_value)
      booking.booking_type = scrap[:booking_type].presence
      booking.booking_value = scrap[:booking_value].presence
    end
    booking.notify = scrap[:notify].to_s != '0' if scrap.key?(:notify)
    booking.pinned = scrap[:pinned].to_s == '1' || scrap[:pinned] == true if scrap.key?(:pinned)
    booking.plan_task_id = scrap[:plan_task_id].presence if scrap.key?(:plan_task_id)
    if booking.persisted? && booking.pinned? && booking_changed_time_or_user?(booking) &&
       scrap[:unpin].to_s != '1'
      render :json => { :errors => [l(:error_wk_planner_booking_pinned)] }, :status => :unprocessable_entity
      return
    end
    if booking.title.to_s.empty? && booking.issue_id.present?
      booking.title = Issue.where(:id => booking.issue_id).pluck(:subject).first.to_s
    end
    booking.created_by_user_id ||= User.current.id

    conflicts = booking.valid? ? WkPlannerCapacity.conflicts_for(booking) : []
    override = params[:override_conflict].presence || scrap[:override_conflict]
    if conflicts.any? && override.to_s != '1'
      render :json => { :error => l(:label_wk_planner_conflict), :conflicts => conflicts },
             :status => :conflict
      return
    end

    if booking.save
      create_recurring_bookings(booking) if request.post? && params[:recurrence].present?
      notify_planner_booking_change(booking)
      render :json => booking_json(booking), :status => (request.patch? || request.put? ? :ok : :created)
    else
      render :json => { :errors => booking.errors.full_messages }, :status => :unprocessable_entity
    end
  end

  # Splits a booking at a date and time: this booking keeps [start, at] and a new
  # booking takes [at, end]. Both halves stay on the same employee, project and
  # issue; a value stored per day is shared out between the two halves of the day.
  def planner_item_split
    booking = WkResourceBooking.find_by(:id => params[:id])
    if booking.nil? || !can_book_for?(booking.user)
      render :json => { :error => l(:notice_not_authorized) }, :status => :forbidden
      return
    end
    at = parse_time(params[:at])
    if at.nil? || booking.start_at.blank? || booking.end_at.blank? ||
       at <= booking.start_at || at >= booking.end_at
      render :json => { :errors => [l(:error_wk_planner_split_at)] }, :status => :unprocessable_entity
      return
    end
    original_end = booking.end_at
    second = WkResourceBooking.new(booking.attributes.except('id', 'created_at', 'updated_at'))
    second.start_at = at
    second.end_at = original_end
    second.created_by_user_id ||= User.current.id
    booking.end_at = at
    same_day = at.to_date == booking.start_at.to_date && original_end.to_date == booking.start_at.to_date
    if booking.booking_type.present? && same_day
      half = (booking.booking_value.to_f / 2.0).round(2)
      booking.booking_value = half
      second.booking_value = half
    end
    if booking.invalid? || second.invalid?
      render :json => { :errors => booking.errors.full_messages + second.errors.full_messages },
             :status => :unprocessable_entity
      return
    end
    booking.save
    second.save
    notify_planner_booking_change(booking)
    render :json => { :booking => booking_json(booking), :created => booking_json(second) }, :status => :created
  end

  # Saved planner views: the filter, view and metric set of the grid, stored per
  # user. A public view is offered to everybody who may manage the planner.
  def planner_queries
    if request.get?
      render :json => { :queries => planner_queries_json }
      return
    end
    attrs = params[:planner_query].is_a?(ActionController::Parameters) ? params[:planner_query].to_unsafe_h : {}
    if attrs.empty?
      attrs = { 'name' => params[:name], 'is_public' => params[:is_public],
                'view' => params[:view], 'scope' => params[:scope], 'metric' => params[:metric],
                'filters' => params[:filters] }
    end
    query = WkPlannerQuery.new(:user_id => User.current.id)
    query.name = attrs['name'].to_s.strip
    query.is_public = attrs['is_public'].to_s == '1' || attrs['is_public'] == true
    query.view = attrs['view'].to_s.presence
    query.scope = attrs['scope'].to_s.presence
    query.metric = attrs['metric'].to_s.presence
    query.filters = planner_query_filters(attrs['filters'])
    unless query.valid?
      render :json => { :errors => query.errors.full_messages }, :status => :unprocessable_entity
      return
    end
    if query.is_public && !canManagePlannerBookings
      render :json => { :error => l(:notice_not_authorized) }, :status => :forbidden
      return
    end
    query.save
    render :json => planner_query_json(query), :status => :created
  end

  # Deletes a saved view. Only its owner may delete it.
  def planner_query_destroy
    query = WkPlannerQuery.find_by(:id => params[:id])
    if query.nil? || query.user_id != User.current.id
      render :json => { :error => l(:notice_not_authorized) }, :status => :forbidden
      return
    end
    query.destroy
    render :json => { :status => 'deleted', :id => query.id }
  end

  def planner_issues
    q = params[:q].to_s.downcase
    scope = Issue.visible(User.current)
    scope = scope.where(:project_id => params[:project_id]) if params[:project_id].present?
    scope = scope.where(:assigned_to_id => params[:assigned_to_id]) if params[:assigned_to_id].present?
    issues = scope.order(:id => :desc).limit(50).to_a
    if q.present?
      issues = issues.select { |i| i.subject.to_s.downcase.include?(q) || "##{i.id}".include?(q) }
    end
    render :json => { :issues => issues.map { |i| { :id => i.id, :label => "##{i.id} #{i.subject}" } } }
  end

  # The scrap's rp-holidays-json: { user_id => { "YYYY-MM-DD" => name } }.
  def planner_holidays_json
    result = {}
    @entries.each do |entry|
      next unless entry.item_type.to_s == 'holiday'
      next if entry.start_at.blank?
      key = entry.user_id.to_s
      result[key] ||= {}
      (entry.start_at.to_date..(entry.end_at&.to_date || entry.start_at.to_date)).each do |date|
        result[key][date.to_s] = entry.title.to_s
      end
    end
    result
  end

  # The scrap grid reads workload.daily[user][day] and spent.by_user/daily.
  def planner_workload_json
    daily = {}
    @users.each do |user|
      days = {}
      @dates.each do |date|
        cell = @grid[user.id][date]
        hours = cell[:booked].to_f
        capacity = cell[:capacity].to_f
        days[date.to_s] = { :hours => hours, :capacity => capacity,
                            :overbooked => capacity > 0 && hours > capacity }
      end
      daily[user.id.to_s] = days
    end
    { :daily => daily, :total => {} }
  end

  def planner_spent_json
    entries = spent_entries(@users.map(&:id))
    by_user = {}
    daily = {}
    @users.each do |user|
      mine = entries.select { |entry| entry.user_id == user.id }
      booked = @dates.sum { |date| @grid[user.id][date][:booked].to_f }
      spent = mine.sum { |entry| entry.hours.to_f }
      by_user[user.id.to_s] = { :booked => booked.round(2), :estimated => 0, :spent => spent.round(2) }
      days = {}
      @dates.each do |date|
        days[date.to_s] = { :planned => @grid[user.id][date][:booked].to_f,
                            :spent => mine.select { |entry| entry.spent_on.to_date == date }
                                          .sum { |entry| entry.hours.to_f }.round(2) }
      end
      daily[user.id.to_s] = days
    end
    { :by_user => by_user, :daily => daily }
  end

  # The item payload the planner JS posts.
  def planner_item_payload
    value = params[:planner_item]
    value.is_a?(ActionController::Parameters) ? value.to_unsafe_h : {}
  end

  # "50%" or "4 h" for a booking stored as a share of the day or as hours per
  # day; nil for a time based booking.
  def booking_value_label(entry)
    type = entry.extra[:booking_type].to_s
    return nil if type.empty?
    value = short_hours(entry.extra[:booking_value].to_f)
    type == 'percent' ? "#{value}%" : "#{value} h"
  end

  # Hours the entry books inside the visible range (the stored value for a
  # booking kept as a share of the day or as hours per day).
  def entry_planned_hours(entry)
    return 0.0 if entry.start_at.blank? || entry.end_at.blank?
    from = [entry.start_at.to_date, @from].max
    to = [entry.end_at.to_date, @to].min
    return 0.0 if to < from
    (from..to).sum { |date| WkPlannerCapacity.hours_on(entry, date) }.round(2)
  end

  # The hours logged against the issue of a planner item in the visible range.
  def entry_spent_hours(entry)
    return 0.0 if entry.issue_id.blank?
    @spent_cache ||= TimeEntry.where(:issue_id => @entries.map(&:issue_id).compact.uniq,
                                     :user_id => @users.map(&:id),
                                     :spent_on => @from..@to).group(:issue_id).sum(:hours)
    @spent_cache[entry.issue_id].to_f.round(2)
  end

  def planner_items_json
    @entries.reject { |entry| entry.item_type.to_s == 'allocation' }.map do |entry|
      all_day = entry.start_at.present? && entry.end_at.present? &&
                entry.start_at.to_time == entry.start_at.to_date.beginning_of_day &&
                entry.end_at.to_time == entry.end_at.to_date.end_of_day
      { :id => (entry.source == 'booking' ? entry.reference_id : entry.key),
        :item_type => entry.item_type, :title => entry.title.to_s, :user_id => entry.user_id,
        :project_id => entry.project_id,
        :project_name => @projects.find { |project| project.id == entry.project_id }&.name,
        :issue_id => entry.issue_id, :all_day => all_day,
        :start => entry.start_at&.iso8601, :end => entry.end_at&.iso8601,
        :spent_hours => entry_spent_hours(entry),
        :booking_type => entry.extra[:booking_type],
        :booking_value => entry.extra[:booking_value],
        :ghost => WkPlannerCapacity.ghost_entry?(entry),
        :pinned => entry.extra[:pinned] == true,
        :plan_task_id => entry.extra[:plan_task_id],
        :planned_hours => entry_planned_hours(entry),
        :url => (entry.issue_id.present? ? "/issues/#{entry.issue_id}" : nil) }
    end
  end

  private

  # The scrap's Request Leave types in its order, each resolved to the matching
  # configured leave type (exact name first, then the "<name> leave" form). A
  # name with no configured leave type behind it is left out; when nothing
  # matches at all the configured leave types are offered unchanged.
  def planner_leave_types
    configured = get_leave_type
    by_name = configured.each_with_object({}) do |(label, id), out|
      out[label.to_s.strip.downcase] = id
    end
    picked = PLANNER_LEAVE_TYPE_NAMES.map do |name|
      key = name.strip.downcase
      id = by_name[key] || by_name["#{key} leave"]
      id.nil? ? nil : [name, id]
    end.compact
    picked.any? ? picked : configured
  end

  LEAVE_STATUS_LABELS = { 'N' => :label_new, 'S' => :wk_status_submitted, 'A' => :wk_status_approved,
                          'C' => :wk_status_cancelled, 'R' => :default_issue_status_rejected }.freeze

  def wk_planner_leave_status(status)
    key = LEAVE_STATUS_LABELS[status.to_s]
    key ? l(key) : status.to_s
  end
  helper_method :wk_planner_leave_status

  # Hours already booked for the employee on the days a leave request covers.
  def leave_conflict_hours(entry)
    from = entry.start_date.present? ? entry.start_date.to_date : nil
    to = entry.end_date.present? ? entry.end_date.to_date : nil
    return 0.0 if from.nil? || to.nil? || to < from
    dates = (from..to).to_a
    list = WkPlannerCapacity.entries(from, to, :user_id => entry.user_id)
    list.sum { |e| dates.sum { |d| WkPlannerCapacity.hours_on(e, d) } }.round(2)
  end
  helper_method :leave_conflict_hours

  def decide_leave_request(id, status)
    entry = WkLeaveReq.find_by(:id => id)
    if entry.nil?
      render_404
      return
    end
    unless validateERPPermission('A_ATTEND') || entry.user.parent_id == User.current.id
      render_403
      return
    end
    entry.reviewer_comment = params[:comments].to_s

    # An approval flow decides who may sign off and whether the request waits for
    # another step; a request without a flow is decided on this screen directly.
    outcome = nil
    if WkLeaveApprovalEngine.active_for?(entry)
      outcome = WkLeaveApprovalEngine.decide(entry, User.current, status, params[:comments].to_s)
      case outcome
      when :not_authorized
        flash[:error] = l(:error_wk_leave_not_current_approver)
      when :self_approval_blocked
        flash[:error] = l(:error_wk_leave_self_approval_blocked)
      end
      if %i[awaiting_others next_step].include?(outcome)
        entry.save
        flash[:notice] = l(:notice_wk_leave_step_partially_approved)
        redirect_to action: 'leave_approvals'
        return
      end
    end

    if outcome.nil? || %i[no_flow complete rejected].include?(outcome)
      entry.save
      if entry.status.to_s != status
        entry.wkstatus.create!(:status_for_type => 'WkLeaveReq', :status => status,
                               :status_date => Time.current, :status_by_id => User.current.id)
      end
      notify_leave_decision(entry)
      flash[:notice] = l(:notice_successful_update) unless flash[:error].present?
    end
    if api_request?
      render :json => leave_json(entry.reload)
    else
      redirect_to action: 'leave_approvals'
    end
  end

  # A leave request as JSON: the ids, the type, the dates, the days and the
  # current status.
  def leave_json(entry)
    { :id => entry.id, :leave_type_id => entry.leave_type_id,
      :leave_type => entry.leave_type&.subject.to_s,
      :start_date => entry.start_date, :end_date => entry.end_date,
      :days => WkLeaveRule.request_days(entry).to_i,
      :reason => entry.leave_reasons, :status => entry.status.to_s,
      :reviewer_comment => entry.reviewer_comment }
  end

  # Tells the requester (and the supervisors in cc) that the request was
  # approved or rejected, the same notification the HR approvals page sends.
  def notify_leave_decision(entry)
    status = entry.status.to_s
    return unless %w[A R].include?(status)
    return unless WkNotification.notify('leaveApproved')
    requester = entry.user
    WkUserNotification.userNotification(requester.id, entry, 'leaveApproved')
    email_id = requester.mails
    return if email_id.blank? || WkNotification.first.email.blank?
    cc = entry.admingroupMail('supervisor').pluck(:address) - [email_id]
    notes = l(:label_leave_email_note).to_s + " #{getLeaveStatus[status]} #{l(:label_by)} " + User.current.name
    notes += "\n\n" + "#{l(:field_user)}: " + entry.user_name
    notes += "\n" + l(:label_leave_type).to_s + ": " + entry.leave_type.subject.to_s
    notes += "\n" + l(:label_start_date).to_s + ": " + entry.startDate.to_s + " " + l(:label_end_date) + ": " + entry.endDate.to_s
    notes += "\n" + l(:label_comment).to_s + ": " + entry.leave_reasons.to_s if entry.leave_reasons.present?
    notes += "\n" + l(:label_reviewer_cmt).to_s + ": " + entry.reviewer_comment.to_s if entry.reviewer_comment.present?
    sent_emails(l(:label_leave_request_notification), User.current.language, email_id, notes, cc)
  end

  # Shared by the capacity and forecast pages: filter selects and the filter
  # hash the calculator expects.
  def load_scope
    @project_id = params[:project_id].presence
    @user_id = params[:user_id].presence
    @group_id = params[:group_id].presence
    @projects = Project.active.order(:name).to_a
    @groups = Group.order(:lastname).to_a
    @users = visible_planner_users
    @user_names = @users.map { |u| [u.id, u.name] }.to_h
    @filters = { :project_id => @project_id, :group_id => @group_id, :user_ids => @users.map(&:id) }
    @link_params = shared_link_params
  end

  def visible_planner_users
    scope = User.active
    return scope.where(:id => User.current.id).to_a unless canManagePlannerBookings
    scope = scope.where(:id => @user_id.to_i) if @user_id.present?
    if @group_id.present?
      group = Group.find_by(:id => @group_id.to_i)
      ids = group.present? ? group.users.pluck(:id) : []
      scope = scope.where(:id => ids)
    end
    scope.order(:firstname, :lastname).to_a
  end

  def shared_link_params
    { :project_id => @project_id, :user_id => @user_id, :group_id => @group_id }.compact
  end

  # ---------- CSV exports ----------

  def send_planner_csv(payload, basename)
    send_data(csv_export(payload), :type => 'text/csv; header=present', :filename => "#{basename}.csv")
  end

  # One row per employee and date with the booked hours of the grid.
  def grid_csv
    headers = { :employee => l(:label_employee) }
    @dates.each_with_index { |date, index| headers["d#{index}"] = date.to_s }
    data = @users.map do |user|
      row = { :employee => user.name }
      @dates.each_with_index { |date, index| row["d#{index}"] = @grid[user.id][date][:booked] }
      row
    end
    { :headers => headers, :data => data }
  end

  # One row per employee with the capacity planning numbers.
  def capacity_csv
    headers = { :employee => l(:label_employee), :available => l(:label_wk_planner_available),
                :planned => l(:label_wk_planner_planned), :remaining => l(:label_wk_planner_remaining),
                :utilization => l(:label_wk_planner_utilization), :overtime => l(:label_wk_planner_overtime),
                :idle => l(:label_wk_planner_idle), :shortage_days => l(:label_wk_planner_shortage_days) }
    data = @rows.map do |row|
      { :employee => row[:user].to_s, :available => row[:available], :planned => row[:planned],
        :remaining => row[:remaining], :utilization => row[:utilization], :overtime => row[:overtime],
        :idle => row[:idle], :shortage_days => row[:shortage_days] }
    end
    { :headers => headers, :data => data }
  end

  # One row per employee with the utilisation of each forecast month.
  def forecast_csv
    headers = { :employee => l(:label_employee) }
    @months.each_with_index do |(year, month), index|
      headers["m#{index}"] = l(:label_wk_planner_month_header, :month => Date.new(year, month, 1).strftime('%b %Y'))
    end
    headers[:shortage_days] = l(:label_wk_planner_shortage_days_90)
    data = @users.map do |user|
      row = { :employee => user.name }
      @months.each_with_index do |(year, month), index|
        cell = (@monthly[user.id] || []).detect { |c| c[:year] == year && c[:month] == month }
        row["m#{index}"] = cell.present? ? cell[:utilization] : 0.0
      end
      row[:shortage_days] = @shortage[user.id]
      row
    end
    { :headers => headers, :data => data }
  end

  # One row per balancing suggestion.
  def balancing_csv
    headers = { :kind => l(:label_wk_planner_kind), :employee => l(:label_employee),
                :target => l(:label_wk_planner_target), :title => l(:field_wk_document_title),
                :date => l(:label_wk_planner_start_date), :hours => l(:label_wk_planner_planned) }
    data = @suggestions.map do |suggestion|
      target = suggestion[:kind] == 'reassign' ? @user_names[suggestion[:to_user_id]].to_s : suggestion[:to_date].to_s
      { :kind => suggestion[:kind], :employee => @user_names[suggestion[:user_id]].to_s, :target => target,
        :title => suggestion[:title].to_s, :date => suggestion[:date].to_s, :hours => suggestion[:hours] }
    end
    { :headers => headers, :data => data }
  end

  # One row per employee with the hours booked on each project, plus the total.
  def allocations_csv
    headers = { :employee => l(:label_employee) }
    @table[:projects].each_with_index { |project, index| headers["p#{index}"] = project[:name] }
    headers[:total] = l(:label_total)
    data = @rows.map do |row|
      line = { :employee => row[:user].to_s }
      @table[:projects].each_with_index do |project, index|
        line["p#{index}"] = row[:cells][project[:project_id]].to_f
      end
      line[:total] = row[:total]
      line
    end
    { :headers => headers, :data => data }
  end

  # One row per issue with the booked hours against the estimate.
  def issues_chart_csv
    headers = { :issue => l(:label_issue), :subject => l(:field_subject),
                :booked => l(:label_wk_planner_planned), :estimated => l(:field_estimated_hours),
                :users => l(:field_user) }
    data = @rows.map do |row|
      { :issue => "##{row[:issue_id]}", :subject => row[:subject], :booked => row[:booked],
        :estimated => row[:estimated], :users => row[:users] }
    end
    { :headers => headers, :data => data }
  end

  # One row per employee with the utilisation of each calendar week of the range.
  def users_chart_csv
    headers = { :employee => l(:label_employee) }
    @chart[:days].each_with_index { |date, index| headers["d#{index}"] = date.to_s }
    headers[:capacity] = l(:label_wk_planner_capacity)
    headers[:booked] = l(:label_wk_planner_planned)
    headers[:peak] = l(:label_wk_planner_gantt_peak, :hours => '').strip
    headers[:overloaded_days] = l(:label_wk_planner_shortage_days)
    headers[:utilization] = l(:label_wk_planner_utilization)
    data = @rows.map do |row|
      line = { :employee => row[:user].to_s }
      row[:hours].each_with_index { |hours, index| line["d#{index}"] = hours }
      line[:capacity] = row[:capacity]
      line[:booked] = row[:booked]
      line[:peak] = row[:peak]
      line[:overloaded_days] = row[:overloaded_days]
      line[:utilization] = row[:utilization]
      line
    end
    { :headers => headers, :data => data }
  end

  def task_chart_csv
    headers = { :task => l(:label_wk_planner_plan_task_name), :kind => l(:label_wk_planner_plan_group),
                :bookings => l(:label_wk_planner_plan_task_bookings), :people => l(:label_wk_planner_people),
                :hours => l(:label_wk_planner_planned) }
    data = @rows.map do |row|
      { :task => row[:name].presence || l(:label_wk_planner_plan_task_unassigned),
        :kind => row[:kind], :bookings => row[:bookings], :people => row[:people], :hours => row[:hours] }
    end
    { :headers => headers, :data => data }
  end

  def utilization_csv
    headers = { :employee => l(:label_employee) }
    @report[:columns].each_with_index { |column, index| headers["w#{index}"] = column[:label] }
    headers[:available] = l(:label_wk_planner_available)
    headers[:planned] = l(:label_wk_planner_planned)
    headers[:utilization] = l(:label_wk_planner_utilization)
    data = @rows.map do |row|
      line = { :employee => row[:user].to_s }
      row[:cells].each_with_index { |cell, index| line["w#{index}"] = cell[:utilization] }
      line[:available] = row[:available]
      line[:planned] = row[:planned]
      line[:utilization] = row[:utilization]
      line
    end
    { :headers => headers, :data => data }
  end

  # One row per ghost booking with the hours it books.
  def ghosts_csv
    headers = { :user => l(:field_user), :title => l(:field_wk_document_title),
                :item_type => l(:label_wk_planner_item_type), :start_at => l(:label_wk_start_date),
                :end_at => l(:label_wk_due_date), :hours => l(:field_hours) }
    data = @rows.map do |row|
      { :user => row[:user].to_s, :title => row[:title].to_s,
        :item_type => l("label_wk_planner_type_#{row[:item_type]}"),
        :start_at => row[:start_at], :end_at => row[:end_at], :hours => row[:hours] }
    end
    { :headers => headers, :data => data }
  end

  # One row per employee with the numbers behind the dashboard widgets.
  def dashboard_csv
    headers = { :employee => l(:label_employee), :available => l(:label_wk_planner_available),
                :planned => l(:label_wk_planner_planned), :remaining => l(:label_wk_planner_remaining),
                :utilization => l(:label_wk_planner_utilization),
                :shortage_days => l(:label_wk_planner_shortage_days) }
    data = WkPlannerCapacity.summary(@from, @to, @filters)[:rows].map do |row|
      { :employee => @user_names[row[:user_id]].to_s, :available => row[:available], :planned => row[:planned],
        :remaining => row[:remaining], :utilization => row[:utilization], :shortage_days => row[:shortage_days] }
    end
    { :headers => headers, :data => data }
  end

  # A balancing suggestion is advisory: the day is re-checked when it is applied,
  # so a colleague who filled up since the page loaded is refused instead of
  # being overbooked.
  def planner_day_has_room?(user_id, date, hours)
    return false if date.nil?
    capacity = WkPlannerCapacity.day_capacity(user_id, date)
    return false if capacity <= 0
    return true if hours <= 0
    booked = WkPlannerCapacity.booked_hours(user_id, date)
    (capacity - booked) >= (hours - 0.001)
  end

  # Per-day rows posted by the multi-day schedule: "daily[YYYY-MM-DD][start|end]".
  def daily_rows
    raw = params[:daily]
    return [] if raw.blank?
    hash = raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw.to_h
    rows = []
    hash.each do |date_value, times|
      day = parse_date(date_value.to_s)
      next if day.nil?
      values = times.respond_to?(:to_unsafe_h) ? times.to_unsafe_h : times.to_h
      from = time_on(day, values['start'])
      to = time_on(day, values['end'])
      next if from.nil? || to.nil? || to <= from
      rows << { :date => day, :start_at => from, :end_at => to }
    end
    rows.sort_by { |row| row[:date] }
  end

  def time_on(date, value)
    return nil if value.blank?
    parts = value.to_s.split(':')
    return nil if parts.size < 2
    date.in_time_zone.change(:hour => parts[0].to_i, :min => parts[1].to_i)
  end

  # One booking per extra day of the multi-day schedule, with that day's times.
  def create_daily_bookings(booking, rows)
    created = []
    rows.drop(1).each do |row|
      next unless planner_day_has_room?(booking.user_id, row[:date], ((row[:end_at] - row[:start_at]) / 3600.0))
      copy = WkResourceBooking.new(booking.attributes.except('id', 'created_at', 'updated_at', 'series_id'))
      copy.start_at = row[:start_at]
      copy.end_at = row[:end_at]
      next unless copy.valid?
      copy.save!
      created << copy
    end
    created
  end

  # Repeat a booking on the days the recurrence rule asks for. Every extra
  # occurrence is a booking of its own with the same attributes moved to its
  # day; days that are skipped by the rule, and days without capacity for it,
  # are left out. Returns the bookings created besides the first one.
  def create_recurring_bookings(booking)
    rule = params[:recurrence]
    rule = rule.respond_to?(:to_unsafe_h) ? rule.to_unsafe_h.stringify_keys :
           (rule.is_a?(Hash) ? rule.stringify_keys : {})
    frequency = rule['frequency'].to_s
    return [] unless %w[daily weekly monthly].include?(frequency)

    interval = rule['interval'].to_i
    interval = 1 if interval < 1
    count = rule['count'].to_i
    count = 1 if count < 1
    count = 200 if count > 200
    until_date = parse_date(rule['until'])
    weekdays = Array(rule['weekdays']).map(&:to_i)
    start_date = booking.start_at.to_date
    weekdays = [start_date.cwday % 7] if weekdays.empty?
    skip_weekends = rule['skip_weekends'].to_s == '1'
    skip_holidays = rule['skip_holidays'].to_s == '1'

    offset = booking.start_at - booking.start_at.beginning_of_day
    duration = booking.end_at - booking.start_at
    series_id = booking.id
    booking.update_column(:series_id, series_id) if booking.series_id.blank? && booking.id.present?
    created = []
    date = start_date
    guard = 0
    while created.size < count - 1 && guard < 4000
      date += 1
      guard += 1
      break if until_date.present? && date > until_date
      case frequency
      when 'daily'
        next unless ((date - start_date).to_i % interval).zero?
      when 'weekly'
        next unless weekdays.include?(date.cwday % 7)
        next unless (((date - start_date).to_i / 7) % interval).zero?
      when 'monthly'
        next unless date.day == start_date.day
        months = (date.year - start_date.year) * 12 + (date.month - start_date.month)
        next unless (months % interval).zero?
      end
      next if skip_weekends && date.cwday >= 6
      next if skip_holidays && WkLeaveRule.public_holiday_dates(booking.user_id, date, date).any?

      copy = WkResourceBooking.new(booking.attributes.except('id', 'created_at', 'updated_at', 'series_id'))
      copy.start_at = date.in_time_zone + offset
      copy.series_id = series_id
      copy.end_at = copy.start_at + duration
      next unless copy.valid?
      next unless planner_day_has_room?(booking.user_id, date, (duration / 3600.0))
      copy.save!
      created << copy
    end
    created
  end

  # The grid as JSON: the range, the employees, the entries behind the chips
  # and the per employee per day capacity/booking/band the HTML grid draws.
  def planner_grid_json
    { :from => @from, :to => @to, :view => @view, :scope => @scope, :metric => @metric,
      :users => @users.map { |u| { :id => u.id, :name => u.name } },
      :entries => @entries.map { |e|
        { :key => e.key, :item_type => e.item_type, :title => e.title, :user_id => e.user_id,
          :project_id => e.project_id, :issue_id => e.issue_id, :source => e.source,
          :reference_id => e.reference_id, :start_at => e.start_at, :end_at => e.end_at }
      },
      :grid => @grid.transform_keys(&:to_s).transform_values { |days|
        days.transform_keys { |d| d.to_s }
      } }
  end

  def booking_json(booking)
    { :id => booking.id, :user_id => booking.user_id, :item_type => booking.item_type,
      :title => booking.title, :issue_id => booking.issue_id, :project_id => booking.project_id,
      :start_at => booking.start_at, :end_at => booking.end_at,
      :booking_type => booking.booking_type, :booking_value => booking.booking_value,
      :pinned => booking.pinned, :plan_task_id => booking.plan_task_id,
      :notify => booking.notify, :warnings => booking.warnings }
  end

  # Mails a booking out when it is new or was moved to another time or person.
  def notify_planner_booking_change(booking)
    return unless booking.notify
    created = booking.previously_new_record?
    return unless created || booking.saved_change_to_start_at? ||
                  booking.saved_change_to_end_at? || booking.saved_change_to_user_id?
    WkMailer.planner_booking_notification(booking, created ? 'created' : 'updated',
                                          User.current).deliver_now
  rescue StandardError => e
    Rails.logger.warn "Planner booking notification failed: #{e.class}: #{e.message}"
  end

  # The stored filter set of a saved view: only the grid keys are kept.
  def planner_query_filters(value)
    raw = value.respond_to?(:to_unsafe_h) ? value.to_unsafe_h : value
    raw = raw.to_h if raw.respond_to?(:to_h)
    (raw.is_a?(Hash) ? raw : {}).stringify_keys.slice(*WkPlannerQuery::FILTER_KEYS).reject { |_, v| v.to_s.empty? }.to_json
  end

  def planner_query_json(query)
    { :id => query.id, :name => query.name, :user_id => query.user_id, :is_public => query.is_public,
      :view => query.view, :scope => query.scope, :metric => query.metric,
      :filters => query.filter_hash, :url => planner_query_url(query) }
  end

  def planner_queries_json
    WkPlannerQuery.visible_to(User.current).ordered.map { |query| planner_query_json(query) }
  end

  # The planner URL that applies a saved view.
  def planner_query_url(query)
    pairs = query.filter_hash.merge('view' => query.view, 'scope' => query.scope,
                                    'metric' => query.metric).reject { |_, value| value.to_s.empty? }
    text = pairs.to_query
    text.empty? ? '/planner/grid' : "/planner/grid?#{text}"
  end
  helper_method :planner_query_url

  # The landing page of the current user: the personal choice, else the plugin
  # setting, else the Dashboard.
  def planner_landing_key
    choice = User.current.pref[:wk_planner_landing].to_s
    choice = ((Setting.plugin_redmine_wktime || {})['wktime_planner_landing'] || 'dashboard').to_s if choice.empty?
    LANDINGS.include?(choice) ? choice : 'dashboard'
  end
  helper_method :planner_landing_key

  # The range of the Gantt: an explicit start/end, else the span of its issues,
  # else the current month.
  def gantt_range
    from = parse_date(params[:start])
    to = parse_date(params[:end])
    if from.present? && to.present? && to >= from
      return [from, to]
    end
    starts = @rows.map { |row| row.start_date }.compact
    dues = @rows.map { |row| row.due_date }.compact
    return [starts.min.to_date, dues.max.to_date] if starts.any? && dues.any?
    today = Date.current
    [today.beginning_of_month, today.end_of_month]
  end

  # The booking request fields posted at the top level by the request form.
  def planner_request_params
    { :title => params[:title], :user_id => params[:user_id], :item_type => params[:item_type],
      :project_id => params[:project_id], :issue_id => params[:issue_id],
      :start_datetime => params[:start_datetime], :end_datetime => params[:end_datetime],
      :note => params[:note] }
  end

  def planner_request_json(row)
    { :id => row.id, :title => row.title, :status => row.status, :status_label => row.status_label,
      :requester_id => row.requester_id, :requester => row.requester&.name.to_s,
      :user_id => row.user_id, :user => row.user&.name.to_s, :item_type => row.item_type,
      :project_id => row.project_id, :issue_id => row.issue_id,
      :start_at => row.start_at, :end_at => row.end_at, :note => row.note,
      :approver_id => row.approver_id, :decided_at => row.decided_at,
      :decision_note => row.decision_note }
  end
  helper_method :planner_request_json

  def plan_task_json(task)
    group = task.plan_group_id.present? ? task.plan_group : nil
    { :id => task.id, :name => task.name, :project_id => task.project_id,
      :owner_id => task.owner_id, :is_open => task.is_open,
      :plan_group_id => task.plan_group_id,
      :plan_group => group.nil? ? nil : group.name,
      :booked_hours => task.bookings.sum { |booking| booking.total_hours }.round(2) }
  end

  def plan_group_json(group)
    { :id => group.id, :name => group.name, :project_id => group.project_id,
      :owner_id => group.owner_id, :position => group.position, :is_open => group.is_open,
      :task_count => group.tasks.size, :open_task_count => group.open_task_count,
      :booked_hours => group.booked_hours }
  end
  helper_method :plan_task_json

  # True when the pending changes move the booking in time or to another person.
  def booking_changed_time_or_user?(booking)
    booking.will_save_change_to_start_at? || booking.will_save_change_to_end_at? ||
      booking.will_save_change_to_user_id?
  end

  # The per-assignee daily capacity overrides of the workload pane (user id =>
  # hours): the shared plugin setting, so every planner user reads the same
  # capacities for the same people.
  def planner_capacity_thresholds
    stored = (Setting.plugin_redmine_wktime || {})['wktime_gantt_capacity']
    stored.is_a?(Hash) ? stored.stringify_keys : {}
  end

  def gantt_json
    { :from => @from, :to => @to, :zoom => @zoom, :pane => @pane_mode,
      :show_actual => @show_actual, :color_by_status => @color_by_status,
      :sort => @sort, :critical => @critical, :show_delays => @show_delays, :truncated => @rows_truncated,
      :show_baseline => @show_baseline, :resource_graph_enabled => @show_resource_graph,
      :silent_mail => @silent_mail,
      :rows => @rows.map { |row| gantt_row_json(row) },
      :workload => @workload, :legend => @legend, :versions => @versions,
      :relations => @relations.map { |edge| gantt_relation_json(edge) },
      :cycle => @cycle, :critical_path => gantt_critical_json,
      :schedule => gantt_schedule_json,
      :pinned_ids => (@pinned_ids || []),
      :calendar => gantt_calendar_json,
      :banding => gantt_banding_json,
      :delayed => @delayed, :delayed_projects => @delayed_projects,
      :progress => @progress, :resource_graph => @resource_graph,
      :threshold => WkPlannerGantt::DEFAULT_THRESHOLD,
      :users => @users.map { |user| { :id => user.id, :name => user.name } } }
  end

  helper_method :gantt_json

  # The heatmap band of a day's load under the selected project's thresholds
  # (light/normal/near/over mapped to the pane's cell classes), or nil when the
  # project set no thresholds (the pane falls back to the per-person capacity).
  HEATMAP_BANDS = { 'light' => 'free', 'normal' => 'busy', 'near' => 'near',
                    'over' => 'over' }.freeze

  def project_heatmap_band(hours)
    return nil if @calendar.nil? || !@calendar.thresholds?
    band = @calendar.load_band(hours)
    band.nil? ? nil : HEATMAP_BANDS[band]
  end
  helper_method :project_heatmap_band

  # The duration tolerance (hours) of the duration check: the explicit request
  # value, else the plugin setting, else nil (a round divergence counts).
  def gantt_tolerance
    raw = params[:tolerance].presence || (Setting.plugin_redmine_wktime || {})['wktime_gantt_duration_tolerance'].presence
    value = raw.to_f
    raw.present? && value > 0 ? value : nil
  end

  def gantt_schedule_json
    schedule = @schedule || {}
    { :anchor => schedule[:anchor], :end_date => schedule[:end_date],
      :cycle => schedule[:cycle] == true, :unscheduled => schedule[:unscheduled] || [],
      :critical_ids => schedule[:critical_ids] || [],
      :tasks => (schedule[:tasks] || []).map do |task|
        { :id => task[:id], :subject => task[:subject], :early_start => task[:early_start],
          :early_finish => task[:early_finish], :late_start => task[:late_start],
          :late_finish => task[:late_finish], :duration_days => task[:duration_days],
          :float_days => task[:float_days], :critical => task[:critical] }
      end }
  end

  def gantt_banding_json
    bands = (@calendar.present? && @calendar.thresholds?) ? @calendar.thresholds : nil
    { :source => bands.nil? ? 'capacity' : 'project',
      :thresholds => bands,
      :default_capacity => WkPlannerGantt::DEFAULT_THRESHOLD }
  end

  def gantt_calendar_json
    row = @calendar
    return nil if row.nil?
    { :project_id => row.project_id, :non_working_weekdays => row.non_working_weekdays,
      :holidays => row.holidays.map(&:to_s), :recurring_holidays => row.recurring_holidays,
      :green_light_max => row.green_light_max, :green_normal_max => row.green_normal_max,
      :green_ceiling => row.green_ceiling }
  end

  def gantt_critical_json
    { :critical_ids => @critical_path[:critical_ids], :length_days => @critical_path[:length_days],
      :cycle => @critical_path[:cycle],
      :issues => @critical_path[:issues].map do |entry|
        { :id => entry[:id], :earliest_start => entry[:earliest_start],
          :earliest_finish => entry[:earliest_finish], :latest_start => entry[:latest_start],
          :latest_finish => entry[:latest_finish], :duration_days => entry[:duration_days],
          :float_days => entry[:float_days], :critical => entry[:critical] }
      end }
  end

  def gantt_relation_json(edge)
    { :id => edge[:id], :from_id => edge[:from_id], :to_id => edge[:to_id],
      :type => edge[:type], :kind => edge[:kind], :delay => edge[:delay],
      :delay_working_days => edge[:delay_working_days], :earliest_start => edge[:earliest_start],
      :violated => edge[:violated] }
  end

  def gantt_issue_dates_json(issue)
    { :id => issue.id, :start => issue.start_date, :due => issue.due_date }
  end

  def gantt_row_json(row)
    colors = @legend.to_a
    status_color = colors.detect { |entry| entry[:status_id] == row.status_id }&.fetch(:color)
    drift = (@drift || {})[row.id] || {}
    critical = (@critical_path || {})[:issues].to_a.detect { |entry| entry[:id] == row.id }
    { :id => row.id, :subject => row.subject,
      :start => row.start_date, :due => row.due_date,
      :assigned_to_id => row.assigned_to_id,
      :assigned_to => (@user_names || {})[row.assigned_to_id].to_s,
      :status_id => row.status_id, :status => row.status_name,
      :status_color => status_color,
      :done_ratio => row.done_ratio, :estimated_hours => row.estimated_hours,
      :version_id => row.version_id, :version => row.version_name,
      :project_id => row.project_id, :project => row.project_name,
      :delayed => @delayed.to_a.include?(row.id),
      :critical => critical.present? ? critical[:critical] : false,
      :float_days => critical.present? ? critical[:float_days] : nil,
      :soonest_start => (@soonest || {})[row.id],
      :pinned => (@pinned_ids || []).include?(row.id),
      :notes => gantt_row_notes(row.id),
      :deletable => (@child_counts || {})[row.id].to_i.zero? && (@journal_counts || {})[row.id].to_i <= 1,
      :duration_check => (@verdicts || {})[row.id] || WkPlannerGantt.duration_verdict(row),
      :baseline => { :start => drift[:start_date], :due => drift[:due_date],
                     :start_drift_days => drift[:start_drift_days],
                     :due_drift_days => drift[:due_drift_days],
                     :estimate_drift => drift[:estimate_drift],
                     :done_drift => drift[:done_drift] },
      :url => "/issues/#{row.id}" }
  end

  # The last journal notes of an issue, newest first, for the notes drawer of
  # the Gantt (the hover/focus read of a task).
  def gantt_row_notes(issue_id, limit = 3)
    journals = Journal.where(:journalized_type => 'Issue', :journalized_id => issue_id)
                      .where.not(:notes => [nil, '']).order(:created_on => :desc, :id => :desc)
                      .limit(limit).to_a
    return [] if journals.empty?
    authors = User.where(:id => journals.map(&:user_id).uniq).pluck(:id, :firstname, :lastname)
                  .to_h { |id, first, last| [id, "#{first} #{last}".strip] }
    journals.map do |journal|
      { :id => journal.id, :author => authors[journal.user_id].to_s,
        :created_on => journal.created_on, :notes => journal.notes.to_s }
    end
  end

  # The rows the Gantt write calls work on: the rows of the selected project
  # (or of the whole scope when no project is named).
  def gantt_rows(project_id)
    WkPlannerGantt.rows(project_id.presence, :leaf_only => '0', :include_closed => '1')
  end

  # The date +days+ steps away from a row's date: the day/week/month step of the
  # keyboard counts WORKING days of the row's calendar (unit=working), while a bar
  # drag counts the calendar columns it was pulled over (the caller snaps the
  # result onto a working day).
  def gantt_shifted_date(from_date, days, row)
    return nil if from_date.blank?
    count = days.to_i
    if params[:unit].to_s == 'working'
      WkPlannerGantt.add_working_days(row.assigned_to_id, from_date.to_date, count, row.project_id)
    else
      from_date.to_date + count
    end
  end

  # True when the current user may edit at least one of the issues of the rows.
  def gantt_can_edit?(rows)
    ids = rows.map(&:id)
    return false if ids.empty?
    project_ids = Issue.where(:id => ids).distinct.pluck(:project_id)
    Project.where(:id => project_ids).any? { |project| User.current.allowed_to?(:edit_issues, project) }
  end

  # The Gantt screen with the filters of the current request kept: where a write
  # call lands back after saving.
  def gantt_back_path
    query = { :tab => params[:tab].presence,
              :project_id => params[:project_id].presence, :user_id => params[:user_id].presence,
              :start => params[:start].presence, :end => params[:end].presence,
              :zoom => params[:zoom].presence, :pane => params[:pane].presence,
              :sort => params[:sort].presence,
              :leaf_only => params[:leaf_only].presence, :include_closed => params[:include_closed].presence,
              :actual => params[:actual].presence, :color => params[:color].presence,
              :critical => params[:critical].presence, :delays => params[:delays].presence,
              :baseline => params[:baseline].presence, :resource_graph => params[:resource_graph].presence,
              :silent => params[:silent].presence }.compact
    query.empty? ? '/planner/gantt' : "/planner/gantt?#{query.to_query}"
  end

  # The URL of the per-project calendar editor.
  def planner_calendar_path(project_id = nil, tab = nil)
    query = { :project_id => project_id.presence, :tab => tab.presence }.compact
    query.empty? ? '/planner/calendar' : "/planner/calendar?#{query.to_query}"
  end
  helper_method :planner_calendar_path

  # The Gantt screen of a project (the way back from the calendar editor).
  def planner_calendar_gantt_path(project_id = nil)
    project_id.present? ? "/planner/gantt?project_id=#{project_id}" : '/planner/gantt'
  end
  helper_method :planner_calendar_gantt_path

  # The URL of one Gantt tab with the scope and the switches of the screen kept,
  # so a tab switch does not drop the project, the range or the toggles.
  def gantt_tab_path(key)
    query = { :tab => key,
              :project_id => @project_id, :user_id => @user_id,
              :start => @from.to_s, :end => @to.to_s,
              :zoom => @zoom, :pane => @pane_mode,
              :leaf_only => (@leaf_only ? '1' : '0'),
              :include_closed => (@include_closed ? '1' : nil),
              :actual => (@show_actual ? '1' : '0'),
              :color => (@color_by_status ? 'status' : nil),
              :sort => @sort,
              :critical => (@critical ? '1' : '0'),
              :delays => (@show_delays ? '1' : '0'),
              :baseline => (@show_baseline ? '1' : '0'),
              :resource_graph => (@show_resource_graph ? '1' : '0'),
              :silent => (@silent_mail ? '1' : '0') }.compact
    "/planner/gantt?#{query.to_query}"
  end
  helper_method :gantt_tab_path

  # A flag of the Gantt that falls back to its plugin setting when the request
  # does not carry it.
  def gantt_flag(key, setting_key)
    return params[key].to_s == '1' || params[key].to_s == 'true' if params.key?(key)
    gantt_setting(setting_key)
  end

  # A Gantt plugin setting (UI preferences): wktime_gantt_<key>.
  def gantt_setting(key)
    value = (Setting.plugin_redmine_wktime || {})["wktime_gantt_#{key}"]
    value.to_s == '1'
  end

  def planner_landing_path(key = nil)
    case key.to_s.presence || planner_landing_key
    when 'planner' then '/planner/grid'
    when 'capacity' then '/planner/capacity'
    when 'leave' then '/planner/leave'
    else '/planner/dashboards'
    end
  end
  helper_method :planner_landing_path

  # The grid URL with the filters of the request kept, so a save or a delete
  # lands back on the same grid view.
  def planner_grid_path(extra = {})
    query = planner_index_params.merge(extra).compact.to_query
    query.empty? ? '/planner/grid' : "/planner/grid?#{query}"
  end

  # Keeps the grid filters when a booking is saved or deleted.
  def planner_index_params
    { :date => params[:date].presence, :view => params[:view].presence,
      :scope => params[:scope].presence, :metric => params[:metric].presence,
      :project_id => params[:project_id].presence, :user_id => params[:user_id].presence,
      :group_id => params[:group_id].presence, :item_type => params[:item_type].presence,
      :q => params[:q].presence }.compact
  end

  # The range of the range based screens. start/end are the canonical names;
  # from/to are still accepted for older links, then the date anchor, then the
  # current month.
  def range_bounds
    month_bounds(params[:start].presence || params[:from].presence,
                 params[:end].presence || params[:to].presence,
                 parse_date(params[:date]))
  end

  # Month bounds for the range based screens: explicit from/to win, then the
  # date anchor, then the current month.
  def month_bounds(from_value, to_value, date_value)
    from = parse_date(from_value) || (date_value || Date.current).beginning_of_month
    to = parse_date(to_value) || from.end_of_month
    to < from ? [from, from] : [from, to]
  end

  def redirect_to_dashboard
    redirect_to action: 'dashboard', start: params[:start].presence, end: params[:end].presence,
                                project_id: params[:project_id].presence, group_id: params[:group_id].presence,
                                user_id: params[:user_id].presence
  end

  def build_widget_data(keys)
    data = {}
    # Four of the widgets read the same summary, so it is computed once.
    summary = nil
    load_summary = lambda { summary ||= WkPlannerCapacity.summary(@from, @to, @filters) }
    keys.each do |key|
      data[key] =
        case key
        when 'team_capacity'
          load_summary.call
        when 'overbooked_resources'
          WkPlannerCapacity.overbooked_resources(@from, @to, @filters, load_summary.call[:rows])
        when 'resource_utilization'
          load_summary.call[:rows].sort_by { |row| -row[:utilization] }
        when 'upcoming_leave'
          WkPlannerCapacity.upcoming_leave(@from, @to, @filters)
        when 'workload_trend'
          WkPlannerCapacity.weekly_trend(@from, @to, @filters)
        when 'resource_forecast'
          [30, 60, 90].map { |days| WkPlannerCapacity.interval_summary(@from, days, @filters) }
        when 'project_allocation'
          WkPlannerCapacity.project_allocation(@from, @to, @filters)
        when 'utilization_heatmap'
          WkPlannerCapacity.heatmap(@from, @to, @filters)
        when 'unassigned_capacity'
          WkPlannerCapacity.unassigned_capacity(@from, @to, @filters, load_summary.call[:rows])
        when 'booking_summary'
          WkPlannerCapacity.booking_summary(@from, @to, @filters)
        when 'expiring_allocations'
          WkPlannerCapacity.expiring_allocations(@from, @to, @filters)
        end
    end
    data
  end

  def check_planner_perm
    render_403 unless canUseResourcePlanner
  end

  # Managers may book for anybody; everybody else only for themselves.
  def can_book_for?(user)
    return true if user.present? && user.id == User.current.id
    canManagePlannerBookings
  end

  def canManagePlannerBookings
    validateERPPermission('A_PLANNER') || validateERPPermission('A_EMP') || validateERPPermission('A_ATTEND')
  end

  def planner_layout
    'base'
  end

  def load_planner
    @view = VIEWS.include?(params[:view].to_s) ? params[:view].to_s : 'week'
    @scope = SCOPES.include?(params[:scope].to_s) ? params[:scope].to_s : 'all'
    @metric = METRICS.include?(params[:metric].to_s) ? params[:metric].to_s : 'availability'
    @date = parse_date(params[:date]) || Date.current
    if params[:month].present?
      month_date = parse_date("#{params[:month]}-01")
      if month_date.present?
        @view = 'month'
        @date = month_date
      end
    end
    @from, @to = period_for(@view, @date)
    # The scrap JS asks for an explicit range (start/end, ISO datetimes).
    js_from = parse_date(params[:start])
    js_to = parse_date(params[:end])
    if js_from.present? && js_to.present? && js_to >= js_from
      @from = js_from
      @to = js_to
    end
    @dates = (@from..@to).to_a
    @prev_date = shift_date(@view, @date, -1)
    @next_date = shift_date(@view, @date, 1)

    @project_id = params[:project_id].presence
    @user_id = params[:user_id].presence
    @group_id = params[:group_id].presence
    @item_type = params[:item_type].presence
    @q = params[:q].presence
    # The scrap JS filter names; the older start/due names are still accepted.
    @date_from = parse_date(params[:date_start]) || parse_date(params[:due])
    @date_to = parse_date(params[:date_end])

    @projects = Project.active.order(:name).to_a
    @groups = Group.order(:lastname).to_a
    @users = planner_users
    if params[:department_id].present?
      ids = WkUser.where(:department_id => params[:department_id]).pluck(:user_id)
      @users = @users.select { |u| ids.include?(u.id) }
    end
    @day_names = I18n.t('date.abbr_day_names')

    filters = { :project_id => @project_id, :group_id => @group_id,
                :item_type => @item_type, :q => @q, :user_ids => @users.map(&:id) }
    @entries = WkPlannerCapacity.entries(@from, @to, filters)
    if @date_from || @date_to
      @entries = @entries.select do |e|
        (e.start_at.blank? || @date_to.nil? || e.start_at.to_date <= @date_to) &&
          (e.end_at.blank? || @date_from.nil? || e.end_at.to_date >= @date_from)
      end
    end
    @spent = @metric == 'spent' ? spent_entries(@users.map(&:id)) : []
    @grid = build_grid
    @group_by = params[:group_by].presence
    @item_types = WkPlannerCapacity::ITEM_TYPES
    @legend_types = @item_types - ['allocation']
    @rows = planner_rows
    @holidays_json = planner_holidays_json

    @link_params = { :date => @date.to_s, :view => @view, :scope => @scope, :metric => @metric,
                     :project_id => @project_id, :user_id => @user_id, :group_id => @group_id,
                     :item_type => @item_type, :q => @q,
                     :start => @date_from&.to_s, :due => @date_to&.to_s }.compact
    @can_edit_bookings = canManagePlannerBookings
    @issue_options = Issue.visible(User.current).order(:id => :desc).limit(200).pluck(:subject, :id)
    @booking_form = @conflict_booking || WkResourceBooking.new(
      :user_id => @users.any? { |u| u.id == User.current.id } ? User.current.id : @users.first&.id,
      :item_type => 'meeting',
      :start_at => @date.beginning_of_day + 9.hours,
      :end_at => @date.beginning_of_day + 10.hours
    )
    @conflicts ||= []
    @booking_errors ||= []
    @saved_queries = WkPlannerQuery.visible_to(User.current).ordered.to_a
  end

  def planner_users
    return User.active.where(:id => User.current.id).to_a if @scope == 'me'
    visible_planner_users
  end

  def period_for(view, date)
    case view
    when 'day'
      [date, date]
    when 'month'
      [date.beginning_of_month, date.end_of_month]
    else
      monday = date - (date.cwday - 1)
      [monday, monday + 6]
    end
  end

  def shift_date(view, date, direction)
    case view
    when 'day' then date + direction
    when 'month' then date >> direction
    else date + (7 * direction)
    end
  end

  def spent_entries(user_ids)
    TimeEntry.includes(:issue, :activity).where(:user_id => user_ids, :spent_on => @from..@to).order(:spent_on, :id).to_a
  end

  def build_grid
    grid = {}
    @users.each do |user|
      grid[user.id] = {}
      @dates.each do |date|
        capacity = WkPlannerCapacity.day_capacity(user.id, date)
        if @metric == 'spent'
          entries = @spent.select { |t| t.user_id == user.id && t.spent_on.to_date == date }
          booked = entries.sum { |t| t.hours.to_f }.round(2)
          chips = entries.map do |t|
            { :title => (t.issue.present? ? "##{t.issue.id} #{t.issue.subject}" : t.comments.to_s),
              :time => t.hours.to_f.round(2).to_s + ' h',
              :item_type => 'issue', :key => "spent:#{t.id}" }
          end
        else
          entries = @entries.select { |e| e.user_id == user.id && date >= e.start_at.to_date && date <= e.end_at.to_date }
          booked = entries.sum { |e| WkPlannerCapacity.hours_on(e, date) }.round(2)
          chips = entries.reject { |e| e.item_type.to_s == 'allocation' }.map do |e|
            chip = chip_for(e, date)
            chip[:conflict] = entries.any? { |other| chip_overlaps?(e, other, date) }
            chip
          end
        end
        band = capacity <= 0 ? 'off' : WkPlannerCapacity.band(booked / capacity * 100.0)
        grid[user.id][date] = { :capacity => capacity, :booked => booked, :band => band, :chips => chips }
      end
    end
    grid
  end

  # True when two timed entries of the same employee cover part of the same
  # day — the scrap marks those chips with rp-conflict. Whole-day entries
  # (leave, holidays, allocations) are not compared.
  # 8.00 -> "8", 7.50 -> "7.5".
  # The scrap cell label: whole hours as "7", fractional as "9.50".
  def cell_hours(value)
    number = value.to_f.round(2)
    return number.to_i.to_s if (number - number.to_i).abs < 0.001
    number.to_s
  end

  def short_hours(value)
    WkPlannerCapacity.short_hours(value)
  end

  # The scrap row markup: the cells of a row, plus the chips positioned on the
  # timeline track (left/right in pixels of a 75px day column, top in lanes).
  def planner_rows
    cell_px = 75
    rows = {}
    @users.each do |user|
      cells = @dates.map do |date|
        cell = @grid[user.id][date]
        { :weekend => date.cwday >= 6, :today => date == Date.current,
          :over => cell[:band] == 'overbooked',
          :hours => (cell[:capacity].to_f > 0 && cell[:booked].to_f > 0 ? "#{cell_hours(cell[:booked])}h" : nil),
          :title => "#{date.strftime('%m/%d/%Y')} | #{short_hours(cell[:booked])}h / #{short_hours(cell[:capacity])}h" }
      end
      lanes = Hash.new(0)
      items = []
      @dates.each_with_index do |date, index|
        @grid[user.id][date][:chips].each do |chip|
          lane = lanes[date]
          lanes[date] += 1
          items << { :title => chip[:title], :time => chip[:time], :item_type => chip[:item_type],
                     :booking_id => chip[:booking_id], :conflict => chip[:conflict],
                     :ghost => chip[:ghost], :pinned => chip[:pinned],
                     :left => index * cell_px + 3,
                     :right => (@dates.size - index - 1) * cell_px + 3,
                     :top => 22 + lane * 48 }
        end
      end
      booked = cells.any? ? @dates.sum { |date| @grid[user.id][date][:booked].to_f } : 0
      capacity = @dates.sum { |date| @grid[user.id][date][:capacity].to_f }
      max_lanes = lanes.values.max.to_i
      rows[user.id] = { :cells => cells, :items => items, :booked => booked, :capacity => capacity,
                        :width => @dates.size * cell_px,
                        :min_height => [128, 22 + max_lanes * 48 + 8].max }
    end
    rows
  end

  def chip_overlaps?(a, b, date)
    return false if a.key == b.key
    timed = %w[meeting support issue training other]
    return false unless timed.include?(a.item_type.to_s) && timed.include?(b.item_type.to_s)
    return false if a.start_at.blank? || a.end_at.blank? || b.start_at.blank? || b.end_at.blank?
    day_start = date.beginning_of_day
    day_end = date.end_of_day
    a_from = [a.start_at, day_start].max
    a_to = [a.end_at, day_end].min
    b_from = [b.start_at, day_start].max
    b_to = [b.end_at, day_end].min
    a_from < b_to && b_from < a_to
  end

  def chip_for(entry, date)
    time = booking_value_label(entry)
    if time.nil? && %w[meeting support issue training other].include?(entry.item_type)
      from = [entry.start_at, date.beginning_of_day].max
      to = [entry.end_at, date.end_of_day].min
      time = "#{from.strftime('%I:%M %p')}–#{to.strftime('%I:%M %p')}" if to > from
    end
    { :title => entry.title.to_s, :time => time, :item_type => entry.item_type,
      :key => entry.key, :user_id => entry.user_id,
      :ghost => WkPlannerCapacity.ghost_entry?(entry),
      :pinned => entry.extra[:pinned] == true,
      :booking_id => (entry.source == 'booking' ? entry.reference_id : nil) }
  end

  # The scrap's booking form posts the fields at the top level (item_type,
  # title, user_id, project_id, issue_id, start_datetime, end_datetime,
  # description); the JSON API posts them under booking[...].
  def scrap_booking_attrs
    attrs = {}
    attrs[:item_type] = params[:item_type] if params[:item_type].present?
    attrs[:title] = params[:title] if params[:title].present?
    attrs[:user_id] = params[:user_id] if params[:user_id].present?
    attrs[:project_id] = params[:project_id] if params[:project_id].present?
    attrs[:issue_id] = params[:issue_id] if params[:issue_id].present?
    attrs[:note] = params[:description] if params[:description].present?
    attrs[:start_at] = params[:start_datetime] if params[:start_datetime].present?
    attrs[:end_at] = params[:end_datetime] if params[:end_datetime].present?
    attrs[:booking_type] = params[:booking_type] if params.key?(:booking_type)
    attrs[:booking_value] = params[:booking_value] if params.key?(:booking_value)
    attrs[:pinned] = params[:pinned] if params.key?(:pinned)
    attrs[:plan_task_id] = params[:plan_task_id] if params.key?(:plan_task_id)
    attrs
  end

  def apply_booking_attrs(booking, attrs, target_user)
    booking.item_type = WkResourceBooking::ITEM_TYPES.include?(attrs[:item_type].to_s) ? attrs[:item_type].to_s : 'meeting'
    booking.title = attrs[:title].to_s.strip
    booking.user_id = target_user.id
    booking.project_id = attrs[:project_id].presence
    booking.issue_id = attrs[:issue_id].presence
    if booking.title.empty? && booking.issue_id.present?
      booking.title = Issue.where(:id => booking.issue_id).pluck(:subject).first.to_s
    end
    booking.start_at = parse_time(attrs[:start_at])
    booking.end_at = parse_time(attrs[:end_at])
    booking.note = attrs[:note]
    if attrs.key?(:booking_type) || attrs.key?(:booking_value)
      booking.booking_type = attrs[:booking_type].presence
      booking.booking_value = attrs[:booking_value].presence
    end
    booking.pinned = attrs[:pinned].to_s == '1' || attrs[:pinned] == true if attrs.key?(:pinned)
    booking.plan_task_id = attrs[:plan_task_id].presence if attrs.key?(:plan_task_id)
    booking.notify = attrs[:notify].to_s != '0' if attrs.key?(:notify)
    booking.created_by_user_id ||= User.current.id
  end

  def parse_date(value)
    return nil if value.blank?
    Date.parse(value.to_s)
  rescue ArgumentError
    nil
  end

  def parse_time(value)
    return nil if value.blank?
    Time.zone.parse(value.to_s)
  rescue ArgumentError
    nil
  end
end
