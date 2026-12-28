require 'net/http'
require 'json'
require 'uri'

class WkfxController < ApplicationController
  before_action :require_admin

  def sync
    settings = (Setting.plugin_redmine_wktime || {}).dup
    base = (params[:base_currency].presence || settings['wktime_fx_base_currency'].presence || 'USD').to_s.upcase
    provider = (params[:provider].presence || settings['wktime_fx_provider'].presence || 'frankfurter').to_s
    api_key = (params[:api_key].presence || settings['wktime_fx_api_key'].to_s).to_s

    url = build_provider_url(provider, base, api_key, settings['wktime_fx_custom_providers'])
    if url.blank?
      render json: { ok: false, error: 'Unsupported provider or missing URL.' }, status: :unprocessable_entity
      return
    end

    response = fetch_with_redirect(url)

    unless response.is_a?(Net::HTTPSuccess)
      render json: { ok: false, error: "Provider returned HTTP #{response.code}" }, status: :bad_gateway
      return
    end

    data = JSON.parse(response.body)
    rates = extract_rates(provider, base, data)
    rates[base] = 1.0

    now = Time.current
    last_sync = now.strftime('%d %b %Y, %H:%M')
    retention_days = (settings['wktime_fx_retention_days'].presence || 90).to_i
    retention_days = 90 if retention_days <= 0 || retention_days > 90

    if defined?(WkFxRate) && WkFxRate.table_exists?
      WkFxRate.record_batch(
        provider: provider,
        base_currency: base,
        rates: rates,
        fetched_at: now,
        retention_days: retention_days
      )
    end

    settings['wktime_fx_base_currency'] = base
    settings['wktime_fx_provider'] = provider
    settings['wktime_fx_rates_json'] = rates.to_json
    settings['wktime_fx_last_sync'] = last_sync
    Setting.plugin_redmine_wktime = settings

    render json: { ok: true, base: base, rates: rates, last_sync: last_sync }
  rescue => e
    render json: { ok: false, error: e.message }, status: :internal_server_error
  end

  private

  def fetch_with_redirect(url, limit = 3)
    uri = URI.parse(url)
    res = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https', open_timeout: 5, read_timeout: 10) do |http|
      http.request(Net::HTTP::Get.new(uri.request_uri))
    end
    if res.is_a?(Net::HTTPRedirection) && limit > 0 && res['location'].present?
      return fetch_with_redirect(URI.join(url, res['location']).to_s, limit - 1)
    end
    res
  end

  def build_provider_url(provider, base, api_key, custom_json)
    case provider
    when 'frankfurter'
      "https://api.frankfurter.app/latest?from=#{URI.encode_www_form_component(base)}"
    when 'er_api_open'
      "https://open.er-api.com/v6/latest/#{URI.encode_www_form_component(base)}"
    when 'er_api_key'
      return nil if api_key.blank?
      "https://v6.exchangerate-api.com/v6/#{URI.encode_www_form_component(api_key)}/latest/#{URI.encode_www_form_component(base)}"
    when 'fawazahmed0'
      "https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/#{base.downcase}.json"
    else
      if provider.start_with?('custom:')
        name = provider.sub('custom:', '')
        list = (JSON.parse(custom_json.presence || '[]') rescue [])
        found = list.find { |p| p['name'] == name }
        return nil unless found && found['url'].present?
        found['url'].gsub('{base}', base).gsub('{key}', api_key)
      end
    end
  end

  def extract_rates(provider, base, data)
    raw = if provider == 'fawazahmed0'
            data[base.downcase] || {}
          else
            data['rates'] || data['conversion_rates'] || {}
          end
    out = {}
    raw.each do |k, v|
      out[k.to_s.upcase] = v.to_f
    end
    out
  end
end
