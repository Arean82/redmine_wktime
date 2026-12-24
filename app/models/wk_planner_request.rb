class WkPlannerRequest < ApplicationRecord
  # A booking request: one employee asks for a planner booking, a planner
  # approves it (which creates the booking) or rejects it.
  STATUSES = %w[S A R].freeze
  STATUS_LABELS = { 'S' => :wk_status_submitted, 'A' => :wk_status_approved, 'R' => :default_issue_status_rejected }.freeze

  belongs_to :requester, :class_name => 'User', :foreign_key => 'requester_id'
  belongs_to :user
  belongs_to :approver, :class_name => 'User', :foreign_key => 'approver_id', :optional => true
  belongs_to :project, :optional => true
  belongs_to :issue, :optional => true

  validates_presence_of :title, :requester_id, :user_id, :start_at, :end_at
  validates_inclusion_of :item_type, :in => WkResourceBooking::ITEM_TYPES
  validates_inclusion_of :status, :in => STATUSES
  validate :end_after_start

  scope :ordered, -> { order(:status, :start_at, :id) }
  scope :pending, -> { where(:status => 'S') }

  def end_after_start
    return if start_at.blank? || end_at.blank?
    errors.add(:end_at, I18n.t(:error_wk_booking_end_before_start)) if end_at <= start_at
  end

  def pending?
    status.to_s == 'S'
  end

  def status_label
    key = STATUS_LABELS[status.to_s]
    key ? I18n.t(key) : status.to_s
  end
end
