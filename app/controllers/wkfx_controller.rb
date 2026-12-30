require 'json'

class WkfxController < ApplicationController
  before_action :require_admin

  def sync
    settings = (Setting.plugin_redmine_wktime || {}).dup
    base = WkExCurrencyRate.to_iso(params[:base_currency].presence || settings['wktime_fx_base_currency'].presence || 'USD')
    provider = (params[:provider].presence || settings['wktime_fx_provider'].presence || 'frankfurter').to_s
    api_key = (params[:api_key].presence || settings['wktime_fx_api_key'].to_s).to_s

    result = WkExCurrencyRate.fetch_provider_rates(
      :provider => provider,
      :base => base,
      :api_key => api_key,
      :custom_json => settings['wktime_fx_custom_providers']
    )
    unless result[:ok]
      status_code = result[:error].to_s.start_with?('Provider returned HTTP') ? :bad_gateway : :unprocessable_entity
      render json: { ok: false, error: result[:error] }, status: status_code
      return
    end

    rates = result[:rates]
    rates[base] = 1.0

    now = Time.current
    last_sync = now.strftime('%d %b %Y, %H:%M')
    retention_days = (settings['wktime_fx_retention_days'].presence || 90).to_i
    retention_days = 90 if retention_days <= 0 || retention_days > 90

    # Write into ERPmine's canonical exchange rate tables (respecting is_manual rows).
    if defined?(WkExCurrencyRate) && WkExCurrencyRate.table_exists?
      rates.each do |code, val|
        next if base.length > 5 || code.to_s.length > 5
        rec = WkExCurrencyRate.find_or_initialize_by(from_c: base, to_c: code.to_s.upcase)
        next if rec.persisted? && rec.respond_to?(:is_manual) && rec.is_manual
        rec.ex_rate = val.to_f
        rec.save
      end
    end

    rates.each do |code, val|
      WkExCurrencyRate.record_history_and_purge(
        :from_c => base,
        :to_c => code.to_s.upcase,
        :ex_rate => val.to_f,
        :provider => provider,
        :is_manual => false,
        :retention_days => retention_days
      )
    end

    settings['wktime_fx_base_currency'] = base
    settings['wktime_fx_provider'] = provider
    settings['wktime_fx_last_sync'] = last_sync
    settings.delete('wktime_fx_rates_json')
    Setting.plugin_redmine_wktime = settings

    render json: { ok: true, base: base, rates: rates, last_sync: last_sync }
  rescue => e
    render json: { ok: false, error: e.message }, status: :internal_server_error
  end
end
