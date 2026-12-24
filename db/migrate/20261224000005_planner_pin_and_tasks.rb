class PlannerPinAndTasks < ActiveRecord::Migration[7.0]
  # A booking can be pinned (balancing and move leave it alone), point at a plan
  # task and be the result of an approved booking request.
  def up
    unless column_exists?(:wk_resource_bookings, :pinned)
      add_column :wk_resource_bookings, :pinned, :boolean, :null => false, :default => false
    end
    add_column :wk_resource_bookings, :plan_task_id, :integer unless column_exists?(:wk_resource_bookings, :plan_task_id)
    add_column :wk_resource_bookings, :request_id, :integer unless column_exists?(:wk_resource_bookings, :request_id)
    unless index_exists?(:wk_resource_bookings, :plan_task_id)
      add_index :wk_resource_bookings, :plan_task_id, :name => 'idx_wk_resource_bookings_plan_task'
    end
    return if table_exists?(:wk_plan_tasks)
    create_table :wk_plan_tasks do |t|
      t.string :name, :null => false, :limit => 120
      t.integer :project_id
      t.integer :owner_id
      t.boolean :is_open, :null => false, :default => true
      t.integer :created_by_id
      t.timestamps :null => false
    end
    add_index :wk_plan_tasks, :project_id, :name => 'idx_wk_plan_tasks_project'
  end

  def down
    drop_table :wk_plan_tasks if table_exists?(:wk_plan_tasks)
    remove_column :wk_resource_bookings, :plan_task_id if column_exists?(:wk_resource_bookings, :plan_task_id)
    remove_column :wk_resource_bookings, :request_id if column_exists?(:wk_resource_bookings, :request_id)
    remove_column :wk_resource_bookings, :pinned if column_exists?(:wk_resource_bookings, :pinned)
  end
end
