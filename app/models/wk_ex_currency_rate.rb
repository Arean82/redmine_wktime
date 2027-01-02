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

  CURRENCY_META = {
    '$'    => { name: 'US Dollar',         country: 'United States',        code: 'USD' },
    '€'    => { name: 'Euro',              country: 'Eurozone',             code: 'EUR' },
    '£'    => { name: 'British Pound',     country: 'United Kingdom',       code: 'GBP' },
    '₹'    => { name: 'Indian Rupee',      country: 'India',                code: 'INR' },
    '¥'    => { name: 'Japanese Yen',      country: 'Japan',                code: 'JPY' },
    '円'   => { name: 'Japanese Yen',      country: 'Japan',                code: 'JPY' },
    '₩'    => { name: 'South Korean Won',  country: 'South Korea',          code: 'KRW' },
    'CHF'  => { name: 'Swiss Franc',       country: 'Switzerland',          code: 'CHF' },
    'DKK'  => { name: 'Danish Krone',      country: 'Denmark',              code: 'DKK' },
    'Ft'   => { name: 'Hungarian Forint',  country: 'Hungary',              code: 'HUF' },
    'Rp'   => { name: 'Indonesian Rupiah', country: 'Indonesia',            code: 'IDR' },
    'kr'   => { name: 'Nordic Krone',      country: 'Norway / Sweden',      code: 'NOK' },
    'R$'   => { name: 'Brazilian Real',    country: 'Brazil',               code: 'BRL' },
    'руб.' => { name: 'Russian Ruble',     country: 'Russia',               code: 'RUB' },
    'Kč'   => { name: 'Czech Koruna',      country: 'Czech Republic',       code: 'CZK' },
    'kn'   => { name: 'Croatian Kuna',     country: 'Croatia',              code: 'HRK' },
    'zł'   => { name: 'Polish Zloty',      country: 'Poland',               code: 'PLN' },
    'RM'   => { name: 'Malaysian Ringgit', country: 'Malaysia',             code: 'MYR' },
    '฿'    => { name: 'Thai Baht',         country: 'Thailand',             code: 'THB' },
    'A$'   => { name: 'Australian Dollar', country: 'Australia',            code: 'AUD' },
    'C$'   => { name: 'Canadian Dollar',   country: 'Canada',               code: 'CAD' },
    'AED'  => { name: 'UAE Dirham',        country: 'United Arab Emirates', code: 'AED' },
    'SGD'  => { name: 'Singapore Dollar',  country: 'Singapore',            code: 'SGD' }
  }.freeze

  def self.to_iso(value)
    raw = value.to_s.strip
    return '' if raw.empty?
    SYMBOL_TO_ISO[raw] || raw.upcase
  end

  def self.known_iso_codes
    SYMBOL_TO_ISO.values.uniq.sort
  end

  def self.default_currencies_list
    CURRENCY_META.keys.join(', ')
  end

  def self.configured_iso_codes
    settings = Setting.plugin_erpmine || {}
    raw = settings['wktime_custom_currencies'].presence || default_currencies_list
    codes = raw.split(',').map { |s| to_iso(s) }.reject(&:blank?)
    base = default_currency_iso
    codes.unshift(base) if base.present? && !codes.include?(base)
    codes.uniq
  end

  def self.default_currency_symbol
    ((Setting.plugin_erpmine || {})['wktime_currency'].presence || '$').to_s.strip
  end

  def self.default_currency_iso
    to_iso(default_currency_symbol)
  end

  def self.default_fx_base_iso
    settings = Setting.plugin_erpmine || {}
    to_iso(settings['wktime_fx_base_currency'].presence || default_currency_symbol)
  end

  def self.base_currency_options
    codes = configured_iso_codes.dup
    cur_base = default_fx_base_iso
    codes.unshift(cur_base) if cur_base.present? && !codes.include?(cur_base)
    codes.uniq.map do |code|
      meta = CURRENCY_META.values.find { |m| m[:code] == code }
      label = meta ? "#{code} – #{meta[:name]}" : code
      [label, code]
    end
  end

  # Converts amount between two currencies using the unified FX table (and
  # history when enabled). Returns nil when no rate exists.
  def self.convert(amount, from_c, to_c, date: nil)
    from_iso = to_iso(from_c)
    to_iso = to_iso(to_c)
    return amount.to_f if from_iso.empty? || from_iso == to_iso
    rec, inverted = lookup(from_iso, to_iso, date: date)
    return nil if rec.nil? || rec.ex_rate.to_f <= 0
    rate = inverted ? (1.0 / rec.ex_rate.to_f) : rec.ex_rate.to_f
    (amount.to_f * rate).round(2)
  end

  def self.equivalents(value)
    raw = value.to_s.strip
    return [] if raw.empty?
    iso = to_iso(raw)
    syms = SYMBOL_TO_ISO.select { |_sym, code| code == iso }.keys
    ([raw, iso] + syms).uniq
  end

  # Looks up a rate between from_c and to_c matching exact values or ISO/symbol
  # equivalents in either direction. When date is provided and
  # wktime_fx_use_historical_rate is enabled, prefers the latest history record
  # on or before that date before falling back to the current rate.
  # Returns [record, inverted?].
  def self.lookup(from_c, to_c, date: nil)
    from_list = equivalents(from_c)
    to_list = equivalents(to_c)
    return [nil, false] if from_list.empty? || to_list.empty?

    use_hist = date.present? && (Setting.plugin_erpmine || {})['wktime_fx_use_historical_rate'].to_i == 1
    if use_hist && defined?(WkExchangeRateHistory) && WkExchangeRateHistory.table_exists?
      target_date = date.respond_to?(:to_date) ? date.to_date : Date.parse(date.to_s)
      hist_direct = WkExchangeRateHistory.where(:from_c => from_list, :to_c => to_list)
                                         .where('rate_date <= ?', target_date)
                                         .order(rate_date: :desc, id: :desc).first
      return [hist_direct, false] if hist_direct.present?

      hist_reverse = WkExchangeRateHistory.where(:from_c => to_list, :to_c => from_list)
                                          .where('rate_date <= ?', target_date)
                                          .order(rate_date: :desc, id: :desc).first
      return [hist_reverse, true] if hist_reverse.present?
    end

    direct = where(:from_c => from_list, :to_c => to_list).first
    return [direct, false] if direct.present?

    reverse = where(:from_c => to_list, :to_c => from_list).first
    return [reverse, true] if reverse.present?

    [nil, false]
  rescue ArgumentError
    direct = where(:from_c => from_list, :to_c => to_list).first
    return [direct, false] if direct.present?
    reverse = where(:from_c => to_list, :to_c => from_list).first
    reverse.present? ? [reverse, true] : [nil, false]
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
    settings = Setting.plugin_erpmine || {}
    return if settings.key?('wktime_fx_keep_history') && settings['wktime_fx_keep_history'].to_s == '0'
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
    return if days <= 0
    WkExchangeRateHistory.where('rate_date < ?', days.days.ago.to_date).delete_all
  end

  # Computes the next scheduled FX sync Time from plugin settings.
  # Returns nil when auto-sync is disabled.
  def self.next_scheduled_sync(settings = nil, now = Time.current)
    cfg = settings || Setting.plugin_erpmine || {}
    return nil unless cfg['wktime_fx_auto_sync'].to_i == 1

    freq = cfg['wktime_fx_frequency'].presence || 'daily'
    t_parts = (cfg['wktime_fx_fetch_time'].presence || '06:00').to_s.split(':')
    hr = [[t_parts[0].to_i, 0].max, 23].min
    mn = [[t_parts[1].to_i, 0].max, 59].min

    case freq
    when 'every_15m'
      now + (15 * 60)
    when 'every_30m'
      now + (30 * 60)
    when 'hourly'
      nxt = now.change(:min => 0, :sec => 0)
      nxt += 3600 if nxt <= now
      nxt
    when 'weekly'
      cand = now.change(:hour => hr, :min => mn, :sec => 0)
      # Align to Monday (wday == 1) when weekly
      days_ahead = (1 - now.wday) % 7
      cand += (days_ahead * 86400)
      cand += (7 * 86400) if cand <= now
      cand
    when 'custom'
      parts = cfg['wktime_fx_cron'].to_s.strip.split(' ').reject(&:blank?)
      if parts.length == 5
        c_min, c_hr, _dom, _mon, c_dow = parts
        if c_min.start_with?('*/') && c_hr == '*'
          step = [c_min[2..-1].to_i, 1].max
          return now + (step * 60)
        end
        if c_hr == '*'
          m = [[c_min.to_i, 0].max, 59].min
          nxt = now.change(:min => m, :sec => 0)
          nxt += 3600 if nxt <= now
          return nxt
        end
        ch = [[c_hr.to_i, 0].max, 23].min
        cm = [[c_min.to_i, 0].max, 59].min
        cand = now.change(:hour => ch, :min => cm, :sec => 0)
        if c_dow != '*' && c_dow.to_i.to_s == c_dow
          target_wday = c_dow.to_i % 7
          days_ahead = (target_wday - now.wday) % 7
          cand += (days_ahead * 86400)
          cand += (7 * 86400) if cand <= now
        elsif cand <= now
          cand += 86400
        end
        cand
      else
        cand = now.change(:hour => hr, :min => mn, :sec => 0)
        cand <= now ? cand + 86400 : cand
      end
    else
      cand = now.change(:hour => hr, :min => mn, :sec => 0)
      cand <= now ? cand + 86400 : cand
    end
  end

  # Runs an FX sync using current plugin settings, persists updated rates and
  # updates wktime_fx_last_sync + wktime_fx_next_sync.
  def self.sync_from_settings!
    settings = (Setting.plugin_erpmine || {}).dup
    base_iso = default_fx_base_iso
    provider = settings['wktime_fx_provider'].presence || 'frankfurter'
    api_key = settings['wktime_fx_api_key'].to_s
    custom_json = settings['wktime_fx_custom_providers'].presence || '[]'
    retention = settings['wktime_fx_retention_days'].present? ? settings['wktime_fx_retention_days'].to_i : 365

    result = fetch_provider_rates(
      provider: provider,
      base: base_iso,
      api_key: api_key,
      custom_json: custom_json
    )
    return result unless result[:ok]

    updated = 0
    configured_iso_codes.each do |code_iso|
      next if code_iso == base_iso
      rate_val = result[:rates][code_iso]
      next unless rate_val && rate_val > 0
      rec = find_or_initialize_by(from_c: base_iso, to_c: code_iso)
      next if rec.persisted? && rec.respond_to?(:is_manual) && rec.is_manual
      rec.ex_rate = rate_val
      rec.provider = provider if rec.respond_to?(:provider=)
      rec.is_manual = false if rec.respond_to?(:is_manual=)
      if rec.save
        updated += 1
        record_history_and_purge(
          from_c: base_iso,
          to_c: code_iso,
          ex_rate: rate_val,
          provider: provider,
          is_manual: false,
          retention_days: retention
        )
      end
    end

    settings['wktime_fx_last_sync'] = Time.current.strftime('%d %b %Y, %H:%M')
    nxt = next_scheduled_sync(settings)
    settings['wktime_fx_next_sync'] = nxt ? nxt.strftime('%d %b %Y, %H:%M') : ''
    settings['wktime_fx_next_sync_at'] = nxt ? nxt.to_i : 0
    settings['wktime_fx_schedule_sig'] = [
      settings['wktime_fx_auto_sync'].to_s,
      settings['wktime_fx_frequency'].to_s,
      settings['wktime_fx_fetch_time'].to_s,
      settings['wktime_fx_cron'].to_s
    ].join('|')
    Setting.plugin_erpmine = settings

    { :ok => true, :updated => updated, :base => base_iso, :next_sync => settings['wktime_fx_next_sync'] }
  end
end
