class PlannerQueries < ActiveRecord::Migration[7.0]
  # Saved planner views: a name plus the filter/view/metric set of the grid, per
  # user (private) or shared (public).
  def up
    return if table_exists?(:wk_planner_queries)
    create_table :wk_planner_queries do |t|
      t.string :name, :null => false, :limit => 120
      t.integer :user_id, :null => false
      t.boolean :is_public, :null => false, :default => false
      t.string :view, :limit => 20
      t.string :scope, :limit => 20
      t.string :metric, :limit => 20
      t.text :filters
      t.timestamps :null => false
    end
    add_index :wk_planner_queries, :user_id, :name => 'idx_wk_planner_queries_user'
  end

  def down
    drop_table :wk_planner_queries if table_exists?(:wk_planner_queries)
  end
end
