require_relative '../wktime_test_helper'

# The four planner reports: the allocation table (people x projects), the issue
# chart (booked hours per issue against the estimate), the utilization report
# (per employee and calendar week) and the ghost bookings (placeholders with
# neither an issue nor a project). Each answers HTML, JSON and CSV.
class PlannerReportsTest < WktimePagesTestCase
  MON = Date.new(2026, 12, 14)
  WED = Date.new(2026, 12, 16)

  setup do
    ensure_builtin_groups
    ensure_issue_fixtures
    @previous_rest_api = Setting.rest_api_enabled
    Setting.rest_api_enabled = '1'
    @admin = create_test_user('planner_report_admin', true)
    %w[A_EMP A_ATTEND A_PLANNER].each { |p| grant_erp_permission(@admin, p) }
    WkLeaveCalendar.create!(:name => 'Std 8h', :working_days => '1,2,3,4,5', :hours_per_day => 8, :active => true) unless WkLeaveCalendar.exists?(:name => 'Std 8h')
    WkPlannerCapacity.reset_cache!
    @project = Project.where(:identifier => 'hr-test-project').first
  end

  teardown do
    Setting.rest_api_enabled = @previous_rest_api
  end

  def api_headers
    { 'X-Redmine-API-Key' => @admin.api_key }
  end

  def book(title, date, from_hour, to_hour, attrs = {})
    booking = WkResourceBooking.create!({ :user_id => @admin.id, :item_type => 'meeting', :title => title,
                                          :start_at => Time.zone.local(date.year, date.month, date.day, from_hour, 0),
                                          :end_at => Time.zone.local(date.year, date.month, date.day, to_hour, 0),
                                          :created_by_user_id => @admin.id }.merge(attrs))
    User.current = @admin
    booking
  end

  def work_issue(subject, estimated = nil)
    issue = Issue.new(:project => @project, :tracker => @tracker, :author => @admin,
                      :subject => subject, :status => @issue_status, :priority => @priority,
                      :estimated_hours => estimated)
    save_ignoring_fts(issue)
    User.current = @admin
    issue
  end

  # ---------- allocation table ----------

  test 'the allocation table sums the hours each employee books on each project' do
    book('Project work', WED, 9, 13, :project_id => @project.id)          # 4 h
    WkWorkforceAllocation.create!(:project_id => @project.id, :employee_id => @admin.id,
                                  :start_on => MON, :end_on => WED, :allocation_percent => 50,
                                  :status => 'planned', :allocation_mode => 'percent')
    table = WkPlannerCapacity.allocation_table(MON, WED, :user_ids => [@admin.id])
    assert_equal [@project.id], table[:projects].map { |project| project[:project_id] }
    row = table[:rows].detect { |r| r[:user_id] == @admin.id }
    # 4 h booked plus 50 % of Monday, Tuesday and Wednesday (3 x 4 h).
    assert_in_delta 16.0, row[:cells][@project.id], 0.01
    assert_in_delta 16.0, row[:total], 0.01
    assert_in_delta 16.0, table[:columns_total][@project.id], 0.01
    assert_in_delta 16.0, table[:total], 0.01
  end

  test 'the allocation table answers HTML, JSON and CSV' do
    book('Project work', WED, 9, 13, :project_id => @project.id)
    sign_in(@admin)
    get '/planner/allocations', :params => { :start => MON.to_s, :end => WED.to_s }
    assert_response :success
    assert_includes response.body, 'Allocation Table'
    assert_includes response.body, @project.name
    assert_includes response.body, 'rp-cap-table'

    get '/planner/allocations.json', :params => { :start => MON.to_s, :end => WED.to_s }, :headers => api_headers
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal @project.id, body['projects'].first['project_id']
    row = body['rows'].detect { |r| r['user_id'] == @admin.id }
    assert_in_delta 4.0, row['total'], 0.01

    get '/planner/allocations.csv', :params => { :start => MON.to_s, :end => WED.to_s }
    assert_response :success
    assert response.media_type.to_s.start_with?('text/csv')
    assert_includes response.body.lines.first, 'Employee'
    assert_includes response.body, @project.name
  end

  # ---------- issues chart ----------

  test 'the issue chart pairs the booked hours of an issue with its estimate' do
    issue = work_issue('Dark mode polish', 5)
    book('Dark mode polish', WED, 9, 13, :issue_id => issue.id, :item_type => 'issue')
    load = WkPlannerCapacity.issue_load(MON, WED, :user_ids => [@admin.id])
    assert_equal 1, load[:issues]
    row = load[:rows].first
    assert_equal issue.id, row[:issue_id]
    assert_equal 'Dark mode polish', row[:subject]
    assert_in_delta 4.0, row[:booked], 0.01
    assert_in_delta 5.0, row[:estimated], 0.01
    assert_equal 1, row[:users]
    assert_equal false, row[:over]

    book('Dark mode polish 2', WED, 13, 17, :issue_id => issue.id, :item_type => 'issue')
    load = WkPlannerCapacity.issue_load(MON, WED, :user_ids => [@admin.id])
    assert_equal true, load[:rows].first[:over]
    assert_in_delta 8.0, load[:total], 0.01
  end

  test 'the issues chart answers HTML, JSON and CSV' do
    issue = work_issue('Warehouse schema', 2)
    book('Warehouse schema', WED, 9, 13, :issue_id => issue.id, :item_type => 'issue')
    sign_in(@admin)
    get '/planner/issues_chart', :params => { :start => MON.to_s, :end => WED.to_s }
    assert_response :success
    assert_includes response.body, 'Issues Chart'
    assert_includes response.body, 'Warehouse schema'
    assert_includes response.body, 'rp-cap-bar-fill rp-cap-over'

    get '/planner/issues_chart.json', :params => { :start => MON.to_s, :end => WED.to_s }, :headers => api_headers
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal issue.id, body['rows'].first['issue_id']
    assert_in_delta 200.0, body['rows'].first['estimate_percent'], 0.01

    get '/planner/issues_chart.csv', :params => { :start => MON.to_s, :end => WED.to_s }
    assert_response :success
    assert_includes response.body.lines.first, 'Subject'
    assert_includes response.body, 'Warehouse schema'
  end

  # ---------- utilization report ----------

  test 'the utilization report gives the utilization of each calendar week' do
    book('Half week', WED, 9, 13) # 4 h of a 40 h week
    report = WkPlannerCapacity.utilization_report(MON, MON + 6, :user_ids => [@admin.id])
    assert_equal 1, report[:columns].size
    assert_equal MON, report[:columns].first[:start]
    row = report[:rows].detect { |r| r[:user_id] == @admin.id }
    assert_in_delta 40.0, row[:available], 0.01
    assert_in_delta 4.0, row[:planned], 0.01
    assert_in_delta 10.0, row[:utilization], 0.01
    assert_equal 'free', row[:band]
    assert_in_delta 10.0, row[:cells].first[:utilization], 0.01

    two_weeks = WkPlannerCapacity.utilization_report(MON, MON + 13, :user_ids => [@admin.id])
    assert_equal 2, two_weeks[:columns].size
    assert_in_delta 4.0, two_weeks[:rows].detect { |r| r[:user_id] == @admin.id }[:planned], 0.01
  end

  test 'the utilization report answers HTML, JSON and CSV' do
    book('Half week', WED, 9, 13)
    sign_in(@admin)
    get '/planner/utilization', :params => { :start => MON.to_s, :end => (MON + 6).to_s }
    assert_response :success
    assert_includes response.body, 'Utilization Report'
    assert_includes response.body, '10.0%'

    get '/planner/utilization.json', :params => { :start => MON.to_s, :end => (MON + 6).to_s },
                                      :headers => api_headers
    assert_response :success
    body = JSON.parse(response.body)
    assert_in_delta 10.0, body['utilization'], 0.01
    assert_equal 1, body['columns'].size

    get '/planner/utilization.csv', :params => { :start => MON.to_s, :end => (MON + 6).to_s }
    assert_response :success
    assert_includes response.body.lines.first, 'Utilization'
  end

  # ---------- ghost bookings ----------

  test 'a booking without an issue and without a project is a ghost booking' do
    book('Unassigned placeholder', WED, 9, 11)
    book('Project work', WED, 11, 13, :project_id => @project.id)
    issue = work_issue('Real work')
    book('Real work', WED, 13, 15, :issue_id => issue.id, :item_type => 'issue')

    ghosts = WkPlannerCapacity.ghost_bookings(MON, WED, :user_ids => [@admin.id])
    assert_equal 1, ghosts[:count]
    assert_in_delta 2.0, ghosts[:total], 0.01
    assert_equal 'Unassigned placeholder', ghosts[:rows].first[:title]
  end

  test 'the ghost bookings report answers HTML, JSON and CSV' do
    ghost = book('Unassigned placeholder', WED, 9, 11)
    sign_in(@admin)
    get '/planner/ghosts', :params => { :start => MON.to_s, :end => WED.to_s }
    assert_response :success
    assert_includes response.body, 'Ghost Bookings'
    assert_includes response.body, 'Unassigned placeholder'
    assert_includes response.body, 'rp-cap-badge-ghost'

    get '/planner/ghosts.json', :params => { :start => MON.to_s, :end => WED.to_s }, :headers => api_headers
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 1, body['count']
    assert_equal ghost.id, body['rows'].first['booking_id']

    get '/planner/ghosts.csv', :params => { :start => MON.to_s, :end => WED.to_s }
    assert_response :success
    assert_includes response.body.lines.first, 'Title'
    assert_includes response.body, 'Unassigned placeholder'
  end

  test 'the grid marks a ghost booking and the items payload carries the flag' do
    book('Unassigned placeholder', WED, 9, 11)
    issue = work_issue('Real work')
    book('Real work', WED, 13, 15, :issue_id => issue.id, :item_type => 'issue')

    get '/planner/items', :params => { :start => MON.to_s, :end => (MON + 6).to_s }, :headers => api_headers
    assert_response :success
    items = JSON.parse(response.body)['items']
    ghost_item = items.detect { |item| item['title'] == 'Unassigned placeholder' }
    real_item = items.detect { |item| item['title'] == 'Real work' }
    assert_equal true, ghost_item['ghost']
    assert_equal false, real_item['ghost']

    sign_in(@admin)
    get '/planner/grid', :params => { :date => WED.to_s, :view => 'week' }
    assert_response :success
    assert_includes response.body, 'rp-ghost'
  end

  test 'a user without a planner privilege cannot open the reports' do
    sign_in(create_test_user('planner_report_plain', false))
    %w[/planner/allocations /planner/issues_chart /planner/utilization /planner/ghosts].each do |path|
      get path
      assert_response :forbidden, path
    end
  end

  test 'the capacity tab strip links to the four reports' do
    sign_in(@admin)
    get '/planner/capacity'
    assert_response :success
    %w[/planner/allocations /planner/issues_chart /planner/utilization /planner/ghosts].each do |path|
      assert_includes response.body, "href=\"#{path}"
    end
  end
end
