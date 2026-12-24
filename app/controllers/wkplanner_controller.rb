class WkplannerController < WkbaseController
  menu_item :wkattendance
  include WktimeHelper
  include WkleaverequestHelper
  include WksurveyHelper

  VIEWS = %w[day week month].freeze
  SCOPES = %w[all me].freeze
  METRICS = %w[availability spent].freeze

  before_action :require_login
  before_action :check_planner_perm

  # The scrap planner pages are plain Redmine pages (#main.nosidebar):
  # no ERPmine shell, no aside menu.
  layout :planner_layout

  # The planner answers JSON as well: the grid, the capacity, forecast,
  # balancing and dashboard figures, and the booking and leave write calls.
  accept_api_auth :index, :capacity, :forecast, :balancing, :dashboard,
                  :planner_items, :planner_issues,
                  :booking_save, :booking_destroy,
                  :widget_add, :widget_remove, :widget_move,
                  :leave, :leave_approvals, :leave_new, :leave_create, :leave_approve, :leave_reject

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
        redirect_to action: 'index'
      end
      return
    end
    booking = params[:id].present? ? WkResourceBooking.find_by(:id => params[:id]) : WkResourceBooking.new
    if booking.nil? || (params[:id].present? && !can_book_for?(booking.user))
      render_403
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
        redirect_to planner_index_params.merge(:date => booking.start_at.to_date.to_s)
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
  def balancing
    @from, @to = range_bounds
    load_scope
    @suggestions = WkPlannerCapacity.balancing_suggestions(@from, @to, @filters)
    @can_apply = canManagePlannerBookings
    respond_to do |format|
      format.html
      format.csv { send_planner_csv(balancing_csv, "balancing_#{@from}_#{@to}") }
      format.json do
        render :json => { :from => @from, :to => @to, :can_apply => @can_apply,
                          :suggestions => @suggestions.map { |s|
                            s.merge(:employee => @user_names[s[:user_id]].to_s)
                          } }
      end
    end
  end

  # Applies one balancing suggestion: reassign the booking to a colleague or
  # move it to a later day. Only persisted bookings can be changed.
  def balancing_apply
    booking = WkResourceBooking.find_by(:id => params[:booking_id])
    if booking.nil? || !can_book_for?(booking.user)
      render_403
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
    redirect_to action: 'balancing', start: params[:start].presence, end: params[:end].presence,
                                project_id: params[:project_id].presence, group_id: params[:group_id].presence,
                                user_id: params[:user_id].presence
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
      redirect_to planner_index_params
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
      render :json => booking_json(booking), :status => (request.patch? || request.put? ? :ok : :created)
    else
      render :json => { :errors => booking.errors.full_messages }, :status => :unprocessable_entity
    end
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
      :start_at => booking.start_at, :end_at => booking.end_at }
  end

  # Keeps the grid filters when a booking is saved or deleted.
  def planner_index_params
    { :action => 'index', :date => params[:date].presence, :view => params[:view].presence,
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
    time = nil
    if %w[meeting support issue training other].include?(entry.item_type)
      from = [entry.start_at, date.beginning_of_day].max
      to = [entry.end_at, date.end_of_day].min
      time = "#{from.strftime('%I:%M %p')}–#{to.strftime('%I:%M %p')}" if to > from
    end
    { :title => entry.title.to_s, :time => time, :item_type => entry.item_type,
      :key => entry.key, :user_id => entry.user_id,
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
