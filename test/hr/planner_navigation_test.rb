require_relative '../wktime_test_helper'

# The planner's entry URL and navigation: the Dashboard is the first tab and the
# default landing page, the grid lives on /planner/grid, and a user can choose
# another landing page (with a plugin-wide default behind it).
class PlannerNavigationTest < WktimePagesTestCase
  def with_plugin_settings(values)
    previous = Setting.plugin_redmine_wktime
    Setting.plugin_redmine_wktime = (previous || {}).merge(values)
    yield
  ensure
    Setting.plugin_redmine_wktime = previous || {}
  end

  setup do
    ensure_builtin_groups
    @admin = sign_in(create_test_user('planner_nav_admin', true))
    grant_erp_permission(@admin, 'A_EMP')
    WkPlannerDashboardWidget.where(:user_id => @admin.id).delete_all
    WkPlannerCapacity.reset_cache!
  end

  def set_landing(user, key)
    pref = user.pref
    pref[:wk_planner_landing] = key
    pref.save
  end

  test 'the planner entry URL opens the dashboard' do
    get '/planner'
    assert_response :redirect
    assert_includes response.location, '/planner/dashboards'

    get '/wkplanner'
    assert_response :redirect
    assert_includes response.location, '/planner/dashboards'
  end

  test 'the grid answers on its own URL' do
    get '/planner/grid', :params => { :date => '2026-12-16', :view => 'week' }
    assert_response :success
    assert_includes response.body, 'id="resource-planner-app"'
    assert_includes response.body, 'id="rp-grid"'

    get '/wkplanner/grid', :params => { :date => '2026-12-16', :view => 'week' }
    assert_response :success
    assert_includes response.body, 'id="rp-grid"'

    get '/wkplanner/grid.csv', :params => { :date => '2026-12-16', :view => 'week' }
    assert_response :success
    assert response.media_type.to_s.start_with?('text/csv')
  end

  test 'the section nav lists the dashboard first' do
    get '/planner/dashboards'
    assert_response :success
    body = response.body
    nav = body[body.index('rp-section-nav')...(body.index('</nav>', body.index('rp-section-nav')) || body.length)]
    links = nav.scan(%r{href="([^"]+)"}).flatten
    assert_equal ['/planner/dashboards', '/planner/gantt', '/planner/grid', '/planner/capacity', '/planner/leave', '/planner/requests', '/planner/plan_tasks'], links
  end

  test 'the section nav keeps Capacity Planning selected on the report pages' do
    get '/planner/users_chart'
    assert_response :success
    body = response.body
    nav = body[body.index('rp-section-nav')...(body.index('</nav>', body.index('rp-section-nav')) || body.length)]
    assert_match(/class="rp-section-link active"[^>]*href="\/planner\/capacity"|href="\/planner\/capacity"[^>]*class="rp-section-link active"/, nav)
  end

  test 'a user can pick the landing page of the planner' do
    get '/planner'
    assert_response :redirect
    assert_includes response.location, '/planner/dashboards'

    post '/planner/landing', :params => { :landing => 'capacity' }
    assert_response :redirect
    assert_includes response.location, '/planner/capacity'
    assert_equal 'capacity', @admin.pref.reload[:wk_planner_landing]

    get '/planner'
    assert_response :redirect
    assert_includes response.location, '/planner/capacity'

    # The grid and the leave screens can be the landing as well.
    ['planner', 'leave'].each do |key|
      post '/planner/landing', :params => { :landing => key }
      assert_response :redirect
      get '/planner'
      expected = key == 'planner' ? '/planner/grid' : '/planner/leave'
      assert_includes response.location, expected
    end
  end

  test 'an unknown landing falls back to the dashboard' do
    post '/planner/landing', :params => { :landing => 'nonsense' }
    assert_response :redirect
    assert_includes response.location, '/planner/dashboards'
    assert_equal 'dashboard', @admin.pref.reload[:wk_planner_landing]
  end

  test 'the plugin setting is the landing page for a user who has not chosen one' do
    with_plugin_settings('wktime_planner_landing' => 'planner') do
      get '/planner'
      assert_response :redirect
      assert_includes response.location, '/planner/grid'
    end
    # The personal choice wins over the plugin setting.
    set_landing(@admin, 'dashboard')
    with_plugin_settings('wktime_planner_landing' => 'planner') do
      get '/planner'
      assert_response :redirect
      assert_includes response.location, '/planner/dashboards'
    end
  end

  test 'the dashboard carries the landing choice and the plugin setting is in UI preferences' do
    get '/planner/dashboards'
    assert_response :success
    assert_includes response.body, 'id="rp-landing"'
    assert_includes response.body, 'Open planner on'

    settings_view = File.read(File.expand_path('../../app/views/settings/_tab_ui_preferences.html.erb', __dir__))
    assert_includes settings_view, 'settings[wktime_planner_landing]'
  end

  test 'the top menu entry opens the landing page' do
    with_plugin_settings('wktime_planner_menu' => 'top') do
      get '/my/page'
      assert_response :success
      link = response.body[/<a[^>]*href="\/wkplanner"[^>]*>/].to_s
      assert link.present?, 'no Planner entry in the top menu'
      get '/wkplanner'
      assert_response :redirect
      assert_includes response.location, '/planner/dashboards'
    end
  end

  test 'a user without a planner privilege is refused the planner landing' do
    sign_in(create_test_user('planner_nav_plain', false))
    get '/planner'
    assert_response :forbidden
    post '/planner/landing', :params => { :landing => 'capacity' }
    assert_response :forbidden
  end
end
