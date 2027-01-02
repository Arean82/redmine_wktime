class WkleaveadminController < WkbaseController
  menu_item :wkhradmin
  include WktimeHelper
  helper WkleaverequestHelper

  before_action :require_login
  before_action :check_leave_admin_perm

  # Leave setup landing page: always renders the unified Leave types view.
  def index
    types
    render :types
  end

  # ---- Leave types (backed by Redmine issues + wk_settings leave_settings) ----
  def types
    @leave_types = load_leave_types
    @leave_pipe_map = parse_leave_settings_map
    @issues = Issue.order(:subject).limit(500).to_a
  end

  def type_edit
    @issue_id = params[:id]
    @issue = Issue.find_by(:id => @issue_id)
    @setting = WkLeaveTypeSetting.for(@issue_id.to_i)
    @leave_pipe_map = parse_leave_settings_map
    @leave_pipe = @leave_pipe_map[@issue_id.to_i] || default_leave_pipe
    @setting.code = @leave_pipe[:short_name] if @leave_pipe[:short_name].present?
    @projects = Project.where("#{Project.table_name}.status not in(#{Project::STATUS_CLOSED},#{Project::STATUS_ARCHIVED})").order(:name).to_a
    @selected_project_id = @issue&.project_id || @projects.first&.id
    @issues = if @selected_project_id.present?
                Issue.where(:project_id => @selected_project_id).order(:subject).limit(500).to_a
              else
                Issue.order(:subject).limit(500).to_a
              end
    @issues << @issue if @issue.present? && !@issues.any? { |i| i.id == @issue.id }
  end

  def type_save
    lt_params = params[:leave_type] || {}
    issue_id = lt_params[:issue_id].to_i
    issue = Issue.find_by(:id => issue_id)
    if issue.nil?
      flash[:error] = l(:notice_not_authorized)
      redirect_to action: 'types'
      return
    end

    accrual = lt_params[:accrual].to_s.strip
    accrual_after = lt_params[:accrual_after].to_s.strip
    accrual_multiplier = lt_params[:accrual_multiplier].to_s.strip
    accrual_multiplier = '1' if accrual_multiplier.blank?
    reset_month = lt_params[:reset_month].to_s.strip
    reset_month = '0' if reset_month.blank?
    numeric_errors = []
    numeric_errors << "#{l(:label_wk_leave_accrual)} #{l('activerecord.errors.messages.invalid')}" if accrual.present? && Float(accrual, exception: false).nil?
    numeric_errors << "#{l(:label_wk_leave_accrual_after)} #{l('activerecord.errors.messages.invalid')}" if accrual_after.present? && Float(accrual_after, exception: false).nil?
    numeric_errors << "#{l(:label_accrual_multiplier)} #{l('activerecord.errors.messages.invalid')}" if Float(accrual_multiplier, exception: false).nil?
    if numeric_errors.any?
      flash[:error] = numeric_errors.join('<br>')
      redirect_to action: 'type_edit', id: issue_id
      return
    end

    setting = WkLeaveTypeSetting.find_or_initialize_by(:issue_id => issue_id)
    setting.code = lt_params[:code].to_s.strip
    setting.color = lt_params[:color].presence
    setting.min_notice_days = lt_params[:min_notice_days]
    setting.max_consecutive_days = lt_params[:max_consecutive_days]
    setting.sort_order = lt_params[:sort_order]
    setting.status = lt_params[:status].presence || 'active'
    %w[is_paid tracks_balance allow_half_day sensitive requires_reason count_non_working_days allow_self_cancel_approved].each do |flag|
      setting.send("#{flag}=", lt_params[flag].to_s == '1')
    end

    if setting.save
      upsert_leave_setting_entry(
        issue_id,
        :accrual => accrual,
        :accrual_after => accrual_after,
        :reset_month => reset_month,
        :short_name => setting.code.to_s,
        :accrual_multiplier => accrual_multiplier
      )
      flash[:notice] = l(:notice_successful_update)
      redirect_to action: 'types'
    else
      flash[:error] = setting.errors.full_messages.join("<br>")
      redirect_to action: 'type_edit', id: issue_id
    end
  end

  def type_destroy
    issue_id = params[:id].to_i
    if WkLeaveReq.where(:leave_type_id => issue_id).exists?
      flash[:error] = l(:error_wk_leave_type_in_use)
    else
      remove_leave_type(issue_id)
      WkLeaveTypeSetting.where(:issue_id => issue_id).delete_all
      flash[:notice] = l(:notice_successful_delete)
    end
    redirect_to action: 'types'
  end

  # ---- Policies ----
  def policies
    @policies = WkLeavePolicy.includes(:leave_type).ordered.to_a
    @leave_types = load_leave_types
    @policies_by_type = @leave_types.map do |lt|
      [lt[:issue], @policies.select { |p| p.leave_type_id.to_i == lt[:issue].id }]
    end
    unassigned = @policies.select { |p| p.leave_type_id.blank? }
    @policies_by_type << [nil, unassigned] if unassigned.any?
  end

  def policy_edit
    @policy = params[:id].present? ? WkLeavePolicy.find_by(:id => params[:id]) : WkLeavePolicy.new
    if @policy.nil?
      render_403
      return
    end
    load_policy_options
  end

  def policy_save
    policy = params[:id].present? ? WkLeavePolicy.find_by(:id => params[:id]) : WkLeavePolicy.new
    if policy.nil?
      render_403
      return
    end
    policy.assign_attributes(policy_params)
    policy.created_by_user_id = User.current.id if policy.new_record?
    if policy.save
      flash[:notice] = l(:notice_successful_update)
      redirect_to action: 'policies'
    else
      flash[:error] = policy.errors.full_messages.join("<br>")
      redirect_to action: 'policy_edit', id: policy.id
    end
  end

  def policy_destroy
    policy = WkLeavePolicy.find_by(:id => params[:id])
    policy&.destroy
    flash[:notice] = l(:notice_successful_delete)
    redirect_to action: 'policies'
  end

  # ---- Approval flows ----
  def flows
    @flows = WkLeaveFlow.includes(:steps).order(:priority => :asc, :id => :asc).to_a
  end

  def flow_edit
    @flow = params[:id].present? ? WkLeaveFlow.find_by(:id => params[:id]) : WkLeaveFlow.new
    if @flow.nil?
      render_403
      return
    end
    @flow.steps.build if @flow.steps.empty?
    load_flow_options
  end

  def flow_save
    flow = params[:id].present? ? WkLeaveFlow.find_by(:id => params[:id]) : WkLeaveFlow.new
    if flow.nil?
      render_403
      return
    end
    flow.name = params[:flow][:name]
    flow.purpose = params[:flow][:purpose].presence || 'request'
    flow.priority = params[:flow][:priority]
    flow.status = params[:flow][:status].presence || 'active'
    flow.leave_type_ids = Array(params[:conditions].try(:[], :leave_type_ids)).reject(&:blank?).join(',')
    flow.min_days = params[:conditions].try(:[], :min_days).presence
    flow.allow_self_approval = params[:flow][:allow_self_approval].to_s == '1'

    if flow.save
      save_flow_steps(flow)
      flash[:notice] = l(:notice_successful_update)
      redirect_to action: 'flows'
    else
      flash[:error] = flow.errors.full_messages.join("<br>")
      redirect_to action: 'flow_edit', id: flow.id
    end
  end

  def flow_destroy
    flow = WkLeaveFlow.find_by(:id => params[:id])
    flow&.destroy
    flash[:notice] = l(:notice_successful_delete)
    redirect_to action: 'flows'
  end

  # ---- Working calendars ----
  def calendars
    @calendars = WkLeaveCalendar.order(:name).to_a
  end

  def calendar_edit
    @calendar = params[:id].present? ? WkLeaveCalendar.find_by(:id => params[:id]) : WkLeaveCalendar.new
    if @calendar.nil?
      render_403
      return
    end
    @locations = WkLocation.order(:name).to_a
  end

  def calendar_save
    calendar = params[:id].present? ? WkLeaveCalendar.find_by(:id => params[:id]) : WkLeaveCalendar.new
    if calendar.nil?
      render_403
      return
    end
    calendar.name = params[:calendar][:name]
    calendar.hours_per_day = params[:calendar][:hours_per_day].presence
    calendar.working_days = Array(params[:calendar][:working_days]).reject(&:blank?).join(',')
    calendar.location_ids = Array(params[:calendar][:location_ids]).reject(&:blank?).join(',')
    calendar.active = params[:calendar][:active].to_s == '1'
    if calendar.save
      flash[:notice] = l(:notice_successful_update)
      redirect_to action: 'calendars'
    else
      flash[:error] = calendar.errors.full_messages.join("<br>")
      redirect_to action: 'calendar_edit', id: calendar.id
    end
  end

  def calendar_destroy
    WkLeaveCalendar.find_by(:id => params[:id])&.destroy
    flash[:notice] = l(:notice_successful_delete)
    redirect_to action: 'calendars'
  end

  # ---- Balances ----
  def balances
    @department_id = params[:department_id].presence
    @on_date = params[:on_date].presence
    @search = params[:search].presence

    employees = User.active.order(:firstname, :lastname)
    if @department_id.present?
      employees = employees.where(:id => WkUser.where(:department_id => @department_id).pluck(:user_id))
    end
    if @search.present?
      needle = @search.to_s.downcase
      ids = employees.to_a.select { |u| u.name.to_s.downcase.include?(needle) }.map(&:id)
      employees = employees.where(:id => ids)
    end
    @employees = employees.to_a
    @leave_types = load_leave_types

    scope = WkUserLeave.where(:user_id => @employees.map(&:id))
    scope = scope.where('accrual_on <= ?', @on_date) if @on_date.present?
    latest = scope.group(:user_id, :issue_id).maximum(:accrual_on)
    @balance_map = {}
    scope.where(:accrual_on => latest.values).each do |ul|
      @balance_map[[ul.user_id, ul.issue_id]] = ul.balance.to_f + ul.accrual.to_f - ul.used.to_f
    end
  end

  # The scrap keys the balance page by the balance row id.
  def balance_show
    row = WkUserLeave.find_by(:id => params[:id])
    if row.nil?
      render_404
      return
    end
    params[:user_id] = row.user_id
    params[:leave_type_id] = row.issue_id
    balance_detail
    render :action => 'balance_detail' unless performed?
  end

  def balance_detail
    @user = User.find_by(:id => params[:user_id])
    @leave_type = Issue.find_by(:id => params[:leave_type_id])
    if @user.nil? || @leave_type.nil?
      render_403
      return
    end
    @year = params[:year].presence || Date.current.year.to_s
    year = @year.to_i
    year = Date.current.year if year < 1900 || year > 2200

    entries = WkLeaveLedgerEntry.for_pair(@user.id, @leave_type.id).where(:entry_date => Date.new(year, 1, 1)..Date.new(year, 12, 31)).chronological.to_a
    taken = WkLeaveReq.get_all.where(:user_id => @user.id, :leave_type_id => @leave_type.id, :wk_statuses => { :status => 'A' })
                         .where('wk_leave_reqs.start_date >= ? AND wk_leave_reqs.start_date <= ?', Date.new(year, 1, 1), Date.new(year, 12, 31))
                         .order(:start_date => :asc).to_a

    @ledger = []
    entries.each do |e|
      @ledger << { :date => e.entry_date, :type => e.type_label, :note => e.note, :days => e.days.to_f, :by => e.created_by&.name }
    end
    taken.each do |r|
      days = WkLeaveRule.request_days(r)
      approver = r.wkstatus.detect { |st| st.status == 'A' }
      by = approver&.status_by_id.present? ? User.where(:id => approver.status_by_id).pluck(:firstname, :lastname).map { |f, l| "#{f} #{l}" }.first : nil
      @ledger << { :date => r.start_date.to_date, :type => 'Leave taken', :note => "#{l(:label_leave_request)} #{r.startDate} - #{r.endDate}",
                   :days => -days, :by => by }
    end
    @ledger.sort_by! { |row| row[:date] }

    pending = WkLeaveReq.get_all.where(:user_id => @user.id, :leave_type_id => @leave_type.id, :wk_statuses => { :status => 'S' })
                        .where('wk_leave_reqs.start_date >= ? AND wk_leave_reqs.start_date <= ?', Date.new(year, 1, 1), Date.new(year, 12, 31)).to_a
    @pending_days = pending.sum { |r| WkLeaveRule.request_days(r) }

    @summary = WkLeaveLedgerEntry.summary(@user.id, @leave_type.id, Date.new(year, 12, 31))
    @summary[:used] = taken.sum { |r| WkLeaveRule.request_days(r) }
    has_opening = entries.any? { |e| e.entry_type == 'opening' }
    unless has_opening
      ul = WkUserLeave.where(:user_id => @user.id, :issue_id => @leave_type.id).order(:accrual_on => :desc).first
      if ul.present?
        opening = ul.balance.to_f + ul.accrual.to_f
        @summary[:entitled] += opening
        @summary[:used] = ul.used.to_f if taken.empty? && entries.empty?
        if opening > 0
          @ledger << { :date => ul.accrual_on.to_date, :type => l(:label_wk_opening_balance), :note => 'Balance snapshot', :days => opening, :by => nil }
        end
      end
    end
    @ledger.sort_by! { |row| row[:date] }
    @summary[:balance] = @summary[:entitled] + @summary[:adjusted] + @summary[:carried] - @summary[:used]
    @summary[:available] = @summary[:balance] - @pending_days
    @policy = WkLeaveRule.policy_for(@user.id, @leave_type.id, Date.current)

    @leave_types = load_leave_types.map { |lt| [lt[:issue].subject, lt[:issue].id] }
  end

  def generate_accruals
    year = (params[:year].presence || Date.current.year).to_i
    result = WkLeaveAccrualGenerator.new(year).run
    flash[:notice] = l(:notice_wk_accruals_generated, :year => year, :ledger => result[:ledger_entries], :balances => result[:balances])
    redirect_to action: 'balances', on_date: Date.new(year, 12, 31)
  end

  def balance_adjust
    user = User.find_by(:id => params[:employee_id])
    if user.nil? || params[:leave_type_id].blank?
      flash[:error] = l(:notice_not_authorized)
      redirect_to action: 'balances'
      return
    end

    kind = params[:kind].presence || 'adjustment'
    entry = WkLeaveLedgerEntry.new
    entry.user_id = user.id
    entry.leave_type_id = params[:leave_type_id]
    entry.entry_type = kind == 'opening' ? 'opening' : 'adjustment'
    entry.days = params[:amount].to_f
    entry.entry_date = params[:date].presence || Date.current
    entry.note = params[:reason]
    entry.created_by_user_id = User.current.id

    if entry.save
      flash[:notice] = l(:notice_successful_update)
      redirect_to action: 'balance_detail', user_id: user.id, leave_type_id: params[:leave_type_id], year: entry.entry_date.to_date.year
    else
      flash[:error] = entry.errors.full_messages.join('<br>')
      redirect_to action: 'balance_detail', user_id: user.id, leave_type_id: params[:leave_type_id]
    end
  end

  private

  def check_leave_admin_perm
    render_403 unless validateERPPermission('A_ATTEND') || validateERPPermission('A_EMP')
  end

  def leave_settings_value
    WkSetting.where(:name => 'leave_settings').pluck(:value).first
  end

  def leave_type_issue_ids
    raw = leave_settings_value
    return [] if raw.blank?
    JSON.parse(raw).map { |entry| entry.to_s.split('|').first.to_i }.reject { |id| id <= 0 }
  rescue JSON::ParserError
    []
  end

  def add_leave_type(issue_id)
    ids = leave_type_issue_ids
    return if ids.include?(issue_id)
    ids << issue_id
    write_leave_settings(ids)
  end

  def remove_leave_type(issue_id)
    ids = leave_type_issue_ids - [issue_id]
    write_leave_settings(ids)
  end

  def default_leave_pipe
    { :accrual => '', :accrual_after => '', :reset_month => '0', :short_name => '', :accrual_multiplier => '1' }
  end

  def parse_leave_settings_map
    raw = leave_settings_value
    return {} if raw.blank?
    entries = JSON.parse(raw) rescue []
    entries.each_with_object({}) do |entry, map|
      parts = entry.to_s.split('|')
      eid = parts[0].to_i
      next if eid <= 0
      map[eid] = {
        :accrual => parts[1].to_s,
        :accrual_after => parts[2].to_s,
        :reset_month => parts[3].presence || '0',
        :short_name => parts[4].to_s,
        :accrual_multiplier => parts[5].presence || '1'
      }
    end
  end

  def upsert_leave_setting_entry(issue_id, fields)
    raw = leave_settings_value
    entries = raw.present? ? (JSON.parse(raw) rescue []) : []
    pipe_entry = [
      issue_id,
      fields[:accrual].to_s,
      fields[:accrual_after].to_s,
      fields[:reset_month].presence || '0',
      fields[:short_name].to_s,
      fields[:accrual_multiplier].presence || '1'
    ].join('|')
    idx = entries.index { |entry| entry.to_s.split('|').first.to_i == issue_id.to_i }
    if idx.nil?
      entries << pipe_entry
    else
      entries[idx] = pipe_entry
    end
    setting = WkSetting.where(:name => 'leave_settings').first || WkSetting.new(:name => 'leave_settings')
    setting.value = entries.to_json
    setting.save
  end

  def write_leave_settings(ids)
    existing = {}
    raw = leave_settings_value
    if raw.present?
      (JSON.parse(raw) rescue []).each do |entry|
        eid = entry.to_s.split('|').first.to_i
        existing[eid] = entry.to_s if eid > 0
      end
    end
    setting = WkSetting.where(:name => 'leave_settings').first || WkSetting.new(:name => 'leave_settings')
    setting.value = ids.map { |id| existing[id] || "#{id}||0|1||1" }.to_json
    setting.save
  end

  def load_leave_types
    ids = leave_type_issue_ids
    issues = Issue.where(:id => ids).order(:subject).to_a
    settings = WkLeaveTypeSetting.where(:issue_id => ids).index_by(&:issue_id)
    issues.map { |issue| { :issue => issue, :setting => settings[issue.id] || WkLeaveTypeSetting.new(:issue_id => issue.id) } }
  end

  def load_policy_options
    @leave_types = load_leave_types.map { |lt| [lt[:issue].subject, lt[:issue].id] }
    @employment_types = WkUser::EMPLOYMENT_TYPES.map { |t| [l("label_wk_employment_type_#{t}"), t] }
    @locations = WkLocation.order(:name).pluck(:name, :id)
    @departments = WkCrmEnumeration.where(:enum_type => 'DP').order(:name).pluck(:name, :id)
  end

  def load_flow_options
    @leave_types = load_leave_types.map { |lt| [lt[:issue].subject, lt[:issue].id] }
    @roles = Role.givable.order(:name).pluck(:name, :id)
    @users = User.active.order(:firstname, :lastname).pluck(:firstname, :lastname, :id).map { |f, l, id| ["#{f} #{l}", id] }
  end

  def policy_params
    p = params[:policy] || {}
    {
      :name => p[:name],
      :leave_type_id => p[:leave_type_id].presence,
      :effective_from => p[:effective_from].presence,
      :effective_to => p[:effective_to].presence,
      :priority => p[:priority].presence || 0,
      :entitlement_days => p[:entitlement_days].presence,
      :accrual_method => p[:accrual_method].presence || 'annual',
      :proration => p[:proration].presence || 'none',
      :year_start_month => p[:year_start_month].presence || 1,
      :carry_forward_max => p[:carry_forward_max].presence,
      :carry_forward_expiry_months => p[:carry_forward_expiry_months].presence,
      :max_balance => p[:max_balance].presence,
      :allow_negative => p[:allow_negative].to_s == '1',
      :negative_limit => p[:negative_limit].presence,
      :employment_types => Array(params[:eligibility].try(:[], :employment_types)).reject(&:blank?).join(','),
      :location_ids => Array(params[:eligibility].try(:[], :location_ids)).reject(&:blank?).join(','),
      :department_ids => Array(params[:eligibility].try(:[], :department_ids)).reject(&:blank?).join(','),
      :min_service_days => params[:eligibility].try(:[], :min_service_days).presence
    }
  end

  def save_flow_steps(flow)
    raw = params[:steps]
    return if raw.blank?
    flow.steps.destroy_all
    raw.values.sort_by { |s| s[:position].to_i }.each_with_index do |s, idx|
      next if s[:approver_kind].blank?
      flow.steps.create(
        :position => idx + 1,
        :approver_kind => s[:approver_kind],
        :role_id => s[:role_id].presence,
        :user_id => s[:user_id].presence,
        :decision_rule => s[:decision_rule].presence || 'any',
        :escalate_after_hours => s[:escalate_after_hours].presence,
        :escalate_to_kind => s[:escalate_to_kind].presence,
        :escalate_role_id => s[:escalate_role_id].presence,
        :escalate_user_id => s[:escalate_user_id].presence
      )
    end
  end
end
