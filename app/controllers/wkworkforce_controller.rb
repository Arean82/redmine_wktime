class WkworkforceController < WkbaseController
  menu_item :wkattendance
  include WktimeHelper
  helper WkRhrChartHelper

  before_action :require_login
  before_action :check_workforce_perm

  PERIODS = %w[daily weekly monthly].freeze
  AVAILABILITY = %w[available partially_available fully_allocated overallocated on_leave inactive with_leave].freeze

  def index
    @allocation_count = WkWorkforceAllocation.count
    @conflict_count = WkWorkforceConflict.open.count
    @current_count = WkWorkforceAllocation.current.count
    @reports = WkHrReport.all.select { |r| r.slug.start_with?('wf_') }
    @from = parse_wf_date(params[:from].presence || params[:start], Date.current.beginning_of_month)
    @to = parse_wf_date(params[:to].presence || params[:end], Date.current.end_of_month)
    @organization_id = params[:organization_id].presence
    @location_id = params[:location_id].presence
    @department_id = params[:department_id].presence
    @manager_id = params[:manager_id].presence
    @employment_type = params[:employment_type].presence
    @employment_types = employment_types_param
    @employee_id = params[:employee_id].presence
    @project_id = params[:project_id].presence
    @period = PERIODS.include?(params[:period].to_s) ? params[:period].to_s : 'weekly'
    @filters = workforce_filters
    @summary = WkPlannerCapacity.summary(@from, @to, @filters)
    @weekly_trend = WkPlannerCapacity.weekly_trend(@from, @to, @filters)
    @overbooked = WkPlannerCapacity.overbooked_resources(@from, @to, @filters, @summary[:rows])
    @overbooked_names = User.where(:id => @overbooked.map { |row| row[:user_id] }).pluck(:id, :firstname, :lastname)
                            .to_h { |id, first, last| [id, "#{first} #{last}"] }
    @logged_by_project = TimeEntry.where(:spent_on => @from..@to).group(:project_id).sum(:hours)
    @actual_hours = @logged_by_project.values.sum.to_f.round(2)
    @project_allocation = WkPlannerCapacity.project_allocation(@from, @to, @filters).map do |row|
      row.merge(:actual => @logged_by_project[row[:project_id]].to_f.round(2))
    end
    @upcoming_leave = WkPlannerCapacity.upcoming_leave(@from, @to, @filters)
    @departments = WkCrmEnumeration.where(:enum_type => 'DP').order(:name).to_a
    @organizations = WkCrmEnumeration.where(:enum_type => 'DP', :department_id => nil).order(:name).to_a
    @locations = WkLocation.order(:name).to_a
    @employees = User.active.order(:firstname, :lastname).limit(300).to_a
    @projects = Project.active.order(:name).limit(300).to_a
    @org_names = WkCrmEnumeration.where(:enum_type => 'DP').order(:name).pluck(:name)
    @branches = WkCrmEnumeration.where(:enum_type => 'DP').order(:name).pluck(:name)
    @managers = User.active.order(:firstname, :lastname).limit(100).to_a
    @open_conflicts = WkWorkforceConflict.open.includes(:employee, :project).limit(50).to_a
    @department_allocation = department_allocation(@summary[:rows])
    @planned_vs_actual = @weekly_trend.map { |w| { :start => w[:start], :end => w[:end],
                                                  :planned => w[:planned], :actual => w[:actual] } }
    @availability_heat = WkPlannerCapacity.availability_heat(@from, @to, @filters)
    @project_total = @project_allocation.sum { |row| row[:hours] }.to_f
    @kpis = workforce_kpis
  end

  # The ten key figures above the workforce cards.
  def workforce_kpis
    rows = @summary[:rows]
    { :total => rows.size,
      :available => rows.count { |row| row[:remaining].to_f > 0.01 },
      :assigned => rows.count { |row| row[:planned].to_f > 0 },
      :on_leave => @upcoming_leave.map { |row| row[:user_id] }.uniq.size,
      :overallocated => rows.count { |row| row[:utilization].to_f > 100.0 },
      :underutilized => rows.count { |row| row[:utilization].to_f < 50.0 },
      :active_projects => @project_allocation.size,
      :planned_hours => @summary[:planned].to_f.round(2),
      :actual_hours => @actual_hours,
      :utilization => @summary[:utilization] }
  end

  # The employment status multi-select sends status[]; a single employment_type
  # parameter is still accepted.
  def employment_types_param
    values = params[:status].is_a?(Array) ? params[:status] : [params[:employment_type]]
    values.map(&:to_s).select { |value| WkUser::EMPLOYMENT_TYPES.include?(value) }.uniq
  end

  # Department ids of a department and every department below it.
  def department_scope_ids(root_id)
    children = WkCrmEnumeration.where(:enum_type => 'DP').pluck(:id, :department_id)
    by_parent = children.group_by { |_id, parent| parent }.transform_values { |pairs| pairs.map(&:first) }
    ids = [root_id.to_i]
    queue = [root_id.to_i]
    until queue.empty?
      child_ids = by_parent[queue.shift] || []
      child_ids.each do |child_id|
        next if ids.include?(child_id)
        ids << child_id
        queue << child_id
      end
    end
    ids
  end

  # User scope of the overview: organization, branch, department, manager,
  # employment status, employee and project narrow the employees the capacity
  # maths runs over.
  def workforce_filters
    scopes = []
    if @organization_id.present?
      scopes << WkUser.where(:department_id => department_scope_ids(@organization_id)).pluck(:user_id)
    end
    if @department_id.present?
      scopes << WkUser.where(:department_id => department_scope_ids(@department_id)).pluck(:user_id)
    end
    if @location_id.present?
      scopes << WkUser.where(:location_id => @location_id).pluck(:user_id)
    end
    if @manager_id.present?
      scopes << User.where(:parent_id => @manager_id).pluck(:id)
    end
    if @employment_types.present?
      scopes << WkUser.where(:employment_type => @employment_types).pluck(:user_id)
    end
    user_ids = scopes.reduce { |all, ids| all & ids }
    filters = {}
    filters[:user_ids] = user_ids unless user_ids.nil?
    filters[:user_id] = @employee_id if @employee_id.present?
    filters[:project_id] = @project_id if @project_id.present?
    filters
  end

  # Capacity after leave, allocated and logged hours per department of the
  # employees in the summary rows.
  def department_allocation(rows)
    employees = WkUser.all.index_by(&:user_id)
    departments = WkCrmEnumeration.where(:enum_type => 'DP').pluck(:id, :name).to_h
    logged = TimeEntry.where(:spent_on => @from..@to).group(:user_id).sum(:hours)
    totals = {}
    rows.each do |row|
      name = departments[employees[row[:user_id]]&.department_id].to_s
      bucket = (totals[name] ||= { :capacity => 0.0, :allocated => 0.0, :logged => 0.0 })
      bucket[:capacity] += row[:available].to_f
      bucket[:allocated] += row[:planned].to_f
      bucket[:logged] += logged[row[:user_id]].to_f
    end
    totals.map do |name, bucket|
      { :department => name, :capacity => bucket[:capacity].round(2),
        :allocated => bucket[:allocated].round(2), :logged => bucket[:logged].round(2) }
    end.sort_by { |row| [-row[:capacity], row[:department]] }
  end

  # Planned hours (bookings and allocations) next to hours logged in Redmine.
  def planned_vs_actual(rows)
    logged = TimeEntry.where(:spent_on => @from..@to).group(:user_id).sum(:hours)
    rows.map do |row|
      actual = logged[row[:user_id]].to_f.round(2)
      { :user_id => row[:user_id], :planned => row[:planned].to_f, :actual => actual }
    end
  end

  # Filter options shared by every workforce page.
  def load_wf_filters
    @from = parse_wf_date(params[:from], Date.current.beginning_of_month)
    @to = parse_wf_date(params[:to], Date.current.end_of_month)
    @period = PERIODS.include?(params[:period].to_s) ? params[:period].to_s : 'weekly'
    @availability = AVAILABILITY.include?(params[:availability].to_s) ? params[:availability].to_s : nil
    @department_id = params[:department_id].presence
    @organization_id = params[:organization_id].presence
    @location_id = params[:location_id].presence
    @employment_type = params[:employment_type].presence
    @employee_id = params[:employee_id].presence
    @project_id = params[:project_id].presence
    @manager_id = params[:manager_id].presence
    @alloc_status = params[:alloc_status].presence
    @conflict_status = params[:conflict_status].presence
    @departments = WkCrmEnumeration.where(:enum_type => 'DP').order(:name).to_a
    @organizations = WkCrmEnumeration.where(:enum_type => 'DP', :department_id => nil).order(:name).to_a
    @locations = WkLocation.order(:name).to_a
    @employees = User.active.order(:firstname, :lastname).limit(300).to_a
    @projects = Project.active.order(:name).limit(300).to_a
    @org_names = @departments.map(&:name)
    @branches = @locations.map(&:name)
    @managers = User.active.order(:firstname, :lastname).limit(100).to_a
  end

  def parse_wf_date(value, default)
    return default if value.blank?
    Date.parse(value.to_s)
  rescue ArgumentError
    default
  end

  def wf_employee_ids
    ids = nil
    if @organization_id.present?
      org_num = Integer(@organization_id, 10) rescue nil
      dp_ids = org_num ? department_scope_ids(org_num) : WkCrmEnumeration.where(:enum_type => 'DP', :name => @organization_id).pluck(:id)
      org_users = dp_ids.empty? ? [] : WkUser.where(:department_id => dp_ids).pluck(:user_id)
      ids = ids.nil? ? org_users : (ids & org_users)
    end
    if @location_id.present?
      loc_num = Integer(@location_id, 10) rescue nil
      loc_ids = loc_num ? [loc_num] : WkLocation.where(:name => @location_id).pluck(:id)
      loc_users = loc_ids.empty? ? [] : WkUser.where(:location_id => loc_ids).pluck(:user_id)
      ids = ids.nil? ? loc_users : (ids & loc_users)
    end
    if @department_id.present?
      dp = WkUser.where(:department_id => @department_id).pluck(:user_id)
      ids = ids.nil? ? dp : (ids & dp)
    end
    if @employment_type.present?
      et = WkUser.where(:employment_type => @employment_type).pluck(:user_id)
      ids = ids.nil? ? et : (ids & et)
    end
    if @manager_id.present?
      mg = User.where(:parent_id => @manager_id).pluck(:id)
      ids = ids.nil? ? mg : (ids & mg)
    end
    ids
  end

  def allocations
    load_wf_filters
    @allocations = WkWorkforceAllocation.includes(:project, :employee).recent.to_a
    @allocations = @allocations.select { |a| a.status == @alloc_status } if @alloc_status.present?
    ids = wf_employee_ids
    @allocations = @allocations.select { |a| ids.include?(a.employee_id.to_i) } unless ids.nil?
    @allocations = @allocations.select { |a| a.project_id.to_s == @project_id.to_s } if @project_id.present?
    @allocations = @allocations.select { |a| a.employee_id.to_s == @employee_id.to_s } if @employee_id.present?
    @allocations = @allocations.select { |a| a.start_on <= @to && (a.end_on.nil? || a.end_on >= @from) }
    @allocations = @allocations.first(200)
    @users = @employees
  end

  def allocation_show
    @allocation = WkWorkforceAllocation.includes(:project, :employee).find_by(:id => params[:id])
    if @allocation.nil?
      render_403
      return
    end
    load_wf_filters
    @conflicts = WkWorkforceConflict.where(:employee_id => @allocation.employee_id).order(:from_date => :desc).limit(50).to_a
    @weeks = allocation_weeks(@allocation)
    @history = WkHrAuditLog.where(:employee_id => @allocation.employee_id).recent.limit(50).to_a
  end

  # Week-by-week capacity of one allocation.
  def allocation_weeks(allocation)
    weeks = []
    start = (allocation.start_on || Date.current).beginning_of_week(:monday)
    finish = allocation.end_on || start + 27
    cursor = start
    while cursor <= finish
      week_end = cursor + 6
      capacity = 40.0
      leave = WkLeaveRule.public_holiday_dates(allocation.employee_id, cursor, week_end).size * 8.0
      this_alloc = allocation.allocation_percent.to_f / 100.0 * capacity
      all_alloc = WkWorkforceAllocation.where(:employee_id => allocation.employee_id).to_a.select do |a|
        a.start_on <= week_end && (a.end_on.nil? || a.end_on >= cursor)
      end.sum { |a| a.allocation_percent.to_f / 100.0 * capacity }
      after_leave = [capacity - leave, 0].max
      utilization = after_leave.zero? ? 0.0 : (all_alloc / after_leave * 100).round(1)
      weeks << { :from => cursor, :to => week_end, :this_alloc => this_alloc.round(1), :all_alloc => all_alloc.round(1),
                 :capacity => capacity, :leave => leave, :after_leave => after_leave, :utilization => utilization }
      cursor += 7
    end
    weeks
  end

  def allocation_edit
    @allocation = params[:id].present? ? WkWorkforceAllocation.find_by(:id => params[:id]) : WkWorkforceAllocation.new
    if @allocation.nil?
      render_403
      return
    end
    load_allocation_options
  end

  def allocation_save
    allocation = params[:id].present? ? WkWorkforceAllocation.find_by(:id => params[:id]) : WkWorkforceAllocation.new
    if allocation.nil?
      render_403
      return
    end
    attrs = params[:allocation] || {}
    allocation.project_id = attrs[:project_id]
    allocation.employee_id = attrs[:employee_id]
    allocation.role_name = attrs[:role_name]
    allocation.status = attrs[:status].presence || 'planned'
    allocation.start_on = attrs[:start_on].presence
    allocation.end_on = attrs[:end_on].presence
    allocation.allocation_percent = attrs[:allocation_percent].presence
    allocation.allocated_hours = attrs[:allocated_hours].presence
    allocation.allocation_mode = attrs[:allocation_mode].presence || 'percent'
    allocation.critical = attrs[:critical].to_s == '1'
    allocation.notes = attrs[:notes]
    guard = allocation_guard_error(allocation)
    if guard.present?
      flash[:error] = guard
      @allocation = allocation
      load_allocation_options
      render :allocation_edit
      return
    end
    if allocation.save
      flash[:notice] = l(:notice_successful_update)
      rt = params[:return_to].to_s
      if rt == 'planning'
        redirect_to action: 'planning'
      elsif rt == 'allocation_show'
        redirect_to action: 'allocation_show', id: allocation.id
      else
        redirect_to action: 'allocations'
      end
    else
      flash[:error] = allocation.errors.full_messages.join('<br>')
      @allocation = allocation
      load_allocation_options
      render :allocation_edit
    end
  end

  def allocation_destroy
    WkWorkforceAllocation.find_by(:id => params[:id])&.destroy
    flash[:notice] = l(:notice_successful_delete)
    redirect_to action: 'allocations'
  end

  def availability
    load_wf_filters
    @weekly_hours = 40.0
    @fully_allocated_percent = workforce_setting('wf_fully_allocated_percent', 100).to_f
    @underutilized_percent = workforce_setting('wf_underutilized_percent', 50).to_f
    @fully_allocated_ids = []
    @underutilized_ids = []
    ids = wf_employee_ids
    emp_scope = User.active.includes(:wk_user => [:department, :position]).order(:firstname, :lastname)
    emp_scope = ids.empty? ? emp_scope.none : emp_scope.where(:id => ids) unless ids.nil?
    emp_scope = emp_scope.where(:id => @employee_id) if @employee_id.present?
    @avail_employees = emp_scope.to_a
    emp_ids = @avail_employees.map(&:id)
    parent_ids = @avail_employees.map(&:parent_id).compact.uniq
    @manager_names = parent_ids.empty? ? {} : User.where(:id => parent_ids).pluck(:id, :firstname, :lastname)
                                                  .to_h { |id, f, l| [id, "#{f} #{l}"] }

    weeks_count = [((@to - @from).to_i + 1) / 7.0, 1.0].max
    @weeks = availability_weeks
    win_start = [@from, @weeks.first].compact.min
    win_end = [@to, (@weeks.last ? @weeks.last + 6 : @to)].compact.max

    allocs_by_emp = {}
    leave_by_emp = {}
    if emp_ids.any?
      alloc_scope = WkWorkforceAllocation.where(:employee_id => emp_ids)
                                         .where.not(:status => 'cancelled')
                                         .where('start_on <= ? AND (end_on IS NULL OR end_on >= ?)', win_end, win_start)
      alloc_scope = alloc_scope.where(:project_id => @project_id) if @project_id.present?
      allocs_by_emp = alloc_scope.to_a.group_by(&:employee_id)
      leave_by_emp = WkLeaveReq.get_all.where(:user_id => emp_ids, :wk_statuses => { :status => 'A' })
                               .where('wk_leave_reqs.start_date <= ? AND wk_leave_reqs.end_date >= ?', win_end, win_start)
                               .to_a.group_by(&:user_id)
    end

    @rows = []
    @avail_employees.each do |emp|
      emp_allocs = allocs_by_emp[emp.id] || []
      emp_leaves = leave_by_emp[emp.id] || []
      period_allocs = emp_allocs.select { |a| a.start_on <= @to && (a.end_on.nil? || a.end_on >= @from) }
      period_leaves = emp_leaves.select { |r| r.start_date.to_date <= @to && r.end_date.to_date >= @from }
      allocated = period_allocs.sum { |a| hours_for(a, @from, @to) }.round(2)
      leave = period_leaves.sum { |r| WkLeaveRule.request_days(r).to_f * 8.0 }.round(2)
      capacity = weeks_count * @weekly_hours
      remaining = [capacity - allocated - leave, 0].max
      avail_pct = capacity.zero? ? 0.0 : (remaining / capacity * 100.0).round(1)
      status = if allocated > capacity
                 :overallocated
               elsif allocated >= capacity * @fully_allocated_percent / 100.0
                 :fully_allocated
               elsif allocated <= capacity * @underutilized_percent / 100.0
                 :available
               else
                 :partially_available
               end
      @fully_allocated_ids << emp.id if status == :fully_allocated
      @underutilized_ids << emp.id if status == :available
      next if @availability.present? && @availability != status.to_s
      weekly_pcts = @weeks.map do |w|
        w_end = w + 6
        w_alloc = emp_allocs.select { |a| a.start_on <= w_end && (a.end_on.nil? || a.end_on >= w) }
                            .sum { |a| hours_for(a, w, w_end) }
        w_leave = emp_leaves.select { |r| r.start_date.to_date <= w_end && r.end_date.to_date >= w }
                            .sum { |r| WkLeaveRule.request_days(r).to_f * 8.0 }
        w_rem = [@weekly_hours - w_alloc - w_leave, 0].max
        (@weekly_hours.zero? ? 0.0 : (w_rem / @weekly_hours * 100.0)).round(0)
      end
      @rows << { :employee => emp, :allocated => allocated, :leave => leave, :capacity => capacity.round(1),
                 :remaining => remaining, :availability => avail_pct, :status => status, :weekly => weekly_pcts }
    end
  end

  def leave_hours_for(user_id)
    requests = WkLeaveReq.get_all.where(:user_id => user_id, :wk_statuses => { :status => 'A' })
                            .where('wk_leave_reqs.start_date <= ? AND wk_leave_reqs.end_date >= ?', @to, @from).to_a
    requests.sum { |r| WkLeaveRule.request_days(r).to_f * 8.0 }.round(2)
  end

  def availability_weeks
    weeks = []
    cursor = @from.beginning_of_week(:monday)
    while cursor <= @to
      weeks << cursor
      cursor += 7
    end
    weeks
  end

  def conflicts
    load_wf_filters
    lookahead = workforce_setting('wf_conflict_lookahead_days', 30).to_i
    lookahead = 30 if lookahead <= 0
    @to = @from + lookahead if params[:to].blank?
    @kind = params[:kind].presence || @conflict_status
    @severity = params[:severity].presence
    @state = params[:state].presence
    scope = WkWorkforceConflict.open.includes(:employee, :project).order(:id => :desc)
    @conflicts = scope.limit(200).to_a
    @conflicts = @conflicts.select { |c| c.kind == @kind } if @kind.present?
    @conflicts = @conflicts.select { |c| c.severity == @severity } if @severity.present?
    @conflicts = @conflicts.select { |c| c.state == @state } if @state.present?
    ids = wf_employee_ids
    @conflicts = @conflicts.select { |c| ids.include?(c.employee_id.to_i) } unless ids.nil?
    @conflicts = @conflicts.select { |c| c.project_id.to_s == @project_id.to_s } if @project_id.present?
    @conflicts = @conflicts.select { |c| c.employee_id.to_s == @employee_id.to_s } if @employee_id.present?
    @detected = 0
    @conflict_kpis = {
      :total => @conflicts.size,
      :critical => @conflicts.count { |c| c.severity == 'critical' },
      :warning => @conflicts.count { |c| c.severity == 'warning' },
      :info => @conflicts.count { |c| c.severity == 'info' }
    }
  end

  # The "Check now" button: runs the detectors for the current range.
  def conflicts_check
    load_wf_filters
    found = detect_conflicts(@from, @to)
    flash[:notice] = "#{l(:notice_wk_wf_conflicts_checked)} (#{found} #{l(:label_wk_wf_detected)})"
    redirect_to controller: 'wkworkforce', action: 'conflicts', from: @from, to: @to,
                kind: params[:kind].presence, severity: params[:severity].presence
  end

  # Runs every conflict detector for the range.
  def detect_conflicts(from, to)
    detect_overallocations(from, to) + detect_leave_conflicts(from, to) +
      detect_milestones(from, to) + detect_low_logged(from, to) +
      detect_unallocated(from, to) + detect_over_hours(from, to) +
      detect_booking_conflicts(from, to)
  end

  # Planner bookings that push an employee over the capacity of the range.
  def detect_booking_conflicts(from, to)
    found = 0
    WkPlannerCapacity.overbooked_resources(from, to, {}).each do |row|
      next unless row[:overbooked]
      next if WkWorkforceConflict.exists?(:employee_id => row[:user_id], :kind => 'overbooked', :state => 'open',
                                          :from_date => from, :to_date => to)
      conflict = WkWorkforceConflict.create(:employee_id => row[:user_id], :kind => 'overbooked', :severity => 'warning',
                                            :state => 'open', :from_date => from, :to_date => to,
                                            :note => l(:note_wk_wf_overbooked, :percent => row[:utilization],
                                                        :days => row[:shortage_days]))
      notify_conflict(conflict) if workforce_setting('wf_notify_conflicts', nil).to_s == '1'
      found += 1
    end
    found
  end

  # Active employees with no allocation in the range.
  def detect_unallocated(from, to)
    found = 0
    allocated_ids = WkWorkforceAllocation.where.not(:status => 'cancelled')
                                         .where('start_on <= ? AND (end_on IS NULL OR end_on >= ?)', to, from)
                                         .pluck(:employee_id).uniq
    User.active.where.not(:id => allocated_ids).order(:id).each do |emp|
      next if WkWorkforceConflict.exists?(:employee_id => emp.id, :kind => 'unallocated', :state => 'open',
                                          :from_date => from, :to_date => to)
      conflict = WkWorkforceConflict.create(:employee_id => emp.id, :kind => 'unallocated', :severity => 'info',
                                            :state => 'open', :from_date => from, :to_date => to,
                                            :note => l(:note_wk_wf_unallocated))
      notify_conflict(conflict) if workforce_setting('wf_notify_conflicts', nil).to_s == '1'
      found += 1
    end
    found
  end

  # Allocated hours above the capacity of the range (40 h per week).
  def detect_over_hours(from, to)
    found = 0
    weeks = [(to - from).to_i + 1, 1].max / 7.0
    capacity = weeks * 40.0
    allocs_by_emp = WkWorkforceAllocation.where.not(:status => 'cancelled')
                                         .where('start_on <= ? AND (end_on IS NULL OR end_on >= ?)', to, from)
                                         .to_a.group_by(&:employee_id)
    allocs_by_emp.each do |emp_id, allocations|
      hours = allocations.sum { |a| hours_for(a, from, to) }.to_f
      next if hours <= capacity
      next if WkWorkforceConflict.exists?(:employee_id => emp_id, :kind => 'over_hours', :state => 'open',
                                          :from_date => from, :to_date => to)
      conflict = WkWorkforceConflict.create(:employee_id => emp_id, :kind => 'over_hours', :severity => 'warning',
                                            :state => 'open', :from_date => from, :to_date => to,
                                            :note => l(:note_wk_wf_over_hours, :hours => hours.round(1),
                                                        :capacity => capacity.round(1)))
      notify_conflict(conflict) if workforce_setting('wf_notify_conflicts', nil).to_s == '1'
      found += 1
    end
    found
  end

  # Approved leave that overlaps a live allocation.
  def detect_leave_conflicts(from, to)
    found = 0
    live_allocs = WkWorkforceAllocation.where(:status => %w[planned confirmed])
                                       .where('start_on <= ? AND (end_on IS NULL OR end_on >= ?)', to, from).to_a
    return 0 if live_allocs.empty?
    leave_by_emp = WkLeaveReq.get_all.where(:user_id => live_allocs.map(&:employee_id).uniq, :wk_statuses => { :status => 'A' })
                             .where('wk_leave_reqs.start_date <= ? AND wk_leave_reqs.end_date >= ?', to, from)
                             .to_a.group_by(&:user_id)
    live_allocs.each do |alloc|
      (leave_by_emp[alloc.employee_id] || []).each do |request|
        overlap_from = [request.start_date.to_date, alloc.start_on, from].compact.max
        overlap_to = [request.end_date.to_date, alloc.end_on, to].compact.min
        next if overlap_to < overlap_from
        next if WkWorkforceConflict.exists?(:employee_id => alloc.employee_id, :project_id => alloc.project_id,
                                           :kind => 'leave_conflict', :state => 'open',
                                           :from_date => overlap_from, :to_date => overlap_to)
        conflict = WkWorkforceConflict.create(:employee_id => alloc.employee_id, :project_id => alloc.project_id,
                                              :kind => 'leave_conflict', :severity => 'warning', :state => 'open',
                                              :from_date => overlap_from, :to_date => overlap_to,
                                              :note => l(:note_wk_wf_leave_conflict))
        notify_conflict(conflict) if workforce_setting('wf_notify_conflicts', nil).to_s == '1'
        found += 1
      end
    end
    found
  end

  # Allocations ending inside the milestone window with less than the minimum
  # percent allocated.
  def detect_milestones(from, to)
    window = workforce_setting('wf_milestone_window_days', 0).to_i
    min_percent = workforce_setting('wf_milestone_min_percent', 0).to_f
    return 0 if window <= 0 || min_percent <= 0
    found = 0
    WkWorkforceAllocation.where.not(:end_on => nil).to_a.each do |alloc|
      next unless alloc.end_on >= from && alloc.end_on <= to + window
      next unless alloc.allocation_percent.to_f < min_percent
      next if WkWorkforceConflict.exists?(:employee_id => alloc.employee_id, :project_id => alloc.project_id,
                                         :kind => 'milestone', :state => 'open')
      conflict = WkWorkforceConflict.create(:employee_id => alloc.employee_id, :project_id => alloc.project_id,
                                            :kind => 'milestone', :severity => 'info', :state => 'open',
                                            :from_date => alloc.end_on, :to_date => alloc.end_on,
                                            :note => l(:note_wk_wf_milestone, :percent => alloc.allocation_percent.to_f))
      notify_conflict(conflict) if workforce_setting('wf_notify_conflicts', nil).to_s == '1'
      found += 1
    end
    found
  end

  # Logged hours below the low percent of the planned hours.
  def detect_low_logged(from, to)
    low = workforce_setting('wf_low_logged_percent', 0).to_f
    return 0 if low <= 0
    found = 0
    allocs_by_emp = WkWorkforceAllocation.where.not(:status => 'cancelled')
                                         .where('start_on <= ? AND (end_on IS NULL OR end_on >= ?)', to, from)
                                         .to_a.group_by(&:employee_id)
    logged_by_emp = TimeEntry.where(:spent_on => from..to).group(:user_id).sum(:hours)
    allocs_by_emp.each do |emp_id, allocations|
      planned = allocations.sum { |a| hours_for(a, from, to) }.to_f
      next if planned <= 0
      logged = logged_by_emp[emp_id].to_f
      percent = logged / planned * 100.0
      next if percent >= low
      next if WkWorkforceConflict.exists?(:employee_id => emp_id, :kind => 'low_logged', :state => 'open',
                                          :from_date => from, :to_date => to)
      conflict = WkWorkforceConflict.create(:employee_id => emp_id, :kind => 'low_logged', :severity => 'warning',
                                            :state => 'open', :from_date => from, :to_date => to,
                                            :note => l(:note_wk_wf_low_logged, :percent => percent.round(1)))
      notify_conflict(conflict) if workforce_setting('wf_notify_conflicts', nil).to_s == '1'
      found += 1
    end
    found
  end

  def detect_overallocations(from, to)
    found = 0
    tolerance = workforce_setting('wf_overallocation_tolerance', 0).to_f
    allocs_by_emp = WkWorkforceAllocation.where.not(:status => 'cancelled')
                                         .where('start_on <= ? AND (end_on IS NULL OR end_on >= ?)', to, from)
                                         .to_a.group_by(&:employee_id)
    allocs_by_emp.each do |emp_id, allocations|
      percent = allocations.sum { |a| a.allocation_percent.to_f }
      next if percent <= 100 + tolerance
      unless WkWorkforceConflict.exists?(:employee_id => emp_id, :kind => 'overallocation', :state => 'open',
                                        :from_date => from, :to_date => to)
        conflict = WkWorkforceConflict.create(:employee_id => emp_id, :kind => 'overallocation', :severity => 'warning',
                                              :state => 'open', :from_date => from, :to_date => to,
                                              :note => "Allocated #{percent.round(2)}%")
        notify_conflict(conflict) if workforce_setting('wf_notify_conflicts', nil).to_s == '1'
        found += 1
      end
    end
    found
  end

  # Workload: per employee allocation load for the selected range.
  def workload
    load_wf_filters
    @project = params[:project_id].present? ? Project.find_by(:id => params[:project_id]) : nil
    @projects_workload = workload_projects.select { |w| @project.nil? || w[:project].id == @project.id }
    project_ids = @projects_workload.map { |w| w[:project].id }
    @allocation_counts = WkWorkforceAllocation.where(:project_id => project_ids).group(:project_id).count
    @time_entry_counts = TimeEntry.where(:project_id => project_ids).group(:project_id).count
    total_est = @projects_workload.sum { |w| w[:estimated].to_f }
    total_spent = @projects_workload.sum { |w| w[:spent].to_f }
    @workload_kpis = {
      :projects => @projects_workload.size,
      :assigned_employees => project_ids.empty? ? 0 : WkWorkforceAllocation.where(:project_id => project_ids).where.not(:status => 'cancelled').distinct.count(:employee_id),
      :estimated => total_est.round(1),
      :spent => total_spent.round(1),
      :completion => total_est.zero? ? 0.0 : (total_spent / total_est * 100.0).round(1)
    }
    @hours_by_user = TimeEntry.where(:spent_on => @from..@to).group(:user_id).sum(:hours)
    top_contributors = @hours_by_user.sort_by { |_, h| -h.to_f }.first(20)
    names = User.where(:id => top_contributors.map(&:first)).pluck(:id, :firstname, :lastname)
                .to_h { |id, first, last| [id, "#{first} #{last}"] }
    @employee_contributions = top_contributors.map { |uid, h| { :name => names[uid], :hours => h.to_f.round(1) } }
    @department_contributions = department_hours(@hours_by_user)
    @weeks = availability_weeks
    if @weeks.any?
      trend_start = @weeks.first
      trend_end = @weeks.last + 6
      trend_allocs = WkWorkforceAllocation.where.not(:status => 'cancelled')
                                          .where('start_on <= ? AND (end_on IS NULL OR end_on >= ?)', trend_end, trend_start).to_a
      trend_allocs = trend_allocs.select { |a| a.project_id == @project.id } if @project.present?
      trend_entries = TimeEntry.where(:spent_on => trend_start..trend_end)
      trend_entries = trend_entries.where(:project_id => @project.id) if @project.present?
      hours_by_day = trend_entries.group(:spent_on).sum(:hours)
      @trend = @weeks.map do |w|
        week_end = w + 6
        planned = trend_allocs.select { |a| a.start_on <= week_end && (a.end_on.nil? || a.end_on >= w) }
                              .sum { |a| hours_for(a, w, week_end) }
        actual = (w..week_end).sum { |d| hours_by_day[d].to_f }
        { :week => w, :planned => planned.round(1), :actual => actual.round(1) }
      end
    else
      @trend = []
    end
    @rows = @projects_workload.map { |w| { :employee => nil } }
  end

  # Per-project estimates, allocations and logged hours. Everything is loaded
  # once for all projects, so the page does not run a query per row.
  def workload_projects
    projects = Project.active.order(:name).to_a
    ids = projects.map(&:id)
    issues_by_project = Issue.where(:project_id => ids).to_a.group_by(&:project_id)
    issue_ids = issues_by_project.values.flatten.map(&:id)
    spent_by_issue = TimeEntry.where(:issue_id => issue_ids).group(:issue_id).sum(:hours)
    spent_by_project = TimeEntry.where(:project_id => ids, :spent_on => @from..@to).group(:project_id).sum(:hours)
    allocations_by_project = WkWorkforceAllocation.where(:project_id => ids).to_a.group_by(&:project_id)
    projects.map do |project|
      issues = issues_by_project[project.id] || []
      estimated = issues.sum { |i| i.estimated_hours.to_f }
      spent = spent_by_project[project.id].to_f
      remaining = issues.reject(&:closed?).sum { |i| remaining_hours_for(i, spent_by_issue) }
      overdue = issues.reject(&:closed?).select { |i| i.due_date.present? && i.due_date < Date.current }.sum { |i| remaining_hours_for(i, spent_by_issue) }
      project_allocations = allocations_by_project[project.id] || []
      planned = project_allocations.select do |a|
        a.start_on <= @to && (a.end_on.nil? || a.end_on >= @from)
      end.sum { |a| hours_for(a, @from, @to) }
      assigned = project_allocations.map(&:employee_id).uniq.size
      { :project => project, :issues => issues, :estimated => estimated.round(1), :spent => spent.round(1),
        :remaining => remaining.round(1), :overdue => overdue.round(1),
        :completion => estimated.zero? ? 0.0 : (spent / estimated * 100).round(1),
        :ratio => estimated.zero? ? 0.0 : (spent / estimated * 100).round(1),
        :planned => planned.round(1), :assigned => assigned,
        :actual_vs_planned => planned.zero? ? 0.0 : (spent / planned * 100).round(1) }
    end
  end

  # Issue#remaining_hours would read TimeEntry once per issue; the sums are
  # passed in from one grouped query instead.
  def remaining_hours_for(issue, spent_by_issue)
    return issue.remaining_hours.to_f if issue.respond_to?(:remaining_hours)
    [issue.estimated_hours.to_f - spent_by_issue[issue.id].to_f, 0.0].max
  end

  def department_hours(hours_by_user)
    departments = WkCrmEnumeration.where(:enum_type => 'DP').order(:name).to_a
    staff_by_department = WkUser.where.not(:department_id => nil).pluck(:department_id, :user_id).group_by(&:first)
    departments.map do |dept|
      staff = (staff_by_department[dept.id] || []).map(&:last)
      total = staff.sum { |id| hours_by_user[id].to_f }
      { :name => dept.name, :hours => total.round(1) }
    end
  end

  def workload_show
    load_wf_filters
    @project = Project.find_by(:id => params[:id])
    if @project.nil?
      render_404
      return
    end
    @people = WkWorkforceAllocation.where(:project_id => @project.id).to_a.group_by(&:employee_id).map do |employee_id, list|
      planned = list.sum { |a| hours_for(a, @from, @to) }
      actual = TimeEntry.where(:project_id => @project.id, :user_id => employee_id, :spent_on => @from..@to).sum(:hours).to_f
      issues = Issue.open.where(:project_id => @project.id, :assigned_to_id => employee_id).to_a
      { :employee => User.find_by(:id => employee_id), :planned => planned.round(1), :actual => actual.round(1),
        :open_issues => issues.size, :remaining => issues.sum { |i| issue_remaining_hours(i) }.round(1) }
    end
    @by_priority = IssuePriority.all.map do |priority|
      issues = Issue.open.where(:project_id => @project.id, :priority_id => priority.id).to_a
      { :priority => priority, :issues => issues.size, :remaining => issues.sum { |i| issue_remaining_hours(i) }.round(1) }
    end
    @weeks = availability_weeks
    @trend = @weeks.map do |w|
      week_end = w + 6
      planned = WkWorkforceAllocation.where(:project_id => @project.id).to_a.select { |a| a.start_on <= week_end && (a.end_on.nil? || a.end_on >= w) }
                                    .sum { |a| hours_for(a, w, week_end) }
      actual = TimeEntry.where(:project_id => @project.id, :spent_on => w..week_end).sum(:hours).to_f
      { :week => w, :planned => planned.round(1), :actual => actual.round(1) }
    end
    @overdue = Issue.open.where(:project_id => @project.id).to_a
                    .select { |i| i.due_date.present? && i.due_date < Date.current }
                    .map { |i| { :issue => i, :remaining => issue_remaining_hours(i).round(1) } }
  end

  def planning
    load_wf_filters
    @date = parse_wf_date(params[:date], Date.current)
    @span = (params[:span].presence || 30).to_i
    @span = 30 if @span <= 0
    @span = 365 if @span > 365
    @weeks = (@date..(@date + @span.days)).step(7).to_a
    range_start = @weeks.first || @date
    range_end = (@weeks.last || @date) + 6

    @organization_id = params[:organization_id].presence
    @location_id = params[:location_id].presence
    @organizations = WkCrmEnumeration.where(:enum_type => 'DP', :department_id => nil).order(:name).to_a
    @locations = WkLocation.order(:name).to_a

    # Keep @employees intact for the filter dropdown; filter @plan_employees for the grid.
    allowed_ids = wf_employee_ids
    if @organization_id.present?
      org_num = Integer(@organization_id, 10) rescue nil
      dp_ids = org_num ? department_scope_ids(org_num) : WkCrmEnumeration.where(:enum_type => 'DP', :name => @organization_id).pluck(:id)
      org_user_ids = dp_ids.empty? ? [] : WkUser.where(:department_id => dp_ids).pluck(:user_id)
      allowed_ids = allowed_ids.nil? ? org_user_ids : (allowed_ids & org_user_ids)
    end
    if @location_id.present?
      loc_num = Integer(@location_id, 10) rescue nil
      loc_ids = loc_num ? [loc_num] : WkLocation.where(:name => @location_id).pluck(:id)
      loc_user_ids = loc_ids.empty? ? [] : WkUser.where(:location_id => loc_ids).pluck(:user_id)
      allowed_ids = allowed_ids.nil? ? loc_user_ids : (allowed_ids & loc_user_ids)
    end
    if @employee_id.present?
      emp_id = Integer(@employee_id, 10) rescue nil
      emp_ids = emp_id ? [emp_id] : []
      allowed_ids = allowed_ids.nil? ? emp_ids : (allowed_ids & emp_ids)
    end

    emp_scope = User.active.order(:firstname, :lastname)
    if allowed_ids.nil?
      @plan_employees = emp_scope.to_a
    elsif allowed_ids.empty?
      @plan_employees = []
    else
      @plan_employees = emp_scope.where(:id => allowed_ids).to_a
    end

    # Batch-load allocations overlapping the displayed window (avoids N+1).
    plan_emp_ids = @plan_employees.map(&:id)
    allocs_by_emp = {}
    if plan_emp_ids.any?
      alloc_scope = WkWorkforceAllocation
        .where(:employee_id => plan_emp_ids)
        .where.not(:status => 'cancelled')
        .where('start_on <= ? AND (end_on IS NULL OR end_on >= ?)', range_end, range_start)
      if @project_id.present?
        alloc_scope = alloc_scope.where(:project_id => @project_id)
      end
      allocs_by_emp = alloc_scope.to_a.group_by(&:employee_id)
    end

    if @project_id.present?
      @plan_employees = @plan_employees.select { |emp| (allocs_by_emp[emp.id] || []).any? }
    end

    @commitments = {}
    @plan_employees.each do |emp|
      emp_allocs = allocs_by_emp[emp.id] || []
      @commitments[emp.id] = @weeks.map do |w|
        week_end = w + 6
        emp_allocs.select do |a|
          a.start_on <= week_end && (a.end_on.nil? || a.end_on >= w)
        end.sum { |a| a.allocation_percent.to_f }
      end
    end

    @new_allocation = WkWorkforceAllocation.new(
      :start_on => @date,
      :end_on => @date + 6,
      :allocation_mode => 'percent',
      :status => 'planned'
    )
    @users = @employees
  end

  def departments
    load_wf_filters
    ids = wf_employee_ids
    emp_scope = User.active.includes(:wk_user => :department).order(:firstname, :lastname)
    emp_scope = ids.empty? ? emp_scope.none : emp_scope.where(:id => ids) unless ids.nil?
    emp_scope = emp_scope.where(:id => @employee_id) if @employee_id.present?
    @dept_employees = emp_scope.to_a
    emp_ids = @dept_employees.map(&:id)
    @departments = WkCrmEnumeration.where(:enum_type => 'DP').order(:name).to_a
    weeks = [((@to - @from).to_i + 1) / 7.0, 1.0].max
    tolerance = workforce_setting('wf_overallocation_tolerance', 0).to_f
    low = workforce_setting('wf_underutilized_percent', 50).to_f
    @weeks = availability_weeks

    @months = []
    cursor = Date.current.beginning_of_month - 3.months
    7.times do
      @months << cursor
      cursor = cursor.next_month
    end
    win_start = [@from, @weeks.first, @months.first].compact.min
    win_end = [@to, (@weeks.last ? @weeks.last + 6 : @to), @months.last.end_of_month].compact.max

    all_allocs = WkWorkforceAllocation.where.not(:status => 'cancelled')
                                      .where('start_on <= ? AND (end_on IS NULL OR end_on >= ?)', win_end, win_start)
    all_allocs = all_allocs.where(:project_id => @project_id) if @project_id.present?
    all_allocs = all_allocs.to_a
    allocs_by_emp = all_allocs.group_by(&:employee_id)

    leave_by_emp = emp_ids.empty? ? {} : WkLeaveReq.get_all.where(:user_id => emp_ids, :wk_statuses => { :status => 'A' })
                                                   .where('wk_leave_reqs.start_date <= ? AND wk_leave_reqs.end_date >= ?', @to, @from)
                                                   .to_a.group_by(&:user_id)
    logged_by_emp = emp_ids.empty? ? {} : TimeEntry.where(:user_id => emp_ids, :spent_on => @from..@to).group(:user_id).sum(:hours)
    logged_by_proj_emp = emp_ids.empty? ? {} : TimeEntry.where(:user_id => emp_ids, :spent_on => @from..@to).group(:project_id, :user_id).sum(:hours)
    project_names = Project.where(:id => all_allocs.map(&:project_id).compact.uniq).pluck(:id, :name).to_h

    @rows = []
    @metrics = []
    @project_contribution = []
    @departments.each do |dept|
      staff = @dept_employees.select { |e| e.wk_user&.department_id == dept.id }
      next if staff.empty?
      staff_ids = staff.map(&:id)
      allocated = 0.0
      logged = 0.0
      leave = 0.0
      on_leave = 0
      available = 0
      over = 0
      under = 0
      per_project = Hash.new(0.0)
      staff.each do |emp|
        emp_allocs = (allocs_by_emp[emp.id] || []).select { |a| a.start_on <= @to && (a.end_on.nil? || a.end_on >= @from) }
        alloc = emp_allocs.sum { |a| hours_for(a, @from, @to) }
        emp_allocs.each { |a| per_project[a.project_id] += hours_for(a, @from, @to) if a.project_id }
        cap = weeks * 40.0
        lv = (leave_by_emp[emp.id] || []).sum { |r| WkLeaveRule.request_days(r).to_f * 8.0 }.round(2)
        allocated += alloc
        logged += logged_by_emp[emp.id].to_f
        leave += lv
        on_leave += 1 if lv > 0
        available += 1 if alloc < cap
        over += 1 if alloc > cap * (1 + tolerance / 100.0)
        under += 1 if alloc <= cap * low / 100.0
      end
      capacity = staff.size * weeks * 40.0
      @metrics << { :department => dept, :employees => staff.size, :available => available, :on_leave => on_leave,
                    :capacity => capacity.round(1), :allocated => allocated.round(1), :logged => logged.round(1),
                    :available_capacity => [capacity - allocated, 0].max.round(1),
                    :average_utilization => capacity.zero? ? 0.0 : (allocated / capacity * 100).round(1),
                    :overallocated => over, :underutilized => under }
      @rows << { :department => dept, :employees => staff.size, :allocated => allocated.round(2),
                 :capacity => capacity.round(2), :available => (capacity - allocated).round(2),
                 :utilization => capacity.zero? ? 0.0 : ((allocated / capacity) * 100).round(2) }
      per_project.each do |pid, hours|
        proj_logged = staff_ids.sum { |uid| logged_by_proj_emp[[pid, uid]].to_f }
        @project_contribution << { :department => dept, :project => project_names[pid].to_s,
                                   :allocated => hours.round(1), :logged => proj_logged.round(1) }
      end
    end

    monthly_logged = TimeEntry.where(:spent_on => @months.first..@months.last.end_of_month).group(:spent_on).sum(:hours)
    @monthly = @months.map do |m|
      month_start = m
      month_end = m.end_of_month
      alloc = all_allocs.select { |a| a.start_on <= month_end && (a.end_on.nil? || a.end_on >= month_start) }
                        .sum { |a| hours_for(a, month_start, month_end) }
      logged = (month_start..month_end).sum { |d| monthly_logged[d].to_f }
      { :month => m, :allocated => alloc.round(1), :logged => logged.round(1) }
    end

    @emp_week_pct = {}
    @dept_employees.each do |emp|
      emp_allocs = allocs_by_emp[emp.id] || []
      @emp_week_pct[emp.id] = @weeks.map do |w|
        w_end = w + 6
        emp_allocs.select { |a| a.start_on <= w_end && (a.end_on.nil? || a.end_on >= w) }
                  .sum { |a| a.allocation_percent.to_f }.round
      end
    end
  end

  def settings
    @settings = workforce_settings
    @custom_fields = IssueCustomField.all.to_a
  end

  def settings_save
    value = params[:settings].is_a?(ActionController::Parameters) ? params[:settings].to_h : {}
    setting = WkSetting.where(:name => 'wktime_workforce_settings').first || WkSetting.new(:name => 'wktime_workforce_settings')
    setting.value = value.to_json
    setting.save
    flash[:notice] = l(:notice_successful_update)
    redirect_to action: 'settings'
  end

  def timesheets
    load_wf_filters
    weeks = [((@to - @from).to_i + 1) / 7.0, 1.0].max
    ids = wf_employee_ids
    emp_scope = User.active.includes(:wk_user => :department).order(:firstname, :lastname)
    emp_scope = ids.empty? ? emp_scope.none : emp_scope.where(:id => ids) unless ids.nil?
    emp_scope = emp_scope.where(:id => @employee_id) if @employee_id.present?
    @ts_employees = emp_scope.to_a
    emp_ids = @ts_employees.map(&:id)

    alloc_scope = WkWorkforceAllocation.where.not(:status => 'cancelled')
                                       .where('start_on <= ? AND (end_on IS NULL OR end_on >= ?)', @to, @from)
    alloc_scope = alloc_scope.where(:project_id => @project_id) if @project_id.present?
    all_allocs = alloc_scope.to_a
    allocs_by_emp = all_allocs.group_by(&:employee_id)

    logged_scope = TimeEntry.where(:spent_on => @from..@to)
    logged_scope = logged_scope.where(:project_id => @project_id) if @project_id.present?
    logged_by_emp = emp_ids.empty? ? {} : logged_scope.where(:user_id => emp_ids).group(:user_id).sum(:hours)
    est_by_emp = emp_ids.empty? ? {} : Issue.open.where(:assigned_to_id => emp_ids).group(:assigned_to_id).sum(:estimated_hours)

    @rows = @ts_employees.map do |emp|
      allocated = (allocs_by_emp[emp.id] || []).sum { |a| hours_for(a, @from, @to) }
      logged = logged_by_emp[emp.id].to_f
      estimated = est_by_emp[emp.id].to_f
      capacity = weeks * 40.0
      ratio = allocated.zero? ? 0.0 : (logged / allocated * 100.0).round(1)
      { :employee => emp, :estimated => estimated.round(1), :allocated => allocated.round(1), :logged => logged.round(1),
        :remaining => [estimated - logged, 0].max.round(1), :ratio => ratio,
        :overtime => [logged - capacity, 0].max.round(1) }
    end

    low = workforce_setting('wf_low_logged_percent', 60).to_f
    high = workforce_setting('wf_high_logged_percent', 120).to_f
    @exceeding = @rows.select { |r| high > 0 && r[:ratio] >= high }
    @low_logged = @rows.select { |r| low > 0 && r[:ratio] <= low }

    active_projects = Project.active.order(:name).to_a
    active_proj_ids = active_projects.map(&:id)
    est_by_proj = active_proj_ids.empty? ? {} : Issue.where(:project_id => active_proj_ids).group(:project_id).sum(:estimated_hours)
    spent_by_proj = active_proj_ids.empty? ? {} : TimeEntry.where(:project_id => active_proj_ids, :spent_on => @from..@to).group(:project_id).sum(:hours)
    allocs_by_proj = all_allocs.group_by(&:project_id)
    @projects_over = active_projects.map do |project|
      estimated = est_by_proj[project.id].to_f
      spent = spent_by_proj[project.id].to_f
      planned = (allocs_by_proj[project.id] || []).sum { |a| hours_for(a, @from, @to) }
      { :project => project, :estimated => estimated.round(1), :spent => spent.round(1), :planned => planned.round(1) }
    end
    @projects_exceeded = @projects_over.select { |p| p[:estimated] > 0 && p[:spent] > p[:estimated] }
    @projects_insufficient = @projects_over.select { |p| p[:planned] > 0 && p[:spent] < p[:planned] * 0.6 }
  end

  # One project with its workforce allocations.
  def project_show
    @project = Project.find_by(:id => params[:id])
    if @project.nil?
      render_404
      return
    end
    load_wf_filters
    @allocations = WkWorkforceAllocation.where(:project_id => @project.id).includes(:employee).order(:start_on).to_a
    emp_ids = @allocations.map(&:employee_id).uniq
    all_emp_allocs = emp_ids.empty? ? {} : WkWorkforceAllocation.where(:employee_id => emp_ids)
                                                                .where.not(:status => 'cancelled')
                                                                .where('start_on <= ? AND (end_on IS NULL OR end_on >= ?)', @to, @from)
                                                                .to_a.group_by(&:employee_id)
    leave_by_emp = emp_ids.empty? ? {} : WkLeaveReq.get_all.where(:user_id => emp_ids, :wk_statuses => { :status => 'A' })
                                                   .where('wk_leave_reqs.start_date <= ? AND wk_leave_reqs.end_date >= ?', @to, @from)
                                                   .to_a.group_by(&:user_id)
    weeks = [((@to - @from).to_i + 1) / 7.0, 1.0].max
    capacity = weeks * 40.0
    @team = @allocations.group_by(&:employee_id).map do |employee_id, list|
      planned = list.sum { |a| hours_for(a, @from, @to) }
      all_planned = (all_emp_allocs[employee_id] || []).sum { |a| hours_for(a, @from, @to) }
      leave_days = (leave_by_emp[employee_id] || []).sum { |r| WkLeaveRule.request_days(r).to_f }
      { :employee => list.first.employee, :roles => list.map(&:role_name).reject(&:blank?).uniq.join(', '),
        :allocations => list.size, :planned => planned.round(1),
        :utilization => capacity.zero? ? 0.0 : (all_planned / capacity * 100.0).round(1),
        :leave_days => leave_days }
    end
  end

  # A single workforce planning report: the HR report registry holds them under wf_*.
  def report_show
    load_wf_filters
    @report = WkHrReport.find('wf_' + params[:slug].to_s)
    if @report.nil?
      render_404
      return
    end
    @as_of = parse_wf_date(params[:as_of], Date.current)
    @from = parse_wf_date(params[:from], Date.current.beginning_of_month)
    @to = parse_wf_date(params[:to], Date.current.end_of_month)
    @ctx = { :as_of => @as_of, :from => @from, :to => @to, :department_id => @department_id, :location_id => @location_id }
    WkHrReport.reset_cache!
    @rows = WkHrReport.rows(@report, @ctx)
    @department_name = @department_id.present? ? @departments.find { |d| d.id.to_s == @department_id.to_s }&.name : nil
    @location_name = @location_id.present? ? @locations.find { |l| l.id.to_s == @location_id.to_s }&.name : nil
    render :template => 'wkworkforce/report_show'
  end

  # The workforce planning reports of the HR report registry.
  def reports
    @reports = WkHrReport.all.select { |report| report.category == 'Workforce planning' }
  end

  def projects
    @projects = Project.active.order(:name).to_a
    allocs_by_proj = WkWorkforceAllocation.where(:project_id => @projects.map(&:id)).to_a.group_by(&:project_id)
    @rows = @projects.map do |project|
      allocations = allocs_by_proj[project.id] || []
      { :project => project, :allocations => allocations.size,
        :employees => allocations.map(&:employee_id).uniq.size,
        :allocated_percent => allocations.sum { |a| a.allocation_percent.to_f }.round(2),
        :allocated_hours => allocations.sum { |a| a.allocated_hours.to_f }.round(2) }
    end
  end

  def recommend
    load_wf_filters
    @roles = WkCrmEnumeration.where(:enum_type => 'PS').order(:name).to_a
    @role_id = params[:role_id].presence || params[:designation_id].presence
    @skills = WkCrmEnumeration.where(:enum_type => 'SK').order(:name).to_a
    @skill_id = params[:skill_id].presence
    @candidates = recommended_employees
  end

  private

  def check_workforce_perm
    render_403 unless validateERPPermission('A_EMP') || validateERPPermission('A_ATTEND') || validateERPPermission('V_REPORT')
  end

  def load_allocation_options
    @projects = Project.active.order(:name).to_a
    @users = User.active.order(:firstname, :lastname).to_a
  end

  # Settings driven guards: project membership and the maximum allocation length.
  def allocation_guard_error(allocation)
    if workforce_setting('wf_require_membership', nil).to_s == '1' && allocation.project_id.present? && allocation.employee_id.present?
      project = Project.find_by(:id => allocation.project_id)
      if project.present? && !project.members.exists?(:user_id => allocation.employee_id)
        return l(:error_wk_wf_not_a_member, :project => project.name)
      end
    end
    max_days = workforce_setting('wf_max_allocation_days', 0).to_i
    if max_days > 0 && allocation.start_on.present? && allocation.end_on.present?
      days = (allocation.end_on - allocation.start_on).to_i + 1
      return l(:error_wk_wf_allocation_too_long, :days => max_days) if days > max_days
    end
    nil
  end

  def notify_conflict(conflict)
    employee = User.find_by(:id => conflict.employee_id)
    return nil if employee.nil? || employee.mail.blank?
    WkMailer.workforce_conflict(employee, conflict).deliver_now
  rescue StandardError => e
    Rails.logger.error "Workforce conflict mail failed for user #{conflict.employee_id}: #{e.message}"
    nil
  end

  def workforce_setting(key, default)
    WkSetting.workforce(key, default)
  end

  # Remaining hours of an issue: Redmine's own remaining_hours when the
  # calculation plugin provides it, else estimate minus spent.
  def issue_remaining_hours(issue)
    return issue.remaining_hours.to_f if issue.respond_to?(:remaining_hours)
    [issue.estimated_hours.to_f - issue.spent_hours.to_f, 0.0].max
  end

  def hours_for(allocation, from, to)
    return allocation.allocated_hours.to_f if allocation.allocation_mode == 'hours'
    from_date = [allocation.start_on, from].max
    to_date = allocation.end_on.present? ? [allocation.end_on, to].min : to
    return 0.0 if to_date < from_date
    weeks = ((to_date - from_date).to_i + 1) / 7.0
    weeks * 40.0 * (allocation.allocation_percent.to_f / 100.0)
  end

  def workforce_settings
    raw = WkSetting.where(:name => 'wktime_workforce_settings').pluck(:value).first
    raw.present? ? (JSON.parse(raw) rescue {}) : {}
  end

  # Transparent role-match score: availability, position and recorded skills,
  # weighted by the workforce settings (defaults 40 / 40 / 20). Employees at
  # 100 % allocation are left out.
  def recommended_employees
    employees = User.active.includes(:wk_user => [:department, :position]).order(:firstname, :lastname).to_a
    emp_ids = employees.map(&:id)
    return [] if emp_ids.empty?
    allocs_by_emp = WkWorkforceAllocation.where(:employee_id => emp_ids)
                                         .where.not(:status => 'cancelled')
                                         .where('start_on <= ? AND (end_on IS NULL OR end_on >= ?)', @to, @from)
                                         .to_a.group_by(&:employee_id)
    skills_by_emp = WkSkill.where(:user_id => emp_ids).pluck(:user_id, :skill_set_id).group_by(&:first)
    availability_weight = workforce_setting('wf_match_weight_availability', 40).to_f
    position_weight = workforce_setting('wf_match_weight_position', 40).to_f
    skill_weight = workforce_setting('wf_match_weight_skills', 20).to_f

    scored = employees.map do |emp|
      allocated = (allocs_by_emp[emp.id] || []).sum { |a| a.allocation_percent.to_f }
      next nil if allocated >= 100
      availability = [100 - allocated, 0].max
      wk = emp.wk_user
      next nil if @department_id.present? && wk&.department_id.to_s != @department_id.to_s
      position_match = @role_id.present? && wk.present? && wk.position_id.to_i == @role_id.to_i
      emp_skill_ids = (skills_by_emp[emp.id] || []).map(&:last)
      has_skills = emp_skill_ids.any?
      has_skills &&= emp_skill_ids.include?(@skill_id.to_i) if @skill_id.present?
      score = (availability * availability_weight / 100.0) +
              (position_match ? position_weight : 0.0) +
              (has_skills ? skill_weight : 0.0)
      { :employee => emp, :score => score.round(1), :availability => availability.round(1),
        :position_match => position_match, :has_skills => has_skills }
    end.compact
    scored.sort_by { |row| -row[:score] }
  end
end
