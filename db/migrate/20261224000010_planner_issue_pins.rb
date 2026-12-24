class PlannerIssuePins < ActiveRecord::Migration[7.0]
  # The issues pinned on the planner Gantt: a pinned issue is held at its saved
  # dates by the cascade (its successors move around it) and a successor whose
  # unclamped earliest start lands past the pin is a pin-cascade conflict.
  def up
    return if table_exists?(:wk_planner_issue_pins)
    create_table :wk_planner_issue_pins do |t|
      t.integer :issue_id, :null => false
      t.integer :project_id
      t.integer :user_id
      t.timestamps :null => false
    end
    add_index :wk_planner_issue_pins, :issue_id, :name => 'idx_wk_planner_issue_pins_issue', :unique => true
    add_index :wk_planner_issue_pins, :project_id, :name => 'idx_wk_planner_issue_pins_project'
  end

  def down
    drop_table :wk_planner_issue_pins if table_exists?(:wk_planner_issue_pins)
  end
end
