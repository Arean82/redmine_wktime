require_relative '../wktime_test_helper'
require 'rake'
load File.expand_path('../../lib/tasks/wktime_sample_data.rake', __dir__)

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
    tasks = WkPlanTask.where(:name => WktimeSampleData::PLANNER_PLAN_TASK_NAMES).to_a
    assert_equal 2, tasks.size
    groups = WkPlanGroup.where(:name => WktimeSampleData::PLANNER_PLAN_GROUP_NAMES).to_a
    assert_equal 2, groups.size
    assert tasks.any? { |task| task.plan_group_id.present? }, 'no plan task was put in a group'
    assert week.any? { |b| b.pinned? }, 'no planner booking was pinned'
    if Project.active.exists?
      assert week.any? { |b| b.plan_task_id.present? }, 'no planner booking points at a plan task'
    end
    requests = WkPlannerRequest.where(:title => WktimeSampleData::PLANNER_REQUEST_TITLE).to_a
    assert_equal 1, requests.size
    assert_equal 'S', requests.first.status
    # The Gantt demo hangs off a project and its work issues; without one the
    # task skips it, so the baseline and the link are only asserted when a
    # project exists.
    if Project.active.exists?
      baselines = WkGanttBaseline.where(:label => WktimeSampleData::PLANNER_GANTT_BASELINE).to_a
      assert baselines.any?, 'no gantt baseline was captured'
      links = IssueRelation.where(:relation_type => IssueRelation::TYPE_PRECEDES,
                                  :delay => WktimeSampleData::PLANNER_GANTT_DELAY).to_a
      assert links.any?, 'no gantt dependency link was seeded'
      calendar = WkPlannerProjectCalendar.for_project(Project.active.order(:id).first.id)
      assert_not_nil calendar, 'no project calendar was seeded'
      assert_includes calendar.recurring_holidays, '12-25'
    end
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
