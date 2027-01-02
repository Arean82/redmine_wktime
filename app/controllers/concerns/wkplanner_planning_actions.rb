# The planner screens around the grid: the booking grid and its writes, the
# capacity and forecast views, the levelling, the reports and charts, the plan
# tasks/groups/requests, the dashboard widgets and the booking delete.
module WkplannerPlanningActions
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
      @status_filter = params[:status].presence
      mine = WkPlannerRequest.ordered.where(:requester_id => User.current.id)
                             .or(WkPlannerRequest.ordered.where(:user_id => User.current.id)).to_a
      mine = mine.select { |r| r.status.to_s == @status_filter } if @status_filter.present?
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
end
