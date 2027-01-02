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

  before_action :check_perm_and_redirect, :only => [:index, :update, :save_rate, :sync_rates]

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
				retention_days = (Setting.plugin_erpmine['wktime_fx_retention_days'].presence || 90).to_i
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

	def save_rate
		from_c = WkExCurrencyRate.to_iso(params[:from_c].presence || WkExCurrencyRate.default_fx_base_iso)
		to_c   = WkExCurrencyRate.to_iso(params[:to_c])
		rate_val = params[:ex_rate].to_f
		is_manual = params[:is_manual].to_s == '1' || params[:is_manual].to_s == 'true'

		if from_c.blank? || to_c.blank? || from_c.length > 5 || to_c.length > 5
			return render json: { ok: false, error: 'Invalid currency code.' }, status: :unprocessable_entity
		end
		if rate_val <= 0
			return render json: { ok: false, error: 'Exchange rate must be greater than 0.' }, status: :unprocessable_entity
		end

		rec = WkExCurrencyRate.find_or_initialize_by(from_c: from_c, to_c: to_c)
		rec.ex_rate = rate_val
		rec.is_manual = is_manual
		unless rec.save
			return render json: { ok: false, error: rec.errors.full_messages.join(', ') }, status: :unprocessable_entity
		end

		retention_days = (Setting.plugin_erpmine['wktime_fx_retention_days'].present? ? Setting.plugin_erpmine['wktime_fx_retention_days'].to_i : 365)
		WkExCurrencyRate.record_history_and_purge(
			:from_c => from_c,
			:to_c => to_c,
			:ex_rate => rate_val,
			:provider => is_manual ? 'manual' : 'updated',
			:is_manual => is_manual,
			:retention_days => retention_days
		)

		render json: {
			ok: true,
			from_c: from_c,
			to_c: to_c,
			ex_rate: rec.ex_rate.to_f,
			is_manual: rec.is_manual,
			updated_at: Time.current.strftime('%d %b %Y, %H:%M')
		}
	end

	def sync_rates
		settings = (Setting.plugin_erpmine || {}).dup
		provider = settings['wktime_fx_provider'].presence || 'frankfurter'
		api_key  = settings['wktime_fx_api_key'].to_s.strip
		base_iso = WkExCurrencyRate.default_fx_base_iso
		retention_days = (settings['wktime_fx_retention_days'].present? ? settings['wktime_fx_retention_days'].to_i : 365)
		updated = 0
		synced_rates = {}

		result = WkExCurrencyRate.fetch_provider_rates(
			:provider => provider,
			:base => base_iso,
			:api_key => api_key,
			:custom_json => settings['wktime_fx_custom_providers']
		)
		unless result[:ok] && result[:rates].present?
			msg = "Sync failed: #{result[:error] || 'Unknown error'}"
			respond_to do |format|
				format.json { return render json: { ok: false, error: msg }, status: :unprocessable_entity }
				format.html { flash[:error] = msg; return redirect_to(:controller => 'wkexchangerate', :action => 'index', :tab => 'wkexchangerate') }
			end
		end

		rates = result[:rates]
		rates[base_iso] = 1.0
		rates.each do |code, val|
			code_iso = code.to_s.upcase
			next if base_iso.length > 5 || code_iso.length > 5
			rec = WkExCurrencyRate.find_or_initialize_by(from_c: base_iso, to_c: code_iso)
			if rec.persisted? && rec.respond_to?(:is_manual) && rec.is_manual
				synced_rates[code_iso] = rec.ex_rate.to_f
				next
			end
			rec.ex_rate = val.to_f
			if rec.save
				WkExCurrencyRate.record_history_and_purge(
					:from_c => base_iso,
					:to_c => code_iso,
					:ex_rate => val.to_f,
					:provider => provider,
					:is_manual => false,
					:retention_days => retention_days
				)
				synced_rates[code_iso] = val.to_f
				updated += 1
			end
		end

		last_sync = Time.current.strftime('%d %b %Y, %H:%M')
		settings['wktime_fx_base_currency'] = base_iso
		settings['wktime_fx_last_sync'] = last_sync
		Setting.plugin_erpmine = settings

		respond_to do |format|
			format.json { render json: { ok: true, base: base_iso, rates: synced_rates, last_sync: last_sync, updated: updated } }
			format.html do
				flash[:notice] = "Synced #{updated} exchange rate(s) via #{provider}."
				redirect_to :controller => 'wkexchangerate', :action => 'index', :tab => 'wkexchangerate'
			end
		end
	rescue => e
		respond_to do |format|
			format.json { render json: { ok: false, error: e.message }, status: :internal_server_error }
			format.html do
				flash[:error] = "Sync failed: #{e.message}"
				redirect_to :controller => 'wkexchangerate', :action => 'index', :tab => 'wkexchangerate'
			end
		end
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
