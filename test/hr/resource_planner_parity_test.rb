require_relative '../wktime_test_helper'

# The Resource Planner instance of the scrap (resources.redminekit.com) served a
# second Redmine: the planner screens, the leave screens behind it and the
# separate request page. These are the gaps that cross-check turned up.
class ResourcePlannerParityTest < WktimePagesTestCase
  setup do
    ensure_builtin_groups
    ensure_issue_fixtures
    @admin = sign_in(create_test_user('rp_parity_admin', true))
    %w[A_EMP A_ATTEND V_REPORT A_PAYRL ADM_ERP A_PLANNER].each { |p| grant_erp_permission(@admin, p) }
    Setting.plugin_redmine_wktime = (Setting.plugin_redmine_wktime || {}).merge(
      'wktime_enable_time_module' => '1', 'wktime_enable_expense_module' => '1')
  end

  test 'the planner pages carry the scrap section nav and the scrap page titles' do
    { '/wkplanner' => nil, '/wkplanner/capacity' => 'Capacity Planning',
      '/wkplanner/forecast' => 'Forecast', '/wkplanner/balancing' => 'Balancing',
      '/wkplanner/dashboard' => 'Dashboard' }.each do |path, title|
      get path
      assert_response :success, "#{path} answered #{response.status}"
      assert_includes response.body, 'rp-section-nav'
      assert_includes response.body, 'href="/resource_planner/leave"'
      headings = response.body.scan(%r{<h1[^>]*>(.*?)</h1>}m).flatten.map { |h| h.gsub(/<[^>]+>/, '').gsub(/\s+/, ' ').strip }
      page_h1 = headings.reject { |h| h == 'Redmine' }.first
      assert_nil page_h1, "#{path} has no h1 in the scrap, got #{page_h1.inspect}"
      next if title.nil?
      titles = response.body.scan(%r{<h2[^>]*>(.*?)</h2>}m).flatten.map { |h| h.gsub(/<[^>]+>/, '').gsub(/\s+/, ' ').strip }
      assert titles.any? { |h| h.start_with?(title) }, "#{path} title, got #{titles.inspect}"
    end
  end

  test 'capacity, forecast and balancing carry the capacity tab strip' do
    %w[/wkplanner/capacity /wkplanner/forecast /wkplanner/balancing].each do |path|
      get path
      assert_response :success
      assert_includes response.body, 'rp-cap-tabs'
      assert_includes response.body, 'rp-cap-tab'
    end
  end

  test 'the planner index offers New Booking and the start and due date filters' do
    get '/wkplanner'
    assert_response :success
    assert_includes response.body, 'New Booking'
    assert_includes response.body, 'id="rp-filter-date-start"'
    assert_includes response.body, 'id="rp-filter-date-end"'
  end

  test 'the capacity legend uses the scrap band wording and the table is headed User' do
    get '/wkplanner/capacity'
    assert_response :success
    assert_includes response.body, 'Available &lt;50%'
    assert_includes response.body, 'Overbooked &gt;100%'
    assert_includes response.body, '>User<'
  end

  test 'the balancing table head is rendered even with no suggestions' do
    get '/wkplanner/balancing'
    assert_response :success
    assert_includes response.body, 'Suggestion'
    assert_includes response.body, '<thead>'
  end

  test 'the scrap resource_planner URLs answer' do
    { '/resource_planner' => 'Planner', '/resource_planner/capacity' => 'Capacity Planning',
      '/resource_planner/forecast' => 'Forecast', '/resource_planner/balancing' => 'Balancing',
      '/resource_planner/dashboards' => 'Dashboard', '/wkplanner/dashboards' => 'Dashboard' }.each do |path, title|
      get path
      assert_response :success, "#{path} answered #{response.status}"
      assert_includes response.body, 'rp-section-nav'
      assert_includes response.body, title
    end
    get '/resource_planner/leave/new'
    assert_response :success
    assert_includes response.body, 'Request Leave'
    get '/resource_planner/leave/approvals'
    assert_response :success
    get '/resource_planner/leave'
    assert_response :success
  end

  test 'the leave request new page answers and an unknown leave id is 404' do
    get '/wkleaverequest/new'
    assert_response :success
    assert_includes response.body, 'Leave type'
    %w[/wkleaverequest/99999999 /wkleaverequest/abc /wkleaverequest/0].each do |path|
      get path
      assert_response :not_found, "#{path} answered #{response.status}"
    end
  end

  test 'the leave approvals list carries the scrap columns, the clash note and the decision' do
    employee = create_test_user('rp_parity_emp', false)
    leave_type = Issue.new(:subject => 'Annual leave', :project_id => Project.first.id, :tracker_id => Tracker.first.id,
                           :status_id => IssueStatus.first.id, :priority_id => IssuePriority.first.id,
                           :author_id => @admin.id)
    save_ignoring_fts(leave_type)
    request = WkLeaveReq.new(:user_id => employee.id, :leave_type_id => leave_type.id,
                             :start_date => Date.current + 3, :end_date => Date.current + 4,
                             :leave_reasons => 'Family event', :status => 'S')
    request.save(:validate => false)
    WkStatus.create!(:status_for_id => request.id, :status_for_type => 'WkLeaveReq', :status => 'S',
                     :status_date => Time.current)
    get '/wkleaverequest/approvals'
    assert_response :success
    assert_includes response.body, 'Waiting for my approval'
    assert_includes response.body, 'Annual leave'
    assert_includes response.body, 'Leave Request'
    assert_includes response.body, 'rhr-card-head'
    assert_includes response.body, 'value="approve"'
    assert_includes response.body, 'Approve'
    assert_includes response.body, 'Reject'
  end

  test 'no page renders a generator stub heading' do
    %w[/wkplanner /wkplanner/capacity /wkuser/directory /wkleaverequest/approvals].each do |path|
      get path
      assert_response :success
      assert_not_includes response.body, 'Controller#index'
    end
  end

  test 'the planner leave screens carry the scrap headings and controls' do
    get '/resource_planner/leave'
    assert_response :success
    assert_includes response.body, 'Leave Approvals'
    assert_includes response.body, 'Request Leave'
    assert_includes response.body, 'href="/resource_planner/leave/approvals"'
    assert_includes response.body, 'href="/resource_planner/leave/new"'

    get '/resource_planner/leave/new'
    assert_response :success
    assert_includes response.body, 'Request Leave'
    assert_includes response.body, 'Back'
    assert_includes response.body, 'resource_planner_leave_request[leave_type]'
    assert_includes response.body, 'resource_planner_leave_request[start_date]'
    assert_includes response.body, 'resource_planner_leave_request[end_date]'
    assert_includes response.body, 'resource_planner_leave_request[reason]'
    assert_includes response.body, 'Submit request'

    get '/resource_planner/leave/approvals'
    assert_response :success
    assert_includes response.body, 'Leave Approvals'
    assert_includes response.body, 'My Leave'
    %w[User Type Start\ date Due\ date Days Reason Decision].each do |label|
      assert_includes response.body, label
    end
  end

  test 'a planner leave request is created as submitted and can be approved' do
    leave_type = create_leave_type_issue('Annual leave')
    employee = create_test_user('rp_leave_emp', false)
    employee.parent_id = @admin.id
    employee.save(:validate => false)
    post '/resource_planner/leave', :params => {
      :resource_planner_leave_request => {
        :leave_type => leave_type.id, :start_date => (Date.current + 10).to_s,
        :end_date => (Date.current + 11).to_s, :reason => 'Family event'
      }
    }
    assert_response :redirect
    entry = WkLeaveReq.order(:id).last
    assert_equal 'S', entry.status
    assert_equal 'Family event', entry.leave_reasons

    get '/resource_planner/leave'
    assert_response :success
    assert_includes response.body, 'Annual leave'
    assert_includes response.body, 'Family event'
    assert_includes response.body, entry.start_date.to_date.strftime('%m/%d/%Y')

    get '/resource_planner/leave/approvals'
    assert_response :success
    assert_includes response.body, entry.user.name
    assert_includes response.body, 'Approve'
    assert_includes response.body, 'Reject'

    post "/resource_planner/leave/#{entry.id}/approve", :params => { :comments => 'Approved' }
    assert_response :redirect
    assert_equal 'A', entry.reload.status
    assert_equal 'Approved', entry.reviewer_comment
  end

  test 'the planner approve follows a matching approval flow step by step' do
    leave_type = create_leave_type_issue('Annual leave')
    employee = create_test_user('rp_flow_emp', false)
    employee.parent_id = @admin.id
    employee.save(:validate => false)
    second = create_test_user('rp_flow_second', false)
    grant_erp_permission(second, 'A_ATTEND')
    flow = WkLeaveFlow.create!(:name => 'Planner flow', :purpose => 'request', :priority => 1,
                               :status => 'active', :allow_self_approval => false)
    WkLeaveFlowStep.create!(:flow_id => flow.id, :position => 1, :decision_rule => 'any',
                            :approver_kind => 'user', :user_id => @admin.id)
    WkLeaveFlowStep.create!(:flow_id => flow.id, :position => 2, :decision_rule => 'any',
                            :approver_kind => 'user', :user_id => second.id)
    entry = WkLeaveReq.new(:user_id => employee.id, :leave_type_id => leave_type.id,
                           :start_date => Date.current + 20, :end_date => Date.current + 21,
                           :leave_reasons => 'Family event')
    entry.save(:validate => false)
    entry.wkstatus.create!(:status_for_type => 'WkLeaveReq', :status => 'S',
                           :status_date => Time.current, :status_by_id => employee.id)
    WkLeaveApprovalEngine.start(entry)

    # First step only: the request stays submitted and the next step opens.
    post "/resource_planner/leave/#{entry.id}/approve", :params => { :comments => 'Step one' }
    assert_response :redirect
    assert_equal 'S', entry.reload.status
    second_step = WkLeaveApproval.where(:leave_req_id => entry.id, :position => 2).first
    assert_equal 'pending', second_step.state

    sign_in(second)
    post "/resource_planner/leave/#{entry.id}/approve", :params => { :comments => 'Step two' }
    assert_response :redirect
    assert_equal 'A', entry.reload.status
  end

  test 'a user outside the flow step cannot decide the planner request' do
    leave_type = create_leave_type_issue('Annual leave')
    employee = create_test_user('rp_flow_emp2', false)
    approver = create_test_user('rp_flow_approver', false)
    outsider = create_test_user('rp_flow_outsider', false)
    grant_erp_permission(outsider, 'A_ATTEND')
    flow = WkLeaveFlow.create!(:name => 'Planner flow 2', :purpose => 'request', :priority => 1,
                               :status => 'active', :allow_self_approval => false)
    WkLeaveFlowStep.create!(:flow_id => flow.id, :position => 1, :decision_rule => 'any',
                            :approver_kind => 'user', :user_id => approver.id)
    entry = WkLeaveReq.new(:user_id => employee.id, :leave_type_id => leave_type.id,
                           :start_date => Date.current + 24, :end_date => Date.current + 25)
    entry.save(:validate => false)
    entry.wkstatus.create!(:status_for_type => 'WkLeaveReq', :status => 'S',
                           :status_date => Time.current, :status_by_id => employee.id)
    WkLeaveApprovalEngine.start(entry)

    sign_in(outsider)
    post "/resource_planner/leave/#{entry.id}/approve", :params => { :comments => 'Not mine' }
    assert_response :redirect
    assert_equal 'S', entry.reload.status
  end

  test 'the approvals list notes the hours already booked on the requested days' do
    leave_type = create_leave_type_issue('Vacation')
    employee = create_test_user('rp_clash_emp', false)
    employee.parent_id = @admin.id
    employee.save(:validate => false)
    WkResourceBooking.create!(:item_type => 'meeting', :title => 'Booked', :user_id => employee.id,
                              :start_at => Time.zone.local(2026, 12, 16, 9, 0),
                              :end_at => Time.zone.local(2026, 12, 16, 13, 0),
                              :created_by_user_id => @admin.id)
    request = WkLeaveReq.new(:user_id => employee.id, :leave_type_id => leave_type.id,
                             :start_date => Date.new(2026, 12, 16), :end_date => Date.new(2026, 12, 16),
                             :leave_reasons => 'Clash day')
    request.save(:validate => false)
    request.wkstatus.create!(:status_for_type => 'WkLeaveReq', :status => 'S',
                             :status_date => Time.current, :status_by_id => employee.id)
    get '/resource_planner/leave/approvals'
    assert_response :success
    assert_includes response.body, 'rp-lv-clash'
    assert_includes response.body, 'rp-lv-danger'
  end

  test 'the Request Leave dropdown offers the scrap leave types in the scrap order' do
    names = ['Vacation', 'Sick leave', 'Personal', 'Unpaid leave', 'Other']
    entries = names.map do |name|
      issue = create_leave_type_issue(name)
      "#{issue.id}|0|0|1|#{name.upcase.tr(' ', '_')}|1"
    end
    WkSetting.where(:name => 'leave_settings').delete_all
    WkSetting.create!(:name => 'leave_settings', :value => entries.to_json)
    get '/resource_planner/leave/new'
    assert_response :success
    select = response.body[/<select[^>]*resource_planner_leave_request\[leave_type\].*?<\/select>/m].to_s
    labels = select.scan(/>([^<>]+)<\/option>/).flatten.map(&:strip).reject(&:empty?)
    assert_equal ['Vacation', 'Sick', 'Personal', 'Unpaid', 'Other'], labels
  end
end
