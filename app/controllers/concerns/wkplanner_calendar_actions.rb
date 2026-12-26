# The per-project working calendar editor of the planner Gantt: the
# weekdays, the dated and recurring holidays and the heatmap thresholds.
module WkplannerCalendarActions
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
end
