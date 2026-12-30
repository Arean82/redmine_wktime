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

require 'net/http'
require 'json'

class WkexchangerateController < WkbillingController

  menu_item :wkcrmenumeration

  before_action :check_perm_and_redirect, :only => [:index, :update, :sync_rates]

	def index
		entries = WkExCurrencyRate.all
		formPagination(entries)
	end

	def update
		arrId = WkExCurrencyRate.all.pluck(:id)
		manual_flags = params[:is_manual] || {}
		row_keys      = Array(params[:row_key])
		exrate_ids    = Array(params[:exrate_id])
		from_currency = Array(params[:from_currency])
		to_currency   = Array(params[:to_currency])
		rates         = Array(params[:rate])

		exrate_ids.each_with_index do |exrate_id, i|
			if exrate_id.blank?
				curExchanges = WkExCurrencyRate.new
			else
				curExchanges = WkExCurrencyRate.find_by(:id => exrate_id.to_i)
				next if curExchanges.nil?
				arrId.delete(exrate_id.to_i)
			end

			curExchanges.from_c = from_currency[i]
			curExchanges.to_c = to_currency[i]
			curExchanges.ex_rate = rates[i]
			curExchanges.is_manual = manual_flags[row_keys[i].to_s].to_s == '1'
			curExchanges.save

			if curExchanges.from_c.present? && curExchanges.to_c.present? && curExchanges.ex_rate.present?
				retention_days = (Setting.plugin_redmine_wktime['wktime_fx_retention_days'].presence || 90).to_i
				WkExCurrencyRate.record_history_and_purge(
					:from_c => curExchanges.from_c,
					:to_c => curExchanges.to_c,
					:ex_rate => curExchanges.ex_rate,
					:provider => curExchanges.is_manual ? 'manual' : 'updated',
					:is_manual => curExchanges.is_manual,
					:retention_days => retention_days
				)
			end
		end

		if !arrId.blank?
			WkExCurrencyRate.where(:id => arrId).delete_all
		end

		redirect_to :controller => 'wkexchangerate',:action => 'index' , :tab => 'wkexchangerate'
		flash[:notice] = l(:notice_successful_update)
	end

	def sync_rates
		settings = (Setting.plugin_redmine_wktime || {}).dup
		provider = settings['wktime_fx_provider'].presence || 'frankfurter'
		api_key  = settings['wktime_fx_api_key'].to_s.strip
		retention_days = (settings['wktime_fx_retention_days'].presence || 90).to_i
		retention_days = 90 if retention_days <= 0 || retention_days > 90
		updated = 0

		WkExCurrencyRate.where(is_manual: false).group_by { |r| WkExCurrencyRate.to_iso(r.from_c) }.each do |base_iso, rows|
			next if base_iso.blank?
			result = WkExCurrencyRate.fetch_provider_rates(
				:provider => provider,
				:base => base_iso,
				:api_key => api_key,
				:custom_json => settings['wktime_fx_custom_providers']
			)
			next unless result[:ok] && result[:rates].present?
			rates = result[:rates]

			rows.each do |row|
				to_iso = WkExCurrencyRate.to_iso(row.to_c)
				rate_val = (to_iso == base_iso ? 1.0 : rates[to_iso])
				next unless rate_val
				row.update(ex_rate: rate_val)
				WkExCurrencyRate.record_history_and_purge(
					:from_c => row.from_c,
					:to_c => row.to_c,
					:ex_rate => rate_val,
					:provider => provider,
					:is_manual => false,
					:retention_days => retention_days
				)
				updated += 1
			end
		end

		settings['wktime_fx_last_sync'] = Time.current.strftime('%d %b %Y, %H:%M')
		Setting.plugin_redmine_wktime = settings

		flash[:notice] = "Synced #{updated} exchange rate(s) via #{provider}."
		redirect_to :controller => 'wkexchangerate', :action => 'index', :tab => 'wkexchangerate'
	rescue => e
		flash[:error] = "Sync failed: #{e.message}"
		redirect_to :controller => 'wkexchangerate', :action => 'index', :tab => 'wkexchangerate'
	end

	public

	def formPagination(entries)
		@entry_count = entries.count
        setLimitAndOffset()
		@curentry = entries.limit(@limit).offset(@offset)
	end

	def setLimitAndOffset
		if api_request?
			@offset, @limit = api_offset_and_limit
			if !params[:limit].blank?
				@limit = params[:limit]
			end
			if !params[:offset].blank?
				@offset = params[:offset]
			end
		else
			@entry_pages = Paginator.new @entry_count, per_page_option, params['page']
			@limit = @entry_pages.per_page
			@offset = @entry_pages.offset
		end
	end

end
