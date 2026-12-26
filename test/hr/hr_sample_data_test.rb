require_relative '../wktime_test_helper'
require 'rake'
# the rake file defines its constants and tasks at load time, so it is
# loaded once per test process (a second load re-defines every constant)
load File.expand_path('../../lib/tasks/wktime_sample_data.rake', __dir__) unless defined?(WktimeSampleData)

class HrSampleDataTest < WktimeTestCase
  setup do
    # WktimeTestCase signs in with one admin account. The per-employee demo rows
    # (documents, onboarding checklists, leave requests, performance goals) sit on
    # the other seats, so the demo employees the task expects are created here.
    ['demo_seat_one', 'demo_seat_two', 'demo_seat_three'].each { |login| create_test_user(login, false) }
  end

  def counts
    {
      :public_holidays => WkPublicHoliday.count, :holiday_groups => WkHolidayGroup.count,
      :holiday_calendars => WkHolidayCalendar.count, :announcements => WkAnnouncement.count,
      :hr_documents => WkHrDocument.count, :performance_cycles => WkPerformanceCycle.count,
      :performance_goals => WkPerformanceGoal.count, :performance_reviews => WkPerformanceReview.count,
      :performance_plans => WkPerformancePlan.count,
      :recruitment_stages => WkRecruitmentStage.count,
      :recruitment_requisitions => WkRecruitmentRequisition.count,
      :recruitment_candidates => WkRecruitmentCandidate.count,
      :recruitment_applications => WkRecruitmentApplication.count,
      :compensation_components => WkCompensationComponent.count,
      :compensation_structures => WkCompensationStructure.count,
      :compensation_revisions => WkCompensationRevision.count,
      :payroll_groups => WkPayrollGroup.count, :payslip_entities => WkPayslipEntity.count,
      :payslip_templates => WkPayslipTemplate.count, :payslip_countries => WkPayslipCountry.count,
      :payroll_periods => WkPayrollPeriod.count, :payroll_runs => WkPayrollRun.count,
      :payslips => WkPayslip.count, :payslip_lines => WkPayslipLine.count,
      :hr_roles => WkHrRole.count, :hr_role_assignments => WkHrRoleAssignment.count,
      :hr_webhooks => WkHrWebhook.count, :timesheet_requests => WkTimesheetRequest.count,
      :attendance_corrections => WkAttendanceCorrection.count, :hr_audit_logs => WkHrAuditLog.count,
      :resource_bookings => WkResourceBooking.count
    }
  end

  test 'the sample data task seeds HR operations records and is idempotent' do
    before = counts
    capture_io { WktimeSampleData.run }
    after_first = counts
    counts.each_key do |key|
      assert_operator after_first[key], :>, before[key], "#{key} was not seeded"
    end

    capture_io { WktimeSampleData.run }
    assert_equal after_first, counts
  end

  test 'the planner demo data fills the grid and the leave approval queue' do
    capture_io { WktimeSampleData.run }
    monday = Date.current.beginning_of_week
    week = WkResourceBooking.where(:start_at => monday.beginning_of_day..(monday + 6).end_of_day).to_a
    assert week.any?, 'no planner booking was seeded for the current week'
    assert week.any? { |b| b.item_type == 'meeting' }
    assert week.any? { |b| b.booking_type == 'percent' && b.booking_value.to_f == 50.0 },
           'no percent booking was seeded'
    assert week.any? { |b| b.booking_type == 'hours' && b.booking_value.to_f == 2.0 },
           'no hours per day booking was seeded'
    # The work issues hang off the first active project; without a project in the
    # database the task skips them, so they are only asserted when one exists.
    if Project.active.exists?
      assert week.any? { |b| b.issue_id.present? && b.project_id.present? },
             'no planner booking carries a project issue'
      assert week.any? { |b| b.issue_id.nil? && b.project_id.nil? && b.title == 'Unassigned placeholder' },
             'no ghost booking was seeded'
    end
    views = WkPlannerQuery.where(:name => WktimeSampleData::PLANNER_VIEWS.map { |view| view[:name] }).to_a
    assert_equal 2, views.size
    assert views.any? { |view| view.is_public }
    # a database without an active project still gets the project-less rows, so
    # the seed falls back to one nil project
    demo_projects = WktimeSampleData.planner_demo_projects
    demo_projects = [nil] if demo_projects.empty?
    tasks = WkPlanTask.where(:name => WktimeSampleData::PLANNER_PLAN_TASK_NAMES).to_a
    assert_equal 2 * demo_projects.size, tasks.size
    groups = WkPlanGroup.where(:name => WktimeSampleData::PLANNER_PLAN_GROUP_NAMES).to_a
    assert_equal 2 * demo_projects.size, groups.size
    assert tasks.any? { |task| task.plan_group_id.present? }, 'no plan task was put in a group'
    assert week.any? { |b| b.pinned? }, 'no planner booking was pinned'
    if Project.active.exists?
      assert week.any? { |b| b.plan_task_id.present? }, 'no planner booking points at a plan task'
    end
    requests = WkPlannerRequest.where(:title => WktimeSampleData::PLANNER_REQUEST_TITLE).to_a
    assert_equal demo_projects.size, requests.size
    assert_equal 'S', requests.first.status
    # The Gantt demo hangs off a project and its work issues; without one the
    # task skips it, so the baseline and the link are only asserted when a
    # project exists.
    if Project.active.exists?
      baselines = WkGanttBaseline.where(:label => WktimeSampleData::PLANNER_GANTT_BASELINE).to_a
      assert baselines.any?, 'no gantt baseline was captured'
      assert_equal demo_projects.size, baselines.map(&:project_id).uniq.size,
                   'a demo project has no gantt baseline'
      links = IssueRelation.where(:relation_type => IssueRelation::TYPE_PRECEDES,
                                  :delay => WktimeSampleData::PLANNER_GANTT_DELAY).to_a
      assert links.any?, 'no gantt dependency link was seeded'
      demo_projects.each do |demo_project|
        calendar = WkPlannerProjectCalendar.for_project(demo_project.id)
        assert_not_nil calendar, "no project calendar was seeded for project #{demo_project.id}"
        assert_includes calendar.recurring_holidays, '12-25'
        assert_operator calendar.holidays.size, :>=, 4, 'the demo calendar carries too few holidays'
        assert_equal [6, 7], calendar.non_working_weekdays, 'the demo calendar has no weekend'
        assert WkPlannerIssuePin.pinned_ids(demo_project.id).any?,
               "no gantt issue was pinned in project #{demo_project.id}"
        assert WkGanttBaseline.latest(demo_project.id).any?,
               "no gantt baseline was captured for project #{demo_project.id}"
      end
      # the demo issues carry every detail the planner reads, in every demo project
      demo = Issue.where(:subject => WktimeSampleData::PLANNER_ISSUES.map { |attrs| attrs[:subject] })
      assert_equal WktimeSampleData::PLANNER_ISSUES.size * demo_projects.size, demo.count
      assert demo.all? { |issue| issue.start_date.present? && issue.due_date.present? },
             'a demo issue has no dates'
      # the estimate is read from the column: the advanced_roadmap patch gates
      # estimated_hours on a permission and User.current is anonymous here (the
      # full text search hook resets it while the test process saves issues)
      assert demo.all? { |issue| issue.assigned_to_id.present? && issue.read_attribute(:estimated_hours).to_f > 0 },
             'a demo issue has no assignee or estimate'
      assert demo.all? { |issue| issue.description.present? && issue.priority_id.present? },
             'a demo issue has no description or priority'
      assert demo.any? { |issue| issue.closed? }, 'no closed demo issue'
      assert demo.any? { |issue| issue.parent_id.present? }, 'no child demo issue'
      assert WkPlannerGantt.delayed_issues(WkPlannerGantt.rows(Project.active.order(:id).first.id)).any?,
             'no delayed demo issue'
      assert IssueRelation.where(:relation_type => IssueRelation::TYPE_BLOCKS).exists?,
             'no blocking link was seeded'
    end
    # The per-person capacity is a shared planner setting, the place the Workload
    # tab writes it to.
    capacities = (Setting.plugin_redmine_wktime || {})['wktime_gantt_capacity']
    assert capacities.is_a?(Hash), 'no planner capacity setting was seeded'
    assert capacities.values.any? { |hours| hours.to_f == WktimeSampleData::PLANNER_CAPACITY_HOURS },
           'no planner capacity override was seeded'
    # The leave queue hangs off leave type issues; without any issue in the test
    # database the task skips those rows, so the count is only asserted when the
    # database has a leave type to point at.
    if Issue.exists?
      queued = WkLeaveReq.get_all.where(:leave_reasons => WktimeSampleData::PLANNER_LEAVE_REASONS).to_a
      assert_equal 6, queued.size
      assert queued.all? { |r| r.status.to_s == 'S' }
      dates = queued.map { |r| r.start_date.to_date }
      assert_includes dates, Date.new(2026, 11, 13)
    end
  end

  test 'the seeded payslips and payroll run totals are consistent' do
    capture_io { WktimeSampleData.run }
    slip = WkPayslip.order(:id).first
    assert_not_nil slip
    assert_equal (slip.gross - slip.deductions).round(2), slip.net.round(2)
    run = WkPayrollRun.order(:id).first
    assert_equal WkPayslip.where(:period_name => slip.period_name).count, run.employee_count
  end

  test 'the seeded access role carries the full permission checklist' do
    capture_io { WktimeSampleData.run }
    role = WkHrRole.find_by(:name => 'HR Administrator')
    assert_not_nil role
    assert_equal WkaccessHelper::PERMISSIONS.size, role.permissions.split("\n").size
  end

  test 'the seeded onboarding tasks carry an owner and the policy grace / auto-close values' do
    capture_io { WktimeSampleData.run }
    tasks = WkOnboardingTask.where(:user_id => User.active.order(:id).limit(3).pluck(:id))
    assert tasks.any?, 'no onboarding tasks were seeded'
    tasks.each { |t| assert t.owner.present?, "task #{t.name} has no owner" }

    policy = WkAttendancePolicy.find_by(:code => 'DEMO-STD')
    assert_not_nil policy
    assert_equal 10, policy.grace_minutes
    assert_equal 12, policy.auto_close_hours

    # A blank owner on an existing row is filled in, a set one is left alone.
    blank = WkOnboardingTask.find_by(:user_id => tasks.first.user_id)
    blank.update_column(:owner, nil)
    capture_io { WktimeSampleData.run }
    assert_equal blank.reload.category, blank.owner
  end
end
