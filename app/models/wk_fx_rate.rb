class WkFxRate < ActiveRecord::Base
  self.table_name = 'wk_fx_rates'

  validates :provider, :base_currency, :currency_code, :rate, :fetched_at, presence: true

  def self.record_batch(provider:, base_currency:, rates:, fetched_at: Time.current, retention_days: 90)
    days = retention_days.to_i
    days = 90 if days <= 0 || days > 90

    rows = rates.map do |code, val|
      {
        provider: provider.to_s,
        base_currency: base_currency.to_s.upcase,
        currency_code: code.to_s.upcase,
        rate: val.to_f,
        fetched_at: fetched_at
      }
    end
    insert_all(rows) if rows.any?
    where('fetched_at < ?', days.days.ago).delete_all
  end
end
