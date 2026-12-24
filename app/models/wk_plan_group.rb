class WkPlanGroup < ApplicationRecord
  # A named group of plan tasks of one project (open or closed). The hours of a
  # group are the hours of the bookings that point at its tasks.
  belongs_to :project, :optional => true
  belongs_to :owner, :class_name => 'User', :foreign_key => :owner_id, :optional => true
  has_many :tasks, :class_name => 'WkPlanTask', :foreign_key => :plan_group_id, :dependent => :nullify

  validates_presence_of :name
  validates_length_of :name, :maximum => 120

  scope :ordered, -> { order(:position => :asc, :name => :asc, :id => :asc) }
  scope :open_groups, -> { where(:is_open => true) }

  def booked_hours
    WkResourceBooking.where(:plan_task_id => tasks.map(&:id)).sum { |booking| booking.total_hours }.round(2)
  end

  def open_task_count
    tasks.count { |task| task.is_open }
  end
end
