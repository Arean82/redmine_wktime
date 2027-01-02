class AddHrPerformanceIndexes < ActiveRecord::Migration[6.1]
  def change
    if table_exists?(:wk_attendances)
      add_index :wk_attendances, :start_time, if_not_exists: true unless index_exists?(:wk_attendances, :start_time)
      add_index :wk_attendances, [:user_id, :start_time], if_not_exists: true unless index_exists?(:wk_attendances, [:user_id, :start_time])
    end

    if table_exists?(:wk_invoices)
      add_index :wk_invoices, :invoice_date, if_not_exists: true unless index_exists?(:wk_invoices, :invoice_date)
    end

    if table_exists?(:wk_payments)
      add_index :wk_payments, :payment_date, if_not_exists: true unless index_exists?(:wk_payments, :payment_date)
    end

    if table_exists?(:wk_holiday_selections) && !index_exists?(:wk_holiday_selections, [:user_id, :year])
      add_index :wk_holiday_selections, [:user_id, :year], if_not_exists: true
    end

    if table_exists?(:wk_leave_approvals) && !index_exists?(:wk_leave_approvals, [:state, :leave_req_id])
      add_index :wk_leave_approvals, [:state, :leave_req_id], if_not_exists: true
    end

    if table_exists?(:wk_leave_delegations) && !index_exists?(:wk_leave_delegations, [:deputy_id, :starts_on, :ends_on])
      add_index :wk_leave_delegations, [:deputy_id, :starts_on, :ends_on],
                name: 'idx_wk_leave_delegations_deputy_dates', if_not_exists: true
    end
  end
end
