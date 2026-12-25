class PlannerPerformanceIndexes < ActiveRecord::Migration[7.0]
  # The planner screens ask these tables by person and by date range:
  #   - the bookings of a range: start_at/end_at filtered by user
  #   - the public holidays of a range: holiday_date
  #   - the approved leave of a range: user, start and end date
  #   - the active leave calendars
  # The indexes are added only when the columns exist and the index is missing, so
  # the migration is safe on an installation where a table has no such column.
  INDEXES = [
    [:wk_resource_bookings, [:user_id, :start_at], 'idx_wk_bookings_user_start'],
    [:wk_public_holidays, [:holiday_date], 'idx_wk_holidays_date'],
    [:wk_leave_reqs, [:user_id, :start_date, :end_date], 'idx_wk_leave_reqs_user_range'],
    [:wk_leave_calendars, [:active], 'idx_wk_leave_calendars_active']
  ].freeze

  def up
    INDEXES.each do |table, columns, name|
      next unless table_exists?(table)
      next unless columns.all? { |column| column_exists?(table, column) }
      next if index_exists?(table, columns, :name => name)
      add_index table, columns, :name => name
    end
  end

  def down
    INDEXES.each do |table, columns, name|
      next unless table_exists?(table)
      next unless index_exists?(table, columns, :name => name)
      remove_index table, :name => name
    end
  end
end
