# ERPmine - ERP for service industry
# Copyright (C) 2011-  Adhi software pvt ltd
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program; if not, write to the Free Software
# Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA  02110-1301, USA.

require 'json'
require 'uri'

class WkExCurrencyRate < ApplicationRecord
  SYMBOL_TO_ISO = {
    '$' => 'USD',
    '€' => 'EUR',
    '£' => 'GBP',
    '₹' => 'INR',
    '¥' => 'JPY',
    '円' => 'JPY',
    '₩' => 'KRW',
    'CHF' => 'CHF',
    'DKK' => 'DKK',
    'Ft' => 'HUF',
    'Rp' => 'IDR',
    'kr' => 'NOK',
    'R$' => 'BRL',
    'руб.' => 'RUB',
    'Kč' => 'CZK',
    'kn' => 'HRK',
    'zł' => 'PLN',
    'RM' => 'MYR',
    '฿' => 'THB',
    'A$' => 'AUD',
    'C$' => 'CAD',
    'AED' => 'AED',
    'SGD' => 'SGD'
  }.freeze

  def self.to_iso(value)
    raw = value.to_s.strip
    return '' if raw.empty?
    SYMBOL_TO_ISO[raw] || raw.upcase
  end

  def self.known_iso_codes
    SYMBOL_TO_ISO.values.uniq.sort
  end

  def self.equivalents(value)
    raw = value.to_s.strip
    return [] if raw.empty?
    iso = to_iso(raw)
    syms = SYMBOL_TO_ISO.select { |_sym, code| code == iso }.keys
    ([raw, iso] + syms).uniq
  end

  # Looks up a rate between from_c and to_c matching exact values or ISO/symbol
  # equivalents in either direction. Returns [record, inverted?].
  def self.lookup(from_c, to_c)
    from_list = equivalents(from_c)
    to_list = equivalents(to_c)
    return [nil, false] if from_list.empty? || to_list.empty?

    direct = where(:from_c => from_list, :to_c => to_list).first
    return [direct, false] if direct.present?

    reverse = where(:from_c => to_list, :to_c => from_list).first
    return [reverse, true] if reverse.present?

    [nil, false]
  end

  def self.build_provider_url(provider, base_iso, api_key, custom_json)
    base = to_iso(base_iso)
    return nil if base.blank?

    if provider.to_s.start_with?('custom:')
      cp_name = provider.to_s.sub('custom:', '')
      custom_list = (JSON.parse(custom_json.presence || '[]') rescue [])
      cp = custom_list.find { |p| p['name'] == cp_name }
      return nil unless cp && cp['url'].present?
      effective_key = api_key.to_s.strip.presence || cp['key'].to_s
      cp['url'].gsub('{base}', URI.encode_www_form_component(base))
               .gsub('{key}', URI.encode_www_form_component(effective_key))
    else
      case provider.to_s
      when 'fawazahmed0'
        "https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/#{base.downcase}.json"
      when 'er_api_open'
        "https://open.er-api.com/v6/latest/#{URI.encode_www_form_component(base)}"
      when 'er_api_key'
        return nil if api_key.to_s.strip.blank?
        "https://v6.exchangerate-api.com/v6/#{URI.encode_www_form_component(api_key.to_s.strip)}/latest/#{URI.encode_www_form_component(base)}"
      else
        "https://api.frankfurter.app/latest?from=#{URI.encode_www_form_component(base)}"
      end
    end
  end

  def self.fetch_provider_rates(provider:, base:, api_key:, custom_json:)
    base_iso = to_iso(base)
    url = build_provider_url(provider, base_iso, api_key, custom_json)
    return { :ok => false, :error => 'Unsupported provider or missing URL.', :rates => {} } if url.blank?

    resp = WkSafeHttp.get_following_redirects(url)
    return { :ok => false, :error => 'Blocked or unreachable provider URL.', :rates => {} } if resp.nil?
    return { :ok => false, :error => "Provider returned HTTP #{resp.code}", :rates => {} } unless resp.is_a?(Net::HTTPSuccess)

    data = JSON.parse(resp.body)
    raw = if provider.to_s == 'fawazahmed0'
            data[base_iso.downcase] || {}
          else
            data['rates'] || data['conversion_rates'] || {}
          end
    rates = {}
    raw.each { |k, v| rates[k.to_s.upcase] = v.to_f }
    { :ok => true, :error => nil, :rates => rates }
  end

  def self.record_history_and_purge(from_c:, to_c:, ex_rate:, provider:, is_manual:, retention_days:)
    return unless defined?(WkExchangeRateHistory) && WkExchangeRateHistory.table_exists?
    return if from_c.to_s.length > 10 || to_c.to_s.length > 10

    WkExchangeRateHistory.create(
      :from_c => from_c,
      :to_c => to_c,
      :ex_rate => ex_rate.to_f,
      :rate_date => Date.current,
      :provider => provider,
      :is_manual => !!is_manual
    )
    days = retention_days.to_i
    days = 90 if days <= 0 || days > 90
    WkExchangeRateHistory.where('rate_date < ?', days.days.ago.to_date).delete_all
  end
end
