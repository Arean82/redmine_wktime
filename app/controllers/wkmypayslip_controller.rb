class WkmypayslipController < WkbaseController
  menu_item :wkattendance
  include WktimeHelper

  before_action :require_login

  # An employee only ever sees and downloads their own payslips.
  def index
    @q = params[:q].to_s.strip
    @status_filter = params[:status].presence
    scope = WkPayslip.where(:user_id => User.current.id).recent
    scope = scope.where(:status => @status_filter) if @status_filter.present?
    @payslips = scope.to_a
    if @q.present?
      needle = @q.downcase
      @payslips = @payslips.select { |p| p.respond_to?(:reference) ? p.reference.to_s.downcase.include?(needle) : p.id.to_s.include?(needle) }
    end
    @total_net = @payslips.sum { |p| p.net.to_f }.round(2)
  end
end
