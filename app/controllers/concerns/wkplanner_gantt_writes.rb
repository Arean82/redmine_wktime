# The shared writes of the planner Gantt: the atomic date cascade, the
# error/denied answers, the project-row drag, the cache reset and the per-person
# capacity setting.
module WkplannerGanttWrites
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
end
