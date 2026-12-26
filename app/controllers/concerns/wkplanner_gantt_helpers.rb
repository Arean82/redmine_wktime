# The private helpers of the Gantt screen: the range, the JSON payload, the
# row and relation serialisers and the URL builders.
module WkplannerGanttHelpers
  private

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
  def planner_capacity_thresholds
    stored = (Setting.plugin_redmine_wktime || {})['wktime_gantt_capacity']
    stored.is_a?(Hash) ? stored.stringify_keys : {}
  end

  def gantt_json
    { :from => @from, :to => @to, :zoom => @zoom, :pane => @pane_mode,
      :show_actual => @show_actual, :color_by_status => @color_by_status,
      :sort => @sort, :critical => @critical, :show_lowest => @show_lowest,
      :show_delays => @show_delays, :truncated => @rows_truncated,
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
      :lowest_progress => @lowest_progress,
      :progress => @progress, :resource_graph => @resource_graph,
      :threshold => WkPlannerGantt::DEFAULT_THRESHOLD,
      :users => @users.map { |user| { :id => user.id, :name => user.name } } }
  end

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
      :lowest_progress => (@lowest_ids || []).include?(row.id),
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
              :critical => params[:critical].presence, :lowest => params[:lowest].presence,
              :delays => params[:delays].presence,
              :baseline => params[:baseline].presence, :resource_graph => params[:resource_graph].presence,
              :silent => params[:silent].presence }.compact
    query.empty? ? '/planner/gantt' : "/planner/gantt?#{query.to_query}"
  end

  # The URL of the per-project calendar editor.
  def planner_calendar_path(project_id = nil, tab = nil)
    query = { :project_id => project_id.presence, :tab => tab.presence }.compact
    query.empty? ? '/planner/calendar' : "/planner/calendar?#{query.to_query}"
  end

  # The Gantt screen of a project (the way back from the calendar editor).
  def planner_calendar_gantt_path(project_id = nil)
    project_id.present? ? "/planner/gantt?project_id=#{project_id}" : '/planner/gantt'
  end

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
              :lowest => (@show_lowest ? '1' : '0'),
              :delays => (@show_delays ? '1' : '0'),
              :baseline => (@show_baseline ? '1' : '0'),
              :resource_graph => (@show_resource_graph ? '1' : '0'),
              :silent => (@silent_mail ? '1' : '0') }.compact
    "/planner/gantt?#{query.to_query}"
  end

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
end
