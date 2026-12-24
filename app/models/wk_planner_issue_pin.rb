class WkPlannerIssuePin < ApplicationRecord
  # A pinned issue of the planner Gantt: the cascade holds it at its saved dates
  # and reports a pin conflict when a successor would need it to move.
  belongs_to :issue, :optional => true
  belongs_to :project, :optional => true
  belongs_to :user, :optional => true

  def self.pinned?(issue_id)
    exists?(:issue_id => issue_id.to_i)
  end

  # The pinned issue ids of a project (or of every project when none is named).
  def self.pinned_ids(project_id = nil)
    scope = project_id.present? ? where(:project_id => project_id.to_i) : all
    scope.pluck(:issue_id)
  end

  def self.pin(issue, user)
    find_or_create_by!(:issue_id => issue.id) do |row|
      row.project_id = issue.project_id
      row.user_id = user&.id
    end
  end

  def self.unpin(issue_id)
    where(:issue_id => issue_id.to_i).delete_all
  end

  # Sets the pin state of an issue and answers the new state.
  def self.toggle(issue, user)
    if pinned?(issue.id)
      unpin(issue.id)
      false
    else
      pin(issue, user)
      true
    end
  end
end
