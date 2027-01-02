class WkhrreportController < WkbaseController
  menu_item :wkattendance
  include WktimeHelper

  before_action :require_login
  before_action :check_report_perm

  def index
    @reports = WkHrReport.all
  end

  def show
    @report = WkHrReport.find(params[:slug])
    if @report.nil?
      render_403
      return
    end
    load_context
    WkHrReport.reset_cache!
    @rows = WkHrReport.rows(@report, @ctx)
    @departments = WkCrmEnumeration.where(:enum_type => 'DP').order(:name).to_a
    @locations = WkLocation.order(:name).to_a
    @department_name = @departments.detect { |d| d.id.to_s == @department_id.to_s }.try(:name)
    @location_name = @locations.detect { |l| l.id.to_s == @location_id.to_s }.try(:name)
  end

  def export
    @report = WkHrReport.find(params[:slug])
    if @report.nil?
      render_403
      return
    end
    load_context
    WkHrReport.reset_cache!
    rows = WkHrReport.rows(@report, @ctx)
    data = ([@report.columns] + rows.map { |r| r.map { |c| c.to_s } }).map do |line|
      line.map { |cell| "\"#{cell.to_s.gsub('"', '""')}\"" }.join(',')
    end.join("\n")
    send_data(data, :type => 'text/csv; header=present', :filename => "#{@report.slug}.csv")
  end

  def export_pdf
    @report = WkHrReport.find(params[:slug])
    if @report.nil?
      render_403
      return
    end
    load_context
    WkHrReport.reset_cache!
    rows = WkHrReport.rows(@report, @ctx)
    send_data(build_report_pdf(@report, rows), :type => 'application/pdf',
              :filename => "#{@report.slug}.pdf", :disposition => 'attachment')
  end

  private

  def build_report_pdf(report, rows)
    pdf = Redmine::Export::PDF::ITCPDF.new(current_language, 'L')
    pdf.set_title(report.title)
    pdf.add_page

    pdf.SetFontStyle('B', 14)
    pdf.RDMCell(0, 8, report.title.to_s, 0, 1, 'L')

    meta_parts = []
    if report.filters == :period
      meta_parts << "#{l(:label_wk_period)}: #{@from} - #{@to}"
    elsif report.filters == :as_of
      meta_parts << "#{l(:label_wk_as_of)}: #{@as_of}"
    end
    dims = report.dims || []
    if dims.include?(:department)
      dept_name = @department_id.present? ? WkCrmEnumeration.where(:id => @department_id).pluck(:name).first : nil
      meta_parts << "#{l(:label_wk_department)}: #{dept_name.presence || l(:label_wk_all_in_my_scope)}"
    end
    if dims.include?(:location)
      loc_name = @location_id.present? ? WkLocation.where(:id => @location_id).pluck(:name).first : nil
      meta_parts << "#{l(:label_wk_location)}: #{loc_name.presence || l(:label_wk_all_in_my_scope)}"
    end
    meta_parts << "#{l(:label_wk_generated_at)}: #{Time.zone.now.strftime('%Y-%m-%d %H:%M %Z')}"

    pdf.SetFontStyle('', 8)
    pdf.RDMCell(0, 5, meta_parts.join('   |   '), 0, 1, 'L')
    pdf.Ln(2)

    cols = report.columns || []
    if cols.empty?
      pdf.RDMCell(0, 6, l(:label_no_data), 0, 1, 'L')
      return pdf.output
    end

    # Compute proportional column widths fitting landscape A4 (~277mm usable width).
    usable_width = 277.0
    weights = cols.each_with_index.map do |header, idx|
      max_len = header.to_s.length
      rows.first(50).each do |row|
        len = row[idx].to_s.length
        max_len = len if len > max_len
      end
      [[max_len, 8].max, 36].min.to_f
    end
    total_weight = weights.sum
    widths = weights.map { |w| (w / total_weight) * usable_width }
    numeric = rows.empty? ? Array.new(cols.size, false) : WkHrReport.numeric_columns(rows, cols.size)
    font_size = cols.size > 10 ? 7 : 8

    draw_header = lambda do
      pdf.SetFontStyle('B', font_size)
      pdf.SetFillColor(232, 237, 251)
      cols.each_with_index do |col, idx|
        align = numeric[idx] ? 'R' : 'L'
        pdf.RDMCell(widths[idx], 7, col.to_s, 1, (idx == cols.length - 1 ? 1 : 0), align, 1)
      end
    end

    draw_header.call

    if rows.empty?
      pdf.SetFontStyle('', font_size)
      pdf.RDMCell(usable_width, 8, l(:label_wk_no_data_for_filters), 1, 1, 'C')
    else
      pdf.SetFontStyle('', font_size)
      rows.each do |row|
        if pdf.GetY > 185
          pdf.add_page
          draw_header.call
          pdf.SetFontStyle('', font_size)
        end
        row.each_with_index do |cell, idx|
          align = numeric[idx] ? 'R' : 'L'
          text = cell.to_s
          text = "#{text[0, 38]}..." if text.length > 41
          pdf.RDMCell(widths[idx], 6, text, 1, (idx == cols.length - 1 ? 1 : 0), align)
        end
      end

      footer_cells = report.footer.present? ? report.footer.call(@ctx) : WkHrReport.totals(rows, cols.size, report.footer_label)
      if pdf.GetY > 185
        pdf.add_page
        draw_header.call
      end
      pdf.SetFontStyle('B', font_size)
      pdf.SetFillColor(244, 246, 250)
      footer_cells.each_with_index do |val, idx|
        align = idx.zero? ? 'L' : (numeric[idx] || val.to_s == WkHrReport::DASH ? 'R' : 'L')
        pdf.RDMCell(widths[idx], 7, val.to_s, 1, (idx == cols.length - 1 ? 1 : 0), align, 1)
      end
    end

    pdf.Ln(2)
    pdf.SetFontStyle('', 7)
    pdf.RDMCell(0, 5, "#{l(:label_wk_records_count, :count => rows.size)}   |   #{l(:label_wk_scope_note)}", 0, 1, 'L')
    pdf.output
  end

  def check_report_perm
    render_403 unless validateERPPermission('V_REPORT') || validateERPPermission('A_EMP') || validateERPPermission('A_ATTEND')
  end

  def load_context
    @as_of = params[:as_of].present? ? (Date.parse(params[:as_of]) rescue Date.current) : Date.current
    @from = params[:from].present? ? (Date.parse(params[:from]) rescue Date.current.beginning_of_month) : Date.current.beginning_of_month
    @to = params[:to].present? ? (Date.parse(params[:to]) rescue Date.current.end_of_month) : Date.current.end_of_month
    @department_id = params[:department_id].presence
    @location_id = params[:location_id].presence
    @ctx = { :as_of => @as_of, :from => @from, :to => @to,
             :department_id => @department_id, :location_id => @location_id }
  end
end
