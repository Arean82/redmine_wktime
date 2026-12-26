# The Gantt timeline screen and its write calls: the plan rows, the
# dependency links, the reschedule, the baseline, the drag and the new-task
# forms, and the lowest-progress and delay-recalculation actions.
module WkplannerGanttActions
  # The task list sort keys of the Gantt.
  GANTT_SORTS = %w[start due done subject].freeze
  # The tabs of the Gantt screen.
  GANTT_TABS = %w[timeline workload dependencies baseline calendar].freeze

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
    @show_lowest = params[:lowest].to_s == '1'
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
    @lowest_progress = WkPlannerGantt.lowest_progress(@rows)
    @lowest_ids = @lowest_progress.map { |entry| entry[:id] }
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
  # Recomputes the fixed delay of every precedes link of the project from the
  # dates the two issues carry today: the working days between the predecessor's
  # due date and the successor's start, minus the day a link already adds,
  # stored as the calendar-day delay the relation keeps. The issues are not
  # moved — the links only stop disagreeing with the plan.
  def gantt_recalculate_delays
    rows = gantt_rows(params[:project_id])
    by_id = rows.to_h { |row| [row.id, row] }
    projects = Project.where(:id => rows.map(&:project_id).uniq).index_by(&:id)
    updated = []
    denied = []
    WkPlannerGantt.relations(rows).each do |edge|
      next unless edge[:type] == 'precedes'
      predecessor = by_id[edge[:from_id]]
      successor = by_id[edge[:to_id]]
      next if predecessor.nil? || successor.nil?
      next if predecessor.due_date.blank? || successor.start_date.blank?
      link = IssueRelation.find_by(:id => edge[:id])
      next if link.nil?
      project = projects[successor.project_id]
      unless project.present? && User.current.allowed_to?(:edit_issues, project)
        denied << link.id
        next
      end
      user_id = WkPlannerGantt.edge_user(successor, predecessor)
      working = WkPlannerGantt.working_days_between(user_id, predecessor.due_date,
                                                     successor.start_date, successor.project_id) - 1
      working = 0 if working < 0
      delay = WkPlannerGantt.calendar_delay_for(user_id, predecessor.due_date, working,
                                                successor.project_id)
      next if link.delay.to_i == delay
      link.update_column(:delay, delay)
      updated << { :id => link.id, :from_id => predecessor.id, :to_id => successor.id,
                   :delay => delay, :delay_working_days => working }
    end
    respond_to do |format|
      format.json { render :json => { :updated => updated, :count => updated.size, :denied => denied } }
      format.html do
        flash[:notice] = l(:notice_wk_planner_gantt_delays_recalculated, :count => updated.size)
        redirect_to gantt_back_path
      end
    end
  end

  # The issues whose progress lags the elapsed schedule, the list the Gantt
  # timeline can highlight: one entry per issue with the days it is behind. JSON
  # for the API, a redirect back to the Gantt for the page.
  def gantt_lowest_progress
    rows = WkPlannerGantt.sort_rows(gantt_rows(params[:project_id]), params[:sort].to_s)
    entries = WkPlannerGantt.lowest_progress(rows)
    payload = entries.map { |entry| entry.merge(:url => "/issues/#{entry[:id]}") }
    respond_to do |format|
      format.json { render :json => { :issues => payload, :count => payload.size } }
      format.html { redirect_to gantt_back_path }
    end
  end
end
