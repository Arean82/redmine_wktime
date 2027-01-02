# Exchange rate adapter backed by the unified WkExCurrencyRate / history engine,
# with fallback to legacy wk_expense_rates rows when no unified rate exists.
class WkExpenseRate < ApplicationRecord
  validates_presence_of :currency, :rate, :effective_on

  RateSnapshot = Struct.new(:currency, :rate, :effective_on, :source, keyword_init: true)

  # The newest rate of the currency on or before the given date (to target currency,
  # defaulting to EUR for legacy amount_eur callers).
  def self.rate_for(currency, date = Date.current, target = 'EUR')
    code = WkExCurrencyRate.to_iso(currency)
    target_iso = WkExCurrencyRate.to_iso(target)
    return nil if code.empty? || code == target_iso

    rec, inverted = WkExCurrencyRate.lookup(code, target_iso, date: date)
    if rec.present? && rec.ex_rate.to_f > 0
      computed = inverted ? (1.0 / rec.ex_rate.to_f) : rec.ex_rate.to_f
      return RateSnapshot.new(currency: code, rate: computed, effective_on: rec.respond_to?(:rate_date) ? rec.rate_date : date, source: 'unified')
    end

    where(:currency => code).where('effective_on <= ?', date).order(:effective_on => :desc, :id => :desc).first
  end

  # Converts an amount in the currency to EUR using the unified FX table first,
  # falling back to legacy WkExpenseRate rows if unset.
  def self.to_eur(amount, currency, date = Date.current)
    code = WkExCurrencyRate.to_iso(currency)
    return amount.to_f if code.empty? || code == 'EUR'
    converted = WkExCurrencyRate.convert(amount, code, 'EUR', date: date)
    return converted unless converted.nil?
    legacy = where(:currency => code).where('effective_on <= ?', date).order(:effective_on => :desc, :id => :desc).first
    legacy.nil? ? nil : (amount.to_f * legacy.rate.to_f).round(2)
  end
end