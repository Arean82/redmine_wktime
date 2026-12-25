class WkPlannerCapacity
  # Workload maths behind the Resource Planner screens (calendar grid, capacity
  # planning, forecast, balancing, dashboards).
  #
  # Bookings come from five sources so nothing is stored twice:
  #   * wk_resource_bookings   - manual items (meeting, support, issue, training, other)
  #   * wk_leave_reqs          - approved leave (type leave)
  #   * wk_public_holidays     - holidays (type holiday)
  #   * wk_training_sessions   - training sessions the employee is attending
  #   * wk_workforce_allocations - project allocations (type allocation)
  #
  # Day capacity is the employee working calendar hours_per_day (default 8) times
  # the employee FTE, zero on non-working days and public holidays.
  Entries = Struct.new(:key, :item_type, :title, :user_id, :project_id, :issue_id, :start_at, :end_at,
                       :source, :reference_id, :extra, keyword_init: true)

  ITEM_TYPES = %w[issue meeting leave training holiday support allocation].freeze
  MANUAL_TYPES = WkResourceBooking::ITEM_TYPES

  TYPE_COLORS = {
    'issue' => '#2e7d32', 'meeting' => '#ef6c00', 'leave' => '#c62828',
    'training' => '#5e35b1', 'holiday' => '#37474f', 'support' => '#0891b2',
    'allocation' => '#0d6e6e'
  }.freeze
  TYPE_TEXT_COLOR = '#ffffff'.freeze
  DEFAULT_HOURS_PER_DAY = 8.0
  DEFAULT_START_TIME = '09:00'
  DEFAULT_END_TIME = '17:00'

  # The scrap planner JS strings, exactly as its rp-i18n-json tag lists them.
  PLANNER_JS_I18N = {
    "rp_js_assigned_of_capacity" => "Assigned %{hours} / %{capacity}",
    "rp_js_assignee" => "Assignee",
    "rp_js_author" => "Author",
    "rp_js_availability" => "Availability",
    "rp_js_booking_conflict" => "Booking conflict",
    "rp_js_booking_duplicated" => "Booking duplicated",
    "rp_js_booking_update_failed" => "Unable to update booking",
    "rp_js_booking_updated" => "Booking updated",
    "rp_js_calendar_error" => "Calendar sync error",
    "rp_js_calendar_pending" => "Calendar sync pending",
    "rp_js_calendar_synced" => "Synced to calendar",
    "rp_js_confirm_delete_item" => "Delete this planning item?",
    "rp_js_conflict_default" => "This resource already has a booking in the selected range.",
    "rp_js_conflict_override_confirm" => "%{message}. Override conflict?",
    "rp_js_conflicted_days_not_saved" => "%{count} day(s) already had a booking and were not saved.",
    "rp_js_date" => "Date",
    "rp_js_delete_failed" => "Delete failed",
    "rp_js_delete_scope_all" => "all",
    "rp_js_delete_scope_future" => "future",
    "rp_js_delete_series_prompt" => "This booking repeats. Type \"%{all}\" to delete the whole series, \"%{future}\" for this and later, or leave blank for just this one. (Cancel aborts.)",
    "rp_js_duplicate_failed" => "Unable to duplicate booking",
    "rp_js_edit_item" => "Edit planner item",
    "rp_js_estimated_short" => "Est %{hours}",
    "rp_js_full_hours" => "Full %{hours}",
    "rp_js_holiday" => "Holiday",
    "rp_js_holiday_named" => "Holiday: %{name}",
    "rp_js_hours_free" => "%{hours} free",
    "rp_js_hours_short" => "%{hours}h",
    "rp_js_issue_search_placeholder" => "Search issue by subject",
    "rp_js_item_deleted" => "Planner item deleted",
    "rp_js_item_save_failed" => "Unable to save planner item",
    "rp_js_item_saved" => "Planner item saved",
    "rp_js_item_update_failed" => "Unable to update planner item",
    "rp_js_item_updated" => "Planner item updated",
    "rp_js_items_create_failed" => "Unable to create planning items",
    "rp_js_items_created_one" => "%{count} planning item created",
    "rp_js_items_created_other" => "%{count} planning items created",
    "rp_js_leave" => "Leave",
    "rp_js_load_failed" => "Unable to load planner items",
    "rp_js_more_results" => "%{count} more \u2014 keep typing to narrow down",
    "rp_js_name" => "Name",
    "rp_js_new_item" => "New planner item",
    "rp_js_no_issues_found" => "No issues found",
    "rp_js_no_matches" => "No matches",
    "rp_js_no_matches_found" => "No matches found",
    "rp_js_non_working" => "Non-working",
    "rp_js_on_leave" => "On leave",
    "rp_js_overbooked_hours" => "Overbooked %{hours}",
    "rp_js_planned" => "Planned",
    "rp_js_planned_hours" => "Planned %{hours}",
    "rp_js_request_failed" => "Request failed",
    "rp_js_search_placeholder" => "Search\u2026",
    "rp_js_select_issue" => "Please select an issue.",
    "rp_js_something_went_wrong" => "Something went wrong",
    "rp_js_spent_empty" => "No bookings, leave or holidays in this range.",
    "rp_js_spent_hours" => "Spent hours",
    "rp_js_spent_of_planned" => "Spent %{spent} / Planned %{planned}",
    "rp_js_spent_of_planned_title" => "Spent %{spent} of planned %{planned}",
    "rp_js_status" => "Status",
    "rp_js_title_required" => "Title is required",
    "rp_js_total_hours" => "Total hours",
    "rp_js_type" => "Type",
    "rp_js_used" => "Used",
    "rp_js_used_hours" => "Used %{hours}",
    "rp_js_user" => "User",
    "rp_js_user_locked_me" => "Locked to you in Me view",
    "rp_js_when" => "When",
    "_hour12" => true,
  }.freeze

  # The scrap capacity screen bands: the rp-cap-free / busy / near / over classes
  # and the status words used in the bar tooltip.
  CAPACITY_BANDS = [
    [50.0, 'free', 'available'],
    [80.0, 'busy', 'busy'],
    [100.0, 'near', 'near_capacity'],
    [nil, 'over', 'overbooked']
  ].freeze

  def self.short_hours(value)
    text = value.to_f.round(2).to_s
    text = text[0..-3] if text.end_with?('.0')
    text
  end

  def self.capacity_band(utilization)
    percent = utilization.to_f
    band = CAPACITY_BANDS.find { |bound, _cls, _status| bound.nil? || percent < bound }
    (band || CAPACITY_BANDS.last)[1]
  end

  def self.capacity_status(band)
    row = CAPACITY_BANDS.find { |_bound, cls, _status| cls == band }
    (row || CAPACITY_BANDS.last)[2]
  end

  # Upper bound of each workload band, in percent of capacity.
  BAND_BOUNDS = [
    ['free', 25.0],
    ['light', 50.0],
    ['busy', 80.0],
    ['full', 100.0]
  ].freeze

  class << self
    def reset_cache!
      @calendar_cache = nil
      @work_calendar_rows = nil
      @leave_calendar_rows = nil
      @wk_user_rows = nil
      @working_day_cache = nil
      @holiday_month_cache = nil
      @fte_cache = nil
      @capacity_cache = nil
      @holiday_cache = nil
      @user_name_cache = nil
    end

    # ---------- calendar / capacity ----------

    # The employee work calendar rows of one user, read once: the assignment is
    # a list of date ranges, so the row that covers a date is picked here in
    # Ruby instead of querying the table again for every date of the range.
    def work_calendar_rows(user_id)
      @work_calendar_rows ||= {}
      @work_calendar_rows[user_id] ||= WkEmployeeWorkCalendar.where(:user_id => user_id)
                                                             .order(:effective_from => :desc, :id => :desc).to_a
    end

    def work_calendar_for(user_id, date)
      work_calendar_rows(user_id).detect do |row|
        (row.effective_from.nil? || row.effective_from <= date) &&
          (row.effective_to.nil? || row.effective_to >= date)
      end
    end

    # The active leave calendars, read once per cache lifetime, and the single
    # calendar row of an id (the work calendar points at it by id).
    def leave_calendar_rows
      @leave_calendar_rows ||= WkLeaveCalendar.where(:active => true).order(:id).to_a
    end

    def leave_calendar_by_id(id)
      return nil if id.blank?
      leave_calendar_rows.detect { |calendar| calendar.id == id.to_i }
    end

    def wk_user_for(user_id)
      @wk_user_rows ||= {}
      return @wk_user_rows[user_id] if @wk_user_rows.key?(user_id)
      @wk_user_rows[user_id] = WkUser.find_by(:user_id => user_id)
    end

    def calendar_for(user_id, date)
      @calendar_cache ||= {}
      key = "#{user_id}:#{date.to_date}"
      return @calendar_cache[key] if @calendar_cache.key?(key)
      assigned = work_calendar_for(user_id, date.to_date)
      calendar = assigned.present? ? leave_calendar_by_id(assigned.leave_calendar_id) : nil
      if calendar.nil?
        wk_user = wk_user_for(user_id)
        if wk_user.present? && wk_user.location_id.present?
          calendar = leave_calendar_rows.detect { |c| c.location_id_list.include?(wk_user.location_id) }
        end
      end
      calendar ||= leave_calendar_rows.first
      @calendar_cache[key] = calendar
    end

    # True when the day is a working day for the employee, asked once per
    # (user, date): the leave rule itself reads the user, the holiday calendar
    # and the holiday assignments on every call, which made every screen that
    # walks a range query the database once per person and day.
    def working_date?(user_id, date)
      @working_day_cache ||= {}
      key = "#{user_id}:#{date.to_date}"
      return @working_day_cache[key] if @working_day_cache.key?(key)
      day = date.to_date
      @working_day_cache[key] = WkLeaveRule.working_days_for(user_id, day).include?(day.cwday) &&
                                !public_holiday_dates(user_id, day).include?(day)
    end

    # The public holidays of the month the day falls in, read once per user and
    # month instead of once per day: the holiday lookup walks the location, the
    # holiday calendar, the optional selections and the overrides, so a per-day
    # call is the most expensive query of the whole workload pass.
    def public_holiday_dates(user_id, date)
      @holiday_month_cache ||= {}
      month = Date.new(date.year, date.month, 1)
      key = "#{user_id}:#{month.year}-#{month.month}"
      return @holiday_month_cache[key] if @holiday_month_cache.key?(key)
      @holiday_month_cache[key] = Array(WkLeaveRule.public_holiday_dates(user_id, month, month.end_of_month))
                                 .map { |day| day.to_date }
    end

    def hours_per_day(user_id, date)
      calendar = calendar_for(user_id, date)
      hours = calendar.present? ? calendar.hours_per_day.to_f : 0.0
      hours = 8.0 if hours <= 0
      hours
    end

    def fte_for(user_id)
      @fte_cache ||= {}
      return @fte_cache[user_id] if @fte_cache.key?(user_id)
      fte = WkUser.where(:user_id => user_id).pluck(:fte).first.to_f
      @fte_cache[user_id] = fte <= 0 ? 1.0 : fte
    end

    # Hours available to an employee on a date.
    def day_capacity(user_id, date)
      date = date.to_date
      @capacity_cache ||= {}
      key = "#{user_id}:#{date}"
      return @capacity_cache[key] if @capacity_cache.key?(key)
      value =
        if working_date?(user_id, date)
          (hours_per_day(user_id, date) * fte_for(user_id)).round(2)
        else
          0.0
        end
      @capacity_cache[key] = value
    end

    # ---------- entries ----------

    # All bookings for the range, filtered by user scope and the optional
    # filters: :user_id, :user_ids, :group_id, :project_id, :item_type, :q.
    def entries(from, to, filters = {})
      from = from.to_date
      to = to.to_date
      filters = (filters || {}).symbolize_keys
      user_ids = scope_user_ids(filters)
      return [] if user_ids.empty?

      list = []
      list.concat(manual_entries(from, to, user_ids))
      list.concat(leave_entries(from, to, user_ids)) if type_wanted?(filters, 'leave')
      list.concat(holiday_entries(from, to, user_ids)) if type_wanted?(filters, 'holiday')
      list.concat(training_entries(from, to, user_ids)) if type_wanted?(filters, 'training')
      list.concat(allocation_entries(from, to, user_ids)) if type_wanted?(filters, 'allocation')
      filter_entries(list, filters)
    end

    def scope_user_ids(filters)
      ids = User.active.pluck(:id)
      if filters[:user_id].present?
        ids &= [filters[:user_id].to_i]
      elsif filters[:user_ids].present?
        ids &= Array(filters[:user_ids]).map(&:to_i)
      end
      if filters[:group_id].present?
        group = Group.find_by(:id => filters[:group_id].to_i)
        ids &= group.present? ? group.users.pluck(:id) : []
      end
      ids
    end

    def type_wanted?(filters, type)
      filters[:item_type].blank? || filters[:item_type].to_s == 'all' || filters[:item_type].to_s == type
    end

    def filter_entries(list, filters)
      list = list.select { |e| e.project_id.to_i == filters[:project_id].to_i } if filters[:project_id].present?
      if filters[:item_type].present? && filters[:item_type].to_s != 'all'
        list = list.select { |e| e.item_type == filters[:item_type].to_s }
      end
      if filters[:q].present?
        needle = filters[:q].to_s.downcase
        subjects = Issue.where(:id => list.map(&:issue_id).compact.uniq).pluck(:id, :subject)
                        .to_h { |id, subject| [id, subject.to_s.downcase] }
        names = User.where(:id => list.map(&:user_id).compact.uniq).pluck(:id, :firstname, :lastname)
                    .to_h { |id, first, last| [id, "#{first} #{last}".strip.downcase] }
        list = list.select do |e|
          e.title.to_s.downcase.include?(needle) ||
            subjects[e.issue_id].to_s.include?(needle) ||
            names[e.user_id].to_s.include?(needle)
        end
      end
      list.sort_by { |e| [e.start_at, e.user_id.to_i, e.title.to_s] }
    end

    def manual_entries(from, to, user_ids)
      WkResourceBooking.between(from, to).where(:user_id => user_ids).to_a.map do |b|
        Entries.new(:key => "booking:#{b.id}", :item_type => b.item_type, :title => b.title, :user_id => b.user_id,
                    :project_id => b.project_id, :issue_id => b.issue_id, :start_at => b.start_at, :end_at => b.end_at,
                    :source => 'booking', :reference_id => b.id, :extra => b.capacity_extra)
      end
    end

    def leave_entries(from, to, user_ids)
      requests = WkLeaveReq.get_all.where(:user_id => user_ids, :wk_statuses => { :status => 'A' })
                              .where('wk_leave_reqs.start_date <= ? AND wk_leave_reqs.end_date >= ?',
                                     to.end_of_day, from.beginning_of_day).to_a
      return [] if requests.empty?
      titles = Issue.where(:id => requests.map(&:leave_type_id).uniq).pluck(:id, :subject).to_h
      requests.map do |r|
        Entries.new(:key => "leave:#{r.id}", :item_type => 'leave', :title => titles[r.leave_type_id].to_s,
                    :user_id => r.user_id, :project_id => nil, :issue_id => nil,
                    :start_at => r.start_date.to_date.beginning_of_day, :end_at => r.end_date.to_date.end_of_day,
                    :source => 'leave', :reference_id => r.id, :extra => { :half_day => r.half_day.present? })
      end
    end

    def holiday_entries(from, to, user_ids)
      descriptions = WkPublicHoliday.where(:holiday_date => from..to).order(:id).to_a
      return [] if descriptions.empty?
      list = []
      user_ids.each do |user_id|
        WkLeaveRule.public_holiday_dates(user_id, from, to).each do |date|
          holiday = descriptions.detect { |h| h.holiday_date.to_date == date }
          list << Entries.new(:key => "holiday:#{user_id}:#{date}", :item_type => 'holiday',
                              :title => holiday.present? ? holiday.description.to_s : '',
                              :user_id => user_id, :project_id => nil, :issue_id => nil,
                              :start_at => date.beginning_of_day, :end_at => date.end_of_day,
                              :source => 'holiday', :reference_id => holiday&.id, :extra => {})
        end
      end
      list
    end

    def training_entries(from, to, user_ids)
      sessions = WkTrainingSession.where('starts_at <= ? AND ends_at >= ?', to.end_of_day, from.beginning_of_day).to_a
      return [] if sessions.empty?
      attendees = WkTrainingSessionAttendee.where(:session_id => sessions.map(&:id), :user_id => user_ids)
                                           .where.not(:status => 'cancelled').to_a
      return [] if attendees.empty?
      session_by_id = sessions.index_by(&:id)
      course_names = WkTraining.where(:id => sessions.map(&:training_id).uniq).pluck(:id, :name).to_h
      attendees.map do |a|
        session_row = session_by_id[a.session_id]
        next nil if session_row.nil?
        Entries.new(:key => "training:#{a.id}", :item_type => 'training',
                    :title => course_names[session_row.training_id].to_s, :user_id => a.user_id,
                    :project_id => nil, :issue_id => nil, :start_at => session_row.starts_at,
                    :end_at => session_row.ends_at || session_row.starts_at,
                    :source => 'training', :reference_id => a.id, :extra => {})
      end.compact
    end

    def allocation_entries(from, to, user_ids)
      allocations = WkWorkforceAllocation.where(:employee_id => user_ids).to_a.select do |a|
        a.start_on <= to && (a.end_on.nil? || a.end_on >= from)
      end
      return [] if allocations.empty?
      project_names = Project.where(:id => allocations.map(&:project_id).uniq).pluck(:id, :name).to_h
      allocations.map do |a|
        title = project_names[a.project_id].to_s
        title = [title, a.role_name].reject(&:blank?).join(' - ')
        Entries.new(:key => "allocation:#{a.id}", :item_type => 'allocation', :title => title,
                    :user_id => a.employee_id, :project_id => a.project_id, :issue_id => nil,
                    :start_at => a.start_on.to_date.beginning_of_day,
                    :end_at => (a.end_on || [to, a.start_on].max).to_date.end_of_day,
                    :source => 'allocation', :reference_id => a.id,
                    :extra => { :mode => a.allocation_mode, :percent => a.allocation_percent.to_f,
                                :hours => a.allocated_hours.to_f })
      end
    end

    # ---------- hours ----------

    # Hours an entry books on a date: zero unless the date is inside the entry.
    def hours_on(entry, date)
      date = date.to_date
      return 0.0 if entry.start_at.blank? || entry.end_at.blank?
      return 0.0 if date < entry.start_at.to_date || date > entry.end_at.to_date
      case entry.item_type
      when 'holiday'
        0.0
      when 'leave'
        capacity = day_capacity(entry.user_id, date)
        entry.extra[:half_day] ? (capacity * 0.5).round(2) : capacity
      when 'allocation'
        return 0.0 unless working_date?(entry.user_id, date)
        if entry.extra[:mode].to_s == 'hours'
          working_days = working_days_between(entry.user_id, entry.start_at.to_date, entry.end_at.to_date)
          return 0.0 if working_days.zero?
          (entry.extra[:hours].to_f / working_days).round(2)
        else
          (day_capacity(entry.user_id, date) * entry.extra[:percent].to_f / 100.0).round(2)
        end
      else
        booking_hours_on(entry, date)
      end
    end

    # A booking stored as a share of the day or as hours per day books its value
    # on every working day it covers; a time based booking books its clock range.
    def booking_hours_on(entry, date)
      type = entry.extra[:booking_type].to_s
      return hours_overlapping(entry, date) if type.empty?
      return 0.0 unless working_date?(entry.user_id, date)
      value = entry.extra[:booking_value].to_f
      return 0.0 if value <= 0
      hours = type == 'percent' ? (day_capacity(entry.user_id, date) * value / 100.0) : value
      hours.round(2)
    end

    def hours_overlapping(entry, date)
      return 0.0 if entry.start_at.blank? || entry.end_at.blank?
      day_from = date.to_date.beginning_of_day
      day_to = date.to_date.end_of_day
      from = entry.start_at > day_from ? entry.start_at : day_from
      to = entry.end_at < day_to ? entry.end_at : day_to
      return 0.0 if to <= from
      ((to - from) / 3600.0).round(2)
    end

    def working_days_between(user_id, from, to)
      (from..to).count { |d| working_date?(user_id, d) }
    end

    def booked_hours(user_id, date, list = nil)
      date = date.to_date
      list ||= entries(date, date, :user_id => user_id)
      list.select { |e| e.user_id == user_id }.sum { |e| hours_on(e, date) }.round(2)
    end

    # ---------- bands ----------

    def band(pct)
      return 'off' if pct.nil?
      BAND_BOUNDS.each do |name, bound|
        return name if pct <= bound
      end
      'overbooked'
    end

    def band_for(user_id, date, list = nil)
      capacity = day_capacity(user_id, date)
      return 'off' if capacity <= 0
      band(booked_hours(user_id, date, list) / capacity * 100.0)
    end

    # ---------- capacity planning ----------

    def capacity_row(user_id, from, to, list = nil, daily = nil)
      from = from.to_date
      to = to.to_date
      list ||= entries(from, to, :user_id => user_id) if daily.nil?
      mine = daily.present? ? nil : list.select { |e| e.user_id == user_id }
      bucket = daily.present? ? (daily[user_id] || {}) : nil
      available = 0.0
      planned = 0.0
      overtime = 0.0
      idle = 0.0
      shortage_days = 0
      (from..to).each do |date|
        capacity = day_capacity(user_id, date)
        next if capacity <= 0
        booked = bucket.nil? ? mine.sum { |e| hours_on(e, date) } : (bucket[date] || 0.0)
        available += capacity
        planned += booked
        overtime += booked - capacity if booked > capacity
        idle += capacity - booked if booked < capacity
        shortage_days += 1 if booked > capacity + 0.001
      end
      utilization = available.zero? ? 0.0 : (planned / available * 100.0).round(1)
      { :user_id => user_id, :available => available.round(2), :planned => planned.round(2),
        :remaining => (available - planned).round(2), :utilization => utilization,
        :overtime => overtime.round(2), :idle => idle.round(2), :shortage_days => shortage_days }
    end

    # The KPI totals shown above the capacity table.
    def summary(from, to, filters = {})
      from = from.to_date
      to = to.to_date
      list = entries(from, to, filters)
      users = scope_user_ids(filters)
      daily = daily_hours(list, from, to)
      rows = users.map { |id| capacity_row(id, from, to, list, daily) }
      available = rows.sum { |r| r[:available] }.round(2)
      planned = rows.sum { |r| r[:planned] }.round(2)
      { :users => rows.size, :available => available, :planned => planned,
        :remaining => (available - planned).round(2),
        :utilization => available.zero? ? 0.0 : (planned / available * 100.0).round(1),
        :overtime => rows.sum { |r| r[:overtime] }.round(2),
        :idle => rows.sum { |r| r[:idle] }.round(2),
        :shortage_days => rows.sum { |r| r[:shortage_days] },
        :rows => rows }
    end

    # The 30 / 60 / 90 / 180 day forecast cards.
    def interval_summary(from, days, filters = {})
      from = from.to_date
      to = from + days.to_i - 1
      totals = summary(from, to, filters)
      { :days => days.to_i, :from => from, :to => to, :available => totals[:available],
        :planned => totals[:planned], :utilization => totals[:utilization],
        :shortage_days => totals[:shortage_days] }
    end

    # Per-user utilisation for each month of the forecast table.
    def monthly_percent(months, filters = {})
      user_ids = scope_user_ids(filters)
      result = {}
      user_ids.each { |id| result[id] = [] }
      months.each do |year, month|
        from = Date.new(year.to_i, month.to_i, 1)
        to = from.end_of_month
        list = entries(from, to, filters)
        user_ids.each do |id|
          row = capacity_row(id, from, to, list)
          result[id] << { :year => year.to_i, :month => month.to_i, :label => from.strftime('%b %Y'),
                          :utilization => row[:utilization], :available => row[:available],
                          :planned => row[:planned] }
        end
      end
      result
    end

    # ---------- balancing ----------

    # Advisory suggestions to relieve overbooked people: move a booking to a
    # colleague with room on that day, or delay it to the next free day of the
    # same employee. Nothing is written.
    # Level mode (the default): reassign to a colleague with room, else delay to
    # the next free day. Smooth mode only reassigns — the dates stay. A pinned
    # booking is never moved. Returns {suggestions:, unresolved:}; an unresolved
    # row carries the reason nothing could be proposed.
    def balancing_plan(from, to, filters = {}, mode = 'level')
      from = from.to_date
      to = to.to_date
      user_ids = scope_user_ids(filters)
      list = entries(from, to, filters)
      rows = user_ids.map { |id| [id, capacity_row(id, from, to, list)] }.to_h
      suggestions = []
      unresolved = []
      rows.each do |user_id, row|
        next if row[:utilization] <= 100.0
        (from..to).each do |date|
          capacity = day_capacity(user_id, date)
          next if capacity <= 0
          mine = list.select { |e| e.user_id == user_id }
          booked = mine.sum { |e| hours_on(e, date) }
          next if booked <= capacity + 0.001
          candidates = mine.select do |entry|
            %w[meeting support issue training other allocation].include?(entry.item_type) && !entry.extra[:pinned]
          end.map { |entry| [entry, hours_on(entry, date)] }.select { |_, hours| hours > 0 }
              .sort_by { |_, hours| -hours }
          entry, hours = candidates.first
          if entry.nil?
            unresolved << { :date => date, :user_id => user_id, :hours => (booked - capacity).round(2),
                            :title => '', :reason => :pinned, :booking_id => nil }
            next
          end
          target_user = reassign_target(user_id, date, hours, list, user_ids)
          if target_user.present?
            suggestions << { :kind => 'reassign', :date => date, :user_id => user_id, :to_user_id => target_user,
                             :hours => hours, :title => entry.title, :entry_key => entry.key,
                             :booking_id => (entry.source == 'booking' ? entry.reference_id : nil) }
          elsif mode.to_s == 'smooth'
            unresolved << { :date => date, :user_id => user_id, :hours => hours, :title => entry.title,
                            :reason => :no_colleague, :booking_id => (entry.source == 'booking' ? entry.reference_id : nil) }
          else
            new_date = next_free_date(user_id, date, hours, list, to + 60)
            if new_date.nil?
              unresolved << { :date => date, :user_id => user_id, :hours => hours, :title => entry.title,
                              :reason => :no_free_day, :booking_id => (entry.source == 'booking' ? entry.reference_id : nil) }
            else
              suggestions << { :kind => 'delay', :date => date, :user_id => user_id, :to_date => new_date,
                               :hours => hours, :title => entry.title, :entry_key => entry.key,
                               :booking_id => (entry.source == 'booking' ? entry.reference_id : nil) }
            end
          end
          break if suggestions.size >= 100
        end
      end
      { :suggestions => suggestions.sort_by { |s| [s[:date], s[:user_id].to_i] },
        :unresolved => unresolved.sort_by { |u| [u[:date], u[:user_id].to_i] } }
    end

    def balancing_suggestions(from, to, filters = {})
      balancing_plan(from, to, filters, 'level')[:suggestions]
    end

    def reassign_target(user_id, date, hours, list, user_ids)
      capacity_cache = {}
      user_ids.each do |other_id|
        next if other_id == user_id
        capacity = day_capacity(other_id, date)
        next if capacity <= 0
        busy = list.select { |e| e.user_id == other_id }.sum { |e| hours_on(e, date) }
        free = capacity - busy
        capacity_cache[other_id] = free if free >= hours
      end
      capacity_cache.max_by { |_, free| free }&.first
    end

    def next_free_date(user_id, date, hours, list, last_date)
      (date + 1).upto(last_date) do |candidate|
        capacity = day_capacity(user_id, candidate)
        next if capacity <= 0
        busy = list.select { |e| e.user_id == user_id }.sum { |e| hours_on(e, candidate) }
        return candidate if capacity - busy >= hours
      end
      nil
    end

    # ---------- dashboards ----------

    # Yields each date the entry covers inside the range together with its hours
    # on that day, so the dashboard widgets scan an entry once instead of once
    # per employee and day.
    def each_daily_hours(entry, from, to)
      return if entry.start_at.blank? || entry.end_at.blank?
      first = entry.start_at.to_date
      first = from if first < from
      last = entry.end_at.to_date
      last = to if last > to
      return if last < first
      (first..last).each do |date|
        hours = hours_on(entry, date)
        next if hours.zero?
        yield date, hours
      end
    end

    # Booked hours per employee per date for the entries in the range.
    def daily_hours(list, from, to)
      from = from.to_date
      to = to.to_date
      totals = {}
      Array(list).each do |entry|
        bucket = (totals[entry.user_id] ||= {})
        each_daily_hours(entry, from, to) { |date, hours| bucket[date] = (bucket[date] || 0.0) + hours }
      end
      totals
    end

    # Hours per project for every dated entry in the range, biggest first.
    def project_allocation(from, to, filters = {})
      from = from.to_date
      to = to.to_date
      list = entries(from, to, filters).select { |e| e.project_id.present? }
      return [] if list.empty?
      names = Project.where(:id => list.map(&:project_id).uniq).pluck(:id, :name).to_h
      totals = Hash.new(0.0)
      list.each { |entry| each_daily_hours(entry, from, to) { |_date, value| totals[entry.project_id] += value } }
      totals.map { |project_id, hours| { :project_id => project_id, :name => names[project_id].to_s, :hours => hours.round(2) } }
            .sort_by { |row| [-row[:hours], row[:name]] }
    end

    # Utilisation of each calendar week (Monday to Sunday) clipped to the range.
    def weekly_trend(from, to, filters = {})
      from = from.to_date
      to = to.to_date
      user_ids = scope_user_ids(filters)
      list = entries(from, to, filters)
      daily = daily_hours(list, from, to)
      buckets = {}
      (from..to).each { |date| (buckets[date.beginning_of_week] ||= []) << date }
      buckets.keys.sort.map do |week_start|
        days = buckets[week_start]
        available = 0.0
        planned = 0.0
        days.each do |date|
          user_ids.each do |user_id|
            capacity = day_capacity(user_id, date)
            next if capacity <= 0
            available += capacity
            planned += (daily[user_id] || {})[date] || 0.0
          end
        end
        utilization = available.zero? ? 0.0 : (planned / available * 100.0).round(1)
        first_day = days.first
        last_day = days.last
        actual = TimeEntry.where(:user_id => user_ids, :spent_on => first_day..last_day).sum(:hours).to_f
        { :start => first_day, :end => last_day, :label => week_label(first_day, last_day),
          :available => available.round(2), :planned => planned.round(2), :utilization => utilization,
          :actual => actual.round(2) }
      end
    end

    # Per-day free capacity (percent of the day capacity that is not allocated)
    # and how many people are on leave each day, for the availability calendar.
    def availability_heat(from, to, filters = {})
      from = from.to_date
      to = to.to_date
      user_ids = scope_user_ids(filters)
      list = entries(from, to, filters)
      daily = daily_hours(list, from, to)
      leave = upcoming_leave(from, to, filters)
      dates = (from..to).to_a
      free = {}
      on_leave = Hash.new(0)
      working = Hash.new(0)
      dates.each do |date|
        capacity = 0.0
        planned = 0.0
        user_ids.each do |user_id|
          day_cap = day_capacity(user_id, date)
          next if day_cap <= 0
          working[date] += 1
          capacity += day_cap
          planned += (daily[user_id] || {})[date] || 0.0
        end
        free[date] = capacity.zero? ? nil : [((capacity - planned) / capacity * 100.0).round, 0].max
        on_leave[date] = leave.count { |l| l[:from] <= date && l[:to] >= date }
      end
      { :dates => dates, :free => free, :on_leave => on_leave, :working => working }
    end

    # Axis label of a weekly trend bar: the Monday date for a whole Monday to
    # Sunday week, the real first and last day for a week clipped by the range.
    def week_label(first_day, last_day)
      if first_day == first_day.beginning_of_week && last_day == first_day + 6
        first_day.strftime('%b %d')
      else
        "#{first_day.strftime('%b %d')}\u2013#{last_day.strftime('%b %d')}"
      end
    end

    # Approved leave touching the range, soonest first.
    def upcoming_leave(from, to, filters = {})
      list = leave_entries(from.to_date, to.to_date, scope_user_ids(filters))
      list.map do |entry|
        { :user_id => entry.user_id, :title => entry.title,
          :from => entry.start_at.to_date, :to => entry.end_at.to_date }
      end.sort_by { |row| [row[:from], row[:user_id].to_i] }
    end

    # Employees above 80% of their capacity, worst first.
    def overbooked_resources(from, to, filters = {}, rows = nil)
      (rows || summary(from, to, filters)[:rows]).select { |row| row[:utilization] > 80.0 }
                                      .sort_by { |row| -row[:utilization] }
                                      .map do |row|
        { :user_id => row[:user_id], :utilization => row[:utilization],
          :shortage_days => row[:shortage_days], :overbooked => row[:utilization] > 100.0 }
      end
    end

    # Employees with unused capacity in the range, most free hours first.
    def unassigned_capacity(from, to, filters = {}, rows = nil)
      (rows || summary(from, to, filters)[:rows]).select { |row| row[:remaining] > 0.01 }
                                      .sort_by { |row| -row[:remaining] }
                                      .map do |row|
        { :user_id => row[:user_id], :remaining => row[:remaining], :utilization => row[:utilization] }
      end
    end

    # Entry count and hours per booking type in the range.
    def booking_summary(from, to, filters = {})
      from = from.to_date
      to = to.to_date
      list = entries(from, to, filters)
      ITEM_TYPES.filter_map do |type|
        items = list.select { |e| e.item_type == type }
        next nil if items.empty?
        hours = 0.0
        items.each { |entry| each_daily_hours(entry, from, to) { |_date, value| hours += value } }
        { :item_type => type, :count => items.size, :hours => hours.round(2) }
      end
    end

    # Allocations whose end date falls within +days+ after the range end.
    def expiring_allocations(from, to, filters = {}, within_days = nil)
      within_days = within_days.present? ? within_days.to_i : WkSetting.workforce('wf_expiring_allocation_days', 30).to_i
      within_days = 30 if within_days <= 0
      last_date = to.to_date + within_days
      allocations = WkWorkforceAllocation.where(:employee_id => scope_user_ids(filters))
                                         .where(:end_on => to.to_date..last_date)
                                         .where.not(:status => 'cancelled')
                                         .order(:end_on).to_a
      return [] if allocations.empty?
      project_names = Project.where(:id => allocations.map(&:project_id).uniq).pluck(:id, :name).to_h
      allocations.map do |allocation|
        { :user_id => allocation.employee_id, :project_id => allocation.project_id,
          :project => project_names[allocation.project_id].to_s, :end_on => allocation.end_on.to_date,
          :days_left => (allocation.end_on.to_date - to.to_date).to_i,
          :percent => allocation.allocation_percent.to_f, :hours => allocation.allocated_hours.to_f }
      end
    end

    # Per employee, per day utilisation band for the heatmap widget.
    def heatmap(from, to, filters = {})
      from = from.to_date
      to = to.to_date
      list = entries(from, to, filters)
      daily = daily_hours(list, from, to)
      result = {}
      scope_user_ids(filters).each do |user_id|
        bucket = daily[user_id] || {}
        result[user_id] = (from..to).map do |date|
          capacity = day_capacity(user_id, date)
          if capacity <= 0
            { :date => date, :utilization => 0.0, :band => 'off' }
          else
            utilization = ((bucket[date] || 0.0) / capacity * 100.0).round(1)
            { :date => date, :utilization => utilization, :band => band(utilization) }
          end
        end
      end
      result
    end

    # ---------- reports: allocation table, issue load, utilization, ghosts ----------

    # The allocation table: the hours each employee books on each project in the
    # range — bookings that carry a project plus the workforce allocations, which
    # are project entries of their own. Returns the project columns, one row per
    # employee with the hours per project, and the totals.
    def allocation_table(from, to, filters = {})
      from = from.to_date
      to = to.to_date
      list = entries(from, to, filters).select { |entry| entry.project_id.present? }
      project_ids = list.map(&:project_id).uniq
      names = Project.where(:id => project_ids).pluck(:id, :name).to_h
      rows = scope_user_ids(filters).map do |user_id|
        cells = Hash.new(0.0)
        list.each do |entry|
          next unless entry.user_id == user_id
          each_daily_hours(entry, from, to) { |_date, hours| cells[entry.project_id] += hours }
        end
        cells = cells.transform_values { |hours| hours.round(2) }
        { :user_id => user_id, :cells => cells, :total => cells.values.sum.round(2) }
      end
      { :projects => project_ids.map { |id| { :project_id => id, :name => names[id].to_s } },
        :rows => rows,
        :columns_total => project_ids.map { |id| [id, rows.sum { |row| row[:cells][id].to_f }.round(2)] }.to_h,
        :total => rows.sum { |row| row[:total] }.round(2) }
    end

    # The issue chart: booked hours per issue in the range, biggest first, with
    # the issue estimate, the employees on it and how far it is over.
    def issue_load(from, to, filters = {}, limit = 20)
      from = from.to_date
      to = to.to_date
      list = entries(from, to, filters).select { |entry| entry.issue_id.present? }
      totals = Hash.new(0.0)
      people = Hash.new { |hash, key| hash[key] = {} }
      list.each do |entry|
        hours = 0.0
        each_daily_hours(entry, from, to) { |_date, value| hours += value }
        next if hours.zero?
        totals[entry.issue_id] += hours
        people[entry.issue_id][entry.user_id] = true
      end
      if totals.empty?
        return { :rows => [], :issues => 0, :total => 0.0, :estimated => 0.0, :max => 0.0 }
      end
      issues = {}
      Issue.where(:id => totals.keys).pluck(:id, :subject, :estimated_hours).each do |id, subject, estimated|
        issues[id] = { :subject => subject.to_s, :estimated => estimated.to_f }
      end
      rows = totals.map do |issue_id, hours|
        info = issues[issue_id] || { :subject => '', :estimated => 0.0 }
        { :issue_id => issue_id, :subject => info[:subject], :booked => hours.round(2),
          :estimated => info[:estimated], :users => people[issue_id].size,
          :over => info[:estimated] > 0 && hours > info[:estimated] + 0.001 }
      end.sort_by { |row| [-row[:booked], row[:issue_id]] }
      { :rows => rows.first(limit), :issues => rows.size,
        :total => rows.sum { |row| row[:booked] }.round(2),
        :estimated => rows.sum { |row| row[:estimated] }.round(2),
        :max => rows.map { |row| row[:booked] }.max.to_f }
    end

    # The utilization report: one row per employee with the utilisation of each
    # calendar week (Monday to Sunday, clipped to the range) and the range total.
    def utilization_report(from, to, filters = {})
      from = from.to_date
      to = to.to_date
      user_ids = scope_user_ids(filters)
      daily = daily_hours(entries(from, to, filters), from, to)
      weeks = {}
      (from..to).each { |date| (weeks[date.beginning_of_week] ||= []) << date }
      week_starts = weeks.keys.sort
      columns = week_starts.map do |week_start|
        days = weeks[week_start]
        { :start => days.first, :end => days.last, :label => week_label(days.first, days.last) }
      end
      rows = user_ids.map do |user_id|
        cells = week_starts.map do |week_start|
          available = 0.0
          planned = 0.0
          weeks[week_start].each do |date|
            capacity = day_capacity(user_id, date)
            next if capacity <= 0
            available += capacity
            planned += (daily[user_id] || {})[date] || 0.0
          end
          utilization = available.zero? ? nil : (planned / available * 100.0).round(1)
          { :available => available.round(2), :planned => planned.round(2), :utilization => utilization,
            :band => utilization.nil? ? 'off' : band(utilization) }
        end
        available = cells.sum { |cell| cell[:available] }.round(2)
        planned = cells.sum { |cell| cell[:planned] }.round(2)
        utilization = available.zero? ? 0.0 : (planned / available * 100.0).round(1)
        { :user_id => user_id, :cells => cells, :available => available, :planned => planned,
          :utilization => utilization, :band => band(utilization) }
      end
      available = rows.sum { |row| row[:available] }.round(2)
      planned = rows.sum { |row| row[:planned] }.round(2)
      { :columns => columns, :rows => rows, :available => available, :planned => planned,
        :utilization => available.zero? ? 0.0 : (planned / available * 100.0).round(1),
        :users => rows.size }
    end

    # The per-user load chart: each employee's booked hours day by day over the
    # range, the capacity of their working days, the peak, the days over the
    # capacity and the utilisation of the range.
    def user_load_chart(from, to, filters = {})
      from = from.to_date
      to = to.to_date
      days = (from..to).to_a
      daily = daily_hours(entries(from, to, filters), from, to)
      rows = scope_user_ids(filters).map do |user_id|
        hours = days.map { |date| (daily[user_id] || {})[date].to_f.round(2) }
        capacities = days.map { |date| day_capacity(user_id, date).to_f }
        capacity = capacities.sum.round(2)
        booked = hours.sum.round(2)
        over = days.each_with_index.count do |_date, index|
          capacities[index] > 0 && hours[index] > capacities[index] + 0.001
        end
        { :user_id => user_id, :hours => hours,
          :capacities => capacities.map { |value| value.round(2) },
          :booked => booked, :capacity => capacity, :peak => hours.max.to_f.round(2),
          :overloaded_days => over,
          :utilization => capacity.zero? ? nil : (booked / capacity * 100.0).round(1) }
      end
      max = [rows.map { |row| row[:peak] }.max.to_f, rows.map { |row| row[:capacity] }.max.to_f, 1.0].max
      { :days => days, :rows => rows, :max => max.round(2),
        :booked => rows.sum { |row| row[:booked] }.round(2),
        :capacity => rows.sum { |row| row[:capacity] }.round(2), :users => rows.size }
    end

    # The per-task load chart: the booked hours per plan task over the range (a
    # booking without a plan task counts on its issue, and one without an issue
    # under "unassigned"), with the number of bookings and the people on it.
    def task_load_report(from, to, filters = {})
      from = from.to_date
      to = to.to_date
      filters = (filters || {}).symbolize_keys
      totals = Hash.new(0.0)
      counts = Hash.new(0)
      people = Hash.new { |hash, key| hash[key] = {} }
      entries(from, to, filters).each do |entry|
        next unless entry.source == 'booking'
        hours = 0.0
        each_daily_hours(entry, from, to) { |_date, value| hours += value }
        next if hours.zero?
        key = entry_task_key(entry)
        totals[key] += hours
        counts[key] += 1
        people[key][entry.user_id] = true
      end
      return { :rows => [], :count => 0, :total => 0.0, :max => 0.0 } if totals.empty?

      task_ids = []
      issue_ids = []
      totals.each_key do |key|
        parts = key.to_s.split(':')
        next unless parts.size == 2
        task_ids << parts[1].to_i if parts[0] == 'task'
        issue_ids << parts[1].to_i if parts[0] == 'issue'
      end
      task_names = task_ids.any? ? WkPlanTask.where(:id => task_ids).pluck(:id, :name).to_h : {}
      issues = issue_ids.any? ? Issue.where(:id => issue_ids).pluck(:id, :subject).to_h : {}
      rows = totals.map do |key, hours|
        parts = key.to_s.split(':')
        kind = parts[0].to_s
        id = parts[1].to_i
        name = if kind == 'task' then task_names[id].to_s
               elsif kind == 'issue' then issues[id].to_s
               else ''
               end
        { :kind => kind == 'task' || kind == 'issue' ? kind : 'none', :reference_id => kind == 'none' ? nil : id,
          :name => kind == 'none' ? nil : name, :hours => hours.round(2), :bookings => counts[key],
          :people => people[key].size }
      end.sort_by { |row| [-row[:hours], row[:name].to_s] }
      { :rows => rows, :count => rows.size, :total => rows.sum { |row| row[:hours] }.round(2),
        :max => rows.map { |row| row[:hours] }.max.to_f.round(2) }
    end

    # The bucket a booking lands in on the task chart: its plan task, else its
    # issue, else the unassigned bucket.
    def entry_task_key(entry)
      extra = entry.extra || {}
      task_id = extra[:plan_task_id] || extra['plan_task_id']
      return "task:#{task_id}" if task_id.present?
      return "issue:#{entry.issue_id}" if entry.issue_id.present?
      'none:0'
    end

    # A ghost booking carries neither an issue nor a project: a placeholder on
    # somebody's calendar that is not pinned to any work yet.
    def ghost_entry?(entry)
      entry.source == 'booking' && entry.issue_id.blank? && entry.project_id.blank?
    end

    # The ghost bookings of the range with the hours they book, soonest first.
    def ghost_bookings(from, to, filters = {})
      from = from.to_date
      to = to.to_date
      rows = entries(from, to, filters).select { |entry| ghost_entry?(entry) }.map do |entry|
        hours = 0.0
        each_daily_hours(entry, from, to) { |_date, value| hours += value }
        next nil if hours.zero?
        { :booking_id => entry.reference_id, :title => entry.title, :item_type => entry.item_type,
          :user_id => entry.user_id, :start_at => entry.start_at, :end_at => entry.end_at,
          :hours => hours.round(2) }
      end.compact.sort_by { |row| [row[:start_at], row[:user_id].to_i] }
      { :rows => rows, :count => rows.size, :total => rows.sum { |row| row[:hours] }.round(2) }
    end

    # ---------- conflict check for the New Booking form ----------

    # Returns the conflicts a booking would create: an overlap with another
    # booking of the same employee, or a day pushed above capacity.
    def conflicts_for(booking)
      conflicts = []
      return conflicts if booking.nil? || booking.user_id.blank? || booking.start_at.blank? || booking.end_at.blank?

      from = booking.start_at.to_date
      to = booking.end_at.to_date
      others = WkResourceBooking.between(from, to).where(:user_id => booking.user_id)
      others = others.where.not(:id => booking.id) if booking.id.present?
      overlap = others.to_a.detect { |o| o.start_at < booking.end_at && o.end_at > booking.start_at }
      if overlap.present?
        conflicts << { :kind => 'overlap', :title => overlap.title, :start_at => overlap.start_at,
                       :end_at => overlap.end_at }
      end

      list = entries(from, to, :user_id => booking.user_id, :item_type => 'all')
      list = list.reject { |e| e.source == 'booking' && e.reference_id == booking.id } if booking.id.present?
      (from..to).each do |date|
        capacity = day_capacity(booking.user_id, date)
        next if capacity <= 0
        booked = list.select { |e| e.user_id == booking.user_id }.sum { |e| hours_on(e, date) }
        projected = booked + booking_hours_on(
          Entries.new(:user_id => booking.user_id, :start_at => booking.start_at, :end_at => booking.end_at,
                      :item_type => booking.item_type, :extra => booking.capacity_extra), date
        )
        next unless projected > capacity + 0.001
        conflicts << { :kind => 'over_capacity', :date => date, :capacity => capacity,
                       :projected => projected.round(2) }
      end
      conflicts
    end
  end
end
