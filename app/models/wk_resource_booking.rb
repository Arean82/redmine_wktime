class WkResourceBooking < ApplicationRecord
  ITEM_TYPES = %w[meeting support issue training other].freeze
  # A booking is normally a clock range. "percent" and "hours" store the day's
  # workload as a value instead: a share of the day's capacity or a number of
  # hours per day.
  BOOKING_TYPES = %w[percent hours].freeze
  MAX_HOURS_PER_DAY = 24.0
  # The ERP privileges the planner is open to (see WktimeHelper#canUseResourcePlanner).
  PLANNER_PERMISSIONS = %w[A_PLANNER A_EMP A_ATTEND V_REPORT].freeze

  belongs_to :user
  belongs_to :project, :optional => true
  belongs_to :issue, :optional => true
  belongs_to :created_by, :class_name => 'User', :foreign_key => 'created_by_user_id', :optional => true
  belongs_to :plan_task, :class_name => 'WkPlanTask', :foreign_key => 'plan_task_id', :optional => true
  belongs_to :request, :class_name => 'WkPlannerRequest', :foreign_key => 'request_id', :optional => true

  validates_presence_of :user_id, :title, :start_at, :end_at
  validates_inclusion_of :item_type, :in => ITEM_TYPES
  validates_inclusion_of :booking_type, :in => BOOKING_TYPES, :allow_blank => true
  validate :end_after_start
  validate :booking_value_valid

  before_validation :normalize_booking_value

  scope :between, ->(from, to) { where('start_at <= ? AND end_at >= ?', to.to_date.end_of_day, from.to_date.beginning_of_day) }
  scope :recent, -> { order(:start_at => :desc, :id => :desc) }

  # The activity stream shows the planner bookings of a user the planner is open
  # to, whichever project the booking carries.
  scope :visible, lambda { |*args|
    user = args.shift || User.current
    planner_visible?(user) ? all : none
  }

  acts_as_event :title => Proc.new { |booking| booking.title.to_s },
                :description => Proc.new { |booking| booking.note.to_s },
                :url => Proc.new { |booking| { :controller => 'wkplanner', :action => 'index',
                                               :date => booking.start_at.to_date.to_s } },
                :datetime => :start_at,
                :author => Proc.new { |booking| booking.created_by },
                :type => 'wk-planner-booking'

  acts_as_activity_provider :type => 'wk_planner_bookings',
                            :timestamp => 'wk_resource_bookings.updated_at',
                            :author_key => :created_by_user_id,
                            :scope => Proc.new { WkResourceBooking.joins(:project) }

  def self.planner_visible?(user)
    return false if user.nil?
    return true if user.admin?
    WkGroupPermission.joins(:permission).where(:group_id => user.groups.map(&:id))
                     .where(:wk_permissions => { :short_name => PLANNER_PERMISSIONS }).exists?
  end

  def end_after_start
    return if start_at.blank? || end_at.blank?
    errors.add(:end_at, I18n.t(:error_wk_booking_end_before_start)) if end_at <= start_at
  end

  def percent_booking?
    booking_type.to_s == 'percent'
  end

  def hours_booking?
    booking_type.to_s == 'hours'
  end

  def normalize_booking_value
    return if BOOKING_TYPES.include?(booking_type.to_s)
    self.booking_type = nil
    self.booking_value = nil
  end

  def booking_value_valid
    return if booking_type.blank?
    if booking_value.blank?
      errors.add(:booking_value, I18n.t(:error_wk_planner_booking_value_missing))
    elsif booking_value.to_f <= 0
      errors.add(:booking_value, I18n.t(:error_wk_planner_booking_value_positive))
    elsif percent_booking? && booking_value.to_f > 100
      errors.add(:booking_value, I18n.t(:error_wk_planner_booking_percent_range))
    elsif hours_booking? && booking_value.to_f > MAX_HOURS_PER_DAY
      errors.add(:booking_value, I18n.t(:error_wk_planner_booking_hours_range))
    end
  end

  def hours
    return 0.0 if start_at.blank? || end_at.blank?
    ((end_at - start_at) / 3600.0).round(2)
  end

  # Hours the booking books, day by day: the clock range when it is time based,
  # the stored value when it is a share of the day or hours per day.
  def total_hours
    return 0.0 if start_at.blank? || end_at.blank?
    entry = WkPlannerCapacity::Entries.new(:item_type => item_type, :user_id => user_id,
                                           :start_at => start_at, :end_at => end_at,
                                           :extra => capacity_extra)
    (start_at.to_date..end_at.to_date).sum { |date| WkPlannerCapacity.hours_on(entry, date) }.round(2)
  end

  # The extra payload WkPlannerCapacity reads a booking's hours from.
  def capacity_extra
    { :booking_type => booking_type, :booking_value => booking_value.to_f, :pinned => pinned,
      :plan_task_id => plan_task_id }
  end

  # A booking created by an approved request is locked: only a planner manager
  # may change or remove it.
  def locked_for?(user = nil)
    return false if request_id.blank?
    return false unless WkPlannerRequest.where(:id => request_id, :status => 'A').exists?
    !WkResourceBooking.planner_manager?(user || User.current)
  end

  def self.planner_manager?(user)
    return false if user.nil?
    return true if user.admin?
    WkGroupPermission.joins(:permission).where(:group_id => user.groups.map(&:id))
                     .where(:wk_permissions => { :short_name => 'A_PLANNER' }).exists?
  end

  # Advisory warnings shown when the booking is saved; they never block the save.
  def warnings
    return [] if issue.blank?
    list = []
    list << I18n.t(:label_wk_planner_warning_issue_closed) if issue.closed?
    if issue.due_date.present? && issue.due_date.to_date < Date.current
      list << I18n.t(:label_wk_planner_warning_issue_overdue, :date => issue.due_date.to_date.to_s)
    end
    estimated = issue.estimated_hours.to_f
    if estimated > 0
      others = WkResourceBooking.where(:issue_id => issue_id).where.not(:id => id).to_a
      booked = others.sum(&:total_hours) + total_hours
      if booked > estimated + 0.001
        list << I18n.t(:label_wk_planner_warning_over_estimated,
                       :booked => WkPlannerCapacity.short_hours(booked),
                       :estimated => WkPlannerCapacity.short_hours(estimated))
      end
    end
    list
  end
end
