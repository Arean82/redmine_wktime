# ERPmine - ERP for service industry
# Copyright (C) 2011-  Adhi software pvt ltd
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program; if not, write to the Free Software
# Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA  02110-1301, USA.

class WkleaverequestController < WkbaseController
  menu_item :wkattendance
  include WkleaverequestHelper
	include WkpayrollHelper
  include WksurveyHelper
  accept_api_auth :index, :edit, :save, :get_leave_options

  def index
    sort_init [["start_date", "desc"], ["submitted_date", "asc"]]
		sort_update "user_name" => "CONCAT(users.firstname, users.lastname)",
                "leave_type" => "issues.subject",
                "start_date" => "start_date",
                "end_date" => "end_date",
                "submitted_date" => "created_at",
                "status" => "wk_statuses.status"
    set_filter_session
    session[controller_name][:period] = 'all' if session[controller_name][:period].blank? && session[controller_name][:period_type].blank?
    getUsersAndGroups
    retrieve_date_range
    entries = WkLeaveReq.get_all
    entries = entries.leaveReqSupervisor if isSupervisor && !validateERPPermission("A_ATTEND")
    entries = entries.leaveReqUser unless isSupervisor || validateERPPermission("A_ATTEND")

    entries = entries.leaveType(session[controller_name][:leave_type]) if session[controller_name].try(:[], :leave_type).present?
    entries = entries.userGroup(session[controller_name][:group_id]) if session[controller_name].try(:[], :group_id).present? && session[controller_name].try(:[], :group_id) != "0"
    entries = entries.groupUser(session[controller_name][:user_id]) if session[controller_name].try(:[], :user_id).present? && session[controller_name].try(:[], :user_id) != "0"
    entries = entries.leaveReqStatus(session[controller_name][:lveStatus]) if session[controller_name].try(:[], :lveStatus).present?
    entries = entries.dateFilter(@from, @to) if !@from.blank? && !@to.blank?
    submitted_from = parse_leave_request_date(session[controller_name].try(:[], :submitted_from))
    submitted_to = parse_leave_request_date(session[controller_name].try(:[], :submitted_to))
    if submitted_from
      from_time = WkLeaveReq.date_for_user_time_zone(submitted_from.year, submitted_from.month, submitted_from.day)
      entries = entries.where("wk_leave_reqs.created_at >= ?", from_time.beginning_of_day)
    end
    if submitted_to
      to_time = WkLeaveReq.date_for_user_time_zone(submitted_to.year, submitted_to.month, submitted_to.day)
      entries = entries.where("wk_leave_reqs.created_at <= ?", to_time.end_of_day)
    end
    entries = entries.reorder(sort_clause)
    @leave_count = entries.length
    @leave_pages = Paginator.new @leave_count, per_page_option, params["page"]

		respond_to do |format|
			format.html do
        @leaveReqEntires = entries.limit(@leave_pages.per_page).offset(@leave_pages.offset).to_a
			  render :layout => !request.xhr?
      end
			format.api do
        @leaveReqEntires = entries
      end
      format.csv do
        headers = {user: l(:field_user), type: l(:label_leave_type), startDate: l(:label_start_date), endDate: l(:label_end_date), date: l(:label_submitted_date), status: l(:field_status) }
        data = entries.map{|e| {user: e.user_name, type: e.leave_type&.subject, startDate: e.startDate, endDate: e.endDate, date: e.created_at&.to_date, status: getLeaveStatus[e&.status]}}
        send_data(csv_export(headers: headers, data: data), type: "text/csv; header=present", filename: "leaverequest.csv")
      end
		end
  end

  def my_leave
    @leave_year_start = Date.current.beginning_of_year
    @leave_year_end = Date.current.end_of_year
    @status_filter = params[:status].presence
    @leave_type_filter = params[:leave_type_id].presence
    @balances = WkUserLeave.leaveCounts.to_a
    req_scope = WkLeaveReq.get_all.leaveReqUser.order("wk_leave_reqs.start_date DESC")
    req_scope = req_scope.where(:leave_type_id => @leave_type_filter) if @leave_type_filter.present?
    req_scope = req_scope.leaveReqStatus(@status_filter) if @status_filter.present?
    @my_requests = req_scope.limit(50).to_a
    @pending_by_type = Hash.new(0.0)
    pending_scope = WkLeaveReq.get_all.leaveReqUser.leaveReqStatus('S').dateFilter(@leave_year_start, @leave_year_end)
    pending_scope.to_a.each do |r|
      @pending_by_type[r.leave_type_id.to_i] += WkLeaveRule.request_days(r).to_f
    end
  end

  def ledger
    @user = User.current
    @leave_type = Issue.find_by(:id => params[:leave_type_id])
    if @leave_type.nil?
      render_404
      return
    end
    @year = (params[:year].presence || Date.current.year).to_s
    year = @year.to_i
    year = Date.current.year if year < 1900 || year > 2200

    entries = WkLeaveLedgerEntry.for_pair(@user.id, @leave_type.id)
                                 .where(:entry_date => Date.new(year, 1, 1)..Date.new(year, 12, 31))
                                 .chronological.to_a
    taken = WkLeaveReq.get_all.where(:user_id => @user.id, :leave_type_id => @leave_type.id, :wk_statuses => { :status => 'A' })
                      .where('wk_leave_reqs.start_date >= ? AND wk_leave_reqs.start_date <= ?', Date.new(year, 1, 1).beginning_of_day, Date.new(year, 12, 31).end_of_day)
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

    pending = WkLeaveReq.get_all.where(:user_id => @user.id, :leave_type_id => @leave_type.id, :wk_statuses => { :status => 'S' })
                        .where('wk_leave_reqs.start_date >= ? AND wk_leave_reqs.start_date <= ?', Date.new(year, 1, 1).beginning_of_day, Date.new(year, 12, 31).end_of_day).to_a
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
  end

  def calendar
    @month = params[:month].presence || Date.current.strftime('%Y-%m')
    parts = @month.to_s.split('-')
    @year = parts[0].to_i
    @mon = parts[1].to_i
    if @year < 1900 || @mon < 1 || @mon > 12
      @month = Date.current.strftime('%Y-%m')
      @year = Date.current.year
      @mon = Date.current.month
    end
    @start_date = Date.new(@year, @mon, 1)
    @end_date = @start_date.end_of_month
    @days = (@start_date..@end_date).to_a

    @departments = WkCrmEnumeration.where(:enum_type => 'DP').order(:name).to_a
    @department_options = department_options_with_depth
    @department_id = params[:department_id].presence

    employees = User.active.order(:firstname, :lastname)
    if @department_id.present?
      employees = employees.where(:id => WkUser.where(:department_id => @department_id).pluck(:user_id))
    end
    @employees = employees.to_a

    @leave_map = {}
    return if @employees.empty?

    requests = WkLeaveReq.get_all
                        .where(:user_id => @employees.map(&:id))
                        .where.not(:wk_statuses => { :status => 'C' })
                        .where('wk_leave_reqs.start_date <= ? AND wk_leave_reqs.end_date >= ?', @end_date.end_of_day, @start_date.beginning_of_day)
    requests.each do |r|
      from = r.start_date.to_date > @start_date ? r.start_date.to_date : @start_date
      to = r.end_date.to_date < @end_date ? r.end_date.to_date : @end_date
      (from..to).each { |d| @leave_map[[r.user_id, d]] = r }
    end
  end

  # Department select options of the calendar filter: every department with its
  # depth shown as leading em dashes, parents before their children.
  def department_options_with_depth
    rows = WkCrmEnumeration.where(:enum_type => 'DP').order(:name).pluck(:id, :name, :department_id)
    children = rows.group_by { |_id, _name, parent| parent }
    options = []
    walk = lambda do |parent_id, depth|
      (children[parent_id] || []).each do |id, name, _parent|
        label = depth.zero? ? name : "#{('— ' * depth).strip} #{name}"
        options << [label, id]
        walk.call(id, depth + 1)
      end
    end
    walk.call(nil, 0)
    orphan_ids = rows.map(&:first) - options.map(&:last)
    orphan_ids.each { |id| row = rows.find { |r| r.first == id }; options << [row[1], id] }
    options
  end

  def approvals
    @approval_steps = {}
    WkLeaveApproval.where(:state => 'pending').includes(:step).find_each do |a|
      next unless a.candidate_ids.include?(User.current.id)
      hours = a.step&.escalate_after_hours
      @approval_steps[a.leave_req_id] = { :step => a.position,
                                          :due_at => (hours.present? ? a.created_at + hours.to_i.hours : nil) }
    end
    base = WkLeaveReq.get_all.leaveReqStatus('S')
    @recent_decisions = WkLeaveApprovalDecision.where(:user_id => User.current.id)
                                               .order(:decided_at => :desc).limit(20).to_a
    engine_ids = @approval_steps.keys
    engine_entries = engine_ids.any? ? base.where(:id => engine_ids).order("wk_leave_reqs.start_date ASC").to_a : []

    if validateERPPermission("A_ATTEND")
      @approval_entries = base.order("wk_leave_reqs.start_date ASC").to_a
      return
    end

    delegations = WkLeaveDelegation.current.where(:deputy_id => User.current.id).to_a
    if delegations.any? { |d| d.scope == 'all' }
      @approval_entries = base.order("wk_leave_reqs.start_date ASC").to_a
      return
    end

    user_ids = User.where(:parent_id => User.current.id).pluck(:id)
    delegated_ids = delegations.map(&:approver_id)
    user_ids += User.where(:parent_id => delegated_ids).pluck(:id) if delegated_ids.any?
    supervised = base.where(:user_id => user_ids).order("wk_leave_reqs.start_date ASC").to_a
    @approval_entries = (supervised + engine_entries).uniq { |r| r.id }
  end

  # Hours already booked for the employee on the days the request covers.
  def leave_conflict_hours(entry)
    from = entry.startDate
    to = entry.endDate
    return 0.0 if from.nil? || to.nil? || to < from
    dates = (from..to).to_a
    list = WkPlannerCapacity.entries(from, to, :user_id => entry.user_id)
    list.sum { |e| dates.sum { |d| WkPlannerCapacity.hours_on(e, d) } }.round(2)
  end
  helper_method :leave_conflict_hours

  def delegations
    @q = params[:q].to_s.strip
    @scope_filter = params[:scope].presence
    scope = WkLeaveDelegation.includes(:approver, :deputy).order(:starts_on => :desc)
    scope = scope.where('approver_id = ? OR deputy_id = ?', User.current.id, User.current.id) unless validateERPPermission('A_ATTEND')
    scope = scope.where(:scope => @scope_filter) if @scope_filter.present?
    @delegations = scope.to_a
    if @q.present?
      needle = @q.downcase
      @delegations = @delegations.select { |d| d.approver&.name.to_s.downcase.include?(needle) || d.deputy&.name.to_s.downcase.include?(needle) || d.reason.to_s.downcase.include?(needle) }
    end
    @delegation = WkLeaveDelegation.new
    @deputies = User.active.where.not(:id => User.current.id).order(:firstname, :lastname).to_a
    @approvers = validateERPPermission('A_ATTEND') ? User.active.order(:firstname, :lastname).to_a : [User.current]
  end

  def delegation_save
    del_params = params[:delegation] || {}
    delegation = WkLeaveDelegation.new
    delegation.approver_id = validateERPPermission('A_ATTEND') ? del_params[:approver_id].presence || User.current.id : User.current.id
    delegation.deputy_id = del_params[:deputy_id]
    delegation.starts_on = del_params[:starts_on].presence
    delegation.ends_on = del_params[:ends_on].presence
    delegation.scope = del_params[:scope].presence || 'all'
    delegation.reason = del_params[:reason]
    delegation.created_by_user_id = User.current.id
    if delegation.save
      flash[:notice] = l(:notice_successful_update)
    else
      flash[:error] = delegation.errors.full_messages.join("<br>")
    end
    redirect_to action: 'delegations'
  end

  def delegation_destroy
    delegation = WkLeaveDelegation.find_by(:id => params[:id])
    if delegation.nil? || (!validateERPPermission('A_ATTEND') && delegation.approver_id != User.current.id)
      render_403
      return
    end
    delegation.destroy
    flash[:notice] = l(:notice_successful_delete)
    redirect_to action: 'delegations'
  end

  # The scrap's Request Leave page: the edit form with no record loaded.
  def new
    @leaveReqEntry = nil
    @leaveReqStatus = ""
    @readonly = false
    respond_to do |format|
      format.html { render :action => 'edit', :layout => !request.xhr? }
      format.api { render :action => 'edit' }
    end
  end

  def edit
    if params[:id].present?
      @leaveReqEntry = WkLeaveReq.getEntry(params[:id])
    else
      @leaveReqEntry = nil
    end
    isCurrentUser = @leaveReqEntry.blank? || @leaveReqEntry.user_id == User.current.id
    @leaveReqStatus = @leaveReqEntry.present? ? @leaveReqEntry.try(:status) : ""
    @readonly = ["C", "A", "S"].include?(@leaveReqStatus) || (!isCurrentUser && ["N", "R"].include?(@leaveReqStatus))
    respond_to do |format|
			format.html {
			  render :layout => !request.xhr?
			}
			format.api
		end
  end

  def show
    @leaveReqEntry = WkLeaveReq.getEntry(params[:id])
    if @leaveReqEntry.nil?
      render_404
      return
    end
    unless can_view_leave_req?(@leaveReqEntry)
      render_403
      return
    end
    @statuses = @leaveReqEntry.wkstatus.order(:status_date => :asc, :id => :asc).to_a
    @day_rows = leave_day_rows(@leaveReqEntry)
    @days_count = WkLeaveRule.request_days(@leaveReqEntry)
  end

  def cancel
    leave_req = WkLeaveReq.getEntry(params[:id])
    if leave_req.nil? || leave_req.user_id != User.current.id
      render_403
      return
    end

    approved = leave_req.try(:status) == 'A'
    if approved && !wk_leave_self_cancel_allowed?(leave_req)
      flash[:error] = l(:error_wk_leave_cannot_self_cancel)
      redirect_to action: 'show', id: leave_req.id
      return
    end

    leave_req.cancel_reason = params[:cancel_reason]
    leave_req.wkstatus_attributes = [{ :status_for_type => 'WkLeaveReq', :status => 'C',
                                       :status_date => Time.now, :status_by_id => User.current.id }]
    if leave_req.save
      flash[:notice] = l(:notice_wk_leave_cancelled)
    else
      flash[:error] = leave_req.errors.full_messages.join('<br>')
    end
    redirect_to action: 'show', id: leave_req.id
  end

  # Scrap form posts decision=approve|reject with a comment to the same decision
  # path as the older inline buttons.
  def approval_decide
    params[:lveReqID] = params[:id]
    params[:reviewer_comment] = params[:comment]
    params["submit_#{params[:decision].to_s == 'approve' ? 'A' : 'R'}"] = '1'
    save
  end

  def save
    errorMsg = nil
    user = User.current
    leaveReq = params[:lveReqID].blank? ? WkLeaveReq.new : WkLeaveReq.find_by(:id => params[:lveReqID])
    if leaveReq.nil?
      render_404
      return
    end
    leaveReq.user_id = user.id if params[:lveReqID].blank?
    previous_status = leaveReq.wkstatus.blank? ? nil : leaveReq.wkstatus.last.status

    lveReqStatus = "S"
    params.each do |param, val|
      lveReqStatus = param.split("_").last if param.include?("submit_")
    end

    is_owner = leaveReq.user_id == user.id
    is_admin = validateERPPermission('A_ATTEND') || isLeaveReqAdmin
    engine_active = !leaveReq.new_record? && WkLeaveApprovalEngine.active_for?(leaveReq)

    if !leaveReq.new_record? && %w[A R].include?(lveReqStatus)
      is_supervisor = User.where(:id => leaveReq.user_id, :parent_id => user.id).exists?
      delegated_deputy = WkLeaveDelegation.current.where(:deputy_id => user.id).to_a
      is_deputy = delegated_deputy.any? { |d| d.scope == 'all' || User.where(:id => leaveReq.user_id, :parent_id => d.approver_id).exists? }
      unless is_admin || engine_active || is_supervisor || is_deputy
        render_403
        return
      end
    elsif !is_owner && !is_admin
      render_403
      return
    end

    fields_editable = leaveReq.new_record? || (is_owner && %w[N R S].include?(previous_status))
    if fields_editable && !%w[A R].include?(lveReqStatus)
      leaveReq.leave_type_id = params[:leave_type_id]
      leaveReq.start_date = params[:start_date]
      leaveReq.end_date = params[:end_date]
      leaveReq.leave_reasons = params[:leave_reasons]
      apply_day_portions(leaveReq)
    end
    leaveReq.reviewer_comment = params[:reviewer_comment] if leaveReq.wkstatus.present? && previous_status == "S" && !is_owner

    if errorMsg.nil? && lveReqStatus == 'S' && fields_editable
      rule_errors = WkLeaveRule.violations(leaveReq)
      errorMsg = rule_errors.join("<br>") if rule_errors.present?
    end

    # Approval-flow engine: when a flow matched this request, only its current
    # step approver may approve/reject, and a non-final step keeps the request
    # in 'submitted' rather than writing the final status.
    engine_outcome = nil
    if errorMsg.nil? && engine_active && %w[A R].include?(lveReqStatus)
      engine_outcome = WkLeaveApprovalEngine.decide(leaveReq, user, lveReqStatus, params[:reviewer_comment])
      case engine_outcome
      when :not_authorized
        errorMsg = l(:error_wk_leave_not_current_approver)
      when :self_approval_blocked
        errorMsg = l(:error_wk_leave_self_approval_blocked)
      end
    end

    if engine_outcome == :awaiting_others
      leaveReq.reviewer_comment = params[:reviewer_comment] if leaveReq.persisted?
      leaveReq.save
      respond_to do |format|
        format.html do
          flash[:notice] = l(:notice_wk_leave_step_partially_approved)
          redirect_to action: 'show', id: leaveReq.id
        end
        format.api { head :ok }
      end
      return
    end

    if engine_outcome == :next_step
      leaveReq.save
      respond_to do |format|
        format.html do
          flash[:notice] = l(:notice_wk_leave_step_approved)
          redirect_to action: 'show', id: leaveReq.id
        end
        format.api { head :ok }
      end
      return
    end

    wkstatus = [{status_for_type: "WkLeaveReq", status: lveReqStatus, status_date: Time.now, status_by_id: user.id}]
    leaveReq.wkstatus_attributes = wkstatus if leaveReq.wkstatus.blank? || previous_status != lveReqStatus

    if errorMsg.nil? && leaveReq.valid?
			leaveReq.save
		else
			errorMsg = leaveReq.errors.full_messages.join("<br>") if errorMsg.nil?
		end

    if errorMsg.nil? && leaveReq.persisted? && lveReqStatus == 'S' && previous_status != 'S'
      WkLeaveApprovalEngine.start(leaveReq)
    end

    respond_to do |format|
			format.html {
        if errorMsg.nil?
          leaveReqMail(leaveReq)
        else
          flash[:error] = errorMsg
          fallback_id = leaveReq.id || params[:lveReqID].presence
          redirect_to(fallback_id ? { action: "show", id: fallback_id } : { action: "my_leave" })
        end
      }
      format.api{
        if errorMsg.blank?
          leaveReqMail(leaveReq)
        else
          @error_messages = errorMsg.split("\n")
          render :template => 'common/error_messages', :format => [:api], :status => :unprocessable_entity, :layout => nil
        end
      }
    end
  end

  def leaveReqMail(leaveReq)
    user = User.current
    leaveReq = WkLeaveReq.getEntry(leaveReq.id)
    isUser = user.id == leaveReq.user_id
    status = getLeaveStatus[leaveReq.status]
    if WkNotification.notify("leaveRequested") && leaveReq.status == "S" || WkNotification.notify("leaveApproved") &&
      ["A","R"].include?(leaveReq.status)
      if (leaveReq.status == "S" && isUser)
        notifyusrIDs = ""
        notifyusrIDs = leaveReq.admingroupMail("supervisor").pluck(:user_id)
        notifyusrIDs << user.parent_id if user.parent_id?
        notifyusrIDs.uniq.each do | userID |
          WkUserNotification.userNotification(userID, leaveReq, "leaveRequested")
        end
        email_id = leaveReq.supervisor_mail
      elsif (["A","R", "S"].include?(leaveReq.status) && !isUser)
        WkUserNotification.userNotification(leaveReq.user.id, leaveReq, "leaveApproved") if ["A", "R"].include?(leaveReq.status)
        email_id = leaveReq.user.mails
        status = "UnApproved" if leaveReq.status == "S"
      end
      ccMailId = leaveReq.admingroupMail("supervisor").pluck(:address) - [email_id]
      if email_id.present? && WkNotification.first.email
        emailNotes = l(:label_leave_email_note).to_s + " #{status} #{l(:label_by)} " + user.name
        emailNotes += "\n\n" + "#{l(:field_user)}: " + leaveReq.user_name
        emailNotes += "\n" + l(:label_leave_type).to_s + ": " + leaveReq.leave_type.subject
        emailNotes += "\n" + l(:label_start_date).to_s + ": " + leaveReq.startDate.to_s + " " + l(:label_end_date) + ": " + leaveReq.endDate.to_s
        emailNotes += "\n" + l(:field_status).to_s + ": " + status
        emailNotes += "\n" + l(:label_comment).to_s + ": " + leaveReq.leave_reasons if leaveReq.leave_reasons.present?
        emailNotes += "\n" + l(:label_reviewer_cmt).to_s + ": " + leaveReq.reviewer_comment if leaveReq.reviewer_comment.present?
        emailNotes += "\n" + l(:label_submitted_date).to_s + ": " + get_status_date(leaveReq, "S").to_date.to_s
        emailNotes += "\n" + l(:label_approved_date).to_s + ": " + get_status_date(leaveReq, "A").to_date.to_s if leaveReq.status == "A"
        emailNotes += "\n" + l(:label_rejected_date).to_s + ": " + get_status_date(leaveReq, "R").to_date.to_s if leaveReq.status == "R"
        err_msg = sent_emails(l(:label_leave_request_notification), user.language, email_id, emailNotes, ccMailId)
      end
    end
    respond_to do |format|
			format.html {
        redirect_to action: "index" , tab: "wkleaverequest"
        flash[:notice] = l(:notice_successful_update)
        flash[:error] = err_msg if err_msg.present?
      }
      format.api{
        if err_msg.blank?
          render :plain => err_msg, :layout => nil
        else
          @error_messages = err_msg.split("\n")
          render :template => 'common/error_messages', :format => [:api], :status => :unprocessable_entity, :layout => nil
        end
      }
    end
  end

	def set_filter_session
    filters = [:group_id, :user_id, :leave_type, :lveStatus, :period, :period_type, :from, :to,
      :submitted_from, :submitted_to]
		super(filters, {:from => @from, :to => @to})
  end

  def parse_leave_request_date(value)
    Date.iso8601(value.to_s) if value.present?
  rescue ArgumentError
    nil
  end

  def retrieve_date_range
		@free_period = false
		@from, @to = nil, nil
		period_type = session[controller_name].try(:[], :period_type)
		period = session[controller_name].try(:[], :period)
		fromdate = session[controller_name].try(:[], :from)
		todate = session[controller_name].try(:[], :to)

		if (period_type == "1" || (period_type.nil? && !period.nil?))
		    case period.to_s
			  when "today"
				@from = @to = Date.today
			  when "yesterday"
				@from = @to = Date.today - 1
			  when "current_week"
				@from = getStartDay(Date.today - (Date.today.cwday - 1)%7)
				@to = @from + 6
			  when "last_week"
				@from =getStartDay(Date.today - 7 - (Date.today.cwday - 1)%7)
				@to = @from + 6
			  when "7_days"
				@from = Date.today - 7
				@to = Date.today
			  when "current_month"
				@from = Date.civil(Date.today.year, Date.today.month, 1)
				@to = (@from >> 1) - 1
			  when "last_month"
				@from = Date.civil(Date.today.year, Date.today.month, 1) << 1
				@to = (@from >> 1) - 1
			  when "30_days"
				@from = Date.today - 30
				@to = Date.today
			  when "current_year"
				@from = Date.civil(Date.today.year, 1, 1)
				@to = Date.civil(Date.today.year, 12, 31)
	        end
		elsif period_type == "2" || (period_type.nil? && (!fromdate.nil? || !todate.nil?))
		    begin; @from = fromdate.to_s.to_date unless fromdate.blank?; rescue; end
		    begin; @to = todate.to_s.to_date unless todate.blank?; rescue; end
		    @free_period = true
		else
		  # default
		  # "current_month"
			@from = Date.civil(Date.today.year, Date.today.month, 1)
			@to = (@from >> 1) - 1
	    end

		@from, @to = @to, @from if @from && @to && @from > @to

  end

  def get_leave_available_hours
    available_days = 0
    data = []
    target_uid = validateERPPermission('A_ATTEND') ? (params[:user_id].presence || User.current.id) : User.current.id
    userHours = WkUserLeave.leaveAvailableHours(params[:issue_id], target_uid).first
    available_days = userHours.balance + userHours.accrual - userHours.used if userHours.present?
    data << { label: "Available", hours: available_days.to_s + " days" }
    render :json => data
  end

  def get_leave_options
		leaves = get_leave_type
		leaveType = []
		leaveType = leaves.map { |leave| { value: leave[1], label: leave[0] }}
		render json: leaveType
  end

  def can_view_leave_req?(entry)
    return true if entry.user_id == User.current.id
    return true if validateERPPermission('A_ATTEND')
    return true if entry.user.parent_id == User.current.id
    isDelegatedApprover?(entry)
  end

  # First and last day portions: a single-day request with a portion is a
  # half-day request (the half_day column keeps that flag); a multi-day request
  # keeps the portions on the two ends and is never a half-day request.
  def apply_day_portions(leaveReq)
    leaveReq.start_portion = params[:start_portion].presence if leaveReq.respond_to?(:start_portion=)
    leaveReq.end_portion = params[:end_portion].presence if leaveReq.respond_to?(:end_portion=)
    return unless leaveReq.respond_to?(:half_day=)
    portion = leaveReq.respond_to?(:start_portion) ? leaveReq.start_portion : nil
    portion = params[:half_day].presence if portion.blank?
    single_day = leaveReq.start_date.present? && leaveReq.end_date.present? &&
                 leaveReq.start_date.to_date == leaveReq.end_date.to_date
    if single_day
      leaveReq.half_day = portion
      leaveReq.end_portion = nil if leaveReq.respond_to?(:end_portion=)
    else
      leaveReq.half_day = nil
    end
  end

  def leave_day_rows(entry)
    start_date = entry.start_date.to_date
    end_date = entry.end_date.to_date
    return [] if end_date < start_date
    half = entry.respond_to?(:half_day) ? entry.half_day.to_s : ''
    start_portion = entry.respond_to?(:start_portion) ? entry.start_portion.to_s : ''
    end_portion = entry.respond_to?(:end_portion) ? entry.end_portion.to_s : ''
    (start_date..end_date).map do |d|
      working_day = WkLeaveRule.working_date?(entry.user_id, d)
      days = working_day ? 1 : 0
      is_half = false
      if half.present? && d == start_date
        days = 0.5
        is_half = true
      elsif working_day && start_date == end_date && (start_portion.present? || end_portion.present?)
        days = 0.5
        is_half = true
      elsif working_day && start_date != end_date
        if d == start_date && WkLeaveRule.afternoon_values.include?(start_portion)
          days = 0.5
          is_half = true
        elsif d == end_date && WkLeaveRule.morning_values.include?(end_portion)
          days = 0.5
          is_half = true
        end
      end
      { :date => d, :working => working_day, :days => days, :half => is_half }
    end
  end

  def wk_count_calendar_days?(entry)
    setting = WkLeaveTypeSetting.find_by(:issue_id => entry.leave_type_id)
    setting.present? && setting.count_non_working_days
  end
end
