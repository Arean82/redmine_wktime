class PlannerBookingSeriesId < ActiveRecord::Migration[7.0]
  def up
    return if column_exists?(:wk_resource_bookings, :series_id)
    add_column :wk_resource_bookings, :series_id, :integer
    add_index :wk_resource_bookings, :series_id, :name => 'idx_wk_resource_bookings_series'
  end

  def down
    remove_column :wk_resource_bookings, :series_id if column_exists?(:wk_resource_bookings, :series_id)
  end
end
