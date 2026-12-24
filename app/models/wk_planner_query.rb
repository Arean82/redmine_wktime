class WkPlannerQuery < ApplicationRecord
  # The grid filters a saved planner view carries.
  FILTER_KEYS = %w[start end date date_start date_end project_id user_id group_id item_type q].freeze
  VIEWS = %w[day week month].freeze
  SCOPES = %w[all me].freeze
  METRICS = %w[availability spent].freeze

  belongs_to :user

  validates_presence_of :name, :user_id
  validates_length_of :name, :maximum => 120
  validates_inclusion_of :view, :in => VIEWS, :allow_blank => true
  validates_inclusion_of :scope, :in => SCOPES, :allow_blank => true
  validates_inclusion_of :metric, :in => METRICS, :allow_blank => true

  scope :ordered, -> { order(:name, :id) }
  # The user's own views plus the public ones.
  scope :visible_to, ->(user) { where(:user_id => user.id).or(where(:is_public => true)) }

  def filter_hash
    parsed = JSON.parse(filters.to_s.presence || '{}')
    parsed.is_a?(Hash) ? parsed : {}
  rescue JSON::ParserError
    {}
  end
end
