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

require 'csv'
class WkuserController < WkbaseController
  
  menu_item :wkattendance
  include WkpayrollHelper
	include WktimeHelper

	before_action :require_login
  before_action :check_perm_and_redirect, :only => [:edit, :save, :employment, :employment_save, :termination_new, :terminate, :export, :rehire, :rehire_save]
  before_action :check_show_perm, :only => [:show]
  before_action :check_save_perm, :only => [:employment_save, :terminate, :rehire_save]
  before_action :check_hr_admin_perm, :only => [:org_chart, :organization, :org_enum_save, :org_enum_destroy]

  accept_api_auth :index, :edit

  def index
    if wk_ui_modern? && request.format.html? && validateERPPermission('A_EMP')
      render_directory
      return
    end
    render_employee_index
  end

  def render_employee_index(template_name = :index)
		if validateERPPermission('A_EMP')
      sort_init "updated_at", "desc"
      sort_update "user_name" => "CONCAT(users.firstname, users.lastname)",
                "email" => "email_addresses.address"
      set_filter_session
      getUsersAndGroups
      @status = getSession(:status) == "0" ? nil : getSession(:status) || 1

      entries = User.joins(:email_address).reorder(sort_clause)
      @departments = WkCrmEnumeration.where(:enum_type => 'DP').order(:name).to_a
      @locations = WkLocation.order(:name).to_a
      @department_id = params[:department_id].presence
      @location_id = params[:location_id].presence
      @employment_type = params[:employment_type].presence
      loc_ids = WkLocation.accessible_location_ids
      if loc_ids
        entries = entries.joins("INNER JOIN wk_users ON wk_users.user_id = users.id")
                         .where(wk_users: { location_id: loc_ids.presence || [-1] })
      end
      if @department_id.present?
        entries = entries.where(:id => WkUser.where(:department_id => @department_id).pluck(:user_id))
      end
      if @location_id.present?
        entries = entries.where(:id => WkUser.where(:location_id => @location_id).pluck(:user_id))
      end
      if @employment_type.present?
        entries = entries.where(:id => WkUser.where(:employment_type => @employment_type).pluck(:user_id))
      end
      if @status.present?
        entries = entries.where("users.status = ? ", @status)
      end
      if getSession(:group_id).present?
        entries = entries.in_group(getSession(:group_id))
      end
      if getSession(:name).present?
        name_like = "%#{getSession(:name)}%"
        entries = entries.where(
          "LOWER(users.firstname) LIKE LOWER(?) OR LOWER(users.lastname) LIKE LOWER(?) OR LOWER(users.login) LIKE LOWER(?)",
          name_like, name_like, name_like
        )
      end

      respond_to do |format|
        format.html do
          @user_count = entries.length
          @user_pages = Paginator.new @user_count, per_page_option, params["page"]
          @userEntries = entries.preload(:wk_user => [:position, :department, :location]).limit(@user_pages.per_page).offset(@user_pages.offset).to_a
          render template_name, :layout => !request.xhr?
        end
        format.api do
          @entry_count = entries.count
          @offset, @limit = api_offset_and_limit
          @userEntries = entries.limit(@limit).offset(@offset).to_a
        end
        format.csv do
          headers = { user: l(:field_user), employee_id: l(:label_employee_id), position: l(:label_position),
                      department: l(:label_wk_department), manager: l(:label_wk_manager),
                      location: l(:label_wk_location), status: l(:field_status) }
          data = entries.preload(:wk_user => [:position, :department, :location]).map do |e|
            wk_user = e.wk_user
            { user: e.name, employee_id: wk_user&.employee_id, position: wk_user&.position&.name,
              department: wk_user&.department&.name, manager: e.supervisor&.name,
              location: wk_user&.location&.name, status: e.status }
          end
          send_data(csv_export(headers: headers, data: data), type: "text/csv; header=present", filename: "employee.csv")
        end
      end
    else
      # There is no profile.api.rsb, so the html fallback would be a missing
      # template for an API caller. 403 instead — /wkbase/my_account.json is the
      # tool for one's own record.
      api_request? ? render_403 : profile
    end
  end

  def edit
    @user = User.where("id =?", params[:id]).first
    @wkuser = @user&.erpmineuser
    load_employee_edit_options
  end

  # My profile is the scraped employee page (the same page as wkuser#show) for
  # the signed in user; ?user_id= opens a colleague when the viewer may see one.
  # Removes an employee record created by mistake: the wk_users row, and the
  # Redmine login too when it has never been used. Refuses for the signed-in
  # user and for Redmine administrators.
  def destroy
    unless validateERPPermission('A_EMP')
      render_403
      return
    end
    user = User.find_by(:id => params[:id])
    if user.nil? || user.admin? || user.id == User.current.id
      flash[:error] = l(:notice_not_authorized)
      redirect_to action: 'directory'
      return
    end
    WkUser.where(:user_id => user.id).delete_all
    user.destroy if user.last_login_on.nil?
    WkHrAuditLog.record!('employee.deleted', nil, { :employee => user.name })
    flash[:notice] = l(:notice_successful_delete)
    redirect_to action: 'directory'
  end

  def profile
    target_id = params[:user_id].to_i
    target_id = User.current.id unless target_id > 0
    if target_id != User.current.id && !validateERPPermission('A_EMP')
      render_403
      return
    end
    @user = profile_user(target_id) || User.current
    @wkuser = @user.erpmineuser
    load_employee_profile
    render :action => 'show'
  end

  def show
    @user = profile_user(params[:id])
    if @user.nil?
      render_403
      return
    end
    @wkuser = @user.erpmineuser
    load_employee_profile
  end

  # The employee profile page (wkuser#show, also rendered by wkuser#profile).
  # Everything the page shows is preloaded: the page used to run ~65 queries.
  def profile_user(id)
    User.includes(:supervisor,
                  :wk_user => [:position, :department, :location, :job_grade, :cost_center, :role,
                               :marital, :emerg_type, :dept_section, :shift, :permitted_location, :address])
        .find_by(:id => id)
  end

  # Assigns an asset to the employee from the employee page.
  def asset_assign
    user = User.find_by(:id => params[:id])
    if user.nil?
      render_403
      return
    end
    unless validateERPPermission('A_EMP') || validateERPPermission('A_ATTEND') || user.id == User.current.id
      render_403
      return
    end
    attrs = param_hash(params[:asset])
    if attrs[:name].to_s.strip.empty?
      flash[:error] = l(:error_wk_asset_name_required)
      redirect_to action: 'show', id: user.id
      return
    end
    asset = WkEmployeeAsset.new(:user_id => user.id, :name => attrs[:name].to_s.strip,
                                :tag => attrs[:tag].to_s.strip.presence,
                                :serial_number => attrs[:serial_number].to_s.strip.presence,
                                :issued_on => attrs[:assigned_on].presence,
                                :created_by_user_id => User.current.id)
    if asset.save
      WkHrAuditLog.record!('employee.asset_assigned', user, { :asset => asset.name, :tag => asset.tag })
      flash[:notice] = l(:notice_successful_update)
    else
      flash[:error] = asset.errors.full_messages.join('<br>')
    end
    redirect_to action: 'show', id: user.id
  end

  def load_employee_profile
    @assets = WkEmployeeAsset.where(:user_id => @user.id).order(:id).to_a if @user.present?
    @direct_reports = User.where(parent_id: @user.id).includes(:wk_user => :position)
                          .order(:firstname, :lastname).to_a
    name = @user.name.to_s
    parts = name.split(' ').reject(&:blank?)
    @initials = parts.first(2).map { |part| part[0].to_s.upcase }.join
    @employment_active = @wkuser&.termination_date.blank? || @wkuser.termination_date >= Date.current
    load_employment_options
    @profile_tab = params[:p_tab].presence || 'overview'
    if @profile_tab == 'training'
      @is_hr_admin = validateERPPermission('A_EMP')
      @q = params[:q].to_s.strip
      @status = params[:status].presence
      @course_id = params[:course_id].presence
      @mandatory_filter = params[:mandatory].presence
      @due_from = params[:due_from].presence
      @due_to = params[:due_to].presence
      @show_employee_col = false
      @all_courses = WkTraining.order(:name).to_a
      @courses = WkTraining.active_courses
      @all_users = @is_hr_admin ? User.active.order(:firstname, :lastname).to_a : []
      scope = WkTrainingAssignment.where(:user_id => @user.id).includes(:training, :user).order(:due_date, :id)
      scope = scope.where(:training_id => @course_id) if @course_id.present?
      if @due_from.present?
        from_date = (Date.parse(@due_from) rescue nil)
        scope = scope.where('due_date >= ?', from_date) if from_date.present?
      end
      if @due_to.present?
        to_date = (Date.parse(@due_to) rescue nil)
        scope = scope.where('due_date <= ?', to_date) if to_date.present?
      end
      @my_assignments = scope.to_a
      if @mandatory_filter == '1'
        @my_assignments = @my_assignments.select { |a| a.training.present? && a.training.is_mandatory }
      elsif @mandatory_filter == '0'
        @my_assignments = @my_assignments.select { |a| a.training.nil? || !a.training.is_mandatory }
      end
      if @status == 'overdue'
        @my_assignments = @my_assignments.select(&:overdue?)
      elsif @status.present?
        @my_assignments = @my_assignments.select { |a| a.status == @status }
      end
      if @q.present?
        needle = @q.downcase
        @my_assignments = @my_assignments.select do |a|
          a.training&.name.to_s.downcase.include?(needle) ||
            a.training&.code.to_s.downcase.include?(needle) ||
            a.training&.category.to_s.downcase.include?(needle)
        end
      end
      @my_assignment_count = @my_assignments.size
      @my_pages = Paginator.new(@my_assignment_count, per_page_option, params['page'])
      @my_assignments_page = @my_assignments.slice(@my_pages.offset, @my_pages.per_page) || []
      @my_course_ids = @my_assignments.map(&:training_id).uniq
      @my_sessions = WkTrainingSession.where(:training_id => @my_course_ids, :status => 'scheduled')
                                      .where('starts_at >= ?', Time.current).includes(:training)
                                      .order(:starts_at).to_a
      session_ids = @my_sessions.map(&:id)
      @session_attendee_counts = session_ids.any? ? WkTrainingSessionAttendee.where(:session_id => session_ids).group(:session_id).count : {}
      trainer_ids = @my_sessions.map(&:trainer_user_id).compact.uniq
      @session_trainer_names = trainer_ids.any? ? User.where(:id => trainer_ids).pluck(:id, :firstname, :lastname).each_with_object({}) { |(id, f, ln), h| h[id] = "#{f} #{ln}".strip } : {}
      @my_completed = @my_assignments.select { |a| a.status == 'completed' }.to_a
      @my_overdue_count = @my_assignments.count { |a| a.overdue? || a.status == 'expired' }
    elsif @profile_tab == 'documents' && (validateERPPermission('A_EMP') || validateERPPermission('A_ATTEND') || @user.id == User.current.id)
      @categories = WkHrDocumentCategory.order(:name).to_a
      @doc_categories_active = @categories.select(&:active)
      @users = [@user]
      @departments = WkCrmEnumeration.where(:enum_type => 'DP').pluck(:id, :name).to_h
      @department_list = []
      @q = params[:q].to_s.strip
      @employee_id = @user.id.to_s
      @department_id = nil
      @category_id = params[:category_id].presence
      @status = params[:status].presence
      @confidentiality = params[:confidentiality].presence
      @visible_to_employee = params[:visible_to_employee].presence
      @requires_ack = params[:requires_acknowledgement].presence
      @expires_from = params[:expires_from].presence
      @expires_to = params[:expires_to].presence
      base_docs = WkHrDocument.where(:user_id => @user.id)
      base_docs = base_docs.where(:visible_to_employee => true) unless validateERPPermission('A_EMP') || validateERPPermission('A_ATTEND')
      scope = base_docs.includes(:user, :category).recent
      if @q.present?
        like_val = "%#{@q.downcase}%"
        scope = scope.where('LOWER(title) LIKE ? OR LOWER(COALESCE(description, \'\')) LIKE ? OR LOWER(COALESCE(file_name, \'\')) LIKE ?', like_val, like_val, like_val)
      end
      scope = scope.where(:category_id => @category_id) if @category_id.present?
      scope = scope.where(:confidentiality => @confidentiality) if @confidentiality.present? && WkHrDocument::CONFIDENTIALITY.include?(@confidentiality)
      scope = scope.where(:visible_to_employee => (@visible_to_employee == '1')) if @visible_to_employee.present?
      scope = scope.where(:requires_acknowledgement => (@requires_ack == '1')) if @requires_ack.present?
      if @expires_from.present?
        ef = (Date.parse(@expires_from) rescue nil)
        scope = scope.where('expires_on >= ?', ef) if ef.present?
      end
      if @expires_to.present?
        et = (Date.parse(@expires_to) rescue nil)
        scope = scope.where('expires_on <= ?', et) if et.present?
      end
      case @status
      when 'expired' then scope = scope.where('expires_on IS NOT NULL AND expires_on < ?', Date.current)
      when 'expiring' then scope = scope.where(:expires_on => Date.current..(Date.current + 30))
      when 'all' then scope = scope.where('expires_on IS NULL OR expires_on >= ?', Date.current)
      when 'unacknowledged' then scope = scope.where(:requires_acknowledgement => true)
      end
      @document_count = scope.count
      @pages = Paginator.new @document_count, per_page_option, params['page']
      @documents = scope.limit(@pages.per_page).offset(@pages.offset).to_a
      @user_departments = {}
      @kpi_total = base_docs.count
      @kpi_expiring = base_docs.where(:expires_on => Date.current..(Date.current + 30)).count
      @kpi_expired = base_docs.where('expires_on IS NOT NULL AND expires_on < ?', Date.current).count
      @kpi_unack = base_docs.where(:requires_acknowledgement => true).count
    elsif @profile_tab == 'onboarding' && (validateERPPermission('A_EMP') || @user.id == User.current.id)
      @tasks = WkOnboardingTask.where(:user_id => @user.id).order(:position, :id).to_a
      @templates = WkOnboardingTemplate.active.order(:name).to_a
      @users = [@user]
    elsif @profile_tab == 'compensation' && (validateERPPermission('A_EMP') || @user.id == User.current.id)
      @revisions = WkCompensationRevision.where(:employee_id => @user.id).recent.to_a
      @structures = WkCompensationStructure.where(:status => 'active').order(:name).to_a
      @groups = WkPayrollGroup.active.order(:name).to_a
      rev = @revisions.detect { |r| r.structure_id.present? }
      if rev.present? && rev.structure.present?
        lines = WkCompensationStructureLine.where(:structure_id => rev.structure_id).order(:sort_order, :id).to_a
        fte = WkUser.where(:user_id => rev.employee_id).pluck(:fte).first.to_f
        fte = 1.0 if fte <= 0
        inputs = {}
        base = rev.base_amount.to_f
        gross = base
        deductions = 0.0
        rows = [['BASE', I18n.t(:label_wk_comp_base_amount), 'earning', base]]
        lines.each do |line|
          component = line.component
          next if component.nil? || line.use == 'no'
          amount = component.amount_for(rev.base_amount, inputs, gross, fte)
          next if amount.nil?
          inputs[component.code.to_s] = amount
          component.kind == 'deduction' ? (deductions += amount) : (gross += amount)
          rows << [component.code, component.name, component.kind, amount]
        end
        @preview = { :rows => rows, :gross => gross, :net => gross - deductions, :fte => fte, :revision => rev }
      else
        @preview = nil
      end
    elsif @profile_tab == 'activity' && (validateERPPermission('A_EMP') || @user.id == User.current.id)
      @action = (params[:action_name].presence || params[:action_filter].to_s).to_s.strip
      @employee_number = @user.id.to_s
      @from = (Date.parse(params[:from].to_s) rescue nil) if params[:from].present?
      @to = (Date.parse(params[:to].to_s) rescue nil) if params[:to].present?
      scope = WkHrAuditLog.includes(:user, :employee).where(:employee_id => @user.id).recent
      scope = scope.where('action LIKE ?', "#{@action}%") if @action.present?
      scope = scope.where('occurred_at >= ?', @from.beginning_of_day) if @from.present?
      scope = scope.where('occurred_at <= ?', @to.end_of_day) if @to.present?
      @entry_count = scope.count
      @pages = Paginator.new @entry_count, per_page_option, params['page']
      @entries = scope.limit(@pages.per_page).offset(@pages.offset).to_a
      @actions = WkHrAuditLog.distinct.order(:action).pluck(:action)
    end
  end

  def employment
    @user = User.find_by(id: params[:id])
    if @user.nil?
      render_403
      return
    end
    @wkuser = @user.erpmineuser
    load_employment_options
  end

  def termination_new
    @user = User.find_by(:id => params[:id])
    if @user.nil?
      render_403
      return
    end
    @wkuser = @user.erpmineuser
    render :action => 'termination'
  end

  # One employment change: the new values are applied and every field that
  # actually changed is written to the employment history.
  def employment_save
    wk_user = @user.erpmineuser
    attrs = params[:change] || params[:employment] || {}
    before = {
      'department' => wk_user.department_id, 'position' => wk_user.position_id,
      'job_grade' => wk_user.job_grade_id, 'cost_center' => wk_user.cost_center_id,
      'location' => wk_user.location_id, 'employment_type' => wk_user.employment_type,
      'employment_status' => wk_user.employment_status.presence || 'active',
      'fte' => wk_user.fte, 'manager' => @user.parent_id
    }
    wk_user.department_id = attrs[:department_id] if attrs.key?(:department_id)
    wk_user.position_id = attrs[:position_id] if attrs.key?(:position_id)
    wk_user.job_grade_id = attrs[:job_grade_id] if attrs.key?(:job_grade_id)
    wk_user.cost_center_id = attrs[:cost_center_id] if attrs.key?(:cost_center_id)
    wk_user.location_id = attrs[:location_id] if attrs.key?(:location_id)
    wk_user.employment_type = attrs[:employment_type] if attrs[:employment_type].present?
    wk_user.employment_status = attrs[:employment_status] if attrs[:employment_status].present?
    wk_user.fte = attrs[:fte] if attrs.key?(:fte)
    wk_user.join_date = attrs[:join_date].presence if attrs[:join_date].present?
    wk_user.probation_end_date = attrs[:probation_end_date].presence if attrs[:probation_end_date].present?
    wk_user.contract_end_date = attrs[:contract_end_date].presence if attrs[:contract_end_date].present?
    wk_user.updated_by_user_id = User.current.id
    @user.parent_id = attrs[:manager_id].presence if attrs.key?(:manager_id)
    after = {
      'department' => wk_user.department_id, 'position' => wk_user.position_id,
      'job_grade' => wk_user.job_grade_id, 'cost_center' => wk_user.cost_center_id,
      'location' => wk_user.location_id, 'employment_type' => wk_user.employment_type,
      'employment_status' => wk_user.employment_status.presence || 'active',
      'fte' => wk_user.fte, 'manager' => @user.parent_id
    }
    if wk_user.save
      @user.save(:validate => false)
      WkEmploymentChange.record(@user.id, attrs[:effective_from].presence, attrs[:change_reason], attrs[:note],
                                before, after, User.current.id)
      WkHrAuditLog.record!('employee.employment_changed', @user, { :reason => attrs[:change_reason] })
      flash[:notice] = l(:notice_successful_update)
      redirect_to action: 'show', id: @user.id
    else
      flash[:error] = wk_user.errors.full_messages.join("<br>")
      redirect_to action: 'employment', id: @user.id
    end
  end

  def terminate
    wk_user = @user.erpmineuser
    attrs = params[:termination].is_a?(ActionController::Parameters) ? params[:termination] : ActionController::Parameters.new
    date = attrs[:termination_date].presence
    if date.blank?
      flash[:error] = l(:error_wk_termination_date_required)
      redirect_to action: 'show', id: @user.id
      return
    end
    wk_user.termination_date = date
    if attrs.key?(:termination_reason_code)
      wk_user.termination_reason_code = attrs[:termination_reason_code].presence
    end
    wk_user.termination_note = attrs[:note] if attrs.key?(:note)
    wk_user.updated_by_user_id = User.current.id
    if wk_user.save
      flash[:notice] = l(:notice_wk_employee_terminated)
    else
      flash[:error] = wk_user.errors.full_messages.join("<br>")
    end
    redirect_to action: 'show', id: @user.id
  end

  # Rehire a terminated employee: the termination record is cleared and a new
  # join date recorded.
  def rehire
    @user = User.find_by(:id => params[:id])
    if @user.nil?
      render_403
      return
    end
    @wkuser = @user.erpmineuser
    load_employment_options
  end

  def rehire_save
    wk_user = @user.erpmineuser
    attrs = params[:rehire] || {}
    join_date = attrs[:effective_from].presence || attrs[:join_date].presence
    wk_user.termination_date = nil
    wk_user.termination_reason_code = nil
    wk_user.termination_note = nil
    wk_user.employment_status = 'active'
    wk_user.join_date = join_date if join_date.present?
    wk_user.department_id = attrs[:department_id] if attrs.key?(:department_id)
    wk_user.position_id = attrs[:position_id] if attrs.key?(:position_id)
    wk_user.location_id = attrs[:location_id] if attrs.key?(:location_id)
    wk_user.employment_type = attrs[:employment_type] if attrs[:employment_type].present?
    wk_user.fte = attrs[:fte] if attrs.key?(:fte)
    wk_user.job_grade_id = attrs[:job_grade_id] if attrs.key?(:job_grade_id)
    wk_user.cost_center_id = attrs[:cost_center_id] if attrs.key?(:cost_center_id)
    @user.parent_id = attrs[:manager_id].presence if attrs.key?(:manager_id)
    wk_user.updated_by_user_id = User.current.id
    if wk_user.save
      WkHrAuditLog.record!('employee.rehired', @user, { :join_date => join_date })
      flash[:notice] = l(:notice_wk_employee_rehired)
    else
      flash[:error] = wk_user.errors.full_messages.join("<br>")
    end
    redirect_to action: 'show', id: @user.id
  end

  def export
    wk_user = @user&.erpmineuser
    data = {
      name: @user.name,
      login: @user.login,
      mail: @user.mail,
      employee_id: wk_user&.employee_id,
      position: wk_user&.position&.name,
      department: wk_user&.department&.name,
      location: wk_user&.location&.name,
      manager: @user.supervisor&.name,
      join_date: wk_user&.join_date,
      termination_date: wk_user&.termination_date,
      employment_type: wk_user&.employment_type,
      fte: wk_user&.fte,
      probation_end_date: wk_user&.probation_end_date,
      contract_end_date: wk_user&.contract_end_date,
      job_grade: wk_user&.job_grade&.name,
      cost_center: wk_user&.cost_center&.name,
      work_phone: wk_user&.address&.work_phone,
      personal_email: wk_user&.address&.email,
      personal_phone: wk_user&.address&.home_phone,
      home_address: wk_user&.address&.fullAddress,
      emergency_contact: wk_user&.emergency_contact
    }
    send_data(data.to_json, type: 'application/json', filename: "employee-#{@user.id}.json")
  end

  def save
    employee_update
  end

  # Saves the HR employee edit page (Identity / Key dates / Personal details).
  def employee_update
    attrs = params[:employee] || {}
    wk_user = @user.erpmineuser
    errors = []
    @user.firstname = attrs[:first_name].to_s.strip if attrs.key?(:first_name)
    @user.lastname = attrs[:last_name].to_s.strip if attrs.key?(:last_name)
    @user.mail = attrs[:work_email].to_s.strip if attrs[:work_email].present?
    if attrs[:login].present? && attrs[:login].to_s.strip != @user.login
      taken = User.where(:login => attrs[:login].to_s.strip).where.not(:id => @user.id).exists?
      if taken
        errors << l(:error_wk_login_taken, :login => attrs[:login].to_s.strip)
      else
        @user.login = attrs[:login].to_s.strip
      end
    end
    unless @user.save
      errors += @user.errors.full_messages
    end
    number = attrs[:employee_number].to_s.strip
    if number.present? && WkUser.where(:employee_id => number).where.not(:user_id => @user.id).exists?
      errors << l(:error_wk_employee_number_taken, :number => number)
    elsif attrs.key?(:employee_number)
      wk_user.employee_id = number.presence
    end
    wk_user.preferred_name = attrs[:preferred_name].to_s.strip.presence if attrs.key?(:preferred_name)
    wk_user.join_date = parse_employee_date(attrs[:hire_date]) if attrs.key?(:hire_date)
    wk_user.probation_end_date = parse_employee_date(attrs[:probation_end_date]) if attrs.key?(:probation_end_date)
    wk_user.contract_end_date = parse_employee_date(attrs[:contract_end_date]) if attrs.key?(:contract_end_date)
    wk_user.emergency_contact = attrs[:emergency_contact].to_s.strip.presence if attrs.key?(:emergency_contact)
    apply_employee_legacy_fields(wk_user, attrs)
    wk_user.updated_by_user_id = User.current.id
    if wk_user.save
      address = wk_user.address || WkAddress.new
      address.work_phone = attrs[:work_phone] if attrs.key?(:work_phone)
      address.email = attrs[:personal_email] if attrs.key?(:personal_email)
      address.home_phone = attrs[:personal_phone] if attrs.key?(:personal_phone)
      address.address1 = attrs[:home_address].to_s if attrs.key?(:home_address)
      apply_employee_address_fields(address, attrs)
      wk_user.update_column(:address_id, address.id) if address.save && wk_user.address_id != address.id
      errors += handle_attachments if params[:attachments].present?
      WkHrAuditLog.record!('employee.updated', @user, { :source => 'edit' })
    else
      errors += wk_user.errors.full_messages
    end
    if errors.present?
      flash[:error] = errors.join('<br>')
      redirect_to action: 'edit', id: @user.id
    else
      flash[:notice] = l(:notice_successful_update)
      redirect_to action: 'show', id: @user.id
    end
  end

  # New employee page. An employee is a Redmine user with a wk_users row; the
  # login may be an existing Redmine user (picked from the list) or a new
  # account created from the work e-mail.
  def employee_new
    unless validateERPPermission('A_EMP')
      render_403
      return
    end
    @employee = {}
    load_employee_form_options
  end

  def employee_create
    unless validateERPPermission('A_EMP')
      render_403
      return
    end
    attrs = params[:employee] || {}
    number = attrs[:employee_number].to_s.strip
    first_name = attrs[:first_name].to_s.strip
    last_name = attrs[:last_name].to_s.strip
    mail = attrs[:work_email].to_s.strip
    errors = []
    errors << "#{l(:field_employee_number)} #{l(:label_wk_is_required)}" if number.empty?
    errors << "#{l(:field_firstname)} #{l(:label_wk_is_required)}" if first_name.empty?
    errors << "#{l(:field_lastname)} #{l(:label_wk_is_required)}" if last_name.empty?
    errors << "#{l(:field_mail)} #{l(:label_wk_is_required)}" if mail.empty?
    if number.present? && WkUser.where(:employee_id => number).exists?
      errors << l(:error_wk_employee_number_taken, :number => number)
    end
    if errors.any?
      flash.now[:error] = errors.join('<br>')
      @employee = attrs.to_unsafe_h
      load_employee_form_options
      render :action => 'employee_new'
      return
    end
    user = attrs[:user_id].present? ? User.find_by(:id => attrs[:user_id]) : nil
    if user.present? && WkUser.where(:user_id => user.id).exists?
      flash.now[:error] = l(:error_wk_login_already_employee, :login => user.login)
      @employee = attrs.to_unsafe_h
      load_employee_form_options
      render :action => 'employee_new'
      return
    end
    if user.nil?
      user = User.new
      user.login = mail.split('@').first.to_s.gsub('+', '.').gsub(' ', '.')
      user.login = "employee#{WkUser.count + 1}" if user.login.blank?
      user.mail = mail
      user.status = User::STATUS_ACTIVE
      user.language = Setting.default_language
    end
    user.firstname = first_name
    user.lastname = last_name
    user.mail = mail if user.new_record?
    if user.save(:validate => false)
      wk = WkUser.find_or_initialize_by(:user_id => user.id)
      wk.employee_id = number
      wk.preferred_name = attrs[:preferred_name].to_s.strip.presence
      wk.join_date = parse_employee_date(attrs[:hire_date])
      wk.department_id = attrs[:department_id].presence
      wk.position_id = attrs[:position_id].presence
      wk.location_id = attrs[:location_id].presence
      wk.employment_type = attrs[:employment_type].presence
      wk.fte = attrs[:fte].presence || 1.0
      wk.job_grade_id = attrs[:job_grade_id].presence
      wk.cost_center_id = attrs[:cost_center_id].presence
      wk.legal_entity_id = attrs[:legal_entity_id].presence
      wk.probation_end_date = parse_employee_date(attrs[:probation_end_date])
      wk.contract_end_date = parse_employee_date(attrs[:contract_end_date])
      wk.emergency_contact = attrs[:emergency_contact].to_s.strip.presence
      wk.created_by_user_id = User.current.id
      if wk.save
        wk.save_address
        address = wk.address
        if address.present?
          address.work_phone = attrs[:work_phone].to_s.strip.presence
          address.home_phone = attrs[:personal_phone].to_s.strip.presence
          address.email = attrs[:personal_email].to_s.strip.presence
          address.address1 = attrs[:home_address].to_s.strip.presence
          address.save(:validate => false)
        end
        if attrs[:manager_id].present?
          user.update_column(:parent_id, attrs[:manager_id].to_i)
        end
        WkHrAuditLog.record!('employee.created', wk, { :employee_number => number })
        flash[:notice] = l(:notice_successful_create)
        redirect_to controller: 'wkuser', action: 'profile', user_id: user.id
        return
      end
      flash.now[:error] = wk.errors.full_messages.join('<br>')
    else
      flash.now[:error] = user.errors.full_messages.join('<br>')
    end
    @employee = attrs.to_unsafe_h
    load_employee_form_options
    render :action => 'employee_new'
  end

  def directory_scope
    @q = params[:q].to_s.strip
    @group_id = params[:group_id].presence
    @department_id = params[:department_id].presence
    @location_id = params[:location_id].presence
    @employment_type = params[:employment_type].presence
    @directory_status = params[:status].presence
    @groups = Group.where(type: 'Group').sorted.to_a
    scope = User.where(type: 'User').order(:firstname, :lastname)
    loc_ids = WkLocation.accessible_location_ids
    if loc_ids
      scope = scope.where(:id => WkUser.where(:location_id => loc_ids.presence || [-1]).pluck(:user_id))
    end
    if @group_id.present?
      scope = scope.in_group(@group_id)
    end
    if @q.present?
      like = Redmine::Database.postgresql? ? 'ILIKE' : 'LIKE'
      emp_ids = WkUser.where("employee_id #{like} ?", "%#{@q}%").pluck(:user_id)
      if emp_ids.any?
        scope = scope.where("firstname #{like} ? OR lastname #{like} ? OR login #{like} ? OR mail #{like} ? OR id IN (?)", "%#{@q}%", "%#{@q}%", "%#{@q}%", "%#{@q}%", emp_ids)
      else
        scope = scope.where("firstname #{like} ? OR lastname #{like} ? OR login #{like} ? OR mail #{like} ?", "%#{@q}%", "%#{@q}%", "%#{@q}%", "%#{@q}%")
      end
    end
    if @department_id.present?
      scope = scope.where(:id => WkUser.where(:department_id => @department_id).pluck(:user_id))
    end
    if @location_id.present?
      scope = scope.where(:id => WkUser.where(:location_id => @location_id).pluck(:user_id))
    end
    if @employment_type.present?
      scope = scope.where(:id => WkUser.where(:employment_type => @employment_type).pluck(:user_id))
    end
    if @directory_status.present?
      status_code = { 'current' => 1, 'registered' => 2, 'locked' => 3 }.fetch(@directory_status.to_s, nil)
      scope = status_code.present? ? scope.where(:status => status_code) : scope
    else
      scope = scope.where(:status => 1)
    end
    @active_count = User.where(type: 'User', status: 1).count
    @departments = WkCrmEnumeration.where(:enum_type => 'DP').order(:name).to_a
    @locations = WkLocation.order(:name).to_a
    scope
  end

  # One row per employee: number, name, login, e-mail, department, location.
  def directory_csv(scope)
    lines = []
    lines << ['employee_number', 'first_name', 'last_name', 'login', 'work_email', 'department', 'location'].to_csv
    scope.each do |user|
      wk = WkUser.where(:user_id => user.id).first
      department = wk&.department_id.present? ? WkCrmEnumeration.where(:id => wk.department_id).pluck(:name).first : nil
      location = wk&.location_id.present? ? WkLocation.where(:id => wk.location_id).pluck(:name).first : nil
      lines << [wk&.employee_id, user.firstname, user.lastname, user.login, user.mail, department, location].to_csv
    end
    lines.join
  end

  def directory_pdf(scope)
    status_labels = { 1 => l(:status_active), 2 => l(:status_registered), 3 => l(:status_locked) }
    pdf = Redmine::Export::PDF::ITCPDF.new(current_language, 'L')
    pdf.set_title(l(:label_wk_directory))
    pdf.add_page
    pdf.SetFontStyle('B', 14)
    pdf.RDMCell(0, 8, l(:label_wk_directory), 0, 1)
    pdf.Ln(2)
    cols = [
      [l(:field_employee_number), 24],
      [l(:field_user), 40],
      [l(:field_mail), 55],
      [l(:label_position), 36],
      [l(:label_wk_department), 34],
      [l(:label_wk_manager), 34],
      [l(:label_wk_location), 30],
      [l(:field_status), 24]
    ]
    pdf.SetFontStyle('B', 8)
    pdf.SetFillColor(238, 241, 246)
    cols.each_with_index do |(label, width), idx|
      pdf.RDMCell(width, 6, label.to_s, 1, (idx == cols.length - 1 ? 1 : 0), 'L', 1)
    end
    pdf.SetFontStyle('', 8)
    scope.each do |user|
      wk = user.wk_user
      values = [
        wk&.employee_id.presence || '',
        user.name,
        user.mail.to_s,
        wk&.position&.name.presence || '',
        wk&.department&.name.presence || '',
        user.supervisor&.name.presence || '',
        wk&.location&.name.presence || '',
        status_labels[user.status] || l(:status_locked)
      ]
      cols.each_with_index do |(_, width), idx|
        pdf.RDMCell(width, 6, values[idx].to_s, 1, (idx == cols.length - 1 ? 1 : 0), 'L')
      end
    end
    pdf.output
  end

  private
  def load_employee_form_options
    @departments = WkCrmEnumeration.where(:enum_type => 'DEPARTMENT', :active => true).order(:position, :name).to_a
    @positions = WkCrmEnumeration.where(:enum_type => 'PS', :active => true).order(:position, :name).to_a
    @locations = WkLocation.order(:name).to_a
    @managers = User.active.order(:firstname, :lastname).limit(300).to_a
    @logins = User.active.order(:login).limit(300).to_a
    @employment_types = WkUser::EMPLOYMENT_TYPES.map { |t| [l("label_wk_employment_type_#{t}"), t] }
    @job_grades = WkCrmEnumeration.where(:enum_type => 'JG', :active => true).order(:position, :name).pluck(:name, :id)
    @cost_centers = WkCrmEnumeration.where(:enum_type => 'CC', :active => true).order(:position, :name).pluck(:name, :id)
    @legal_entities = WkCrmEnumeration.where(:enum_type => 'LE', :active => true).order(:position, :name).pluck(:name, :id)
  end

  def parse_employee_date(value)
    return nil if value.blank?
    Date.parse(value.to_s)
  rescue ArgumentError
    nil
  end



  def load_employment_options
    @employment_types = WkUser::EMPLOYMENT_TYPES.map { |t| [l("label_wk_employment_type_#{t}"), t] }
    @job_grades = WkCrmEnumeration.where(enum_type: 'JG', active: true).order(:position, :name).pluck(:name, :id)
    @cost_centers = WkCrmEnumeration.where(enum_type: 'CC', active: true).order(:position, :name).pluck(:name, :id)
    @legal_entities = WkCrmEnumeration.where(enum_type: 'LE', active: true).order(:position, :name).pluck(:name, :id)
    @departments = WkCrmEnumeration.where(enum_type: 'DP', active: true).order(:position, :name).pluck(:name, :id)
    @positions = WkCrmEnumeration.where(enum_type: 'PS', active: true).order(:position, :name).pluck(:name, :id)
    @locations = WkLocation.order(:name).pluck(:name, :id)
    @managers = User.active.order(:firstname, :lastname).limit(500).pluck(:firstname, :lastname, :id)
                    .map { |f, l, i| ["#{f} #{l}".strip, i] }
  end

	def set_filter_session
		@filters = [:group_id, :name, :status]
		super(@filters)
  end

  def get_filter(key)
    return session[controller_name] && session[controller_name][key]
  end

	def check_perm_and_redirect
		@user = User.find_by(id: params[:id] || "")
		unless validateERPPermission('A_EMP') && @user.present?
			render_403
			return
		end
	end

  def check_show_perm
    @user = User.find_by(id: params[:id] || "")
    unless @user.present? && (validateERPPermission('A_EMP') || @user.id == User.current.id)
      render_403
      return
    end
  end

	def check_save_perm
    @user = User.find_by(id: params[:id] || "")
    unless validateERPPermission('A_EMP') && @user.present? && @user&.id != User.current.id
        render_403
        return
    end
	end

  def check_hr_admin_perm
    unless validateERPPermission('A_EMP')
      render_403
      return
    end
  end


  # Options for the ERPmine fieldset of the employee edit form.
  def load_employee_edit_options
    @marital_types = WkCrmEnumeration.where(:enum_type => 'MS', :active => true).order(:position, :name).pluck(:name, :id)
    @emergency_types = WkCrmEnumeration.where(:enum_type => 'EC', :active => true).order(:position, :name).pluck(:name, :id)
    @dept_sections = WkCrmEnumeration.where(:enum_type => 'DS', :active => true).order(:position, :name).pluck(:name, :id)
    @legal_entities = WkCrmEnumeration.where(:enum_type => 'LE', :active => true).order(:position, :name).pluck(:name, :id)
    @permitted_locations = WkLocation.order(:name).pluck(:name, :id)
    @shifts = WkShift.order(:name).pluck(:name, :id)
    @roles = Role.order(:position, :name).pluck(:name, :id)
    @currencies = employee_currency_list
  end

  def employee_currency_list
    Object.new.extend(WkexpenseHelper).options_for_currency.map(&:last)
  end

  # The ERPmine employee record keeps fields the scraped form does not show; the
  # edit form carries them in its own fieldset. account_number / tax_id / ss_id
  # are encrypted, so they are only replaced when a new value is typed in.
  def apply_employee_legacy_fields(wk_user, attrs)
    wk_user.bank_name = attrs[:bank_name].to_s.strip.presence if attrs.key?(:bank_name)
    wk_user.bank_code = attrs[:bank_code].to_s.strip.presence if attrs.key?(:bank_code)
    wk_user.account_number = attrs[:account_number].to_s.strip if attrs[:account_number].present?
    wk_user.tax_id = attrs[:tax_id].to_s.strip if attrs[:tax_id].present?
    wk_user.ss_id = attrs[:ss_id].to_s.strip if attrs[:ss_id].present?
    wk_user.retirement_account = attrs[:retirement_account].to_s.strip.presence if attrs.key?(:retirement_account)
    wk_user.state_insurance = attrs[:state_insurance].to_s.strip.presence if attrs.key?(:state_insurance)
    wk_user.birth_date = parse_employee_date(attrs[:birth_date]) if attrs.key?(:birth_date)
    wk_user.gender = attrs[:gender].presence if attrs.key?(:gender)
    wk_user.marital_id = attrs[:marital_id].presence if attrs.key?(:marital_id)
    wk_user.emerg_type_id = attrs[:emerg_type_id].presence if attrs.key?(:emerg_type_id)
    wk_user.dept_section_id = attrs[:dept_section_id].presence if attrs.key?(:dept_section_id)
    wk_user.perm_location = attrs[:perm_location].presence if attrs.key?(:perm_location)
    wk_user.role_id = attrs[:role_id].presence if attrs.key?(:role_id)
    wk_user.shift_id = attrs[:shift_id].presence if attrs.key?(:shift_id)
    wk_user.is_schedulable = to_boolean(attrs[:is_schedulable]) if attrs.key?(:is_schedulable)
    wk_user.auto_approve_device = to_boolean(attrs[:auto_approve_device]) if attrs.key?(:auto_approve_device)
    wk_user.allow_multi_device = to_boolean(attrs[:allow_multi_device]) if attrs.key?(:allow_multi_device)
    wk_user.id1 = attrs[:id1].to_s.strip.presence if attrs.key?(:id1)
    wk_user.id2 = attrs[:id2].to_s.strip.presence if attrs.key?(:id2)
    wk_user.id3 = attrs[:id3].to_s.strip.presence if attrs.key?(:id3)
    wk_user.custom_number1 = attrs[:custom_number1].presence if attrs.key?(:custom_number1)
    wk_user.custom_number2 = attrs[:custom_number2].presence if attrs.key?(:custom_number2)
    wk_user.custom_date1 = parse_employee_date(attrs[:custom_date1]) if attrs.key?(:custom_date1)
    wk_user.custom_date2 = parse_employee_date(attrs[:custom_date2]) if attrs.key?(:custom_date2)
    wk_user.notes = attrs[:notes].to_s.presence if attrs.key?(:notes)
    wk_user.legal_entity_id = attrs[:legal_entity_id].presence if attrs.key?(:legal_entity_id)
    wk_user.billing_rate = attrs[:billing_rate].presence if attrs.key?(:billing_rate)
    wk_user.billing_currency = attrs[:billing_currency].presence if attrs.key?(:billing_currency)
  end

  def apply_employee_address_fields(address, attrs)
    address.mobile = attrs[:mobile] if attrs.key?(:mobile)
    address.fax = attrs[:fax] if attrs.key?(:fax)
    address.website = attrs[:website] if attrs.key?(:website)
    address.address2 = attrs[:address2] if attrs.key?(:address2)
    address.city = attrs[:city] if attrs.key?(:city)
    address.state = attrs[:state] if attrs.key?(:state)
    address.country = attrs[:country] if attrs.key?(:country)
    address.pin = attrs[:pin] if attrs.key?(:pin)
  end


  def handle_attachments
    result = save_attachments(@user.id, params[:attachments], params[:container_type])
    result.is_a?(String) ? [result] : []
  end

  public

  def directory
    unless validateERPPermission('A_EMP')
      (api_request? || request.format.csv? || request.format.pdf?) ? render_403 : profile
      return
    end
    render_directory
  end

  def render_directory
    scope = directory_scope
    if request.format.csv?
      send_data directory_csv(scope), :type => 'text/csv', :filename => 'directory.csv'
      return
    end
    if request.format.pdf?
      send_data directory_pdf(scope), :type => 'application/pdf', :filename => 'directory.pdf'
      return
    end
    @q = params[:q].to_s.strip
    @employee_count = scope.count
    @employee_pages = Paginator.new @employee_count, per_page_option, params["page"]
    @employees = scope.limit(@employee_pages.per_page).offset(@employee_pages.offset).to_a
    render :action => 'directory', :layout => !request.xhr?
  end

  # Saves the directory filters as a named view.
  def directory_view_save
    view = WkSavedView.new(:user_id => User.current.id, :view_key => 'directory')
    view.name = params[:view].to_h['name'].to_s.strip
    view.shared = params[:view].to_h['shared'].to_s == '1'
    view.params_json = { :q => params[:q], :department_id => params[:department_id],
                         :location_id => params[:location_id], :status => params[:status],
                         :employment_type => params[:employment_type] }.to_json
    if view.name.blank?
      flash[:error] = l(:error_wk_view_name_required)
    elsif view.save
      flash[:notice] = l(:notice_successful_update)
    else
      flash[:error] = view.errors.full_messages.join('<br>')
    end
    redirect_to action: 'directory'
  end

  def org_chart
    @org_tab = 'org_chart'
    @users = User.active.includes(:wk_user => [:position, :department]).order(:firstname, :lastname).to_a
    @by_manager = @users.group_by { |u| u.parent_id }
    @dept_count = @users.map { |u| u.wk_user&.department_id }.compact.uniq.size
  end

  ORG_ENUM_TYPES = %w[DP PS JG CC].freeze

  # The Organization page (nav entry) renders the scraped organization screen
  # of wkorg#index, so the two entry points cannot drift apart.
  def organization
    @enum_type = params[:org_tab].to_s.presence == 'positions' ? 'PS' : (params[:enum_type].to_s.presence || 'DP')
    @org_tab = { 'DP' => 'departments', 'PS' => 'positions', 'JG' => 'job_grades', 'CC' => 'cost_centers' }.fetch(@enum_type, 'departments')
    @title = l(WkorgController::TITLES[@enum_type]) if WkorgController::TITLES[@enum_type]
    @entries = WkCrmEnumeration.where(:enum_type => @enum_type).order(:position, :name).to_a
    lookup_ids = @entries.flat_map { |e| [e.department_id, e.job_grade_id] }.compact.uniq
    @lookup_names = WkCrmEnumeration.where(:id => lookup_ids).pluck(:id, :name).to_h
    @entry = WkCrmEnumeration.new(:enum_type => @enum_type)
    if @enum_type == 'DP'
      @department_tree = WkOrgTree.build(@entries)
      @department_counts = WkUser.where.not(:department_id => nil).group(:department_id).count
      head_ids = @entries.map(&:head_employee_id).compact.uniq
      @head_names = User.where(:id => head_ids).pluck(:id, :firstname, :lastname)
                        .each_with_object({}) { |(id, first, last), out| out[id] = "#{first} #{last}".strip }
    end
    render :template => 'wkorg/index'
  end

  def org_enum_save
    enum_type = params[:enum_type].to_s
    unless ORG_ENUM_TYPES.include?(enum_type)
      flash[:error] = l(:notice_not_authorized)
      redirect_to action: 'organization', org_tab: params[:org_tab]
      return
    end

    entry = params[:enum_id].present? ? WkCrmEnumeration.find_by(id: params[:enum_id]) : WkCrmEnumeration.new
    if entry.nil?
      flash[:error] = l(:notice_not_authorized)
      redirect_to action: 'organization', org_tab: params[:org_tab]
      return
    end

    entry.name = params[:enum_name]
    entry.position = params[:enum_position]
    entry.active = params[:enum_active].to_s == '1'
    entry.enum_type = enum_type

    if entry.save
      flash[:notice] = l(:notice_successful_update)
    else
      flash[:error] = entry.errors.full_messages.join("<br>")
    end
    redirect_to action: 'organization', org_tab: params[:org_tab]
  end

  def org_enum_destroy
    entry = WkCrmEnumeration.find_by(id: params[:enum_id], enum_type: ORG_ENUM_TYPES)
    if entry.nil?
      flash[:error] = l(:notice_not_authorized)
    else
      used = WkUser.where(department_id: entry.id).or(WkUser.where(position_id: entry.id))
                   .or(WkUser.where(job_grade_id: entry.id)).or(WkUser.where(cost_center_id: entry.id)).exists?
      if used
        flash[:error] = l(:error_wk_org_unit_in_use)
      else
        entry.destroy
        flash[:notice] = l(:notice_successful_delete)
      end
    end
    redirect_to action: 'organization', org_tab: params[:org_tab]
  end

end
