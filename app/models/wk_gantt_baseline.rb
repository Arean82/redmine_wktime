class WkGanttBaseline < ApplicationRecord
  # The Gantt baseline of a project: one row per issue with the dates, estimate
  # and progress it had when the snapshot was taken. The Gantt compares the
  # current dates against it (the signed drift).
  belongs_to :issue, :optional => true
  belongs_to :project, :optional => true
  belongs_to :captured_by, :class_name => 'User', :foreign_key => :captured_by_id, :optional => true

  scope :latest_capture, lambda {
    order(:captured_at => :desc, :id => :desc)
  }

  # The one snapshot the Gantt shows: the rows of the newest capture (the rows
  # sharing its captured_at). A project without a snapshot answers {}.
  def self.latest(project_id = nil)
    scope = project_id.present? ? where(:project_id => project_id) : all
    newest = scope.order(:captured_at => :desc, :id => :desc).first
    return {} if newest.nil?
    newest_time = newest.captured_at
    rows = scope.where(:captured_at => newest_time).order(:issue_id).to_a
    rows.to_h { |row| [row.issue_id, row] }
  end

  # Takes the baseline of the given Gantt rows: the previous snapshot of those
  # issues is replaced, so one snapshot per project is kept.
  def self.capture(rows, project_id, user, label = nil)
    ids = rows.map(&:id)
    return [] if ids.empty?
    where(:issue_id => ids).delete_all
    now = Time.current
    rows.map do |row|
      # the snapshot row belongs to the issue's own project, so a capture taken
      # with "All projects" is still the latest snapshot of each of them
      create!(:project_id => row.project_id || project_id, :issue_id => row.id,
              :start_date => row.start_date, :due_date => row.due_date,
              :estimated_hours => row.estimated_hours, :done_ratio => row.done_ratio,
              :label => label.to_s.strip.presence || now.strftime('%Y-%m-%d %H:%M'),
              :captured_at => now, :captured_by_id => user&.id)
    end
  end

  # The signed drift of every row against the baseline: how many days the start
  # and the due date moved (positive = later), how the estimate moved and how
  # the progress moved. Rows without a baseline entry get nil drifts.
  def self.drift(rows, baselines)
    rows.to_h do |row|
      base = baselines[row.id]
      drift = if base.nil?
                { :captured_at => nil, :label => nil, :start_date => nil, :due_date => nil,
                  :start_drift_days => nil, :due_drift_days => nil,
                  :estimate_drift => nil, :done_drift => nil }
              else
                { :captured_at => base.captured_at, :label => base.label,
                  :start_date => base.start_date,
                  :due_date => base.due_date,
                  :start_drift_days => day_drift(base.start_date, row.start_date),
                  :due_drift_days => day_drift(base.due_date, row.due_date),
                  :estimate_drift => (row.estimated_hours.to_f - base.estimated_hours.to_f).round(2),
                  :done_drift => row.done_ratio.to_i - base.done_ratio.to_i }
              end
      [row.id, drift]
    end
  end

  def self.day_drift(base_date, current_date)
    return nil if base_date.nil? || current_date.nil?
    (current_date.to_date - base_date.to_date).to_i
  end
end
