# The payload builders of the plan tasks, plan groups and booking requests.
module WkplannerPlanHelpers
  private

  def planner_request_params
    { :title => params[:title], :user_id => params[:user_id], :item_type => params[:item_type],
      :project_id => params[:project_id], :issue_id => params[:issue_id],
      :start_datetime => params[:start_datetime], :end_datetime => params[:end_datetime],
      :note => params[:note] }
  end

  def planner_request_json(row)
    { :id => row.id, :title => row.title, :status => row.status, :status_label => row.status_label,
      :requester_id => row.requester_id, :requester => row.requester&.name.to_s,
      :user_id => row.user_id, :user => row.user&.name.to_s, :item_type => row.item_type,
      :project_id => row.project_id, :issue_id => row.issue_id,
      :start_at => row.start_at, :end_at => row.end_at, :note => row.note,
      :approver_id => row.approver_id, :decided_at => row.decided_at,
      :decision_note => row.decision_note }
  end

  def plan_task_json(task)
    group = task.plan_group_id.present? ? task.plan_group : nil
    { :id => task.id, :name => task.name, :project_id => task.project_id,
      :owner_id => task.owner_id, :is_open => task.is_open,
      :plan_group_id => task.plan_group_id,
      :plan_group => group.nil? ? nil : group.name,
      :booked_hours => task.bookings.sum { |booking| booking.total_hours }.round(2) }
  end

  def plan_group_json(group)
    { :id => group.id, :name => group.name, :project_id => group.project_id,
      :owner_id => group.owner_id, :position => group.position, :is_open => group.is_open,
      :task_count => group.tasks.size, :open_task_count => group.open_task_count,
      :booked_hours => group.booked_hours }
  end

  # True when the pending changes move the booking in time or to another person.
  def booking_changed_time_or_user?(booking)
    booking.will_save_change_to_start_at? || booking.will_save_change_to_end_at? ||
      booking.will_save_change_to_user_id?
  end

  # The per-assignee daily capacity overrides of the workload pane (user id =>
  # hours): the shared plugin setting, so every planner user reads the same
  # capacities for the same people.
end
