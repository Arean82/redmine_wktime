# A saved dashboard layout: the order and width of the cards of one dashboard,
# saved for a user (their own view) or for an HR access role (the default the
# role starts from). The JSON form is the one the dashboard engine posts:
# { "desktop" => [{ "w" => widget key, "s" => width }], "tablet" => [...] }.
class WkDashboardLayout < ApplicationRecord
  # The role dashboards in the order the dashboard switcher lists them.
  DASHBOARDS = %w[hr_admin employee manager finance executive hr_operations workforce performance recruitment].freeze

  DASHBOARD_LABELS = {
    'hr_admin' => 'HR admin',
    'employee' => 'My dashboard',
    'manager' => 'My team',
    'finance' => 'Finance and payroll',
    'executive' => 'Executive',
    'hr_operations' => 'HR operations',
    'workforce' => 'Project & Workforce',
    'performance' => 'Performance',
    'recruitment' => 'Recruitment'
  }.freeze

  # The cards each dashboard renders, in the page's default order.
  WIDGETS = {
    'hr_admin' => %w[
                       workforce_total workforce_new_joiners workforce_exits leave_today workforce_by_department
                       workforce_by_status leave_overview pending_approvals onboarding_status document_expiry
                       recruitment_summary legacy_recruitment_open_requisitions appraisal_progress work_anniversaries upcoming_birthdays
                       workforce_gender hr_activity],
    'employee' => %w[
                       legacy_my_profile my_leave_balance legacy_leave_approvals apply_leave my_attendance
                       my_notifications upcoming_events legacy_holidays_upcoming leave_history my_payslips
                       my_expenses my_appraisal my_goals my_documents legacy_training_due
                       legacy_announcements],
    'manager' => %w[
                       team_count team_availability team_leave_approvals team_expense_approvals team_appraisal_tasks
                       team_leave_calendar team_attendance team_performance team_goal_progress team_onboarding
                       team_birthdays team_anniversaries team_activity],
    'finance' => %w[
                       payroll_total payroll_gross payroll_net payroll_deductions payroll_employer
                       reimbursement_pending payroll_status payroll_pending_approvals payslip_status payroll_trend
                       payroll_department_cost expenses_overview payroll_exceptions salary_revisions],
    'executive' => %w[
                       exec_workforce_total exec_turnover exec_retention exec_payroll_cost exec_headcount_trend
                       exec_by_department exec_org_growth exec_salary_trend exec_recruitment exec_performance
                       exec_rating_distribution exec_expense_trend exec_leave_trend],
    'hr_operations' => %w[
                       ops_pending_tasks ops_alerts ops_onboarding ops_offboarding ops_document_completion
                       document_expiry ops_expiring_contracts ops_data_completion ops_holiday_overview ops_policy_acknowledgement],
    'workforce' => %w[
                       wf_utilization wf_open_conflicts wf_team_load wf_overallocated],
    'performance' => %w[
                       perf_active_cycles perf_pending_reviews perf_kpi_achievement appraisal_progress perf_self_assessment
                       perf_manager_review perf_goal_completion perf_rating_distribution perf_department_comparison perf_overdue
                       perf_improvement_plans perf_salary_recommendations],
    'recruitment' => %w[
                       rec_open_positions rec_total_applicants rec_offers_released rec_offers_accepted rec_pipeline
                       rec_time_to_hire rec_interviews rec_tasks rec_hiring_trend rec_sources
                       rec_rejected]
  }.freeze

  # Default card widths of the My dashboard (desktop / tablet columns of the
  # 12 column grid), as the scraped dashboard lays them out.
  DEFAULT_WIDTHS = {
    'legacy_my_profile' => [4, 3], 'my_leave_balance' => [8, 6],
    'legacy_leave_approvals' => [6, 3], 'apply_leave' => [3, 3], 'my_attendance' => [3, 3],
    'my_notifications' => [6, 3], 'upcoming_events' => [6, 3],
    'legacy_holidays_upcoming' => [6, 3], 'leave_history' => [6, 3], 'my_payslips' => [6, 3],
    'my_expenses' => [6, 3], 'my_appraisal' => [6, 3], 'my_goals' => [6, 3],
    'my_documents' => [6, 3], 'legacy_training_due' => [6, 3], 'legacy_announcements' => [6, 3]
  }.freeze

  validates_presence_of :dashboard
  validate :dashboard_is_known

  def dashboard_is_known
    errors.add(:dashboard, 'is not a dashboard') unless self.class.kinds.include?(dashboard.to_s)
  end

  # An administrator builds a dashboard on the Dashboards admin page: a name and
  # the widgets it starts with. The definitions live in the plugin setting
  # `hr_dashboards`, so no schema change is needed.
  SETTING_KEY = 'hr_dashboards'.freeze
  WIDGET_LIBRARY = WIDGETS.values.flatten.uniq.freeze

  def self.custom_definitions
    raw = (::Setting.plugin_redmine_wktime || {})[SETTING_KEY]
    raw = (JSON.parse(raw) rescue []) if raw.is_a?(String)
    Array(raw).select { |entry| entry.is_a?(Hash) && entry['key'].present? }.map do |entry|
      { 'key' => entry['key'].to_s, 'label' => entry['label'].to_s.presence || entry['key'].to_s,
        'widgets' => Array(entry['widgets']).map(&:to_s).select { |w| WIDGET_LIBRARY.include?(w) } }
    end
  end

  def self.custom_keys
    custom_definitions.map { |entry| entry['key'] }
  end

  def self.kinds
    DASHBOARDS + custom_keys
  end

  def self.label_for(kind)
    DASHBOARD_LABELS[kind.to_s] ||
      custom_definitions.detect { |entry| entry['key'] == kind.to_s }.to_h['label'] || kind.to_s
  end

  def self.widgets_for(kind)
    WIDGETS[kind.to_s] || custom_definitions.detect { |entry| entry['key'] == kind.to_s }.to_h['widgets'] || []
  end

  def self.save_custom_dashboard(label, widgets)
    name = label.to_s.strip
    return nil if name.empty?
    key = custom_key_for(name)
    entries = custom_definitions
    entries = entries.reject { |entry| entry['key'] == key }
    entries << { 'key' => key, 'label' => name,
                 'widgets' => Array(widgets).map(&:to_s).select { |w| WIDGET_LIBRARY.include?(w) } }
    setting = (::Setting.plugin_redmine_wktime || {}).merge(SETTING_KEY => entries.to_json)
    ::Setting.plugin_redmine_wktime = setting
    key
  end

  def self.delete_custom_dashboard(key)
    entries = custom_definitions.reject { |entry| entry['key'] == key.to_s }
    ::Setting.plugin_redmine_wktime = (::Setting.plugin_redmine_wktime || {}).merge(SETTING_KEY => entries.to_json)
    where(:dashboard => key.to_s).delete_all
    true
  end

  # "Auditor dashboard" -> auditor_dashboard (letters, digits and underscores only).
  def self.custom_key_for(name)
    text = name.to_s.downcase
    key = +''
    text.each_char do |ch|
      if (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9')
        key << ch
      elsif !key.empty? && !key.end_with?('_')
        key << '_'
      end
    end
    key = key.chomp('_')
    key = 'dashboard' if key.empty?
    key = "custom_#{key}" if DASHBOARDS.include?(key)
    existing = custom_definitions.map { |entry| entry['key'] }
    return key unless existing.include?(key)
    "#{key}_2"
  end

  # The HR roles of a user through their current, non-expired role grants.
  def self.role_ids_for(user)
    return [] if user.nil?
    group_ids = user.groups.map(&:id)
    current = WkHrRoleAssignment.current
    rows = current.where(:user_id => user.id)
    rows = rows.or(current.where(:group_id => group_ids)) if group_ids.any?
    rows.pluck(:role_id).uniq
  end

  # The dashboard an HR role opens first: the first role of the user that has
  # one set. Nothing when no role says so (the caller keeps the hub).
  def self.default_dashboard_for(user)
    role_ids_for(user).each do |role_id|
      kind = WkHrRole.where(:id => role_id).pick(:default_dashboard).to_s
      return kind if kinds.include?(kind)
    end
    nil
  end

  # The stored layout of one dashboard: the user's own, else the default of
  # one of their HR roles, else nothing (the page order applies).
  def self.stored_layout(dashboard, user_id, role_ids)
    own = where(:dashboard => dashboard.to_s, :user_id => user_id).first
    return parse(own.layout) if own

    Array(role_ids).compact.each do |role_id|
      row = where(:dashboard => dashboard.to_s, :role_id => role_id).first
      return parse(row.layout) if row
    end
    nil
  end

  def self.parse(text)
    data = text.is_a?(String) ? parse_strict(text) : text
    data.is_a?(Hash) ? data : {}
  end

  def self.parse_strict(text)
    JSON.parse(text)
  rescue JSON::ParserError
    nil
  end

  # One entry per widget of the dashboard with the order and width at the
  # desktop and tablet breakpoints, so the view can render the saved layout
  # and the dashboard engine can drag cards from where they stand.
  def self.positions(dashboard, layout)
    result = {}
    widgets_for(dashboard).each_with_index do |key, index|
      width = dashboard.to_s == 'employee' ? (DEFAULT_WIDTHS[key] || [6, 6]) : [6, 6]
      result[key] = { 'd_order' => index, 't_order' => index, 'd_width' => width[0], 't_width' => width[1] }
    end
    stored = parse(layout)
    [['desktop', 'd_order', 'd_width'], ['tablet', 't_order', 't_width']].each do |slot, order_key, width_key|
      Array(stored[slot]).each_with_index do |card, index|
        next unless card.is_a?(Hash)
        entry = result[card['w'].to_s]
        next if entry.nil?
        entry[order_key] = index
        entry[width_key] = card['s'].to_i
      end
    end
    result
  end

  # Saves the posted layout for a user or for a role. Only the cards of that
  # dashboard are kept, with widths clamped to the 12 column grid.
  def self.save_layout(dashboard, layout_json, user_id: nil, role_id: nil)
    kind = dashboard.to_s
    allowed = widgets_for(kind)
    return nil if allowed.empty? && !WIDGETS.key?(kind)
    posted = layout_json.is_a?(String) ? parse_strict(layout_json) : layout_json
    return nil unless posted.is_a?(Hash)
    clean = {}
    ['desktop', 'tablet'].each do |slot|
      clean[slot] = Array(posted[slot]).filter_map do |card|
        next unless card.is_a?(Hash)
        key = card['w'].to_s
        next unless allowed.include?(key)
        width = card['s'].to_i
        width = 6 if width < 1 || width > 12
        { 'w' => key, 's' => width }
      end
    end
    row = where(:dashboard => kind, :user_id => user_id, :role_id => role_id).first
    row ||= new(:dashboard => kind, :user_id => user_id, :role_id => role_id)
    row.layout = clean.to_json
    row.save
    row
  end

  def self.reset_layout(dashboard, user_id: nil, role_id: nil)
    where(:dashboard => dashboard.to_s, :user_id => user_id, :role_id => role_id).delete_all
  end

  # The cards a saved layout shows, in order; nil when there is no saved
  # layout (every card of the dashboard shows).
  def self.visible_keys(dashboard, layout)
    cards = parse(layout)['desktop']
    return nil if cards.blank?
    cards.map { |card| card['w'].to_s }.reject(&:empty?)
  end

  # Adds a card to the layout or takes it out, keeping the saved order and
  # widths of the others. A missing card is appended at the end.
  def self.toggle_card(dashboard, layout, widget, add)
    allowed = widgets_for(dashboard)
    return nil unless allowed.include?(widget.to_s)
    existing = parse(layout)['desktop'] || []
    cards = existing.select { |card| card.is_a?(Hash) && allowed.include?(card['w'].to_s) }
    present = cards.any? { |card| card['w'].to_s == widget.to_s }
    if add
      cards << { 'w' => widget.to_s, 's' => 6 } unless present
    else
      cards = cards.reject { |card| card['w'].to_s == widget.to_s }
      # A layout saved before the widget library existed lists every card, so
      # removing one has to name the rest explicitly.
      cards = allowed.reject { |key| key == widget.to_s }.map { |key| { 'w' => key, 's' => 6 } } if existing.blank?
    end
    { 'desktop' => cards, 'tablet' => cards.map { |card| { 'w' => card['w'], 's' => [card['s'].to_i, 6].min } } }
  end

  def self.role_default_layout(role_id, dashboard)
    row = where(:role_id => role_id, :dashboard => dashboard.to_s).first
    row.nil? ? nil : parse(row.layout)
  end
end
