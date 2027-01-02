# HR access: who has which HR role, and the roles themselves. Separate from
# Redmine project roles; Redmine administrators see nothing here unless they
# hold an HR role.
class WkaccessController < WkbaseController
  menu_item :wkhradmin
  include WktimeHelper

  before_action :require_login

  def index
    unless validateERPPermission('A_EMP')
      render_403
      return
    end
    @q = params[:q].to_s.strip
    @role_id = params[:role_id].presence
    @scope_filter = params[:scope].presence
    scope = WkHrRoleAssignment.includes(:role, :user, :group).order(:id)
    scope = scope.where(:role_id => @role_id) if @role_id.present?
    scope = scope.where(:scope => @scope_filter) if @scope_filter.present?
    @assignments = scope.to_a
    if @q.present?
      needle = @q.downcase
      @assignments = @assignments.select { |a| a.grantee_name.to_s.downcase.include?(needle) || a.role&.name.to_s.downcase.include?(needle) }
    end
    @roles = WkHrRole.order(:name).to_a
    @principals = (User.active.to_a + Group.all.to_a).sort_by { |p| p.name.to_s.downcase }
    @departments = WkCrmEnumeration.where(:enum_type => 'DP').order(:name).pluck(:name, :id)
    @locations = WkLocation.order(:name).pluck(:name, :id)
    @permission_labels = WkaccessHelper::PERMISSIONS
  end

  def role_new
    unless validateERPPermission('A_EMP')
      render_403
      return
    end
    @role = WkHrRole.new
    @permission_labels = WkaccessHelper::PERMISSIONS
  end

  def role_edit
    unless validateERPPermission('A_EMP')
      render_403
      return
    end
    @role = WkHrRole.find_by(:id => params[:id])
    if @role.nil?
      render_404
      return
    end
    @permission_labels = WkaccessHelper::PERMISSIONS
  end

  def role_save
    unless validateERPPermission('A_EMP')
      render_403
      return
    end
    role = params[:id].present? ? WkHrRole.find_by(:id => params[:id]) : WkHrRole.new
    if role.nil?
      render_404
      return
    end
    if role.new_record?
      role.name = params.dig(:role, :name).to_s.strip.presence
      role.created_by_user_id = User.current.id
    end
    role.description = params.dig(:role, :description)
    role.permissions = Array(params[:permissions]).map(&:to_s).reject(&:empty?).join("\n")
    if role.save
      WkHrAuditLog.record!('access.role_saved', nil, { :role => role.name })
      flash[:notice] = l(:notice_successful_update)
      redirect_to action: 'index'
    else
      @role = role
      @permission_labels = WkaccessHelper::PERMISSIONS
      flash[:error] = role.errors.full_messages.join('<br>')
      render :role_new
    end
  end

  def role_destroy
    unless validateERPPermission('A_EMP')
      render_403
      return
    end
    role = WkHrRole.find_by(:id => params[:id])
    role&.destroy
    WkHrAuditLog.record!('access.role_deleted', nil, { :role => role&.name })
    flash[:notice] = l(:notice_successful_delete)
    redirect_to action: 'index'
  end

  def assignment_save
    unless validateERPPermission('A_EMP')
      render_403
      return
    end
    role = WkHrRole.find_by(:id => params.dig(:assignment, :role_id))
    if role.nil?
      flash[:error] = l(:notice_not_authorized)
      redirect_to action: 'index'
      return
    end
    is_new = params[:id].blank?
    assignment = is_new ? WkHrRoleAssignment.new : WkHrRoleAssignment.find_by(:id => params[:id])
    if assignment.nil?
      render_404
      return
    end
    assignment.role_id = role.id
    if is_new
      principal_id = params.dig(:assignment, :principal_id).presence
      if principal_id.present?
        principal = Principal.find_by(:id => principal_id)
        if principal.is_a?(Group)
          assignment.group_id = principal.id
        else
          assignment.user_id = principal&.id
        end
      else
        assignment.user_id = params.dig(:assignment, :user_id).presence
        assignment.group_id = params.dig(:assignment, :group_id).presence
      end
      assignment.created_by_user_id = User.current.id
    end
    scope = params.dig(:assignment, :scope).to_s
    assignment.scope = WkHrRoleAssignment::SCOPES.include?(scope) ? scope : WkHrRoleAssignment::SCOPES.first
    assignment.scope_id = params.dig(:assignment, :department_id).presence || params.dig(:assignment, :location_id).presence
    assignment.include_subdepartments = params.dig(:assignment, :include_subdepartments).to_s == '1'
    assignment.valid_from = parse_date(params.dig(:assignment, :valid_from))
    assignment.valid_to = parse_date(params.dig(:assignment, :valid_to))
    if assignment.user_id.blank? && assignment.group_id.blank?
      flash[:error] = l(:error_wk_access_grantee_required)
      redirect_to action: 'index'
      return
    end
    assignment.save
    WkHrAuditLog.record!(is_new ? 'access.granted' : 'access.updated', assignment.user, { :role => role.name, :scope => assignment.scope })
    flash[:notice] = l(:notice_successful_update)
    redirect_to action: 'index'
  end

  def assignment_destroy
    unless validateERPPermission('A_EMP')
      render_403
      return
    end
    assignment = WkHrRoleAssignment.find_by(:id => params[:id])
    assignment&.destroy
    WkHrAuditLog.record!('access.revoked', assignment&.user, { :role => assignment&.role&.name })
    flash[:notice] = l(:notice_successful_delete)
    redirect_to action: 'index'
  end

  private

  def parse_date(value)
    return nil if value.blank?
    Date.parse(value.to_s)
  rescue ArgumentError
    nil
  end
end
