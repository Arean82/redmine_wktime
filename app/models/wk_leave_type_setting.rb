class WkLeaveTypeSetting < ApplicationRecord
  # The bands defined in assets/stylesheets/rhr/rhr_leave.css; a stored
  # colour that is not one of these draws no swatch.
  COLORS = %w[blue green teal amber orange red violet slate].freeze
  STATUSES = %w[active inactive].freeze
  RULE_FLAGS = %w[is_paid tracks_balance allow_half_day sensitive requires_reason count_non_working_days allow_self_cancel_approved].freeze

  belongs_to :issue

  validates_inclusion_of :color, :in => COLORS, :allow_blank => true
  validates_inclusion_of :status, :in => STATUSES

  def self.for(issue_id)
    find_by(:issue_id => issue_id) || new(:issue_id => issue_id)
  end

  def self.meta_map_for(issue_ids)
    ids = Array(issue_ids).map(&:to_i).select { |id| id > 0 }
    return {} if ids.empty?
    where(:issue_id => ids).each_with_object({}) do |lts, map|
      entry = {
        'color' => lts.color.to_s,
        'min_notice_days' => lts.min_notice_days,
        'max_consecutive_days' => lts.max_consecutive_days,
        'sort_order' => lts.sort_order,
        'status' => lts.status.presence || 'active'
      }
      RULE_FLAGS.each { |flag| entry[flag] = !!lts.send(flag) }
      map[lts.issue_id.to_s] = entry
    end
  end
end
