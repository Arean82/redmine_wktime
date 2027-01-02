# The planner leave screens: my leave, the approval queue, the request form
# and the approve/reject calls.
module WkplannerLeaveActions
  def leave
    @status_filter = params[:status].presence
    scope = WkLeaveReq.get_all.leaveReqUser.order('wk_leave_reqs.start_date DESC')
    scope = scope.leaveReqStatus(@status_filter) if @status_filter.present?
    @leave_requests = scope.to_a
    respond_to do |format|
      format.html
      format.json { render :json => { :leave_requests => @leave_requests.map { |r| leave_json(r) } } }
    end
  end

  # Leave Approvals: the requests waiting for a decision.
  def leave_approvals
    @q = params[:q].to_s.strip
    base = WkLeaveReq.get_all.leaveReqStatus('S')
    if validateERPPermission('A_ATTEND')
      @approval_entries = base.order('wk_leave_reqs.start_date ASC').to_a
    else
      supervised_ids = User.where(:parent_id => User.current.id).pluck(:id)
      @approval_entries = base.where(:user_id => supervised_ids).order('wk_leave_reqs.start_date ASC').to_a
    end
    @approval_entries = @approval_entries.select { |r| r.user_name.to_s.downcase.include?(@q.downcase) } if @q.present?
    respond_to do |format|
      format.html
      format.json do
        render :json => { :leave_requests => @approval_entries.map { |r|
          leave_json(r).merge(:user => { :id => r.user_id, :name => r.user_name },
                              :already_booked_hours => leave_conflict_hours(r))
        } }
      end
    end
  end

  def leave_new
    @leave_types = planner_leave_types
    @leave_type_id = params[:leave_type].presence
    @start_date = parse_date(params[:start_date]) || Date.current
    @end_date = parse_date(params[:end_date]) || @start_date
    @reason = params[:reason].to_s
    @errors = []
    respond_to do |format|
      format.html
      format.json do
        render :json => { :leave_types => @leave_types.map { |label, id| { :name => label, :id => id } } }
      end
    end
  end

  def leave_create
    attrs = params[:planner_leave_request]
    attrs = attrs.respond_to?(:to_unsafe_h) ? attrs.to_unsafe_h : {}
    entry = WkLeaveReq.new(:user_id => User.current.id,
                           :leave_type_id => attrs['leave_type'].presence,
                           :start_date => parse_date(attrs['start_date']),
                           :end_date => parse_date(attrs['end_date']),
                           :leave_reasons => attrs['reason'].to_s.presence)
    errors = []
    errors.concat(WkLeaveRule.violations(entry)) if entry.start_date.present? && entry.end_date.present?
    errors.concat(entry.errors.full_messages) unless entry.valid?
    if errors.any?
      if api_request?
        render :json => { :errors => errors }, :status => :unprocessable_entity
        return
      end
      @leave_types = planner_leave_types
      @leave_type_id = entry.leave_type_id
      @start_date = entry.start_date
      @end_date = entry.end_date
      @reason = entry.leave_reasons.to_s
      @errors = errors
      render :leave_new
      return
    end
    entry.save
    entry.wkstatus.create!(:status_for_type => 'WkLeaveReq', :status => 'S',
                           :status_date => Time.current, :status_by_id => User.current.id)
    WkLeaveApprovalEngine.start(entry)
    flash[:notice] = l(:notice_successful_create)
    if api_request?
      render :json => leave_json(entry), :status => :created
    else
      redirect_to action: 'leave'
    end
  end

  def leave_approve
    decide_leave_request(params[:id], 'A')
  end

  def leave_reject
    decide_leave_request(params[:id], 'R')
  end

  # The scrap JS endpoints. Its grid asks data-items-url for {items, users,
  # workload, spent, settings} and data-issues-url for {issues: [{id, label}]}.
end
