class PlannerGanttAdvanced < ActiveRecord::Migration[7.0]
  # The Gantt baseline: a snapshot of the start, due, estimate and progress of
  # the issues of a project, so the timeline can show how far the plan drifted.
  def up
    return if table_exists?(:wk_gantt_baselines)
    create_table :wk_gantt_baselines do |t|
      t.integer :project_id
      t.integer :issue_id, :null => false
      t.date :start_date
      t.date :due_date
      t.float :estimated_hours
      t.integer :done_ratio
      t.string :label, :limit => 60
      t.datetime :captured_at, :null => false
      t.integer :captured_by_id
      t.timestamps :null => false
    end
    add_index :wk_gantt_baselines, [:project_id, :issue_id], :name => 'idx_wk_gantt_baselines_project_issue'
  end

  def down
    drop_table :wk_gantt_baselines if table_exists?(:wk_gantt_baselines)
  end
end
