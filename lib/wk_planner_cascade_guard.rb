module WkPlannerCascadeGuard
  # The planner moves dates itself, on the planner calendar (the project calendar
  # when the project has one). Redmine's own after_save cascade would push the
  # dependents again, to its calendar-blind successor_soonest_start: an extra
  # write and a wrong date whenever a non-working day falls inside the interval.
  # This module is prepended onto Issue: inside a planner write the affected ids
  # are put in a thread-local set and their native reschedule is skipped; outside
  # a planner write (the set is empty) every call goes straight to super.
  SUPPRESSED_IDS_KEY = :wk_planner_suppressed_issue_ids

  module_function

  # Runs the block with the given ids suppressed, restoring the previous set on
  # every exit path so no state leaks into a later request on the same thread.
  def with_suppressed(ids)
    previous = Thread.current[SUPPRESSED_IDS_KEY]
    Thread.current[SUPPRESSED_IDS_KEY] = Array(ids).map(&:to_i)
    yield
  ensure
    Thread.current[SUPPRESSED_IDS_KEY] = previous
  end

  def suppressed?(issue_id)
    list = Thread.current[SUPPRESSED_IDS_KEY]
    return false if list.nil? || list.empty?
    list.include?(issue_id.to_i)
  end

  module IssuePatch
    def reschedule_following_issues
      return if WkPlannerCascadeGuard.suppressed?(id)
      super
    end

    def reschedule_on!(date, journal = nil)
      return if WkPlannerCascadeGuard.suppressed?(id)
      super
    end
  end
end
