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

class WkcrmdashboardController < WkcrmController

  menu_item :wklead
  include WktimeHelper

  def index
    set_filter_session
    setDateRange
    load_crm_kpis
  end

  def set_filter_session
    filters = [:period_type, :period, :from, :to]
    super(filters)
  end

  def graph(path = params[:gPath])
    data = {}
    setDateRange

    begin
      resolved = resolve_graph_path(path)
      raise 'Invalid report path' unless resolved

      load(resolved)
      obj = getGraphModule(resolved)
      data = obj.chart_data({ from: @from, to: @to })
      data[:url] = url_for(data[:url]) if data[:url].present?
    rescue => e
      Rails.logger.error("WkcrmdashboardController#graph error for #{path}: #{e.class}: #{e.message}")
      data = { error: "404" }
    end

    if params[:gPath].blank?
      data[:gPath] = path
      return(data)
    else
      render(json: data)
    end
  end

  def setDateRange
    retrieve_date_range
    @from = params[:from].to_date if params[:from].present?
    @to = params[:to].to_date if params[:to].present?

    if @from.blank? && @to.blank?
      @to = User.current.today.end_of_month
      @from = User.current.today.end_of_month - 12.months + 1.days
    elsif @from.blank? && @to.present?
      @from = @to - 12.months + 1.days
    elsif @to.blank? && @from.present?
      @to = @from + 12.months - 1.days
    end
    @to = User.current.today if @to > User.current.today
  end

  def get_detail_report
    path = params[:gPath] if params[:gPath].present?
    data = nil
    setDateRange

    begin
      resolved = resolve_graph_path(path)
      raise 'Invalid report path' unless resolved

      load(resolved)
      obj = getGraphModule(resolved)
      data = obj.get_detail_report({ from: @from, to: @to })
    rescue => e
      Rails.logger.error("WkcrmdashboardController#get_detail_report error for #{path}: #{e.class}: #{e.message}")
      data = { error: "404" }
    end

    render(json: (data || {}))
  end

  private

  def resolve_graph_path(path)
    return nil unless path.is_a?(String)
    allowed_paths = Dir.glob(File.expand_path('../../../lib/wkcrmdashboard/*.rb', __FILE__)).map { |f| File.expand_path(f) }
    allowed_paths.find { |f| File.basename(f) == File.basename(path) }
  end

  def getGraphModule(path)
    Object.new.extend(("Wkcrmdashboard::" + File.basename(path, ".rb").camelize).constantize)
  end

  def load_crm_kpis
    date_range = getFromDateTime(@from)..getToDateTime(@to)
    loc_ids = WkLocation.accessible_location_ids

    leads_rel = WkLead.joins(:contact).where(created_at: date_range, "wk_crm_contacts.contact_type" => ["C", "SC"])
    leads_rel = leads_rel.where(wk_crm_contacts: { location_id: (loc_ids.presence || [-1]) }) unless loc_ids.nil?
    @kpi_leads = leads_rel.count

    conv_rel = WkLead.joins(:contact).where(status: 'C', status_update_on: date_range, "wk_crm_contacts.contact_type" => ["C", "SC"])
    conv_rel = conv_rel.where(wk_crm_contacts: { location_id: (loc_ids.presence || [-1]) }) unless loc_ids.nil?
    @kpi_converted_leads = conv_rel.count

    opp_rel = WkOpportunity.where(close_date: date_range)
    opp_cond = WkLocation.accessible_parent_sql('wk_opportunities')
    opp_rel = opp_rel.where(opp_cond) if opp_cond
    @kpi_opportunities = opp_rel.count
    @kpi_pipeline_amount = opp_rel.sum(:amount).to_f
    @kpi_currency = WkExCurrencyRate.default_currency_symbol

    act_cond = WkLocation.accessible_parent_sql('wk_crm_activities')
    sched_rel = WkCrmActivity.where(status: 'NS', start_date: date_range)
    sched_rel = sched_rel.where(act_cond) if act_cond
    @kpi_scheduled_activities = sched_rel.count

    done_rel = WkCrmActivity.where(status: 'C')
                            .where(end_date: date_range)
                            .or(WkCrmActivity.where(status: 'C', end_date: nil, start_date: date_range))
    done_rel = done_rel.where(act_cond) if act_cond
    @kpi_completed_activities = done_rel.count
  end
end
