class PlannerPlanGroups < ActiveRecord::Migration[7.0]
  # Plan groups: a named group of plan tasks of one project, so the plan task
  # list is organised and a group can be opened or closed as a whole.
  def up
    unless table_exists?(:wk_plan_groups)
      create_table :wk_plan_groups do |t|
        t.string :name, :null => false, :limit => 120
        t.integer :project_id
        t.integer :owner_id
        t.integer :position, :null => false, :default => 1
        t.boolean :is_open, :null => false, :default => true
        t.integer :created_by_id
        t.timestamps :null => false
      end
      add_index :wk_plan_groups, :project_id, :name => 'idx_wk_plan_groups_project'
    end
    unless column_exists?(:wk_plan_tasks, :plan_group_id)
      add_column :wk_plan_tasks, :plan_group_id, :integer
      add_index :wk_plan_tasks, :plan_group_id, :name => 'idx_wk_plan_tasks_group'
    end
  end

  def down
    remove_column :wk_plan_tasks, :plan_group_id if column_exists?(:wk_plan_tasks, :plan_group_id)
    drop_table :wk_plan_groups if table_exists?(:wk_plan_groups)
  end
end
