class DropUnusedWkFxRates < ActiveRecord::Migration[6.1]
  def up
    drop_table :wk_fx_rates if table_exists?(:wk_fx_rates)
  end

  def down
    unless table_exists?(:wk_fx_rates)
      create_table :wk_fx_rates do |t|
        t.string :provider, null: false, limit: 64
        t.string :base_currency, null: false, limit: 10
        t.string :currency_code, null: false, limit: 10
        t.decimal :rate, null: false, precision: 18, scale: 6
        t.datetime :fetched_at, null: false
      end

      add_index :wk_fx_rates, [:provider, :base_currency, :currency_code], name: 'idx_wk_fx_rates_lookup'
      add_index :wk_fx_rates, :fetched_at, name: 'idx_wk_fx_rates_fetched_at'
    end
  end
end
