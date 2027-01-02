class WkPlannerProjectCalendar < ApplicationRecord
  # The working calendar of one project for the planner Gantt. It overrides the
  # employee (global) calendar of the plugin when a row exists: the weekdays the
  # project does not work (ISO 1=Monday .. 7=Sunday), the holidays of the given
  # years and the recurring month-day holidays ("MM-DD", a Feb-29 rule skips the
  # years that have no 29th of February). It also carries the three heatmap
  # thresholds of the workload pane.
  MAX_DAY_PER_MONTH = { 1 => 31, 2 => 29, 3 => 31, 4 => 30, 5 => 31, 6 => 30,
                        7 => 31, 8 => 31, 9 => 30, 10 => 31, 11 => 30, 12 => 31 }.freeze

  belongs_to :project, :optional => true
  belongs_to :updated_by, :class_name => 'User', :foreign_key => :updated_by_id, :optional => true

  # True when the text is a "M-D" or "MM-DD" rule that exists in at least one
  # year (Feb 29 is allowed, Feb 30 is not).
  def self.valid_month_day?(text)
    month, day = split_month_day(text.to_s)
    return false if month.nil? || day.nil?
    max = MAX_DAY_PER_MONTH[month]
    !max.nil? && day >= 1 && day <= max
  end

  # Splits "MM-DD" into [month, day] with plain string handling; [nil, nil]
  # when the shape is not two numbers around a dash.
  def self.split_month_day(text)
    parts = text.to_s.strip.split('-')
    return [nil, nil] unless parts.size == 2
    return [nil, nil] unless parts[0].present? && parts[1].present?
    return [nil, nil] unless digits?(parts[0]) && digits?(parts[1])
    [parts[0].to_i, parts[1].to_i]
  end

  def self.digits?(text)
    return false if text.empty?
    text.each_char.all? { |char| char >= '0' && char <= '9' }
  end

  # The concrete date of a rule in a given year, or nil when that date does not
  # exist in the year (Feb 29 in a common year is skipped, never moved to the
  # 28th).
  def self.concrete_date(rule, year)
    return nil unless valid_month_day?(rule)
    month, day = split_month_day(rule)
    Date.valid_date?(year, month, day) ? Date.new(year, month, day) : nil
  end

  # The row of a project, or nil when the project inherits the global calendar.
  def self.for_project(project_id)
    return nil if project_id.blank?
    find_by(:project_id => project_id.to_i)
  end

  # The effective calendar of a project: the row's calendar, else nil (the
  # caller falls back to the global one).
  def self.effective(project_id)
    row = for_project(project_id)
    row.nil? ? nil : new(:project_id => row.project_id,
                         :non_working_weekdays => row.non_working_weekdays,
                         :holidays => row.holidays,
                         :recurring_holidays => row.recurring_holidays,
                         :green_light_max => row.green_light_max,
                         :green_normal_max => row.green_normal_max,
                         :green_ceiling => row.green_ceiling)
  end

  # ---- the stored lists (JSON text) ----

  def non_working_weekdays
    read_list(:non_working_weekdays).map { |entry| entry.to_i }
                                    .select { |day| day >= 1 && day <= 7 }.uniq.sort
  end

  def non_working_weekdays=(values)
    write_list(:non_working_weekdays, Array(values).map { |value| value.to_i }
                                                 .select { |day| day >= 1 && day <= 7 }.uniq.sort)
  end

  def holidays
    read_list(:holidays).map { |text| parse_date(text) }.compact.uniq.sort
  end

  def holidays=(values)
    write_list(:holidays, Array(values).map { |value| value.to_s.strip }.reject(&:empty?).uniq.sort)
  end

  def recurring_holidays
    read_list(:recurring_holidays)
  end

  def recurring_holidays=(values)
    write_list(:recurring_holidays, Array(values).map { |value| value.to_s.strip }
                                               .select { |text| self.class.valid_month_day?(text) }.uniq)
  end

  def read_list(column)
    text = read_attribute(column)
    return [] if text.blank?
    parsed = JSON.parse(text)
    parsed.is_a?(Array) ? parsed : []
  rescue JSON::ParserError
    []
  end

  def write_list(column, values)
    write_attribute(column, JSON.generate(values))
  end

  def parse_date(text)
    parts = text.to_s.strip.split('-')
    return nil unless parts.size == 3
    return nil unless parts.all? { |part| self.class.digits?(part) }
    year = parts[0].to_i
    month = parts[1].to_i
    day = parts[2].to_i
    Date.valid_date?(year, month, day) ? Date.new(year, month, day) : nil
  end

  # ---- the calendar arithmetic ----

  # ISO weekday of a date (1=Monday .. 7=Sunday).
  def self.iso_weekday(date)
    date.cwday
  end

  # True when the project works on the date.
  def working?(date)
    day = date.to_date
    nwdays = non_working_weekdays.empty? ? WkLeaveRule.non_working_week_days : non_working_weekdays
    return false if nwdays.include?(self.class.iso_weekday(day))
    return false if holidays.include?(day)
    recurring_holidays.none? { |entry| same_month_day?(entry, day) }
  end

  def same_month_day?(rule, date)
    month, day = self.class.split_month_day(rule)
    !month.nil? && month == date.month && day == date.day
  end

  def pad(value)
    value < 10 ? "0#{value}" : value.to_s
  end

  # The three heatmap thresholds as a hash (nil entries stay nil).
  def thresholds
    { :green_light_max => green_light_max, :green_normal_max => green_normal_max,
      :green_ceiling => green_ceiling }
  end

  def thresholds?
    thresholds.values.any? { |value| !value.nil? }
  end

  # The band of a day's load (hours) under the thresholds: 'light', 'normal',
  # 'near' or 'over'; nil when the project set no thresholds.
  def load_band(hours)
    return nil unless thresholds?
    value = hours.to_f
    return 'over' if green_ceiling.present? && value > green_ceiling.to_f
    return 'near' if green_normal_max.present? && value > green_normal_max.to_f
    return 'light' if green_light_max.present? && value <= green_light_max.to_f
    'normal'
  end
end
