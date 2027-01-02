class WkplannerController < WkbaseController
  menu_item :wkattendance
  include WktimeHelper
  include WkleaverequestHelper
  include WksurveyHelper
  include WkplannerGanttActions
  include WkplannerCalendarActions
  include WkplannerGanttWrites
  include WkplannerPlanningActions
  include WkplannerLeaveActions
  include WkplannerGridActions
  include WkplannerExports
  include WkplannerPlanHelpers
  include WkplannerGanttHelpers

  helper_method :planner_calendar_json, :gantt_json, :project_heatmap_band,
                :planner_calendar_path, :planner_calendar_gantt_path, :gantt_tab_path,
                :planner_request_json, :plan_task_json

  VIEWS = %w[day week month].freeze
  SCOPES = %w[all me].freeze
  METRICS = %w[availability spent].freeze
  # The pages the planner's entry URL can open on. Dashboard is the default.
  LANDINGS = %w[dashboard planner capacity leave].freeze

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
  accept_api_auth :landing, :landing_save, :gantt, :gantt_capacity, :gantt_lowest_progress,
                  :users_chart, :task_chart,
                  :gantt_relation_save, :gantt_baseline, :gantt_reschedule,
                  :gantt_issue_add, :gantt_drag, :gantt_issue_move,
                  :gantt_issue_status, :planner_calendar,
                  :allocations, :issues_chart, :utilization, :ghosts,
                  :planner_requests, :planner_request_decide, :plan_tasks, :plan_task_toggle,
                  :plan_groups, :plan_group_toggle, :plan_task_detail,
                  :gantt_issue_pin, :gantt_subtask_add, :gantt_relation_delete, :gantt_issue_delete,
                  :gantt_issue_duration, :gantt_issue_dates, :gantt_relation_create,
                  :gantt_recalculate_delays,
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
      next if skip_weekends && WkLeaveRule.non_working_week_days.include?(date.cwday)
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
    choice = ((Setting.plugin_erpmine || {})['wktime_planner_landing'] || 'dashboard').to_s if choice.empty?
    LANDINGS.include?(choice) ? choice : 'dashboard'
  end
  helper_method :planner_landing_key

  # The range of the Gantt: an explicit start/end, else the span of its issues,
  # else the current month.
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
        { :weekend => WkLeaveRule.non_working_week_days.include?(date.cwday), :today => date == Date.current,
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
