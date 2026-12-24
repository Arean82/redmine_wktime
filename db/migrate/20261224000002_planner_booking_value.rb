class PlannerBookingValue < ActiveRecord::Migration[7.0]
  # A booking can be stored as a share of the working day ("percent") or as a
  # number of hours per day ("hours") instead of as a clock range. A booking with
  # no type stays time based, as every booking before this migration was.
  def up
    return if column_exists?(:wk_resource_bookings, :booking_type)
    add_column :wk_resource_bookings, :booking_type, :string, :limit => 20
    add_column :wk_resource_bookings, :booking_value, :decimal, :precision => 8, :scale => 2
  end

  def down
    return unless column_exists?(:wk_resource_bookings, :booking_type)
    remove_column :wk_resource_bookings, :booking_type
    remove_column :wk_resource_bookings, :booking_value if column_exists?(:wk_resource_bookings, :booking_value)
  end
end
