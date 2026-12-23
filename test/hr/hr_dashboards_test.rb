require_relative '../wktime_test_helper'

class HrDashboardsPagesTest < WktimePagesTestCase
  setup do
    ensure_builtin_groups
    @admin = sign_in(create_test_user('hr_hub_admin', true))
    grant_erp_permission(@admin, 'A_EMP')
  end

  test 'the performance dashboard tab renders the performance metrics' do
    get '/wkdashboard/hr_hub', :params => { :hub_tab => 'performance' }
    assert_response :success
    assert_includes response.body, 'Performance'
    assert_includes response.body, 'Active cycles'
    assert_includes response.body, 'Overdue reviews'
    assert_includes response.body, '/wkperformance/cycles'
  end

  test 'the recruitment dashboard tab renders the recruitment metrics' do
    get '/wkdashboard/hr_hub', :params => { :hub_tab => 'recruitment' }
    assert_response :success
    assert_includes response.body, 'Recruitment'
    assert_includes response.body, 'Open requisitions'
    assert_includes response.body, 'Active applications'
    assert_includes response.body, '/wkrecruitment/requisitions'
  end

  test 'the My dashboard lays its cards out in the scrap widths' do
    get '/wkdashboard/employee_dashboard'
    assert_response :success
    body = response.body
    { 'legacy_my_profile' => [4, 3], 'my_leave_balance' => [8, 6], 'legacy_leave_approvals' => [6, 3],
      'apply_leave' => [3, 3], 'my_attendance' => [3, 3], 'my_documents' => [6, 3] }.each do |key, width|
      start = body.index(%(id="rhr-card-#{key}"))
      assert_not_nil start, "#{key} card is missing"
      seg = body[start...(body.index('</section>', start) || body.length)]
      assert_includes seg, %(data-size="#{width[0]}"), "#{key} desktop width"
      assert_includes seg, %(data-tablet="#{width[1]}"), "#{key} tablet width"
    end
  end

  test 'the hub lists the performance and recruitment tabs' do
    get '/wkdashboard/hr_hub'
    assert_response :success
    assert_includes response.body, 'hub_tab=performance'
    assert_includes response.body, 'hub_tab=recruitment'
  end
end
