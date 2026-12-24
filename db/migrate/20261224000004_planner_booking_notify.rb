class PlannerBookingNotify < ActiveRecord::Migration[7.0]
  # Whether the planner mails the booking out when it is created or changed. On
  # by default: a booking made in somebody else's calendar is news to them.
  def up
    return if column_exists?(:wk_resource_bookings, :notify)
    add_column :wk_resource_bookings, :notify, :boolean, :null => false, :default => true
  end

  def down
    remove_column :wk_resource_bookings, :notify if column_exists?(:wk_resource_bookings, :notify)
  end
end
