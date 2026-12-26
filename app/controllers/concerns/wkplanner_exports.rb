# The CSV exports of the planner screens, one builder per screen.
module WkplannerExports
  private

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

  # One row per employee with the hours booked on each project, plus the total.
  def allocations_csv
    headers = { :employee => l(:label_employee) }
    @table[:projects].each_with_index { |project, index| headers["p#{index}"] = project[:name] }
    headers[:total] = l(:label_total)
    data = @rows.map do |row|
      line = { :employee => row[:user].to_s }
      @table[:projects].each_with_index do |project, index|
        line["p#{index}"] = row[:cells][project[:project_id]].to_f
      end
      line[:total] = row[:total]
      line
    end
    { :headers => headers, :data => data }
  end

  # One row per issue with the booked hours against the estimate.
  def issues_chart_csv
    headers = { :issue => l(:label_issue), :subject => l(:field_subject),
                :booked => l(:label_wk_planner_planned), :estimated => l(:field_estimated_hours),
                :users => l(:field_user) }
    data = @rows.map do |row|
      { :issue => "##{row[:issue_id]}", :subject => row[:subject], :booked => row[:booked],
        :estimated => row[:estimated], :users => row[:users] }
    end
    { :headers => headers, :data => data }
  end

  # One row per employee with the utilisation of each calendar week of the range.
  def users_chart_csv
    headers = { :employee => l(:label_employee) }
    @chart[:days].each_with_index { |date, index| headers["d#{index}"] = date.to_s }
    headers[:capacity] = l(:label_wk_planner_capacity)
    headers[:booked] = l(:label_wk_planner_planned)
    headers[:peak] = l(:label_wk_planner_gantt_peak, :hours => '').strip
    headers[:overloaded_days] = l(:label_wk_planner_shortage_days)
    headers[:utilization] = l(:label_wk_planner_utilization)
    data = @rows.map do |row|
      line = { :employee => row[:user].to_s }
      row[:hours].each_with_index { |hours, index| line["d#{index}"] = hours }
      line[:capacity] = row[:capacity]
      line[:booked] = row[:booked]
      line[:peak] = row[:peak]
      line[:overloaded_days] = row[:overloaded_days]
      line[:utilization] = row[:utilization]
      line
    end
    { :headers => headers, :data => data }
  end

  def task_chart_csv
    headers = { :task => l(:label_wk_planner_plan_task_name), :kind => l(:label_wk_planner_plan_group),
                :bookings => l(:label_wk_planner_plan_task_bookings), :people => l(:label_wk_planner_people),
                :hours => l(:label_wk_planner_planned) }
    data = @rows.map do |row|
      { :task => row[:name].presence || l(:label_wk_planner_plan_task_unassigned),
        :kind => row[:kind], :bookings => row[:bookings], :people => row[:people], :hours => row[:hours] }
    end
    { :headers => headers, :data => data }
  end

  def utilization_csv
    headers = { :employee => l(:label_employee) }
    @report[:columns].each_with_index { |column, index| headers["w#{index}"] = column[:label] }
    headers[:available] = l(:label_wk_planner_available)
    headers[:planned] = l(:label_wk_planner_planned)
    headers[:utilization] = l(:label_wk_planner_utilization)
    data = @rows.map do |row|
      line = { :employee => row[:user].to_s }
      row[:cells].each_with_index { |cell, index| line["w#{index}"] = cell[:utilization] }
      line[:available] = row[:available]
      line[:planned] = row[:planned]
      line[:utilization] = row[:utilization]
      line
    end
    { :headers => headers, :data => data }
  end

  # One row per ghost booking with the hours it books.
  def ghosts_csv
    headers = { :user => l(:field_user), :title => l(:field_wk_document_title),
                :item_type => l(:label_wk_planner_item_type), :start_at => l(:label_wk_start_date),
                :end_at => l(:label_wk_due_date), :hours => l(:field_hours) }
    data = @rows.map do |row|
      { :user => row[:user].to_s, :title => row[:title].to_s,
        :item_type => l("label_wk_planner_type_#{row[:item_type]}"),
        :start_at => row[:start_at], :end_at => row[:end_at], :hours => row[:hours] }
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
end
