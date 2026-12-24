class PlannerProjectCalendar < ActiveRecord::Migration[7.0]
  # The per-project working calendar of the planner Gantt: the weekdays the
  # project does not work, the holidays of a year and the recurring month-day
  # holidays, plus the three heatmap thresholds of the workload pane. A project
  # without a row inherits the global (employee) calendar.
  def up
    return if table_exists?(:wk_planner_project_calendars)
    create_table :wk_planner_project_calendars do |t|
      t.integer :project_id, :null => false
      t.text :non_working_weekdays
      t.text :holidays
      t.text :recurring_holidays
      t.integer :green_light_max
      t.integer :green_normal_max
      t.integer :green_ceiling
      t.integer :updated_by_id
      t.timestamps :null => false
    end
    add_index :wk_planner_project_calendars, :project_id,
              :name => 'idx_wk_planner_project_calendars_project', :unique => true
  end

  def down
    drop_table :wk_planner_project_calendars if table_exists?(:wk_planner_project_calendars)
  end
end
