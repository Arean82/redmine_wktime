# The planner grid data: the item list, the split, the saved queries, the
# issue picker and the JSON payloads the grid script posts to.
module WkplannerGridActions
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
end
