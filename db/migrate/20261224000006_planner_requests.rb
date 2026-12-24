class PlannerRequests < ActiveRecord::Migration[7.0]
  # A booking request: one employee asks for a planner booking, a planner
  # approves it (the booking is then created) or rejects it.
  def up
    return if table_exists?(:wk_planner_requests)
    create_table :wk_planner_requests do |t|
      t.string :title, :null => false, :limit => 120
      t.integer :requester_id, :null => false
      t.integer :user_id, :null => false
      t.string :item_type, :null => false, :limit => 20, :default => 'meeting'
      t.integer :project_id
      t.integer :issue_id
      t.datetime :start_at, :null => false
      t.datetime :end_at, :null => false
      t.text :note
      t.string :status, :null => false, :limit => 1, :default => 'S'
      t.integer :approver_id
      t.datetime :decided_at
      t.text :decision_note
      t.timestamps :null => false
    end
    add_index :wk_planner_requests, :user_id, :name => 'idx_wk_planner_requests_user'
    add_index :wk_planner_requests, :status, :name => 'idx_wk_planner_requests_status'
  end

  def down
    drop_table :wk_planner_requests if table_exists?(:wk_planner_requests)
  end
end
