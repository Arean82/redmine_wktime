class WkPlanTask < ApplicationRecord
  # A named piece of work a planner booking can point at (open or closed).
  belongs_to :project, :optional => true
  belongs_to :owner, :class_name => 'User', :foreign_key => 'owner_id', :optional => true
  has_many :bookings, :class_name => 'WkResourceBooking', :foreign_key => 'plan_task_id', :dependent => :nullify
  belongs_to :plan_group, :class_name => 'WkPlanGroup', :foreign_key => :plan_group_id, :optional => true

  validates_presence_of :name
  validates_length_of :name, :maximum => 120

  scope :ordered, -> { order(:is_open => :desc, :name => :asc, :id => :asc) }
  scope :open_tasks, -> { where(:is_open => true) }
end
