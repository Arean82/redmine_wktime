# ERPmine - ERP for service industry
# Copyright (C) 2011-  Adhi software pvt ltd
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.

class WktrainingController < WkbaseController
  menu_item :wkhradmin
  menu_item :wkattendance, :only => [:catalog, :team]
  include WktimeHelper

  before_action :require_login
  before_action :check_admin_perm, :only => [:save_course, :destroy_course, :assign, :destroy_assignment,
                                              :requirement_save, :requirement_destroy, :attendee_add, :attendee_destroy,
                                              :course_save, :course_archive, :session_status, :attendee_save,
                                              :course_new, :course_edit, :session_new, :session_edit, :requirement_new]

  def index
    @training_tab = params[:t_tab].presence || 'my'
    @is_hr_admin = validateERPPermission('A_EMP')
    if @training_tab == 'admin' && !@is_hr_admin
      render_403
      return
    end
    @training_tab = 'my' if !@is_hr_admin && @training_tab == 'team'
    @current_menu_item = (@training_tab == 'admin' ? :wkhradmin : :wkattendance)

    @q = params[:q].to_s.strip
    @status = params[:status].presence
    @department_id = params[:department_id].presence
    @course_id = params[:course_id].presence
    @mandatory_filter = params[:mandatory].presence
    @due_from = params[:due_from].presence
    @due_to = params[:due_to].presence
    @selected_user_id = @is_hr_admin ? params[:user_id].presence : User.current.id.to_s
    @show_employee_col = @is_hr_admin && (@selected_user_id.blank? || @selected_user_id.to_i != User.current.id)
    needle = @q.downcase

    @all_courses = WkTraining.order(:name).to_a
    @courses = WkTraining.active_courses
    @mandatory_courses = WkTraining.mandatory
    @departments = @is_hr_admin ? WkCrmEnumeration.where(:enum_type => 'DP').order(:name).to_a : []
    @all_users = @is_hr_admin ? User.active.order(:firstname, :lastname).to_a : []
    dept_user_ids = (@is_hr_admin && @department_id.present?) ? WkUser.where(:department_id => @department_id).pluck(:user_id) : nil

    my_scope = WkTrainingAssignment.includes(:training, :user).order(:due_date, :id)
    if @is_hr_admin
      my_scope = my_scope.where(:user_id => @selected_user_id) if @selected_user_id.present?
      my_scope = my_scope.where(:user_id => dept_user_ids) unless dept_user_ids.nil?
    else
      my_scope = my_scope.where(:user_id => User.current.id)
    end
    my_scope = my_scope.where(:training_id => @course_id) if @course_id.present?
    if @due_from.present?
      from_date = (Date.parse(@due_from) rescue nil)
      my_scope = my_scope.where('due_date >= ?', from_date) if from_date.present?
    end
    if @due_to.present?
      to_date = (Date.parse(@due_to) rescue nil)
      my_scope = my_scope.where('due_date <= ?', to_date) if to_date.present?
    end

    @my_assignments = my_scope.to_a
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
      @my_assignments = @my_assignments.select do |a|
        a.training&.name.to_s.downcase.include?(needle) ||
          a.training&.code.to_s.downcase.include?(needle) ||
          a.training&.category.to_s.downcase.include?(needle) ||
          a.user&.name.to_s.downcase.include?(needle)
      end
    end

    @my_assignment_count = @my_assignments.size
    @my_pages = Paginator.new(@my_assignment_count, per_page_option, params['page'])
    @my_assignments_page = @my_assignments.slice(@my_pages.offset, @my_pages.per_page) || []

    @my_course_ids = @my_assignments.map(&:training_id).uniq
    @my_sessions = WkTrainingSession.where(:training_id => @my_course_ids, :status => 'scheduled')
                                    .where('starts_at >= ?', Time.current).includes(:training)
                                    .order(:starts_at).to_a
    if @q.present?
      @my_sessions = @my_sessions.select do |s|
        s.training&.name.to_s.downcase.include?(needle) || s.location.to_s.downcase.include?(needle)
      end
    end
    session_ids = @my_sessions.map(&:id)
    @session_attendee_counts = session_ids.any? ? WkTrainingSessionAttendee.where(:session_id => session_ids).group(:session_id).count : {}
    trainer_ids = @my_sessions.map(&:trainer_user_id).compact.uniq
    @session_trainer_names = trainer_ids.any? ? User.where(:id => trainer_ids).pluck(:id, :firstname, :lastname).each_with_object({}) { |(id, f, ln), h| h[id] = "#{f} #{ln}".strip } : {}
    @my_mandatory = @my_assignments.select { |a| a.training.present? && a.training.is_mandatory }.to_a
    @my_completed = @my_assignments.select { |a| a.status == 'completed' }.to_a
    @my_overdue_count = @my_assignments.count { |a| a.overdue? || a.status == 'expired' }

    if @is_hr_admin
      dept_name_filter  = @department_id.present? ? WkCrmEnumeration.where(:id => @department_id).pick(:name).to_s : nil
      @team_user_ids    = User.where(:parent_id => User.current.id).pluck(:id)
      @team_assignments = WkTrainingAssignment.where(:user_id => @team_user_ids).includes(:training, :user).order(:due_date)
      @completion_by_course = WkTrainingAssignment.completed.group(:training_id).count
      @assigned_by_course   = WkTrainingAssignment.group(:training_id).count
      overdue_scope = WkTrainingAssignment.pending.where('due_date IS NOT NULL AND due_date < ?', Date.current)
                                          .includes(:training, :user).order(:due_date)
      overdue_scope = overdue_scope.where(:user_id => dept_user_ids) unless dept_user_ids.nil?
      overdue_scope = overdue_scope.where(:status => @status) if @status.present?
      @overdue_assignments = overdue_scope.to_a
      due_soon_scope = WkTrainingAssignment.pending.where(:due_date => Date.current..(Date.current + 7))
                                           .includes(:training, :user).order(:due_date)
      due_soon_scope = due_soon_scope.where(:user_id => dept_user_ids) unless dept_user_ids.nil?
      due_soon_scope = due_soon_scope.where(:status => @status) if @status.present?
      @due_soon_assignments = due_soon_scope.to_a
      @compliance_by_department = compliance_by_department
      if dept_name_filter.present?
        @compliance_by_department = @compliance_by_department.select { |row| row[:department].to_s == dept_name_filter }
      end
      if @q.present?
        @compliance_by_department = @compliance_by_department.select { |row| row[:department].to_s.downcase.include?(needle) }
        @overdue_assignments = @overdue_assignments.select do |a|
          a.user&.name.to_s.downcase.include?(needle) || a.training&.name.to_s.downcase.include?(needle)
        end
        @due_soon_assignments = @due_soon_assignments.select do |a|
          a.user&.name.to_s.downcase.include?(needle) || a.training&.name.to_s.downcase.include?(needle)
        end
      end
      mandatory_assignments       = WkTrainingAssignment.where(:training_id => WkTraining.mandatory.pluck(:id))
      @people_with_mandatory      = mandatory_assignments.distinct.count(:user_id)
      @mandatory_assigned_count   = mandatory_assignments.count
      @mandatory_completed_count  = mandatory_assignments.where(:status => 'completed').count
      @compliant_percent          = @mandatory_assigned_count.zero? ? nil : (100 * @mandatory_completed_count) / @mandatory_assigned_count
      @pending_approval_count     = WkTrainingAssignment.where(:approval_state => 'pending').count
      pending_comp_scope = WkTrainingAssignment.where(:approval_state => 'pending').includes(:user, :training).order(:completed_on)
      pending_comp_scope = pending_comp_scope.where(:user_id => dept_user_ids) unless dept_user_ids.nil?
      @pending_completions = pending_comp_scope.to_a
      if @q.present?
        @pending_completions = @pending_completions.select do |a|
          a.user&.name.to_s.downcase.include?(needle) || a.training&.name.to_s.downcase.include?(needle)
        end
      end
      @upcoming_sessions     = WkTrainingSession.where(:status => 'scheduled').where('starts_at >= ?', Time.current)
                                                .includes(:training).order(:starts_at).to_a
      if @q.present?
        @upcoming_sessions = @upcoming_sessions.select do |s|
          s.training&.name.to_s.downcase.include?(needle) || s.location.to_s.downcase.include?(needle)
        end
      end
      @prerequisites         = WkTraining.where(:active => true, :archived => false).order(:name).to_a
    else
      @departments = []
      @team_user_ids = []
      @team_assignments = []
      @all_courses = []
      @all_users = []
      @completion_by_course = {}
      @assigned_by_course = {}
    end
    respond_to do |format|
      format.html { render :index }
      format.csv do
        require 'csv'
        csv_data = CSV.generate(:headers => true) do |csv|
          csv << ['Employee', 'Course', 'Code', 'Category', 'Delivery', 'Mandatory', 'Status', 'Approval', 'Score', 'Due Date', 'Completed On', 'Expiry Date']
          @my_assignments.each do |a|
            delivery = a.training&.delivery.to_s
            csv << [
              a.user&.name.to_s,
              a.training&.name.to_s,
              a.training&.code.to_s,
              a.training&.category.to_s,
              delivery.present? ? l("label_wk_delivery_#{delivery}") : '',
              a.training&.is_mandatory ? 'Yes' : 'No',
              a.overdue? ? 'Overdue' : a.status.to_s,
              a.approval_state.to_s,
              a.score.to_s,
              a.due_date&.to_s,
              a.completed_on&.to_s,
              a.expiry_date&.to_s
            ]
          end
        end
        send_data csv_data, :filename => 'training_assignments.csv', :type => 'text/csv; charset=utf-8'
      end
    end
  end

  # Training catalogue: every active course with its assignment counts.
  # One course with its assignments and sessions.
  def course_show
    @course = WkTraining.find_by(:id => params[:id])
    if @course.nil?
      render_404
      return
    end
    @assignments = WkTrainingAssignment.where(:training_id => @course.id).includes(:user).to_a
    @sessions = WkTrainingSession.where(:training_id => @course.id).order(:starts_at).to_a
    @upcoming_sessions = @sessions.select { |s| s.status == 'scheduled' && s.starts_at.present? && s.starts_at >= Time.current }
  end

  def catalog
    @q = params[:q].to_s.strip
    @category = params[:category].presence
    @delivery = params[:delivery].presence
    @show_archived = params[:archived].to_s == '1'

    scope = WkTraining.where(:active => true)
    scope = scope.where(:archived => false) unless @show_archived
    scope = scope.where(:category => @category) if @category.present?
    scope = scope.where(:delivery => @delivery) if @delivery.present?
    if @q.present?
      needle = @q.downcase
      scope = scope.to_a.select { |c| c.name.to_s.downcase.include?(needle) || c.code.to_s.downcase.include?(needle) }
    end
    @courses = scope.respond_to?(:order) ? scope.order(:name).to_a : scope
    @assigned_counts = WkTrainingAssignment.where(:training_id => @courses.map(&:id)).group(:training_id).count
    @completed_counts = WkTrainingAssignment.where(:training_id => @courses.map(&:id), :status => 'completed')
                                            .group(:training_id).count
    all = WkTraining.where(:active => true).to_a
    @categories = all.map(&:category).compact.uniq.sort
    @deliveries = all.map(&:delivery).compact.uniq.sort
    @is_hr_admin = validateERPPermission('A_EMP')
    @prerequisites = WkTraining.where(:active => true, :archived => false).order(:name).to_a
    @next_sessions = WkTrainingSession.where(:training_id => @courses.map(&:id), :status => 'scheduled')
                                      .where('starts_at >= ?', Time.current).order(:starts_at)
                                      .group_by(&:training_id).transform_values(&:first)
  end

  def course_new
    @course = WkTraining.new(:active => true)
    @prerequisites = WkTraining.where(:active => true, :archived => false).order(:name).to_a
    render :course_form
  end

  def course_edit
    @course = WkTraining.find_by(:id => params[:id])
    if @course.nil?
      render_404
      return
    end
    @prerequisites = WkTraining.where(:active => true, :archived => false).where.not(:id => @course.id).order(:name).to_a
    render :course_form
  end

  def course_save
    course = params[:id].present? ? WkTraining.find_by(:id => params[:id]) : WkTraining.new
    if course.nil?
      render_403
      return
    end
    attrs = params[:course] || {}
    course.name = attrs[:name]
    course.code = attrs[:code]
    course.category = attrs[:category]
    course.delivery = attrs[:delivery].presence
    course.duration_hours = attrs[:duration_hours].presence
    course.provider = attrs[:provider]
    course.valid_months = attrs[:valid_months].presence
    course.description = attrs[:description]
    course.is_mandatory = attrs[:is_mandatory].to_s == '1'
    course.approval_required = attrs[:approval_required].to_s == '1'
    course.cost_per_participant = attrs[:cost_per_participant].presence
    course.currency = attrs[:currency]
    course.active = attrs[:active].to_s == '1'
    course.prerequisites = Array(attrs[:prerequisite_ids]).reject(&:blank?).join(',')
    course.created_by_user_id = User.current.id if course.new_record?
    if course.save
      flash[:notice] = l(:notice_successful_update)
      redirect_to action: 'course_show', id: course.id
    else
      flash[:error] = course.errors.full_messages.join('<br>')
      @prerequisites = WkTraining.where(:active => true, :archived => false).where.not(:id => course.id).order(:name).to_a
      render :course_form
    end
  end

  def course_archive
    course = WkTraining.find_by(:id => params[:id])
    if course.nil?
      render_403
      return
    end
    course.update(:archived => true)
    flash[:notice] = l(:notice_successful_update)
    redirect_to action: 'course_show', id: course.id
  end

  def session_new
    course = WkTraining.find_by(:id => params[:id])
    if course.nil?
      render_404
      return
    end
    @session_row = WkTrainingSession.new(:training_id => course.id, :status => 'scheduled')
    @trainers = User.active.order(:firstname, :lastname).to_a
    render :session_form
  end

  def session_edit
    @session_row = WkTrainingSession.find_by(:id => params[:id])
    if @session_row.nil?
      render_404
      return
    end
    @trainers = User.active.order(:firstname, :lastname).to_a
    render :session_form
  end

  def session_show
    @session_row = WkTrainingSession.find_by(:id => params[:id])
    if @session_row.nil?
      render_404
      return
    end
    allowed = validateERPPermission('A_EMP') ||
              WkTrainingSessionAttendee.exists?(:session_id => @session_row.id, :user_id => User.current.id) ||
              WkTrainingAssignment.exists?(:training_id => @session_row.training_id, :user_id => User.current.id)
    unless allowed
      render_403
      return
    end
    @attendees = WkTrainingSessionAttendee.includes(:user).where(:session_id => @session_row.id).order(:id).to_a
  end

  def session_status
    session_row = WkTrainingSession.find_by(:id => params[:id])
    status = params[:status].to_s
    if session_row.nil? || !WkTrainingSession::STATUSES.include?(status)
      render_403
      return
    end
    session_row.update(:status => status)
    flash[:notice] = l(:notice_successful_update)
    redirect_to action: 'session_show', id: session_row.id
  end

  def attendee_save
    attendee = WkTrainingSessionAttendee.find_by(:id => params[:id])
    if attendee.nil?
      render_403
      return
    end
    attendee.attendance = params[:attendance].presence
    attendee.result = params[:result].presence
    attendee.score = params[:score].presence
    attendee.completed_on = params[:completed_on].presence
    attendee.certificate = params[:certificate]
    if attendee.save
      flash[:notice] = l(:notice_successful_update)
    else
      flash[:error] = attendee.errors.full_messages.join('<br>')
    end
    redirect_to action: 'session_show', id: attendee.session_id
  end

  def completion_new
    @completion = WkTrainingAssignment.new
    @courses = WkTraining.where(:active => true, :archived => false).order(:name).to_a
    @employee = params[:employee_id].present? ? User.find_by(:id => params[:employee_id]) : User.current
    @employee = User.current if @employee.nil? || (@employee.id != User.current.id && !validateERPPermission('A_EMP'))
  end

  def completion_save
    attrs = params[:completion] || {}
    course = WkTraining.find_by(:id => attrs[:training_id])
    if course.nil?
      flash[:error] = l(:error_wk_training_assign_invalid)
      redirect_to action: 'completion_new'
      return
    end
    employee = params[:employee_id].present? ? User.find_by(:id => params[:employee_id]) : User.current
    if employee.nil? || (employee.id != User.current.id && !validateERPPermission('A_EMP'))
      render_403
      return
    end
    assignment = WkTrainingAssignment.find_or_initialize_by(:training_id => course.id, :user_id => employee.id)
    assignment.status = 'completed'
    assignment.assigned_on ||= Date.current
    assignment.assigned_by_user_id ||= User.current.id
    assignment.completed_on = attrs[:completed_on].presence || Date.current
    assignment.expiry_date = attrs[:expiry_date].presence
    assignment.provider = attrs[:provider]
    assignment.score = attrs[:score].presence
    assignment.certificate = attrs[:certificate]
    assignment.notes = attrs[:notes]
    if assignment.save
      flash[:notice] = l(:notice_successful_update)
      redirect_to '/wkuser/training?status=completed'
    else
      flash[:error] = assignment.errors.full_messages.join('<br>')
      @completion = assignment
      @courses = WkTraining.where(:active => true, :archived => false).order(:name).to_a
      render :completion_new
    end
  end

  # Team training: the direct reports and their assignments.
  def team
    @q = params[:q].to_s.strip
    @is_hr_admin = validateERPPermission('A_EMP')
    team_scope = @is_hr_admin ? User.active : User.active.where(:parent_id => User.current.id)
    @team = team_scope.order(:firstname, :lastname).to_a
    if @q.present?
      needle = @q.downcase
      @team = @team.select { |u| u.name.to_s.downcase.include?(needle) }
    end
    @assignments = WkTrainingAssignment.where(:user_id => @team.map(&:id)).includes(:training)
                                       .order(:due_date).to_a
    @by_user = @assignments.group_by(&:user_id)
    wk_users = WkUser.where(:user_id => @team.map(&:id)).index_by(&:user_id)
    departments = WkCrmEnumeration.where(:enum_type => 'DP').pluck(:id, :name).to_h
    @rows = @team.map do |u|
      list = @by_user[u.id] || []
      mandatory = list.select { |a| a.training.present? && a.training.is_mandatory }
      overdue = mandatory.count { |a| a.status != 'completed' && a.due_date.present? && a.due_date < Date.current }
      status = if mandatory.empty?
                 l(:label_wk_none)
               elsif overdue.positive?
                 l(:label_wk_overdue)
               elsif mandatory.all? { |a| a.status == 'completed' }
                 l(:label_wk_completed)
               else
                 l(:field_status)
               end
      { :user => u, :department => departments[wk_users[u.id]&.department_id].to_s,
        :mandatory => mandatory.size, :overdue => overdue, :status => status }
    end
  end

  # Per-employee training overview.
  def employees
    if params[:id].present?
      @employee = User.find_by(:id => params[:id])
      if @employee.nil?
        render_404
        return
      end
      unless validateERPPermission('A_EMP') || @employee.id == User.current.id || @employee.parent_id == User.current.id
        render_403
        return
      end
      list = WkTrainingAssignment.where(:user_id => @employee.id).includes(:training).order(:due_date).to_a
      @mandatory = list.select { |a| a.training.present? && a.training.is_mandatory }
      @completed = list.select { |a| a.status == 'completed' }
      course_ids = list.map(&:training_id)
      @upcoming = WkTrainingSession.where(:training_id => course_ids, :status => 'scheduled')
                                   .where('starts_at >= ?', Time.current).includes(:training)
                                   .order(:starts_at).to_a
      render :employee_show
      return
    end
    @q = params[:q].to_s.strip
    @department_id = params[:department_id].presence
    @status = params[:status].presence
    @departments = WkCrmEnumeration.where(:enum_type => 'DP').order(:name).to_a
    scope = User.active.order(:firstname, :lastname)
    if @department_id.present?
      dept_user_ids = WkUser.where(:department_id => @department_id).pluck(:user_id)
      scope = scope.where(:id => dept_user_ids)
    end
    @users = scope.limit(500).to_a
    if @q.present?
      needle = @q.downcase
      @users = @users.select do |u|
        u.name.to_s.downcase.include?(needle) || u.login.to_s.downcase.include?(needle) || u.mail.to_s.downcase.include?(needle)
      end
    end
    @assignments = WkTrainingAssignment.includes(:training).order(:user_id, :due_date).to_a
    @by_user = @assignments.group_by(&:user_id)
    case @status
    when 'with_assigned'
      @users = @users.select { |u| (@by_user[u.id] || []).any? }
    when 'pending'
      @users = @users.select { |u| (@by_user[u.id] || []).any? { |a| a.status != 'completed' } }
    when 'completed'
      @users = @users.select do |u|
        list = @by_user[u.id] || []
        list.any? && list.all? { |a| a.status == 'completed' }
      end
    end
  end

  def sessions
    @training_tab = 'sessions'
    @is_hr_admin = validateERPPermission('A_EMP')
    render_403 unless @is_hr_admin
    @q = params[:q].to_s.strip
    @course_id = params[:course_id].presence
    @session_status = params[:status].presence
    scope = WkTrainingSession.includes(:training).order(:starts_at => :desc)
    scope = scope.where(:training_id => @course_id) if @course_id.present?
    scope = scope.where(:status => @session_status) if @session_status.present?
    @sessions = scope.to_a
    if @q.present?
      needle = @q.downcase
      @sessions = @sessions.select do |s|
        s.training&.name.to_s.downcase.include?(needle) || s.location.to_s.downcase.include?(needle)
      end
    end
    @courses = WkTraining.order(:name).to_a
    render :sessions
  end

  def save_session
    session_row = params[:session_id].present? ? WkTrainingSession.find_by(:id => params[:session_id]) : WkTrainingSession.new
    if session_row.nil?
      render_403
      return
    end
    attrs = param_hash(params[:training_session])
    session_row.training_id = params[:training_id]
    session_row.starts_at = attrs[:starts_at].presence || params[:starts_at]
    session_row.ends_at = (attrs[:ends_at].presence || params[:ends_at].presence)
    session_row.location = attrs[:location_name].presence || params[:location]
    session_row.capacity = (attrs[:capacity].presence || params[:capacity].presence)
    session_row.online_link = attrs[:online_url].presence || params[:online_link]
    session_row.trainer_user_id = (attrs[:trainer_user_id].presence || params[:trainer_user_id].presence)
    session_row.trainer_external = attrs[:trainer_name].presence || params[:trainer_external]
    session_row.enrolment_deadline = (attrs[:enrollment_deadline].presence || params[:enrolment_deadline].presence)
    session_row.notes = attrs[:notes].presence || params[:notes]
    session_row.status = params[:session_status].presence || session_row.status.presence || 'scheduled'
    if session_row.save
      flash[:notice] = l(:notice_successful_update)
    else
      flash[:error] = session_row.errors.full_messages.join('<br>')
    end
    redirect_to action: 'session_show', id: session_row.id
  end

  def destroy_session
    WkTrainingSession.find_by(:id => params[:id])&.destroy
    flash[:notice] = l(:notice_successful_delete)
    redirect_to action: 'sessions'
  end

  def save_course
    course = params[:training_id].present? ? WkTraining.find_by(:id => params[:training_id]) : WkTraining.new
    if course.nil?
      flash[:error] = l(:notice_not_authorized)
      redirect_to action: 'index', t_tab: 'admin'
      return
    end

    course.name = params[:course_name]
    course.description = params[:course_description]
    course.category = params[:course_category]
    course.is_mandatory = params[:course_mandatory].to_s == '1'
    course.duration_hours = params[:course_duration]
    course.active = params[:course_active].to_s == '1'
    course.created_by_user_id = User.current.id if course.new_record?

    if course.save
      flash[:notice] = l(:notice_successful_update)
    else
      flash[:error] = course.errors.full_messages.join("<br>")
    end
    redirect_to action: 'index', t_tab: 'admin'
  end

  def destroy_course
    course = WkTraining.find_by(:id => params[:id])
    if course.nil?
      flash[:error] = l(:notice_not_authorized)
    elsif course.assignments.exists?
      flash[:error] = l(:error_wk_training_in_use)
    else
      course.destroy
      flash[:notice] = l(:notice_successful_delete)
    end
    redirect_to action: 'index', t_tab: 'admin'
  end

  def assign
    course = WkTraining.find_by(:id => params[:training_id])
    user_ids = Array(params[:user_ids]).reject(&:blank?).map(&:to_i).uniq
    if course.nil? || user_ids.empty?
      flash[:error] = l(:error_wk_training_assign_invalid)
      redirect_to(params[:return_to] == 'my' ? '/wkuser/training' : { action: 'index', t_tab: 'admin' })
      return
    end

    created = 0
    skipped = 0
    user_ids.each do |uid|
      next unless User.exists?(:id => uid)
      assignment = WkTrainingAssignment.find_or_initialize_by(:training_id => course.id, :user_id => uid)
      if assignment.new_record?
        assignment.status = 'assigned'
        assignment.assigned_on = Date.current
        assignment.due_date = params[:due_date].presence
        assignment.assigned_by_user_id = User.current.id
        created += 1 if assignment.save
      else
        skipped += 1
      end
    end
    flash[:notice] = l(:notice_wk_training_assigned, :created => created, :skipped => skipped)
    redirect_to(params[:return_to] == 'my' ? '/wkuser/training' : { action: 'index', t_tab: 'admin' })
  end

  def update_assignment
    assignment = WkTrainingAssignment.find_by(:id => params[:assignment_id])
    if assignment.nil?
      render_403
      return
    end
    unless validateERPPermission('A_EMP') || assignment.user_id == User.current.id
      render_403
      return
    end

    status = params[:assignment_status].to_s
    unless WkTrainingAssignment::STATUSES.include?(status)
      flash[:error] = l(:error_wk_training_invalid_status)
      redirect_to action: 'index', t_tab: params[:t_tab].presence || 'my'
      return
    end

    assignment.status = status
    # A completion reported by the employee waits for an HR admin to approve it.
    if status == 'completed' && !validateERPPermission('A_EMP') && assignment.approval_state.blank?
      assignment.approval_state = 'pending'
    end
    assignment.due_date = params[:assignment_due_date].presence
    assignment.expiry_date = params[:assignment_expiry_date].presence
    assignment.score = params[:assignment_score].presence
    assignment.remarks = params[:assignment_remarks]

    if assignment.save
      flash[:notice] = l(:notice_successful_update)
    else
      flash[:error] = assignment.errors.full_messages.join("<br>")
    end
    redirect_to(params[:return_to] == 'my' ? '/wkuser/training' : { action: 'index', t_tab: params[:t_tab].presence || 'my' })
  end

  def destroy_assignment
    assignment = WkTrainingAssignment.find_by(:id => params[:id])
    if assignment
      assignment.destroy
      flash[:notice] = l(:notice_successful_delete)
    else
      flash[:error] = l(:notice_not_authorized)
    end
    redirect_to(params[:return_to] == 'my' ? '/wkuser/training' : { action: 'index', t_tab: 'admin' })
  end

  def session_attendees
    @session_row = WkTrainingSession.find_by(:id => params[:id])
    if @session_row.nil?
      render_403
      return
    end
    @q = params[:q].to_s.strip
    @attendee_status = params[:status].presence
    scope = WkTrainingSessionAttendee.includes(:user).where(:session_id => @session_row.id).order(:id)
    scope = scope.where(:status => @attendee_status) if @attendee_status.present?
    @attendees = scope.to_a
    if @q.present?
      needle = @q.downcase
      @attendees = @attendees.select do |a|
        a.user&.name.to_s.downcase.include?(needle) || a.note.to_s.downcase.include?(needle)
      end
    end
    @users = User.active.order(:firstname, :lastname).to_a
  end

  def attendee_add
    session_row = WkTrainingSession.find_by(:id => params[:id])
    user = User.find_by(:id => params[:user_id])
    if session_row.nil? || user.nil?
      flash[:error] = l(:notice_not_authorized)
      redirect_to action: 'sessions'
      return
    end
    if session_row.capacity.to_i > 0 && @attendees_count = WkTrainingSessionAttendee.where(:session_id => session_row.id).count
      if @attendees_count >= session_row.capacity.to_i
        flash[:error] = l(:error_wk_training_session_full, :capacity => session_row.capacity.to_i)
        redirect_to action: 'session_attendees', id: session_row.id
        return
      end
    end
    attendee = WkTrainingSessionAttendee.find_or_initialize_by(:session_id => session_row.id, :user_id => user.id)
    attendee.status = params[:status].presence || 'invited'
    attendee.attended_on = attendee.status == 'attended' ? Date.current : nil
    attendee.note = params[:note]
    attendee.created_by_user_id ||= User.current.id
    if attendee.save
      flash[:notice] = l(:notice_successful_update)
    else
      flash[:error] = attendee.errors.full_messages.join('<br>')
    end
    redirect_to action: 'session_attendees', id: session_row.id
  end

  def attendee_destroy
    attendee = WkTrainingSessionAttendee.find_by(:id => params[:id])
    session_id = attendee&.session_id
    attendee&.destroy
    flash[:notice] = l(:notice_successful_delete)
    redirect_to action: 'session_attendees', id: session_id
  end

  def requirement_new
    @courses = WkTraining.where(:active => true, :archived => false).order(:name).to_a
    @departments = WkCrmEnumeration.where(:enum_type => 'DP').order(:name).to_a
    @positions = WkCrmEnumeration.where(:enum_type => 'PS').order(:name).to_a
    @locations = WkLocation.order(:name).to_a
  end

  # Mandatory training rules: a course becomes required for every employee the
  # rule matches; the compliance report reads them.
  def requirements
    @q = params[:q].to_s.strip
    @course_id = params[:course_id].presence
    @target_kind = params[:target_kind].presence
    @due_kind = params[:due_kind].presence
    scope = WkTrainingRequirementRule.includes(:training).order(:id)
    scope = scope.where(:training_id => @course_id) if @course_id.present?
    scope = scope.where(:target_kind => @target_kind) if @target_kind.present?
    scope = scope.where(:due_kind => @due_kind) if @due_kind.present?
    @rules = scope.to_a
    if @q.present?
      needle = @q.downcase
      @rules = @rules.select do |r|
        r.name.to_s.downcase.include?(needle) || r.training&.name.to_s.downcase.include?(needle) ||
          r.target_value.to_s.downcase.include?(needle)
      end
    end
    @courses = WkTraining.order(:name).to_a
    @users = User.active.order(:firstname, :lastname).to_a
    @departments = WkCrmEnumeration.where(:enum_type => 'DP').order(:name).to_a
    @locations = WkLocation.order(:name).to_a
  end

  def requirement_save
    attrs = params[:requirement] || {}
    course = WkTraining.find_by(:id => attrs[:training_id])
    if course.nil? || attrs[:name].blank?
      flash[:error] = l(:notice_not_authorized)
      redirect_to action: 'requirements'
      return
    end
    rule = params[:id].present? ? WkTrainingRequirementRule.find_by(:id => params[:id]) : WkTrainingRequirementRule.new
    if rule.nil?
      render_403
      return
    end
    rule.name = attrs[:name]
    rule.training_id = course.id
    rule.target_kind = WkTrainingRequirementRule::TARGET_KINDS.include?(attrs[:target_kind].to_s) ? attrs[:target_kind].to_s : 'global'
    rule.target_value = rule.target_kind == 'employment_type' ? attrs[:target_value].presence : nil
    kind_ids = case rule.target_kind
               when 'department' then attrs[:department_ids]
               when 'position' then attrs[:position_ids]
               when 'location' then attrs[:location_ids]
               else nil
               end
    ids = kind_ids.presence || attrs[:target_ids]
    rule.target_ids = rule.target_kind == 'global' || rule.target_kind == 'employment_type' ? nil : Array(ids).reject(&:blank?).join(',')
    rule.include_subdepartments = attrs[:include_subdepartments].to_s == '1'
    rule.employment_type = attrs[:employment_type].presence
    rule.due_kind = WkTrainingRequirementRule::DUE_KINDS.include?(attrs[:due_kind].to_s) ? attrs[:due_kind].to_s : 'none'
    rule.due_days = attrs[:due_days].presence
    rule.due_on = attrs[:due_on].presence
    rule.recurring = attrs[:recurring].to_s == '1'
    rule.active = attrs[:active].to_s != '0'
    rule.created_by_user_id ||= User.current.id
    if rule.save
      flash[:notice] = l(:notice_successful_update)
    else
      flash[:error] = rule.errors.full_messages.join('<br>')
    end
    redirect_to action: 'requirements'
  end

  def requirement_destroy
    WkTrainingRequirementRule.find_by(:id => params[:id])&.destroy
    flash[:notice] = l(:notice_successful_delete)
    redirect_to action: 'requirements'
  end

  private

  # Assigned and completed training per department, all employees.
  def compliance_by_department
    employees = WkUser.all.index_by(&:user_id)
    departments = WkCrmEnumeration.where(:enum_type => 'DP').pluck(:id, :name).to_h
    rows = {}
    WkTrainingAssignment.all.each do |assignment|
      department_id = employees[assignment.user_id]&.department_id
      name = departments[department_id].to_s
      bucket = (rows[name] ||= { :department => name, :assigned => 0, :completed => 0 })
      bucket[:assigned] += 1
      bucket[:completed] += 1 if assignment.status == 'completed'
    end
    rows.values.map do |row|
      row[:percent] = row[:assigned].zero? ? 0.0 : (row[:completed] * 100.0 / row[:assigned]).round(1)
      row
    end.sort_by { |row| [row[:department], row[:assigned]] }
  end

  def check_admin_perm
    render_403 unless validateERPPermission('A_EMP')
  end
end
