# Seeds demo data for ERPmine so the HR and CRM pages are populated on a fresh install.
# Idempotent: safe to run multiple times.
#
#   bundle exec rake redmine:wktime:sample_data RAILS_ENV=production
#
require 'base64'

module WktimeSampleData
  # The demo tenant's head: the profile card reads "Chief Executive Officer ·
  # Northwind Labs".
  HEAD_POSITION = 'Chief Executive Officer'
  HEAD_LEGAL_ENTITY = 'Northwind Labs'
  POSITIONS = ['Software Engineer', 'Senior Engineer', 'Team Lead', 'QA Engineer', 'HR Executive'].freeze
  # Joining dates of the five demo seats, by seat.
  DEMO_JOIN_DATES = [Date.new(2018, 3, 1), Date.new(2020, 1, 13), Date.new(2019, 6, 3),
                     Date.new(2021, 9, 20), Date.new(2022, 4, 11)].freeze
  JOB_GRADES = ['G1 - Junior', 'G2 - Mid', 'G3 - Senior', 'G4 - Principal'].freeze
  COST_CENTERS = ['CC-100 Engineering', 'CC-200 Operations', 'CC-300 HR'].freeze
  DEPARTMENTS = ['Engineering', 'Operations', 'Human Resources'].freeze
  ORG_CODES = {
    'Engineering' => 'ENG',
    'Operations' => 'OPS',
    'Human Resources' => 'HR',
    'Chief Executive Officer' => 'CEO',
    'Software Engineer' => 'SWE',
    'Senior Engineer' => 'SR-ENG',
    'Team Lead' => 'TL',
    'QA Engineer' => 'QA',
    'HR Executive' => 'HR-EXEC',
    'G1 - Junior' => 'G1',
    'G2 - Mid' => 'G2',
    'G3 - Senior' => 'G3',
    'G4 - Principal' => 'G4',
    'CC-100 Engineering' => 'CC-100',
    'CC-200 Operations' => 'CC-200',
    'CC-300 HR' => 'CC-300',
    'Northwind Labs' => 'NW-LABS'
  }.freeze
  COURSES = [
    { name: 'Effective code review', category: 'Engineering', mandatory: false, hours: 4.0,
      code: 'ENG-210', delivery: 'classroom', description: 'Reading code for defects and design.' },
    { name: 'First aid at work', category: 'Health and safety', mandatory: false, hours: 8.0,
      code: 'HSE-001', delivery: 'classroom', description: 'Emergency first aid in the workplace.' },
    { name: 'Negotiation skills', category: 'Sales', mandatory: false, hours: 6.0,
      code: 'SAL-120', delivery: 'classroom', description: 'Preparing and running a negotiation.' },
    { name: 'Security basics', category: 'Compliance', mandatory: false, hours: 2.0,
      code: 'SEC-101', delivery: 'online', description: 'Passwords, phishing and data handling.' },
    { name: 'Soft skills', category: 'People', mandatory: false, hours: 2.0,
      code: '503.001', delivery: 'classroom', approval: true,
      description: 'Working with people across the organization.' }
  ].freeze
  DEFAULT_ONBOARDING = [
    'Complete employee profile and bank details|HR',
    'IT equipment and email provisioning|IT',
    'Security and compliance orientation|Training',
    'Meet the team and assigned buddy|HR'
  ].freeze

  CRM_STAGES = ['Prospecting', 'Qualification', 'Proposal', 'Negotiation', 'Closed Won', 'Closed Lost'].freeze
  CRM_ACCOUNTS = [
    { name: 'Acme Industries', industry: 'Manufacturing', description: 'Industrial equipment maker (demo).' },
    { name: 'Globex Corporation', industry: 'Technology', description: 'Field service software vendor (demo).' },
    { name: 'Initech Systems', industry: 'Software', description: 'Enterprise software house (demo).' }
  ].freeze
  # A second account with the same name so the Duplicates page has a group to show.
  CRM_DUPLICATE_ACCOUNT = { name: 'Acme Industries', industry: 'Information Technology',
                            description: 'Demo duplicate of Acme Industries.' }.freeze
  CRM_CONTACTS = [
    { first_name: 'Asha', last_name: 'Rao', title: 'CTO', department: 'Engineering',
      account: 'Acme Industries', email: 'asha.rao@acme.example', phone: '555-0101' },
    { first_name: 'Ben', last_name: 'Carter', title: 'Operations Manager', department: 'Operations',
      account: 'Globex Corporation', email: 'ben.carter@globex.example', phone: '555-0102' },
    { first_name: 'Deepa', last_name: 'Menon', title: 'Procurement Lead', department: 'Purchasing',
      account: 'Initech Systems', email: 'deepa.menon@initech.example', phone: '555-0103' },
    { first_name: 'Evan', last_name: 'Novak', title: 'Plant Manager', department: 'Production',
      account: 'Acme Industries', email: 'evan.novak@acme.example', phone: '555-0104' }
  ].freeze
  CRM_LEADS = [
    { first_name: 'Farah', last_name: 'Khan', status: 'N', title: 'Head of IT', department: 'IT',
      email: 'farah.khan@newco.example', phone: '555-0110' },
    { first_name: 'Girish', last_name: 'Patel', status: 'A', title: 'Finance Director', department: 'Finance',
      email: 'girish.patel@zenith.example', phone: '555-0111' }
  ].freeze
  CRM_OPPORTUNITIES = [
    { name: 'Acme - plant monitoring rollout', account: 'Acme Industries', amount: 45000, probability: '60',
      close_in_days: 20, stage: 'Proposal' },
    { name: 'Globex - field service upgrade', account: 'Globex Corporation', amount: 18000, probability: '80',
      close_in_days: 10, stage: 'Negotiation' },
    { name: 'Initech - support renewal', account: 'Initech Systems', amount: 9000, probability: '30',
      close_in_days: 40, stage: 'Qualification' }
  ].freeze
  CRM_ACTIVITIES = [
    { name: 'Discovery call with Acme', contact: 'Asha Rao', activity_type: 'C', status: 'IP',
      start_in_days: -2, reminder_in_days: -1 },
    { name: 'Follow-up demo with Globex', contact: 'Ben Carter', activity_type: 'M', status: 'NS',
      start_in_days: 3, reminder_in_days: 2 }
  ].freeze
  CRM_NOTES = [
    { record: 'Asha Rao', note: 'Prefers on-site kickoff in the first week.', private: false },
    { record: 'Globex - field service upgrade', note: 'Decision maker asked for a 12 month discount.', private: true }
  ].freeze
  CRM_TAG_ASSIGNMENTS = {
    'vip' => ['Acme Industries', 'Asha Rao'],
    'renewal' => ['Initech - support renewal']
  }.freeze

  PUBLIC_HOLIDAYS = [
    { month: 1, day: 1, name: "New Year’s Day", optional: false, code: 'PUBLIC' },
    { month: 3, day: 8, name: "International Women’s Day", optional: false, code: 'REGIONAL' },
    { month: 5, day: 1, name: 'Labour Day', optional: false, code: 'PUBLIC' },
    { month: 10, day: 3, name: 'German Unity Day', optional: false, code: 'NATIONAL' },
    { month: 12, day: 25, name: 'Christmas Day', optional: false, code: 'PUBLIC' },
    { month: 12, day: 26, name: 'Second Day of Christmas', optional: false, code: 'PUBLIC' }
  ].freeze
  # Holidays that follow Easter, so their date changes every year: one dated
  # occurrence per year.
  EASTER_HOLIDAYS = [
    { name: 'Good Friday', offset: -2, code: 'PUBLIC' },
    { name: 'Easter Monday', offset: 1, code: 'PUBLIC' },
    { name: 'Ascension Day', offset: 39, code: 'PUBLIC' }
  ].freeze
  # A multi-day closure seeded as one holiday with an occurrence across its
  # dates, so the month grid draws the span bands.
  HOLIDAY_OCCURRENCES = [
    { month: 12, day: 28, end_month: 12, end_day: 31, name: 'Year-end office closure', code: 'COMPANY' }
  ].freeze
  HOLIDAY_GROUPS = [
    { name: 'Office staff', code: 'OFFICE', description: 'Standard office employees (demo).' },
    { name: 'Field staff', code: 'FIELD', description: 'Field and shift workers (demo).' }
  ].freeze
  HOLIDAY_CATEGORIES = [
    { name: 'Public holiday', code: 'PUBLIC', color: 'blue' },
    { name: 'National holiday', code: 'NATIONAL', color: 'violet' },
    { name: 'Regional holiday', code: 'REGIONAL', color: 'teal' },
    { name: 'Company holiday', code: 'COMPANY', color: 'slate' },
    { name: 'Optional holiday', code: 'OPTIONAL', color: 'orange' },
    { name: 'Restricted holiday', code: 'RESTRICTED', color: 'orange' }
  ].freeze
  # The announcements of the demo tenant, oldest first, with the publish time
  # the scrap lists (the dashboard takes the newest four).
  ANNOUNCEMENTS = [
    { title: 'Engineering offsite in Lisbon', body: 'The engineering team meets in Lisbon for the annual offsite.',
      audience_kind: 'all', status: 'published', requires_acknowledgement: false,
      publish_at: [2026, 11, 3, 13, 23] },
    { title: 'Updated remote work policy', body: 'The remote work policy has been updated for this year.',
      audience_kind: 'all', status: 'published', requires_acknowledgement: true,
      publish_at: [2026, 11, 3, 14, 23] },
    { title: 'Important: Monthly Payroll Processing Schedule – December 2026',
      body: 'Payroll for December 2026 is processed on the monthly schedule.',
      audience_kind: 'all', status: 'published', requires_acknowledgement: false,
      publish_at: [2026, 11, 26, 21, 0] },
    { title: 'test Announcement', body: 'A test announcement.',
      audience_kind: 'all', status: 'published', requires_acknowledgement: false,
      publish_at: [2026, 11, 28, 13, 11] },
    { title: 'Important: Monthly Payroll Processing Schedule – December 2026',
      body: 'Please read and confirm the December 2026 payroll processing schedule.',
      audience_kind: 'all', status: 'published', requires_acknowledgement: true,
      publish_at: [2026, 12, 2, 11, 55] }
  ].freeze
  # Titles the demo tenant no longer announces; the seeder clears them.
  LEGACY_ANNOUNCEMENTS = ['Welcome to the ERPmine demo', 'Office closed for maintenance'].freeze
  HR_DOCUMENT_CATEGORIES = [
    { name: 'Employment contract', code: 'CONTRACT', confidentiality: 'confidential' },
    { name: 'Identity proof', code: 'ID', confidentiality: 'restricted' },
    { name: 'Training certificate', code: 'TRAINING', confidentiality: 'normal' }
  ].freeze
  # One employment contract per employee of the demo tenant (the scrap's
  # documents page lists three, none of them on the signed in user).
  HR_DOCUMENTS = [
    { title: 'Employment contract', category: 'Employment contract', expires_in_days: nil,
      confidentiality: 'confidential', requires_acknowledgement: true }
  ].freeze
  # Titles of the identity and training documents earlier demo bundles wrote;
  # the demo tenant keeps contracts only.
  LEGACY_DOCUMENT_TITLES = ['Identity proof', 'Security training certificate'].freeze
  RECRUITMENT_STAGES = [
    { name: 'Applied', code: 'APPLIED', kind: 'screening' },
    { name: 'Screening', code: 'SCREEN', kind: 'screening' },
    { name: 'Interview', code: 'INTERVIEW', kind: 'interview' },
    { name: 'Assessment', code: 'ASSESS', kind: 'assessment' },
    { name: 'Offer', code: 'OFFER', kind: 'offer' },
    { name: 'Hired', code: 'HIRED', kind: 'hired' },
    { name: 'Rejected', code: 'REJECTED', kind: 'rejected' }
  ].freeze
  RECRUITMENT_REQUISITIONS = [
    { title: 'Senior Backend Engineer', reference: 'REQ-0101', employment_type: 'full_time',
      headcount: 2, description: 'Demo requisition.', status: 'open' },
    { title: 'Account Executive (DACH)', reference: 'REQ-0102', employment_type: 'full_time',
      headcount: 1, description: 'Demo requisition.', status: 'open' }
  ].freeze
  RECRUITMENT_CANDIDATES = [
    { first_name: 'Priya', last_name: 'Nair', email: 'priya.nair@example.com', source: 'website',
      application_status: 'active', stage: 'Interview' },
    { first_name: 'Rahul', last_name: 'Verma', email: 'rahul.verma@example.com', source: 'referral',
      application_status: 'hired', stage: 'Hired' },
    { first_name: 'Neha', last_name: 'Iyer', email: 'neha.iyer@example.com', source: 'agency',
      application_status: 'active', stage: 'Screening' },
    { first_name: 'Arjun', last_name: 'Desai', email: 'arjun.desai@example.com', source: 'website',
      application_status: 'active', stage: 'Applied' },
    { first_name: 'Kavya', last_name: 'Reddy', email: 'kavya.reddy@example.com', source: 'agency',
      application_status: 'active', stage: 'Offer' }
  ].freeze
  COMPENSATION_COMPONENTS = [
    { code: 'BASIC', name: 'Basic Salary', kind: 'earning', calculation: 'fixed', default_amount: 5000,
      tags: 'taxable, pensionable', prorate: true, recurring: true, payslip_labels: "en = Basic salary" },
    { code: 'HRA', name: 'House Rent Allowance', kind: 'earning', calculation: 'percent', percent: 20, percent_of: 'base',
      tags: 'taxable', prorate: true, recurring: true, payslip_labels: "en = House rent allowance" },
    { code: 'TAX', name: 'Income Tax', kind: 'deduction', calculation: 'percent', percent: 10, percent_of: 'gross',
      tags: 'statutory', prorate: false, recurring: true, payslip_labels: "en = Income tax" },
    { code: 'PF', name: 'Employer PF', kind: 'employer', calculation: 'percent', percent: 12, percent_of: 'base',
      tags: 'pensionable', prorate: false, recurring: true, payslip_labels: "en = Employer pension" }
  ].freeze
  # Example components that exist on the pay-component list but are not part of
  # the demo salary structure (the structure page ticks the ones it uses).
  COMPENSATION_EXTRA_COMPONENTS = [
    { code: 'HOUSING', name: 'Housing allowance', kind: 'earning', calculation: 'percent', percent: 25, percent_of: 'BASIC',
      tags: 'taxable', prorate: true, recurring: true },
    { code: 'COMMUTE', name: 'Commuting allowance', kind: 'earning', calculation: 'fixed', default_amount: 100,
      tags: 'taxable', prorate: true, recurring: true },
    { code: 'PENSION', name: 'Pension (example)', kind: 'deduction', calculation: 'formula',
      formula: 'round(BASIC * 3 / 100, 2)', recurring: true },
    { code: 'HEALTH', name: 'Health insurance (example)', kind: 'deduction', calculation: 'fixed', default_amount: 150,
      recurring: true },
    { code: 'ER_PENSION', name: 'Employer pension (example)', kind: 'employer', calculation: 'percent', percent: 5,
      percent_of: 'BASIC', recurring: true },
    { code: 'UNPAID', name: 'Unpaid leave', kind: 'earning', calculation: 'formula',
      formula: '-round(BASIC / 21 * unpaid_leave_days, 2)', recurring: true }
  ].freeze
  ATTENDANCE_POLICY = {
    code: 'DEMO-STD', name: 'Demo attendance policy', timesheet_period: 'monthly', round_to_minutes: 5,
    overtime_after_hours: 8, break_after_hours: 6, break_minutes: 30, redmine_time_entries: true,
    web_clock: true, period_approval: true, grace_minutes: 10, auto_close_hours: 12,
    description: 'Seeded attendance policy: monthly timesheets, 5-minute rounding, 30-minute break after 6 hours.'
  }.freeze
  # Leave types of the demo tenant: name, short code, monthly accrual hours and
  # the opening balance each demo user starts with.
  LEAVE_TYPES = [
    { name: 'Casual Leave', code: 'CL', accrual: 0, opening: 0, colour: 'teal' },
    { name: 'Annual leave', code: 'ANNUAL', accrual: 16, opening: 25, colour: 'blue' },
    { name: 'Sick leave', code: 'SICK', accrual: 0, opening: 0, colour: 'red' },
    { name: 'Unpaid leave', code: 'UNPAID', accrual: 0, opening: 0, colour: 'slate' },
    # The Resource Planner instance of the scrap offers Vacation, Sick, Personal,
    # Unpaid and Other on its Request Leave form; Sick and Unpaid are the two
    # above, these are the other three names it expects.
    { name: 'Vacation', code: 'VACATION', accrual: 0, opening: 0, colour: 'green' },
    { name: 'Personal', code: 'PERSONAL', accrual: 0, opening: 0, colour: 'amber' },
    { name: 'Other', code: 'OTHER', accrual: 0, opening: 0, colour: 'violet' }
  ].freeze
  # Resource Planner demo: the work items the planner grid shows for the demo
  # week (day offset from the Monday of the current week, hours, kind and title)
  # and the requests waiting in Leave Approvals, as the scrap lists them.
  PLANNER_BOOKINGS = [
    { :day => 0, :from => 15, :to => 18, :item_type => 'issue', :title => '#16 - Dark mode polish',
      :issue => 'Dark mode polish' },
    { :day => 1, :from => 9, :to => 10, :item_type => 'meeting', :title => 'Sprint planning' },
    { :day => 2, :from => 14, :to => 22, :item_type => 'issue', :title => '#25 - Macro library clean-up',
      :issue => 'Macro library clean-up' },
    { :day => 3, :from => 14, :to => 22, :item_type => 'issue', :title => '#38 - Warehouse schema',
      :issue => 'Warehouse schema' },
    { :day => 4, :from => 20, :to => 22, :item_type => 'meeting', :title => 'Sprint review and demo' },
    # A booking stored as a share of the day and one as hours per day, the two
    # booking values the planner form offers besides a clock range.
    { :day => 1, :from => 13, :to => 17, :item_type => 'support', :title => 'Support rota (half day)',
      :booking_type => 'percent', :booking_value => 50 },
    { :day => 3, :from => 9, :to => 17, :item_type => 'training', :title => 'Course reading (2 h a day)',
      :booking_type => 'hours', :booking_value => 2 },
    # A ghost booking: neither an issue nor a project, the placeholder the Ghost
    # Bookings report lists.
    { :day => 2, :from => 9, :to => 11, :item_type => 'other', :title => 'Unassigned placeholder',
      :ghost => true },
    # The weeks around the demo week, so the Capacity, Forecast, Utilisation and
    # dashboard screens carry a history and a plan instead of a single column.
    { :week => -3, :day => 0, :from => 9, :to => 17, :item_type => 'issue', :title => '#41 - Cycle count pilot',
      :issue => 'Cycle count pilot' },
    { :week => -3, :day => 2, :from => 9, :to => 13, :item_type => 'support', :title => 'Supplier call (morning)' },
    { :week => -3, :day => 4, :from => 14, :to => 17, :item_type => 'meeting', :title => 'Backlog grooming' },
    { :week => -2, :day => 0, :from => 9, :to => 17, :item_type => 'issue', :title => '#37 - Goods receipt rework',
      :issue => 'Goods receipt rework' },
    { :week => -2, :day => 1, :from => 13, :to => 17, :item_type => 'issue', :title => '#40 - Warehouse reports',
      :issue => 'Warehouse reports' },
    { :week => -2, :day => 3, :from => 9, :to => 12, :item_type => 'training', :title => 'Safety refresher' },
    { :week => -1, :day => 0, :from => 9, :to => 13, :item_type => 'issue', :title => '#44 - Returns workflow',
      :issue => 'Returns workflow' },
    { :week => -1, :day => 2, :from => 14, :to => 18, :item_type => 'issue', :title => '#36 - Warehouse schema',
      :issue => 'Warehouse schema' },
    { :week => -1, :day => 4, :from => 9, :to => 11, :item_type => 'meeting', :title => 'Customer status call' },
    { :week => 1, :day => 0, :from => 9, :to => 17, :item_type => 'issue', :title => '#45 - Supplier portal',
      :issue => 'Supplier portal' },
    { :week => 1, :day => 1, :from => 14, :to => 17, :item_type => 'issue', :title => '#46 - Supplier portal API',
      :issue => 'Supplier portal API' },
    { :week => 1, :day => 3, :from => 9, :to => 12, :item_type => 'support', :title => 'Support rota (morning)' },
    { :week => 2, :day => 0, :from => 9, :to => 17, :item_type => 'issue', :title => '#47 - Pick list printing',
      :issue => 'Pick list printing' },
    { :week => 2, :day => 2, :from => 9, :to => 17, :item_type => 'issue', :title => '#48 - Barcode scanner roll-out',
      :issue => 'Barcode scanner roll-out' },
    { :week => 2, :day => 4, :from => 14, :to => 16, :item_type => 'meeting', :title => 'Sprint review and demo' },
    { :week => 3, :day => 1, :from => 9, :to => 15, :item_type => 'issue', :title => '#49 - Supplier portal screens',
      :issue => 'Supplier portal screens' },
    { :week => 3, :day => 3, :from => 9, :to => 12, :item_type => 'training', :title => 'Planner training session' }
  ].freeze
  # The saved planner view the demo offers next to the grid: a public filter set
  # over the demo week.
  PLANNER_VIEWS = [
    { :name => 'This week - issues', :public => true, :view => 'week', :scope => 'all',
      :metric => 'availability', :filters => { 'item_type' => 'issue' } },
    { :name => 'This week - my bookings', :public => false, :view => 'week', :scope => 'me',
      :metric => 'availability', :filters => {} }
  ].freeze
  PLANNER_BOOKING_TITLES = PLANNER_BOOKINGS.map { |b| b[:title] }.freeze
  # The plan tasks the demo planner organises the week around; a booking that
  # carries the matching issue is linked to its task.
  PLANNER_PLAN_TASKS = [
    { :name => 'Sprint 12 delivery', :issue => 'Dark mode polish' },
    { :name => 'Warehouse migration', :issue => 'Warehouse schema' }
  ].freeze
  PLANNER_PLAN_TASK_NAMES = PLANNER_PLAN_TASKS.map { |task| task[:name] }.freeze
  # The demo plan groups, each holding one of the demo plan tasks.
  PLANNER_PLAN_GROUPS = [
    { :name => 'Delivery', :task => 'Sprint 12 delivery' },
    { :name => 'Infrastructure', :task => 'Warehouse migration' }
  ].freeze
  PLANNER_PLAN_GROUP_NAMES = PLANNER_PLAN_GROUPS.map { |group| group[:name] }.freeze
  # The booking the demo pins, so balancing leaves it alone.
  PLANNER_PINNED_TITLE = 'Sprint review and demo'.freeze
  PLANNER_REQUEST_TITLE = 'Customer warehouse review'.freeze
  # The Gantt demo: the work issues chained by a precedes link, the delay in
  # calendar days the relation stores and the baseline label.
  PLANNER_GANTT_CHAIN = ['Dark mode polish', 'Warehouse schema'].freeze
  PLANNER_GANTT_DELAY = 0
  PLANNER_GANTT_STEP = 2
  PLANNER_GANTT_BASELINE = 'Demo baseline'.freeze
  # The scheduling links of the demo (a working-day delay each) and the
  # warning-only blocks links, so the dependency table, the critical path and
  # the delayed list carry more than one chain.
  PLANNER_GANTT_LINKS = [
    { :from => 'Dark mode polish', :to => 'Warehouse schema', :delay => PLANNER_GANTT_DELAY },
    { :from => 'Route planner', :to => 'Dispatch board', :delay => 0 },
    { :from => 'Returns workflow', :to => 'Pick list printing', :delay => 1 },
    { :from => 'Cycle count pilot', :to => 'Warehouse reports', :delay => 0 },
    { :from => 'Supplier portal', :to => 'Barcode scanner roll-out', :delay => 2 }
  ].freeze
  PLANNER_BLOCKS_LINKS = [
    { :from => 'Warehouse schema', :to => 'Fleet dashboard' },
    { :from => 'Goods receipt rework', :to => 'Returns workflow' },
    { :from => 'Hand-held firmware update', :to => 'Barcode scanner roll-out' }
  ].freeze
  # The issues the baseline remembers a few days earlier than the current plan of
  # the issue (the plan moved after the snapshot), so the drift table is real.
  PLANNER_GANTT_DRIFT = {
    'Warehouse schema' => 2, 'Supplier portal' => 3, 'Barcode scanner roll-out' => 1
  }.freeze
  # The Gantt issues the demo pins, so balancing leaves them alone.
  PLANNER_GANTT_PINS = ['Dark mode polish', 'Supplier portal', 'Barcode scanner roll-out'].freeze
  # The demo project calendar: the Saturday and Sunday of a Monday to Friday
  # week and the recurring month-day holidays every demo project observes.
  PLANNER_CALENDAR_WEEKDAYS = [6, 7].freeze
  PLANNER_CALENDAR_RECURRING = ['01-01', '05-01', '08-15', '10-02', '12-25'].freeze
  # The blocking link of the demo, so the dependency table carries both link
  # kinds (a scheduling one above and a warning-only one here).
  PLANNER_BLOCKS_LINK = ['Warehouse schema', 'Fleet dashboard'].freeze
  # Every demo issue the planner books against, chains or plans: the complete
  # record (tracker, status, priority, assignee, dates, estimate, progress,
  # description), so the timeline, the workload pane, the dependency tables and
  # the issue page all have real rows. :seat picks the demo employee, :day and
  # :days the span in days from the Monday of the current week (negative = past).
  PLANNER_ISSUES = [
    { :subject => 'Dark mode polish', :seat => 0, :day => 0, :days => 2, :hours => 8, :done => 60,
      :priority => 'High', :description => 'Dark theme for the planner screens: contrast pass, chart colours, print view.' },
    { :subject => 'Warehouse schema', :seat => 1, :day => 2, :days => 2, :hours => 12, :done => 30,
      :priority => 'Normal', :description => 'Stock locations, batch numbers and the pick list tables of the warehouse.' },
    { :subject => 'Macro library clean-up', :seat => 2, :day => 1, :days => 2, :hours => 6, :done => 100,
      :closed => true, :priority => 'Low', :description => 'Retire the unused macros and document the kept ones.' },
    { :subject => 'Fleet dashboard', :seat => 0, :day => 0, :days => 5, :hours => 8, :done => 20,
      :priority => 'Normal', :description => 'Live fleet tiles: vehicle status, next service, open defects.' },
    { :subject => 'Route planner', :seat => 1, :day => 0, :days => 5, :hours => 10, :done => 45,
      :priority => 'High', :description => 'Stop sequencing and the driver schedule for the day routes.' },
    { :subject => 'Dispatch board', :seat => 2, :day => 0, :days => 5, :hours => 20, :done => 70,
      :priority => 'Urgent', :description => 'Assign orders to drivers, drag the runs, print the run sheets.' },
    { :subject => 'Release checklist', :seat => 0, :day => 0, :days => 2, :hours => 12, :done => 10,
      :priority => 'Urgent', :description => 'Cut-over steps, rollback plan and the go/no-go call sheet.' },
    { :subject => 'Route planner API', :seat => 1, :day => 2, :days => 2, :hours => 4, :done => 25,
      :parent => 'Route planner', :description => 'JSON endpoints for stops, ETA windows and the driver day.' },
    { :subject => 'Route planner UI', :seat => 2, :day => 3, :days => 2, :hours => 4, :done => 10,
      :parent => 'Route planner', :description => 'The board, the stop editor and the route summary card.' },
    { :subject => 'Driver rota', :seat => 3, :day => 0, :days => 5, :hours => 14, :done => 55,
      :priority => 'Normal', :description => 'Next month rota: shifts, rest days and the bank holiday cover.' },
    { :subject => 'Legacy import', :seat => 1, :day => -5, :days => 2, :hours => 9, :done => 40,
      :priority => 'High', :description => 'Load the old dispatch sheet export; overdue, so the timeline flags it.' },
    # The work around the demo week: earlier deliveries that are done or nearly
    # done, and the next four weeks of the plan, so the timeline, the dependency
    # graph, the utilisation report and the baseline drift all have rows.
    { :subject => 'Cycle count pilot', :seat => 1, :day => -19, :days => 5, :hours => 18, :done => 80,
      :priority => 'Normal', :description => 'Pilot cycle count in aisle 4: count sheet, variance report, sign-off.' },
    { :subject => 'Goods receipt rework', :seat => 2, :day => -12, :days => 4, :hours => 9, :done => 70,
      :priority => 'High', :description => 'Rework the goods receipt form: partial deliveries and damage notes.' },
    { :subject => 'Warehouse reports', :seat => 0, :day => -11, :days => 5, :hours => 18, :done => 80,
      :priority => 'Normal', :description => 'Stock on hand, aged stock and the pick accuracy report.' },
    { :subject => 'Hand-held firmware update', :seat => 3, :day => -20, :days => 4, :hours => 10, :done => 100,
      :closed => true, :priority => 'Low', :description => 'Roll the scanner firmware to the 3.4.2 release.' },
    { :subject => 'Returns workflow', :seat => 2, :day => 3, :days => 6, :hours => 22, :done => 25,
      :priority => 'Normal', :description => 'Returns intake, inspection outcome and the restock or scrap decision.' },
    { :subject => 'Supplier portal', :seat => 1, :day => 7, :days => 5, :hours => 20, :done => 35,
      :priority => 'High', :description => 'Delivery window booking and the delivery note upload for suppliers.' },
    { :subject => 'Supplier portal API', :seat => 1, :day => 8, :days => 3, :hours => 6, :done => 20,
      :parent => 'Supplier portal', :description => 'Delivery window endpoints and the note upload token.' },
    { :subject => 'Supplier portal screens', :seat => 2, :day => 22, :days => 3, :hours => 6, :done => 0,
      :parent => 'Supplier portal', :description => 'Supplier dashboard, delivery window picker and document list.' },
    { :subject => 'Pick list printing', :seat => 0, :day => 14, :days => 4, :hours => 8, :done => 0,
      :priority => 'Normal', :description => 'Batch printing of the pick lists and the aisle sorted layout.' },
    { :subject => 'Barcode scanner roll-out', :seat => 3, :day => 16, :days => 5, :hours => 24, :done => 5,
      :priority => 'High', :description => 'Stage the scanners, pair them per site and train the night shift.' },
    { :subject => 'Driver rota export', :seat => 3, :day => 2, :days => 2, :hours => 5, :done => 30,
      :parent => 'Driver rota', :description => 'Weekly rota export handed to the transport office.' },
    { :subject => 'Stock count variance review', :seat => 0, :day => 19, :days => 3, :hours => 7, :done => 0,
      :priority => 'Low', :description => 'Review the cycle count variances and sign the adjustments off.' }
  ].freeze
  # The daily capacity the demo gives the last seat on the Workload tab; it
  # lives in the plugin settings, the way the screen stores it (shared by
  # every planner user, not a personal preference).
  PLANNER_CAPACITY_HOURS = 6.0
  # A second person on a shorter day, so the Workload tab shows two capacities
  # that differ from the 8 h default.
  PLANNER_CAPACITY_SECOND_HOURS = 4.0
  PLANNER_LEAVE_QUEUE = [
    { :seat => 1, :type => 'Personal', :from => Date.new(2026, 11, 13), :to => Date.new(2026, 11, 13),
      :reason => 'School event.' },
    { :seat => 2, :type => 'Vacation', :from => Date.new(2026, 11, 16), :to => Date.new(2026, 11, 19),
      :reason => 'Autumn holiday.' },
    { :seat => 0, :type => 'Vacation', :from => Date.new(2026, 12, 28), :to => Date.new(2026, 12, 31),
      :reason => 'Year-end break.' },
    { :seat => 1, :type => 'Vacation', :from => Date.new(2027, 1, 11), :to => Date.new(2027, 1, 15),
      :reason => 'Ski week.' },
    { :seat => 2, :type => 'Unpaid', :from => Date.new(2027, 2, 15), :to => Date.new(2027, 2, 19),
      :reason => 'Personal project.' },
    { :seat => 0, :type => 'Vacation', :from => Date.new(2027, 3, 8), :to => Date.new(2027, 3, 12),
      :reason => 'Spring trip.' }
  ].freeze
  PLANNER_LEAVE_REASONS = PLANNER_LEAVE_QUEUE.map { |r| r[:reason] }.freeze
  # The payslips the demo tenant issued to its head, by how many months back
  # the period is: the scrap's "My payslips" list.
  DEMO_PAYSLIP_REFERENCES = { 4 => 'RKDE-202608-000001', 3 => 'RKDE-202609-000015',
                              2 => 'RKDE-202610-000029' }.freeze
  # Checklist templates behind the Onboarding templates page: the pipe
  # separated task lines are in WkOnboardingTemplate::TASK_FIELDS order.
  ONBOARDING_TEMPLATES = [
    { name: 'Standard onboarding', kind: 'onboarding',
      tasks: ["Sign the employment contract|task|hr_role|||0|Contract and terms",
              "Collect ID and tax documents|task|hr_role|||0|Identity documents",
              "Set up the laptop and accounts|task|department_head|||1|IT setup",
              "Meet the team|task|manager|||2|Introduction round",
              "Complete the induction training|task|employee|||5|First week training"] },
    { name: 'Standard offboarding', kind: 'offboarding',
      tasks: ["Hand over open work|task|manager|||0|Handover note",
              "Return laptop and badge|asset_return|department_head|||0|Asset return",
              "Revoke system access|access_revocation|hr_role|||0|Access list"] }
  ].freeze
  EXPENSE_CLAIMS = [
    { title: 'Client visit travel', purpose: 'Taxi and train fares for the client workshop',
      total: 2450.0, status: 'submitted' },
    { title: 'Team lunch', purpose: 'Quarterly team lunch for the HR team', total: 1800.0, status: 'approved' },
    { title: 'Conference registration', purpose: 'Annual HR technology conference ticket', total: 7500.0, status: 'draft' }
  ].freeze
  PERFORMANCE_GOALS = [
    { title: 'Ship the HR portal MVP', target_value: 100, unit: '%', weightage: 40 },
    { title: 'Reduce onboarding time by 20%', target_value: 20, unit: 'days', weightage: 30 }
  ].freeze

  module_function

  def run
    missing = required_tables.reject { |t| ActiveRecord::Base.connection.table_exists?(t) }
    unless missing.empty?
      abort("ERPmine demo data: missing tables #{missing.join(', ')} in the #{Rails.env} database. " \
            "Run: RAILS_ENV=#{Rails.env} bundle exec rake redmine:plugins:migrate NAME=erpmine")
    end

    stats = Hash.new(0)
    users = User.active.order(:id).limit(5).to_a
    if users.size < 2
      warn("ERPmine demo data: #{users.size} active user(s) found in the #{Rails.env} database. " \
           'The per-employee rows (documents, onboarding checklists, leave requests, performance ' \
           'goals) are attached to the other seats and were skipped; create the employees and re-run.')
    end

    seed_user_details(users, stats)
    departments = seed_enumerations('DP', DEPARTMENTS, stats)
    positions = seed_enumerations('PS', [HEAD_POSITION] + POSITIONS, stats)
    grades = seed_enumerations('JG', JOB_GRADES, stats)
    centers = seed_enumerations('CC', COST_CENTERS, stats)
    seed_enumerations('LE', [HEAD_LEGAL_ENTITY], stats)
    assign_org_fields(users, departments, positions, grades, centers, stats)
    courses = seed_courses(stats)
    assign_courses(users, courses, stats)
    seed_onboarding(users, stats)
    seed_crm(users, stats)
    seed_hr_operations(users, departments, positions, stats)
    seed_workforce(users, stats)
    seed_expense_claims(users, stats)
    seed_reporting_line(users, stats)
    seed_leave(users, stats)
    seed_planner(users, stats)
    seed_onboarding_templates(stats)
    seed_performance(users, stats)
    seed_branding(stats)

    report(stats)
  end

  # A small solid-colour PNG built in code (no image file in the repository),
  # stored the way the Branding page stores it: the plugin setting `hr_branding`.
  def seed_branding(stats)
    current = (Setting.plugin_erpmine || {})['hr_branding']
    current = {} unless current.is_a?(Hash)
    # A logo the customer uploaded is left alone; the demo logo this task wrote
    # (demo-logo.png) is refreshed so an older install gets the current mark.
    return if current['logo_data'].present? && current['logo_filename'] != 'demo-logo.png'

    png = demo_brand_logo_png
    updated = current.merge('logo_filename' => 'demo-logo.png',
                            'logo_content_type' => 'image/png',
                            'logo_data' => Base64.strict_encode64(png))
    Setting.plugin_erpmine = (Setting.plugin_erpmine || {}).merge('hr_branding' => updated)
    stats[:branding_logo] += 1
  end

  # The letters of the demo mark on a 5 x 7 grid.
  BRAND_GLYPHS = {
    'R' => ['11110', '10001', '10001', '11110', '10100', '10010', '10001'],
    'K' => ['10001', '10010', '10100', '11000', '10100', '10010', '10001']
  }.freeze

  # The demo company logo: a navy tile carrying the letters RK, drawn pixel by
  # pixel, so the sidebar brand shows a mark and not a flat block.
  def demo_brand_logo_png
    width = 64
    height = 32
    navy = [0x1f, 0x3a, 0x5f]
    white = [0xff, 0xff, 0xff]
    scale = 2
    glyph_w = 5 * scale
    glyph_h = 7 * scale
    gap = 4
    letters = BRAND_GLYPHS.keys
    total_w = (letters.size * glyph_w) + ((letters.size - 1) * gap)
    origin_x = (width - total_w) / 2
    origin_y = (height - glyph_h) / 2

    pixels = Array.new(height) { Array.new(width, navy) }
    letters.each_with_index do |letter, index|
      rows = BRAND_GLYPHS[letter]
      left = origin_x + (index * (glyph_w + gap))
      rows.each_with_index do |row, ry|
        row.each_char.with_index do |bit, rx|
          next unless bit == '1'
          scale.times do |sy|
            scale.times do |sx|
              y = origin_y + (ry * scale) + sy
              x = left + (rx * scale) + sx
              pixels[y][x] = white if y < height && x < width
            end
          end
        end
      end
    end

    require 'zlib'
    raw = pixels.map { |row| "\x00".b + row.flatten.pack('C*') }.join
    chunk = lambda do |type, data|
      [data.bytesize].pack('N') + type + data + [Zlib.crc32(type + data)].pack('N')
    end
    header = [width, height, 8, 2, 0, 0, 0].pack('NNCCCCC')
    "\x89PNG\r\n\x1a\n".b +
      chunk.call('IHDR', header) +
      chunk.call('IDAT', Zlib::Deflate.deflate(raw)) +
      chunk.call('IEND', ''.b)
  end

  def demo_logo_png(width, height, red, green, blue)
    require 'zlib'
    row = "\x00".b + ("%c%c%c" % [red, green, blue]).b * width
    raw = row * height
    chunk = lambda do |type, data|
      [data.bytesize].pack('N') + type + data + [Zlib.crc32(type + data)].pack('N')
    end
    header = [width, height, 8, 2, 0, 0, 0].pack('NNCCCCC')
    "\x89PNG\r\n\x1a\n".b +
      chunk.call('IHDR', header) +
      chunk.call('IDAT', Zlib::Deflate.deflate(raw)) +
      chunk.call('IEND', ''.b)
  end

  def required_tables
    %w[wk_users wk_crm_enumerations wk_trainings wk_training_assignments wk_onboarding_tasks
       wk_crm_notes wk_crm_queries wk_crm_tags wk_crm_taggings wk_crm_recent_views wk_crm_project_settings
       wk_leave_calendars wk_employee_work_calendars
       wk_public_holidays wk_holiday_groups wk_holiday_categories wk_holiday_calendars wk_holiday_assignments
       wk_announcements wk_announcement_acknowledgements wk_hr_document_categories wk_hr_documents
       wk_performance_cycles wk_performance_goals wk_performance_reviews wk_performance_plans
       wk_recruitment_stages wk_recruitment_requisitions wk_recruitment_candidates wk_recruitment_applications
       wk_compensation_components wk_compensation_structures wk_compensation_structure_lines
       wk_compensation_revisions wk_payroll_groups wk_payslip_entities wk_payslip_templates
       wk_payslip_countries wk_payroll_periods wk_payroll_runs wk_payslips wk_payslip_lines
       wk_hr_roles wk_hr_role_assignments wk_hr_webhooks wk_timesheet_requests wk_attendance_corrections
       wk_hr_audit_logs wk_attendance_policies wk_attendance_policy_assignments wk_attendances
       wk_recruitment_offers wk_workforce_allocations wk_workforce_conflicts wk_expense_reports
       wk_leave_reqs wk_statuses wk_user_leaves wk_resource_bookings]
  end

  def seed_user_details(users, stats)
    users.each_with_index do |user, idx|
      eu = user.wk_user || WkUser.new(user_id: user.id)
      # The demo joining dates: the employee in the second seat joined seven
      # years ago on 13 January, which is the work anniversary the scrap's
      # Upcoming events card shows; the others are spread over the year.
      eu.join_date = DEMO_JOIN_DATES[idx] || (Date.today - (365 * (idx + 1)))
      eu.birth_date ||= Date.new(1990 + (idx % 5), (idx % 12) + 1, 15)
      eu.billing_rate ||= 50 + (idx * 15)
      eu.billing_currency ||= '$'
      eu.gender ||= idx.even? ? 'M' : 'F'
      eu.employee_id ||= "EMP-#{1000 + user.id}"
      if eu.save
        stats[:user_details] += 1
      else
        warn "  skipped #{user.login}: #{eu.errors.full_messages.join(', ')}"
      end
    end
  end

  def seed_enumerations(enum_type, names, stats)
    names.each_with_index.map do |name, idx|
      entry = WkCrmEnumeration.find_or_initialize_by(enum_type: enum_type, name: name)
      code_val = ORG_CODES[name]
      if entry.new_record?
        entry.position = idx + 1
        entry.active = true
        entry.is_default = idx.zero?
        entry.code = code_val if code_val.present? && entry.respond_to?(:code=)
        entry.save!
        stats[:"enum_#{enum_type}"] += 1
      elsif code_val.present? && entry.respond_to?(:code=) && entry.code.blank?
        entry.update_columns(:code => code_val)
      end
      entry
    end
  end

  def assign_org_fields(users, departments, positions, grades, centers, stats)
    users.each_with_index do |user, idx|
      eu = user.wk_user || WkUser.new(user_id: user.id)
      changed = false

      if eu.department_id.blank? && departments.any?
        eu.department_id = departments[idx % departments.size].id
        changed = true
      end
      if eu.position_id.blank? && positions.any?
        eu.position_id = positions[idx % positions.size].id
        changed = true
      end
      if eu.job_grade_id.blank? && grades.any?
        eu.job_grade_id = grades[idx % grades.size].id
        changed = true
      end
      if eu.cost_center_id.blank? && centers.any?
        eu.cost_center_id = centers[idx % centers.size].id
        changed = true
      end
      if idx.zero?
        head_position = positions.detect { |position| position.name == HEAD_POSITION }
        head_entity = WkCrmEnumeration.find_by(:enum_type => 'LE', :name => HEAD_LEGAL_ENTITY)
        if head_position.present? && eu.position_id != head_position.id
          eu.position_id = head_position.id
          changed = true
        end
        if head_entity.present? && eu.legal_entity_id != head_entity.id
          eu.legal_entity_id = head_entity.id
          changed = true
        end
      end

      next unless changed

      eu.save
      stats[:org_assigned] += 1
    end
  end

  def seed_courses(stats)
    COURSES.map do |attrs|
      course = WkTraining.find_or_initialize_by(name: attrs[:name])
      if course.new_record?
        course.category = attrs[:category]
        course.is_mandatory = attrs[:mandatory]
        course.duration_hours = attrs[:hours]
        course.description = attrs[:description]
        course.code = attrs[:code]
        course.delivery = attrs[:delivery]
        course.approval_required = attrs[:approval].present?
        course.active = true
        course.created_by_user_id = User.current&.id
        course.save!
        stats[:courses] += 1
      end
      course
    end
  end

  def assign_courses(users, courses, stats)
    return if users.empty? || courses.empty?

    users.each_with_index do |user, idx|
      courses.each_with_index do |course, cidx|
        next unless course.is_mandatory

        assignment = WkTrainingAssignment.find_or_initialize_by(training_id: course.id, user_id: user.id)
        next unless assignment.new_record?

        assignment.status = (idx + cidx).even? ? 'completed' : 'assigned'
        assignment.assigned_on = Date.today - 30
        assignment.due_date = Date.today + 30
        assignment.assigned_by_user_id = User.current&.id
        assignment.save!
        stats[:training_assignments] += 1
      end
    end
  end

  def seed_onboarding(users, stats)
    template = (Setting.plugin_erpmine['wktime_onboarding_template'] rescue nil).to_s
    lines = template.strip.empty? ? DEFAULT_ONBOARDING : template.split("\n")

    has_owner = WkOnboardingTask.column_names.include?('owner')

    users.drop(1).first(3).each do |user|
      # Tasks seeded before the owner column existed have no owner; the owner
      # is the task's category (the team that carries it out).
      if has_owner
        WkOnboardingTask.where(:user_id => user.id).where(:owner => [nil, '']).where.not(:category => [nil, '']).each do |task|
          task.update_column(:owner, task.category)
          stats[:onboarding_task_owners] += 1
        end
      end

      next if WkOnboardingTask.where(user_id: user.id).exists?

      position = 0
      lines.each do |line|
        name, category = line.split('|')
        name = name.to_s.strip
        next if name.empty?

        position += 1
        task = WkOnboardingTask.new(
          user_id: user.id,
          name: name,
          category: category.to_s.strip.presence,
          status: position == 1 ? 'completed' : 'pending',
          position: position,
          due_date: Date.today + (position * 7),
          created_by_user_id: User.current&.id
        )
        task.owner = category.to_s.strip.presence if has_owner
        task.save!
        stats[:onboarding_tasks] += 1
      end
    end
  end

  def seed_crm(users, stats)
    owner = users.first || User.current
    return if owner.nil?
    location_id = WkLocation.default_id || WkLocation.first&.id
    stages = seed_enumerations('SS', CRM_STAGES, stats).index_by(&:name)
    accounts = seed_crm_accounts(location_id, owner, stats)
    contacts = seed_crm_contacts(accounts, location_id, owner, stats)
    leads = seed_crm_leads(contacts, owner, stats)
    opportunities = seed_crm_opportunities(accounts, stages, owner, stats)
    seed_crm_activities(contacts, opportunities, owner, stats)
    seed_crm_notes(contacts, opportunities, owner, stats)
    seed_crm_tags(accounts, contacts, opportunities, owner, stats)
    seed_crm_query(owner, stats)
    seed_crm_recent_views(owner, contacts, opportunities, stats)
    seed_crm_project_settings(stats)
  end

  # Accounts are keyed by name AND industry so the duplicate pair (same name,
  # different industry) can be stored twice without colliding with itself.
  def seed_crm_accounts(location_id, owner, stats)
    rows = CRM_ACCOUNTS + [CRM_DUPLICATE_ACCOUNT]
    rows.each_with_object({}) do |attrs, acc|
      account = WkAccount.find_or_initialize_by(name: attrs[:name], industry: attrs[:industry])
      next acc[attrs[:name]] = account unless account.new_record?
      account.account_type = 'A'
      account.description = attrs[:description]
      account.location_id = location_id
      account.assigned_user_id = owner.id
      account.save(validate: !location_id.nil?)
      stats[:crm_accounts] += 1
      acc[attrs[:name]] = account
    end
  end

  def seed_crm_contacts(accounts, location_id, owner, stats)
    (CRM_CONTACTS + CRM_LEADS).each_with_object({}) do |attrs, acc|
      contact = WkCrmContact.find_or_initialize_by(first_name: attrs[:first_name], last_name: attrs[:last_name])
      next acc["#{attrs[:first_name]} #{attrs[:last_name]}"] = contact unless contact.new_record?
      contact.contact_type = 'C'
      contact.title = attrs[:title]
      contact.department = attrs[:department]
      contact.account_id = accounts[attrs[:account]]&.id if attrs[:account].present?
      contact.location_id = location_id
      contact.assigned_user_id = owner.id
      contact.updated_by_user_id = owner.id
      contact.address_id = find_or_create_crm_address(attrs[:email], attrs[:phone]).id
      contact.save(validate: !location_id.nil?)
      stats[:crm_contacts] += 1
      acc["#{attrs[:first_name]} #{attrs[:last_name]}"] = contact
    end
  end

  def seed_crm_leads(contacts, owner, stats)
    CRM_LEADS.each_with_object({}) do |attrs, acc|
      key = "#{attrs[:first_name]} #{attrs[:last_name]}"
      contact = contacts[key]
      next if contact.nil?
      lead = WkLead.find_or_initialize_by(contact_id: contact.id)
      next acc[key] = lead unless lead.new_record?
      lead.status = attrs[:status]
      lead.created_by_user_id = owner.id
      lead.updated_by_user_id = owner.id
      lead.save(validate: false)
      stats[:crm_leads] += 1
      acc[key] = lead
    end
  end

  def seed_crm_opportunities(accounts, stages, owner, stats)
    CRM_OPPORTUNITIES.each_with_object({}) do |attrs, acc|
      opportunity = WkOpportunity.find_or_initialize_by(name: attrs[:name])
      if opportunity.new_record?
        account = accounts[attrs[:account]]
        opportunity.amount = attrs[:amount]
        opportunity.probability = attrs[:probability]
        opportunity.currency = '$'
        opportunity.close_date = Date.today + attrs[:close_in_days]
        opportunity.parent_type = 'WkAccount'
        opportunity.parent_id = account&.id
        opportunity.assigned_user_id = owner.id
        opportunity.created_by_user_id = owner.id
        opportunity.updated_by_user_id = owner.id
        opportunity.save
        stats[:crm_opps] += 1
      end
      ensure_crm_stage(opportunity, stages[attrs[:stage]], owner)
      acc[attrs[:name]] = opportunity
    end
  end

  # The sales stage lives in wk_statuses: one row per opportunity, status is the
  # WkCrmEnumeration id of the stage (enum_type 'SS').
  def ensure_crm_stage(opportunity, stage, owner)
    return if stage.nil?
    status = WkStatus.find_or_initialize_by(status_for_type: 'WkOpportunity', status_for_id: opportunity.id)
    status.status = stage.id.to_s
    status.status_date = Time.current
    status.status_by_id = owner.id
    status.save
  end

  def seed_crm_activities(contacts, opportunities, owner, stats)
    CRM_ACTIVITIES.each do |attrs|
      contact = contacts[attrs[:contact]]
      next if contact.nil?
      name = attrs[:name]
      activity = WkCrmActivity.find_or_initialize_by(name: name, parent_type: 'WkCrmContact', parent_id: contact.id)
      next unless activity.new_record?
      activity.activity_type = attrs[:activity_type]
      activity.status = attrs[:status]
      activity.start_date = Time.current + attrs[:start_in_days].days
      activity.assigned_user_id = owner.id
      activity.created_by_user_id = owner.id
      activity.updated_by_user_id = owner.id
      activity.reminder_on = Date.today + attrs[:reminder_in_days]
      activity.reminder_done = false
      activity.save
      stats[:crm_activities] += 1
    end
  end

  def seed_crm_notes(contacts, opportunities, owner, stats)
    CRM_NOTES.each do |attrs|
      record = contacts[attrs[:record]] || opportunities[attrs[:record]]
      next if record.nil?
      note = WkCrmNote.find_or_initialize_by(noteable_type: record.class.name, noteable_id: record.id,
                                             note: attrs[:note])
      next unless note.new_record?
      note.user_id = owner.id
      note.is_private = attrs[:private]
      note.save
      stats[:crm_notes] += 1
    end
  end

  def seed_crm_tags(accounts, contacts, opportunities, owner, stats)
    CRM_TAG_ASSIGNMENTS.each do |tag_name, record_names|
      record_names.each do |name|
        record = accounts[name] || contacts[name] || opportunities[name]
        next if record.nil?
        before = record.crm_taggings.count
        record.add_tag(tag_name, owner)
        stats[:crm_tags] += 1 if record.crm_taggings.count > before
      end
    end
  end

  def seed_crm_query(owner, stats)
    query = WkCrmQuery.find_or_initialize_by(user_id: owner.id, target: 'wklead', name: 'Demo - my open leads')
    return unless query.new_record?
    query.filters = { 'status' => ['N', 'A', 'IP'] }.to_json
    query.is_shared = true
    query.save
    stats[:crm_queries] += 1
  end

  def seed_crm_recent_views(owner, contacts, opportunities, stats)
    [contacts['Asha Rao'], opportunities['Globex - field service upgrade']].each do |record|
      next if record.nil?
      before = WkCrmRecentView.where(user_id: owner.id, viewable_type: record.class.name, viewable_id: record.id).count
      WkCrmRecentView.record(owner, record)
      stats[:crm_recent_views] += 1 if before.zero?
    end
  end

  def seed_crm_project_settings(stats)
    project = Project.active.order(:id).first
    return if project.nil?
    WkCrmProjectSetting::FEATURES.each_key do |feature|
      row = WkCrmProjectSetting.find_or_initialize_by(project_id: project.id, name: feature)
      next unless row.new_record?
      row.value = '1'
      row.save
      stats[:crm_project_settings] += 1
    end
  end

  def find_or_create_crm_address(email, phone)
    existing = WkAddress.where(email: email).first
    return existing if existing.present?
    WkAddress.create(email: email.presence, work_phone: phone.presence)
  end


  # ---------------------------------------------------------------------------
  # HR operations: holidays, announcements, documents, performance, recruitment,
  # compensation and payroll, access roles, webhooks, requests and the audit log.
  # ---------------------------------------------------------------------------
  def seed_hr_operations(users, departments, positions, stats)
    seed_holiday_data(users, stats)
    seed_announcements(users, stats)
    seed_documents(users, stats)
    seed_recruitment(users, departments, positions, stats)
    seed_attendance_admin(users, stats)
    seed_compensation_and_payroll(users, stats)
    seed_access_and_webhooks(users, stats)
    seed_requests_and_audit(users, stats)
  end

  # The holiday categories with their colour band, keyed by code.
  def seed_holiday_categories(stats)
    HOLIDAY_CATEGORIES.each_with_object({}) do |attrs, by_code|
      category = WkHolidayCategory.find_or_initialize_by(:code => attrs[:code])
      if category.new_record?
        category.name = attrs[:name]
        category.color = attrs[:color]
        category.active = true
        category.save!
        stats[:holiday_categories] += 1
      elsif category.color.blank?
        category.update_column(:color, attrs[:color])
      end
      by_code[attrs[:code]] = category
    end
  end

  # The Gregorian Easter Sunday of a year, the anchor of the holidays that
  # move every year.
  def easter_sunday(year)
    a = year % 19
    b = year / 100
    c = year % 100
    d = b / 4
    e = b % 4
    f = (b + 8) / 25
    g = (b - f + 1) / 3
    h = (19 * a + b - d - g + 15) % 30
    i = c / 4
    k = c % 4
    l = (32 + 2 * e + 2 * i - h - k) % 7
    m = (a + 11 * h + 22 * l) / 451
    month = (h + l - 7 * m + 114) / 31
    day = ((h + l - 7 * m + 114) % 31) + 1
    Date.new(year, month, day)
  end

  def seed_holiday_data(users, stats)
    location_id = WkLocation.default_id || WkLocation.first&.id
    year = Date.current.year
    categories = seed_holiday_categories(stats)
    PUBLIC_HOLIDAYS.each do |attrs|
      date = Date.new(year, attrs[:month], attrs[:day])
      holiday = WkPublicHoliday.find_or_initialize_by(:holiday_date => date, :location_id => location_id)
      if holiday.new_record?
        holiday.description = attrs[:name]
        holiday.is_optional = attrs[:optional]
        holiday.recurrence = 'fixed_date'
        holiday.month = attrs[:month]
        holiday.day_of_month = attrs[:day]
        holiday.category_id = categories[attrs[:code]]&.id
        holiday.created_by_user_id = User.current&.id
        holiday.save!
        stats[:public_holidays] += 1
      elsif holiday.description != attrs[:name]
        # A name written by an earlier demo bundle (a straight apostrophe).
        holiday.update_columns(:description => attrs[:name])
      end
    end

    [year, year + 1].each do |holiday_year|
      EASTER_HOLIDAYS.each do |attrs|
        date = easter_sunday(holiday_year) + attrs[:offset]
        holiday = WkPublicHoliday.find_or_initialize_by(:description => attrs[:name], :recurrence => 'per_year')
        if holiday.new_record?
          holiday.holiday_date = date
          holiday.location_id = location_id
          holiday.is_optional = false
          holiday.month = date.month
          holiday.day_of_month = date.day
          holiday.category_id = categories[attrs[:code]]&.id
          holiday.created_by_user_id = User.current&.id
          holiday.save!
          stats[:public_holidays] += 1
        end
        occurrence = WkHolidayOccurrence.find_or_initialize_by(:holiday_id => holiday.id, :year => holiday_year)
        next unless occurrence.new_record?
        occurrence.start_on = date
        occurrence.end_on = date
        occurrence.name = attrs[:name]
        occurrence.status = 'active'
        occurrence.save!
        stats[:holiday_occurrences] += 1
      end
    end

    HOLIDAY_OCCURRENCES.each do |attrs|
      from = Date.new(year, attrs[:month], attrs[:day])
      to = Date.new(year, attrs[:end_month], attrs[:end_day])
      holiday = WkPublicHoliday.find_or_initialize_by(:holiday_date => from, :description => attrs[:name])
      if holiday.new_record?
        holiday.location_id = location_id
        holiday.is_optional = false
        holiday.recurrence = 'per_year'
        holiday.category_id = categories[attrs[:code]]&.id
        holiday.created_by_user_id = User.current&.id
        holiday.save!
        stats[:public_holidays] += 1
      end
      occurrence = WkHolidayOccurrence.find_or_initialize_by(:holiday_id => holiday.id, :year => year)
      next unless occurrence.new_record?
      occurrence.start_on = from
      occurrence.end_on = to
      occurrence.name = attrs[:name]
      occurrence.status = 'active'
      occurrence.save!
      stats[:holiday_occurrences] += 1
    end

    HOLIDAY_GROUPS.each do |attrs|
      group = WkHolidayGroup.find_or_initialize_by(:code => attrs[:code])
      next unless group.new_record?
      group.name = attrs[:name]
      group.description = attrs[:description]
      group.active = true
      group.created_by_user_id = User.current&.id
      group.save!
      stats[:holiday_groups] += 1
    end

    seed_holiday_categories(stats)

    # The working calendar every work-calendar picker needs: without one,
    # /wkleaveadmin/calendars and /wkholidayadmin/work_calendars have nothing to
    # list and the work-calendar form has an empty select.
    working = WkLeaveCalendar.find_or_initialize_by(:name => 'Standard 8h')
    if working.new_record?
      working.working_days = '1,2,3,4,5'
      working.hours_per_day = 8
      working.active = true
      working.save!
      stats[:leave_calendars] += 1
    end
    stats[:employee_work_calendars] += seed_employee_work_calendars(working)

    calendar = WkHolidayCalendar.find_or_initialize_by(:name => 'Default calendar', :year => year)
    if calendar.new_record?
      calendar.location_ids = location_id.to_s
      calendar.active = true
      calendar.save!
      stats[:holiday_calendars] += 1
    end

    assignment = WkHolidayAssignment.find_or_initialize_by(:holiday_calendar_id => calendar.id,
                                                          :target_kind => 'global')
    if assignment.new_record?
      assignment.active = true
      assignment.created_by_user_id = User.current&.id
      assignment.save!
      stats[:holiday_assignments] += 1
    end
  end

  # One row per active user, effective from the start of the leave year, so the
  # holiday setup's work-calendar list shows who works which week.
  def seed_employee_work_calendars(working_calendar)
    created = 0
    User.active.order(:id).limit(20).each do |user|
      row = WkEmployeeWorkCalendar.find_or_initialize_by(:user_id => user.id,
                                                         :leave_calendar_id => working_calendar.id,
                                                         :effective_from => Date.current.beginning_of_year)
      next if row.persisted?

      row.effective_to = nil
      row.save!
      created += 1
    end
    created
  end

  def seed_announcements(users, stats)
    # Rows written by earlier demo bundles: the notification card lists every
    # announcement that still needs an acknowledgement, so a stale demo row
    # would sit next to the ones the demo tenant has.
    expected = ANNOUNCEMENTS.map { |attrs| [attrs[:title], attrs[:publish_at]] }
    demo_titles = expected.map(&:first).uniq + LEGACY_ANNOUNCEMENTS
    WkAnnouncement.where(:title => demo_titles).to_a.each do |existing|
      stamp = existing.publish_at.present? ? [existing.publish_at.year, existing.publish_at.month,
                                              existing.publish_at.day, existing.publish_at.hour,
                                              existing.publish_at.min] : nil
      next if expected.include?([existing.title, stamp])
      existing.destroy
    end

    ANNOUNCEMENTS.each do |attrs|
      published_at = attrs[:publish_at].present? ? Time.zone.local(*attrs[:publish_at]) : nil
      announcement = WkAnnouncement.find_or_initialize_by(:title => attrs[:title], :publish_at => published_at)
      next unless announcement.new_record?
      announcement.body = attrs[:body]
      announcement.audience_kind = attrs[:audience_kind]
      announcement.status = attrs[:status]
      announcement.publish_mode = 'now'
      announcement.publish_at = attrs[:status] == 'published' ? (published_at || Time.current) : nil
      announcement.requires_acknowledgement = attrs[:requires_acknowledgement]
      announcement.send_email = false
      announcement.created_by_user_id = User.current&.id
      announcement.save!
      stats[:announcements] += 1
      # The acknowledgement goes on a report's name, so the first user still
      # has it on their "Please acknowledge" list the way the scrap shows it.
      accepter = users.size > 1 ? users[1] : users.first
      next unless attrs[:requires_acknowledgement] && accepter.present?
      ack = WkAnnouncementAcknowledgement.find_or_initialize_by(:announcement_id => announcement.id,
                                                               :user_id => accepter.id)
      next unless ack.new_record?
      ack.acknowledged_at = Time.current
      ack.save!
      stats[:announcement_acks] += 1
    end
  end

  def seed_documents(users, stats)
    categories = HR_DOCUMENT_CATEGORIES.each_with_object({}) do |attrs, map|
      category = WkHrDocumentCategory.find_or_initialize_by(:code => attrs[:code])
      if category.new_record?
        category.name = attrs[:name]
        category.confidentiality = attrs[:confidentiality]
        category.visible_to_employee = true
        category.active = true
        category.save!
        stats[:document_categories] += 1
      end
      map[attrs[:name]] = category
    end

    # Documents written by earlier demo bundles: the contract goes on the
    # employees, never on the signed in user (the scrap's My documents card is
    # empty and the documents list shows three contracts).
    WkHrDocument.where(:title => LEGACY_DOCUMENT_TITLES).destroy_all
    holders = users.drop(1).first(3)
    WkHrDocument.where(:title => HR_DOCUMENTS.map { |attrs| attrs[:title] })
                 .where.not(:user_id => holders.map(&:id)).destroy_all

    holders.each do |user|
      HR_DOCUMENTS.each do |attrs|
        category = categories[attrs[:category]]
        document = WkHrDocument.find_or_initialize_by(:user_id => user.id, :title => attrs[:title])
        next unless document.new_record?
        document.category_id = category&.id
        document.issued_on = Date.current - 60
        document.expires_on = attrs[:expires_in_days].present? ? Date.current + attrs[:expires_in_days] : nil
        document.confidentiality = attrs[:confidentiality]
        document.visible_to_employee = true
        document.requires_acknowledgement = attrs[:requires_acknowledgement]
        document.description = "Demo document: #{attrs[:title]}"
        document.created_by_user_id = User.current&.id
        document.save!
        stats[:hr_documents] += 1
      end
    end
  end

  def seed_performance(users, stats)
    return if users.empty?

    half_start = Date.current.beginning_of_year + 6.months
    cycle = WkPerformanceCycle.find_or_initialize_by(:name => "H2 #{Date.current.year} review")
    if cycle.new_record?
      cycle.starts_on = half_start
      cycle.ends_on = Date.current.end_of_year
      cycle.kind = 'half_yearly'
      cycle.status = 'active'
      cycle.save!
      stats[:performance_cycles] += 1
    end

    # The signed in user's own self review, so the dashboard's My appraisals
    # card shows the cycle and the stage the scrap lists.
    self_review = WkPerformanceReview.find_or_initialize_by(:cycle_id => cycle.id,
                                                            :employee_id => users.first.id, :kind => 'self')
    if self_review.new_record?
      self_review.reviewer_id = users.first.id
      self_review.status = 'draft'
      self_review.due_on = cycle.ends_on ? cycle.ends_on - 30 : (Date.current + 14)
      self_review.save!
      stats[:performance_reviews] += 1
    end

    users.drop(1).first(3).each_with_index do |user, idx|
      PERFORMANCE_GOALS.each_with_index do |attrs, gi|
        goal = WkPerformanceGoal.find_or_initialize_by(:employee_id => user.id, :cycle_id => cycle.id,
                                                      :title => attrs[:title])
        next unless goal.new_record?
        goal.goal_scope = 'employee'
        goal.description = "Demo objective: #{attrs[:title]}"
        goal.target_value = attrs[:target_value]
        goal.actual_value = (idx + gi).even? ? attrs[:target_value] : attrs[:target_value] / 2
        goal.unit = attrs[:unit]
        goal.weightage = attrs[:weightage]
        goal.period_start = cycle.starts_on
        goal.period_end = cycle.ends_on
        goal.progress = (idx + gi).even? ? 100 : 50
        goal.status = 'active'
        goal.save!
        stats[:performance_goals] += 1
      end

      next unless idx.zero?

      plan = WkPerformancePlan.find_or_initialize_by(:employee_id => user.id,
                                                    :title => 'Demo improvement plan')
      if plan.new_record?
        plan.period_start = Date.current.beginning_of_month
        plan.period_end = Date.current.end_of_month
        plan.objectives_met = 1
        plan.objectives_total = 2
        plan.status = 'active'
        plan.notes = 'Seeded improvement plan.'
        plan.save!
        stats[:performance_plans] += 1
      end
    end

    # Reviews follow the reporting line: every report has a review written by their manager.
    User.active.where.not(:parent_id => nil).order(:id).each do |employee|
      manager = User.find_by(:id => employee.parent_id)
      next if manager.nil?
      review = WkPerformanceReview.where(:cycle_id => cycle.id, :employee_id => employee.id,
                                         :kind => 'manager').first
      if review.nil?
        review = WkPerformanceReview.new(:cycle_id => cycle.id, :employee_id => employee.id,
                                         :kind => 'manager', :reviewer_id => manager.id)
        review.status = 'draft'
        review.due_on = cycle.manager_due_on.presence || (Date.current + 14)
        review.achievements = 'Delivered the demo objectives.'
        review.save!
        stats[:performance_reviews] += 1
      elsif review.reviewer_id.blank?
        review.update_column(:reviewer_id, manager.id)
      end
    end
  end

  def seed_recruitment(users, departments, positions, stats)
    stages = RECRUITMENT_STAGES.each_with_index.each_with_object({}) do |(attrs, idx), map|
      stage = WkRecruitmentStage.find_or_initialize_by(:code => attrs[:code])
      if stage.new_record?
        stage.name = attrs[:name]
        stage.stage_kind = attrs[:kind]
        stage.sort_order = idx + 1
        stage.status = 'active'
        stage.save!
        stats[:recruitment_stages] += 1
      end
      map[attrs[:name]] = stage
    end

    requisition = nil
    RECRUITMENT_REQUISITIONS.each do |attrs|
      row = WkRecruitmentRequisition.find_or_initialize_by(:reference => attrs[:reference])
      if row.new_record?
        row.title = attrs[:title]
        row.department_id = departments.first&.id
        row.position_id = positions.first&.id
        row.location_id = WkLocation.default_id || WkLocation.first&.id
        row.employment_type = attrs[:employment_type]
        row.headcount = attrs[:headcount]
        row.target_start = Date.current + 30
        row.hiring_manager_id = users.first&.id
        row.description = attrs[:description]
        row.status = attrs[:status]
        row.allow_internal_applications = false
        row.allow_referrals = false
        row.save!
        stats[:recruitment_requisitions] += 1
      end
      requisition ||= row
    end

    RECRUITMENT_CANDIDATES.each do |attrs|
      candidate = WkRecruitmentCandidate.find_or_initialize_by(:email => attrs[:email])
      if candidate.new_record?
        candidate.first_name = attrs[:first_name]
        candidate.last_name = attrs[:last_name]
        candidate.phone = '555-0199'
        candidate.source = attrs[:source]
        candidate.consent_on = Date.current - 7
        candidate.save!
        stats[:recruitment_candidates] += 1
      end
      application = WkRecruitmentApplication.find_or_initialize_by(:requisition_id => requisition.id,
                                                                 :candidate_id => candidate.id)
      next unless application.new_record?
      application.stage_id = stages[attrs[:stage]]&.id
      application.status = attrs[:application_status]
      application.applied_on = Date.current - 5
      application.save!
      stats[:recruitment_applications] += 1
    end

    seed_recruitment_activity(requisition, stages, stats)
  end

  # One scheduled interview and one draft offer, so the application page's
  # Interviews and Offers panels have rows.
  def seed_recruitment_activity(requisition, stages, stats)
    interview_application = WkRecruitmentApplication.includes(:candidate)
                                                     .where(:requisition_id => requisition.id)
                                                     .detect { |a| a.stage_id == stages['Interview']&.id }
    if interview_application.present?
      interview = WkRecruitmentInterview.find_or_initialize_by(:application_id => interview_application.id,
                                                               :scheduled_at => (Date.current + 2).beginning_of_day + 10.hours)
      if interview.new_record?
        interview.duration_minutes = 60
        interview.interview_kind = 'video'
        interview.meeting_place = 'https://meet.example.com/demo-interview'
        interview.location = interview.meeting_place
        interview.interviewer_ids = User.active.order(:id).limit(1).pluck(:id).join(',')
        interview.interviewer = User.active.order(:id).first&.name
        interview.status = 'scheduled'
        interview.notes = 'Seeded panel interview.'
        interview.save!
        stats[:recruitment_interviews] += 1
      end
    end

    offer_application = WkRecruitmentApplication.includes(:candidate)
                                                 .where(:requisition_id => requisition.id)
                                                 .detect { |a| a.stage_id == stages['Offer']&.id }
    return if offer_application.nil?
    offer = WkRecruitmentOffer.find_or_initialize_by(:application_id => offer_application.id)
    return unless offer.new_record?
    offer.proposed_start_on = Date.current + 30
    offer.position_id = requisition.position_id
    offer.notes = 'Seeded draft offer.'
    offer.status = 'draft'
    offer.save!
    stats[:recruitment_offers] += 1
  end

  # Attendance administration: the policy the scrap's form describes, its
  # organization assignment and a couple of clocked days, so the attendance
  # admin pages, the team roster and "my attendance" have data.
  def seed_attendance_admin(users, stats)
    policy = WkAttendancePolicy.find_or_initialize_by(:code => ATTENDANCE_POLICY[:code])
    if policy.new_record?
      ATTENDANCE_POLICY.each { |field, value| policy.send("#{field}=", value) if policy.respond_to?("#{field}=") }
      policy.status = 'active'
      policy.save!
      stats[:attendance_policies] += 1
    else
      # Policies seeded before the grace / auto-close columns existed carry no
      # values; fill only the blanks so a hand-edited policy is left alone.
      columns = WkAttendancePolicy.column_names
      changed = false
      if columns.include?('grace_minutes') && policy.grace_minutes.blank?
        policy.grace_minutes = ATTENDANCE_POLICY[:grace_minutes]
        changed = true
      end
      if columns.include?('auto_close_hours') && policy.auto_close_hours.blank?
        policy.auto_close_hours = ATTENDANCE_POLICY[:auto_close_hours]
        changed = true
      end
      if changed
        policy.save!
        stats[:attendance_policy_updates] += 1
      end
    end

    assignment = WkAttendancePolicyAssignment.find_or_initialize_by(:policy_id => policy.id,
                                                                    :target_kind => 'organization')
    if assignment.new_record?
      assignment.active = true
      assignment.effective_from = Date.current.beginning_of_year
      assignment.save!
      stats[:attendance_policy_assignments] += 1
    end

    # The signed in user has no punch this month (the scrap's "0 h of …
    # expected this month"); the team members do. Punches earlier demo runs
    # wrote for them are cleared so an already seeded install shows the same.
    demo_hours = [8.5, 9.0]
    WkAttendance.where(:user_id => users.first.id).to_a.each do |punch|
      next unless punch.start_time.present? && punch.start_time.hour == 9 && demo_hours.include?(punch.hours.to_f)
      punch.destroy
      stats[:attendance_cleanup] += 1
    end

    users.drop(1).first(2).each do |user|
      [[Date.current, 9, 17.5], [Date.current - 1, 9, 18]].each do |day, from_hour, to_hour|
        start_at = Time.zone.local(day.year, day.month, day.day, from_hour, 0)
        next if WkAttendance.exists?(:user_id => user.id, :start_time => start_at)
        punch = WkAttendance.new(:user_id => user.id, :start_time => start_at,
                                 :end_time => start_at + (to_hour - from_hour).hours,
                                 :hours => (to_hour - from_hour).round(2))
        punch.save!
        stats[:attendance_punches] += 1
      end
    end

    # One clock-in without a clock-out, so the review card and the Today chip
    # are rendered the way the scrap's team page shows them.
    open_user = users[2]
    if open_user.present?
      start_at = Time.zone.local(Date.current.year, Date.current.month, Date.current.day, 8, 30)
      unless WkAttendance.exists?(:user_id => open_user.id, :start_time => start_at)
        WkAttendance.new(:user_id => open_user.id, :start_time => start_at, :end_time => nil).save!
        stats[:attendance_punches] += 1
      end
    end
  end

  def seed_compensation_and_payroll(users, stats)
    components = COMPENSATION_COMPONENTS.each_with_index.each_with_object({}) do |(attrs, idx), map|
      component = WkCompensationComponent.find_or_initialize_by(:code => attrs[:code])
      if component.new_record?
        fill_component(component, attrs, idx + 1)
        component.save!
        stats[:compensation_components] += 1
      end
      map[attrs[:code]] = component
    end

    COMPENSATION_EXTRA_COMPONENTS.each_with_index do |attrs, idx|
      component = WkCompensationComponent.find_or_initialize_by(:code => attrs[:code])
      next unless component.new_record?
      fill_component(component, attrs, COMPENSATION_COMPONENTS.size + idx + 1)
      component.save!
      stats[:compensation_components] += 1
    end

    structure = WkCompensationStructure.find_or_initialize_by(:code => 'DEMO-STD')
    if structure.new_record?
      structure.name = 'Demo standard structure'
      structure.currency = 'INR'
      structure.country_code = 'IN'
      structure.status = 'active'
      structure.description = 'Seeded salary structure.'
      structure.save!
      stats[:compensation_structures] += 1
    end

    COMPENSATION_COMPONENTS.each_with_index do |attrs, idx|
      component = components[attrs[:code]]
      next if component.nil?
      line = WkCompensationStructureLine.find_or_initialize_by(:structure_id => structure.id,
                                                               :component_id => component.id)
      next unless line.new_record?
      line.use = 'yes'
      line.amount = attrs[:default_amount]
      line.sort_order = idx + 1
      line.save!
      stats[:compensation_structure_lines] += 1
    end

    payroll_group = WkPayrollGroup.find_or_initialize_by(:name => 'Demo monthly payroll')
    if payroll_group.new_record?
      payroll_group.description = 'Seeded monthly payroll group.'
      payroll_group.active = true
      payroll_group.country_code = 'IN'
      payroll_group.save!
      stats[:payroll_groups] += 1
    end

    entity = WkPayslipEntity.find_or_initialize_by(:code => 'RKDE')
    if entity.new_record?
      entity.name = 'RedmineKit Demo GmbH'
      entity.legal_name = 'RedmineKit Demo GmbH'
      entity.country_code = 'DE'
      entity.default_currency = 'EUR'
      entity.reference_pattern = WkPayslipEntity::DEFAULT_REFERENCE_PATTERN
      entity.fiscal_year_start_month = 4
      entity.status = 'active'
      entity.contact_email = 'payroll@demo.example'
      entity.created_by_user_id = User.current&.id
      entity.save!
      stats[:payslip_entities] += 1
    end

    template = WkPayslipTemplate.find_or_initialize_by(:name => 'Demo payslip template')
    if template.new_record?
      template.description = 'Seeded payslip template.'
      template.body = 'Payslip for {{period_name}} - {{employee_name}}'
      template.active = true
      template.save!
      stats[:payslip_templates] += 1
    end

    country = WkPayslipCountry.find_or_initialize_by(:code => 'IN')
    if country.new_record?
      country.country = 'India'
      country.active = true
      country.tax_rate = 10
      country.region_code = 'IN'
      country.default_language = 'en'
      country.payroll_frequency = 'monthly'
      country.currency = 'INR'
      country.currency_symbol = 'Rs'
      country.symbol_position = 'before'
      country.space_between_symbol = true
      country.decimal_mark = '.'
      country.thousands_separator = ','
      country.digit_grouping = 'indian'
      country.decimal_places = 2
      country.date_format = '%d/%m/%Y'
      country.visible_fields = 'employee_number,department,position,location,date_of_joining,legal_name,address'
      country.save!
      stats[:payslip_countries] += 1
    end

    if users.any?
      users.first(2).each_with_index do |user, idx|
        revision = WkCompensationRevision.find_or_initialize_by(:employee_id => user.id,
                                                               :effective_from => Date.current.beginning_of_month)
        next unless revision.new_record?
        revision.pay_basis = 'monthly'
        revision.base_amount = 5000 + (idx * 500)
        revision.currency = 'INR'
        revision.structure_id = structure.id
        revision.payroll_group_id = payroll_group.id
        revision.reason_code = 'demo'
        revision.justification = 'Seeded initial salary.'
        revision.status = 'applied'
        revision.created_by_user_id = User.current&.id
        revision.save!
        stats[:compensation_revisions] += 1
      end
    end

    seed_payroll_periods(users, components, stats)
  end

  # The pay-component form fields (see the component form the scrap describes).
  def fill_component(component, attrs, sort_order)
    component.name = attrs[:name]
    component.kind = attrs[:kind]
    component.calculation = attrs[:calculation]
    component.default_amount = attrs[:default_amount]
    component.percent = attrs[:percent]
    component.percent_of = attrs[:percent_of]
    component.formula = attrs[:formula]
    component.tags = attrs[:tags]
    component.labels = attrs[:payslip_labels]
    component.prorate = attrs[:prorate] ? true : false
    component.recurring = attrs.key?(:recurring) ? attrs[:recurring] : true
    component.effective_from = Date.current.beginning_of_year
    component.sort_order = sort_order
    component.status = 'active'
  end

  def seed_payroll_periods(users, components, stats)
    current = Date.current
    periods = [
      # The three locked periods the demo payslips belong to, then a period
      # nobody locked (the timeline's "Ended - not locked" warning) and the
      # open one.
      [(current - 4.months).beginning_of_month, (current - 4.months).end_of_month, 'closed'],
      [(current - 3.months).beginning_of_month, (current - 3.months).end_of_month, 'closed'],
      [(current - 2.months).beginning_of_month, (current - 2.months).end_of_month, 'closed'],
      [(current - 1.month).beginning_of_month, (current - 1.month).end_of_month, 'open'],
      [current.beginning_of_month, current.end_of_month, 'open']
    ]
    periods.each_with_index do |(starts_on, ends_on, status), pidx|
      name = starts_on.strftime('%B %Y')
      period = WkPayrollPeriod.find_or_initialize_by(:name => name)
      if period.new_record?
        period.starts_on = starts_on
        period.ends_on = ends_on
        period.status = status
        period.save!
        stats[:payroll_periods] += 1
      end
      next unless status == 'closed' # payslips for the closed previous month

      run = WkPayrollRun.find_or_initialize_by(:period_id => period.id)
      if run.new_record?
        run.status = 'completed'
        run.started_at = starts_on + 25.days
        run.completed_at = starts_on + 25.days + 2.hours
        run.save!
        stats[:payroll_runs] += 1
      end

      users.first(3).each_with_index do |user, idx|
        payslip = WkPayslip.find_or_initialize_by(:user_id => user.id, :period_name => name)
        next unless payslip.new_record?
        base = 5000 + (idx * 500)
        hra = (base * 0.2).round(2)
        tax = (base * 0.1).round(2)
        pf = (base * 0.12).round(2)
        gross = (base + hra).round(2)
        net = (gross - tax).round(2)
        payslip.payroll_run_id = run.id
        payslip.gross = gross
        payslip.deductions = tax
        payslip.net = net
        payslip.status = 'issued'
        payslip.issued_on = ends_on
        payslip.currency = 'INR'
        payslip.calculated_at = ends_on
        months_ago = (current.year * 12 + current.month) - (starts_on.year * 12 + starts_on.month)
        payslip.reference = DEMO_PAYSLIP_REFERENCES[months_ago] if idx.zero?
        payslip.save!
        stats[:payslips] += 1

        [['BASIC', 'Basic Salary', 'earning', base], ['HRA', 'House Rent Allowance', 'earning', hra],
         ['TAX', 'Income Tax', 'deduction', tax], ['PF', 'Employer PF', 'employer', pf]].each_with_index do |(code, label, kind, amount), lidx|
          line = WkPayslipLine.find_or_initialize_by(:payslip_id => payslip.id, :code => code)
          next unless line.new_record?
          line.name = label
          line.kind = kind
          line.amount = amount
          line.component_id = components[code]&.id
          line.sort_order = lidx + 1
          line.save!
          stats[:payslip_lines] += 1
        end

        if pidx == 2 && idx == 2 && payslip.revision.to_i <= 1 && !WkPayslip.exists?(:revision_of_id => payslip.root_payslip_id)
          payslip.assign_reference!
          payslip.update(:sha256 => payslip.content_digest)
          payslip.reissue!
          stats[:payslips] += 1
        end
      end

      # Demo the other list states on rows that already existed: one issued slip
      # and one reissued pair (the earlier slip reads Replaced).
      demo_slips = WkPayslip.where(:period_name => name).order(:id).to_a
      demo_slips.each do |slip|
        next if slip.reference.present?
        slip.assign_reference!
        slip.update(:sha256 => slip.content_digest)
      end
      unless demo_slips.any? { |s| s.status == 'issued' }
        candidate = demo_slips.detect { |s| s.status == 'paid' && s.revision_of_id.nil? }
        if candidate
          candidate.update(:status => 'issued')
          stats[:payslips_issued] = stats[:payslips_issued].to_i + 1
        end
      end
      if demo_slips.none? { |s| s.revision_of_id.present? }
        candidate = demo_slips.detect { |s| s.revision_of_id.nil? && s.revision.to_i <= 1 && s.user_id != users.first.id }
        if candidate
          candidate.assign_reference!
          candidate.update(:sha256 => candidate.content_digest)
          candidate.reissue!
          stats[:payslips] += 1
        end
      end

      slips = WkPayslip.where(:period_name => name)
      run.update_columns(:employee_count => slips.count,
                         :total_gross => slips.sum(:gross).to_f,
                         :total_net => slips.sum(:net).to_f)
    end
  end

  def seed_access_and_webhooks(users, stats)
    roles = [
      { name: 'HR Administrator', description: 'Full HR administration (demo role).',
        permissions: WkaccessHelper::PERMISSIONS },
      { name: 'Recruiter', description: 'Recruitment pipeline (demo role).',
        permissions: ['View requisitions and pipelines', 'Create and manage requisitions',
                      'Manage candidates and the pipeline', 'View candidate contact details',
                      'Schedule interviews', 'Submit interview feedback',
                      'Prepare and record job offers', 'Configure recruitment'] }
    ]
    roles.each do |attrs|
      role = WkHrRole.find_or_initialize_by(:name => attrs[:name])
      next unless role.new_record?
      role.description = attrs[:description]
      role.permissions = attrs[:permissions].join("\n")
      role.active = true
      role.created_by_user_id = User.current&.id
      role.save!
      stats[:hr_roles] += 1
    end

    admin_role = WkHrRole.find_by(:name => 'HR Administrator')
    if admin_role && users.any?
      assignment = WkHrRoleAssignment.find_or_initialize_by(:role_id => admin_role.id,
                                                           :user_id => users.first.id)
      if assignment.new_record?
        assignment.scope = 'all'
        assignment.valid_from = Date.current
        assignment.valid_to = Date.current + 1.year
        assignment.created_by_user_id = User.current&.id
        assignment.save!
        stats[:hr_role_assignments] += 1
      end
    end

    webhook = WkHrWebhook.find_or_initialize_by(:name => 'Demo HR webhook')
    if webhook.new_record?
      webhook.url = 'https://example.com/erpmine-webhook'
      webhook.secret = SecureRandom.hex(16)
      webhook.active = true
      webhook.events = "employee.hired\nemployee.updated\nemployment.changed"
      webhook.created_by_user_id = User.current&.id
      webhook.save!
      stats[:hr_webhooks] += 1
    end
  end

  # Allocations and open conflicts behind the Workforce page cards: one
  # overallocated employee so the workload and conflicts cards have a row, and
  # the rest inside capacity so the trend and distribution charts draw.
  def seed_workforce(users, stats)
    projects = Project.where(:status => Project::STATUS_ACTIVE).order(:id).limit(3).to_a
    return if users.empty? || projects.empty?

    users.each_with_index do |user, index|
      project = projects[index % projects.size]
      allocation = WkWorkforceAllocation.find_or_initialize_by(:employee_id => user.id, :project_id => project.id,
                                                              :start_on => Date.current.beginning_of_month)
      next unless allocation.new_record?
      percent = index.zero? ? 80 : 60
      allocation.end_on = Date.current.end_of_month
      allocation.allocation_mode = 'percent'
      allocation.allocation_percent = percent
      allocation.allocated_hours = percent * 8 / 20.0
      allocation.role_name = index.zero? ? 'Lead' : 'Contributor'
      allocation.status = index.even? ? 'confirmed' : 'planned'
      allocation.save!
      stats[:workforce_allocations] += 1
    end
  end

  # Resource Planner demo data: the work items of the current week on the grid
  # and the requests waiting in Leave Approvals. Rows written by an earlier run
  # are removed first, so a re-run does not pile bookings up.
  def seed_planner(users, stats)
    return if users.empty?

    projects = planner_demo_projects
    # A database without an active project still gets the project-less rows: the
    # demo week of the seats, the plan tasks, the saved views and the leave queue.
    projects = [nil] if projects.empty?
    # A ghost booking carries no project, so it is seeded once whatever the
    # number of demo projects.
    WkResourceBooking.where(:user_id => users.map(&:id), :project_id => nil,
                            :title => PLANNER_BOOKING_TITLES).delete_all
    projects.each_with_index do |project, index|
      seed_planner_project(users, stats, project, index.zero?)
    end

    # The saved views sit on the first seat, which is the planner of the demo.
    owner = users.first
    WkPlannerQuery.where(:user_id => owner.id, :name => PLANNER_VIEWS.map { |view| view[:name] }).delete_all
    PLANNER_VIEWS.each do |view|
      WkPlannerQuery.create!(:name => view[:name], :user_id => owner.id, :is_public => view[:public],
                             :view => view[:view], :scope => view[:scope], :metric => view[:metric],
                             :filters => view[:filters].to_json)
      stats[:planner_views] += 1
    end

    return if users.size < 2
    WkLeaveReq.where(:user_id => users.map(&:id), :leave_reasons => PLANNER_LEAVE_REASONS).destroy_all
    PLANNER_LEAVE_QUEUE.each do |queued|
      user = users[queued[:seat]] || users.first
      leave_type = Issue.where(:subject => queued[:type]).order(:id).first || Issue.order(:id).first
      next if leave_type.nil?
      request = WkLeaveReq.new(:user_id => user.id, :leave_type_id => leave_type.id,
                               :start_date => queued[:from].beginning_of_day,
                               :end_date => queued[:to].end_of_day,
                               :leave_reasons => queued[:reason])
      request.save!
      request.wkstatus.create!(:status_for_type => 'WkLeaveReq', :status => 'S',
                               :status_date => Time.current, :status_by_id => user.id)
      stats[:planner_leave_requests] += 1
    end
  end

  # The full planner demo of one project: the issues, the bookings of the demo
  # week, the plan tasks, the Gantt chain and the calendar. Every project the
  # planner can show gets the same set, so a project filter never lands on an
  # empty screen.
  def seed_planner_project(users, stats, project, first_project)
    project_id = project&.id
    WkResourceBooking.where(:user_id => users.map(&:id), :project_id => project_id,
                            :title => PLANNER_BOOKING_TITLES).delete_all
    monday = Date.current.beginning_of_week
    issues = seed_planner_issues(users, project, stats)
    users.each_with_index do |user, seat|
      PLANNER_BOOKINGS.each_with_index do |booking, index|
        next if seat.odd? && index == PLANNER_BOOKINGS.size - 1
        ghost = booking[:ghost].to_s == 'true'
        next if ghost && !first_project
        day = monday + (booking[:week].to_i * 7) + booking[:day]
        issue = booking[:issue].present? ? issues[booking[:issue]] : nil
        row = WkResourceBooking.new(:user_id => user.id, :item_type => booking[:item_type],
                                    :title => booking[:title],
                                    :start_at => Time.zone.local(day.year, day.month, day.day, booking[:from], 0),
                                    :end_at => Time.zone.local(day.year, day.month, day.day, booking[:to], 0),
                                    :booking_type => booking[:booking_type],
                                    :booking_value => booking[:booking_value],
                                    :project_id => ghost ? nil : project_id,
                                    :issue_id => issue&.id,
                                    :created_by_user_id => user.id)
        next unless row.valid?
        row.save!
        stats[:planner_bookings] += 1
      end
    end

    seed_planner_phase3(users, stats, project, issues)
    seed_planner_gantt(users, stats, project, issues)
    seed_planner_gantt_state(users, stats, project, issues)
  end

  # Plan tasks, the pinned booking and a pending booking request: the three
  # things the Phase 3 planner screens (Plan Tasks, Requests, pin and levelling)
  # need to carry rows.
  def seed_planner_phase3(users, stats, project, issues)
    owner = users.first
    WkPlanTask.where(:name => PLANNER_PLAN_TASK_NAMES, :project_id => project&.id).delete_all
    PLANNER_PLAN_TASKS.each do |attrs|
      task = WkPlanTask.new(:name => attrs[:name], :project_id => project&.id, :owner_id => owner.id,
                            :created_by_id => owner.id)
      next unless task.valid?
      task.save!
      stats[:planner_plan_tasks] += 1
      issue = issues[attrs[:issue]]
      next if issue.nil?
      WkResourceBooking.where(:user_id => users.map(&:id), :issue_id => issue.id)
                       .update_all(:plan_task_id => task.id)
    end

    pinned = WkResourceBooking.where(:user_id => users.map(&:id), :project_id => project&.id,
                                     :title => PLANNER_PINNED_TITLE)
    pinned.update_all(:pinned => true)
    stats[:planner_pinned_bookings] += pinned.count

    WkPlanGroup.where(:name => PLANNER_PLAN_GROUP_NAMES, :project_id => project&.id).delete_all
    PLANNER_PLAN_GROUPS.each_with_index do |attrs, index|
      group = WkPlanGroup.new(:name => attrs[:name], :project_id => project&.id,
                              :owner_id => owner.id, :position => index + 1,
                              :created_by_id => owner.id)
      next unless group.valid?
      group.save!
      stats[:planner_plan_groups] += 1
      task = WkPlanTask.find_by(:name => attrs[:task], :project_id => project&.id)
      task.update(:plan_group_id => group.id) if task.present?
    end


    return if users.size < 2
    requester = users[1]
    WkPlannerRequest.where(:requester_id => requester.id, :title => PLANNER_REQUEST_TITLE,
                           :project_id => project&.id).delete_all
    day = Date.current.beginning_of_week + 2
    request = WkPlannerRequest.new(:title => PLANNER_REQUEST_TITLE, :requester_id => requester.id,
                                   :user_id => requester.id, :item_type => 'meeting',
                                   :project_id => project&.id,
                                   :start_at => Time.zone.local(day.year, day.month, day.day, 11, 0),
                                   :end_at => Time.zone.local(day.year, day.month, day.day, 12, 0),
                                   :note => 'Customer review of the warehouse cut-over.',
                                   :status => 'S')
    return unless request.valid?
    request.save!
    stats[:planner_requests] += 1
  end

  # The Gantt scheduling demo: the work issues chained by a precedes link with a
  # working-day delay, and a baseline snapshot so the drift table has rows.
  def seed_planner_gantt(users, stats, project, issues)
    return if project.nil?
    planner = users.first
    monday = Date.current.beginning_of_week
    # the demo work issues carry no dates of their own: the Gantt gives the
    # chained pair a span (the successor the working day after the predecessor)
    PLANNER_GANTT_CHAIN.each_with_index do |name, index|
      issue = issues[name]
      next if issue.nil?
      start = monday + (index * PLANNER_GANTT_STEP)
      updates = {}
      if issue.start_date.blank? || issue.due_date.blank?
        updates[:start_date] = start
        updates[:due_date] = start + 1
      end
      Issue.where(:id => issue.id).update_all(updates) if updates.any?
      issue.reload
    end
    PLANNER_GANTT_LINKS.each do |link|
      first = issues[link[:from]]
      second = issues[link[:to]]
      next if first.nil? || second.nil? || first.id == second.id
      next if IssueRelation.where(:issue_from_id => first.id, :issue_to_id => second.id).exists?
      IssueRelation.new(:issue_from_id => first.id, :issue_to_id => second.id,
                        :relation_type => IssueRelation::TYPE_PRECEDES,
                        :delay => link[:delay]).save(:validate => false)
      stats[:planner_gantt_links] += 1
    end

    PLANNER_BLOCKS_LINKS.each do |link|
      blocker = issues[link[:from]]
      blocked = issues[link[:to]]
      next if blocker.nil? || blocked.nil? || blocker.id == blocked.id
      next if IssueRelation.where(:issue_from_id => blocker.id, :issue_to_id => blocked.id,
                                  :relation_type => IssueRelation::TYPE_BLOCKS).exists?
      IssueRelation.new(:issue_from_id => blocker.id, :issue_to_id => blocked.id,
                        :relation_type => IssueRelation::TYPE_BLOCKS).save(:validate => false)
      stats[:planner_gantt_links] += 1
    end

    previous_user = User.current
    User.current = planner if planner.present?
    rows = WkPlannerGantt.rows(project.id)
    return if rows.empty?
    # a snapshot that does not cover every row of the project is refreshed, so
    # the drift table has a baseline for each of them
    if WkGanttBaseline.latest(project.id).size < rows.size
      WkGanttBaseline.capture(rows, project.id, planner, PLANNER_GANTT_BASELINE)
    end
    seed_gantt_baseline_drift(project, issues)
    stats[:planner_gantt_baselines] += 1 if WkGanttBaseline.exists?(:project_id => project.id)

    calendar = WkPlannerProjectCalendar.for_project(project.id)
    if calendar.nil? || planner_calendar_seed_default?(calendar)
      calendar ||= WkPlannerProjectCalendar.new(:project_id => project.id)
      calendar.non_working_weekdays = PLANNER_CALENDAR_WEEKDAYS
      calendar.holidays = planner_calendar_holidays
      calendar.recurring_holidays = PLANNER_CALENDAR_RECURRING
      calendar.green_light_max = 4
      calendar.green_normal_max = 6
      calendar.green_ceiling = 8
      calendar.updated_by_id = planner&.id
      calendar.save
      stats[:planner_project_calendars] += 1
    end
    User.current = previous_user
  end

  # The snapshot of a few demo issues remembers the dates the plan had before it
  # moved, so the Plan vs baseline table shows a real drift. The stored date is
  # always derived from the issue date, so a re-run lands on the same value.
  def seed_gantt_baseline_drift(project, issues)
    PLANNER_GANTT_DRIFT.each do |subject, days|
      issue = issues[subject]
      next if issue.nil?
      start_date, due_date = Issue.where(:id => issue.id).pick(:start_date, :due_date)
      updates = {}
      updates[:start_date] = start_date - days if start_date.present?
      updates[:due_date] = due_date - days if due_date.present?
      next if updates.empty?
      WkGanttBaseline.where(:project_id => project.id, :issue_id => issue.id).update_all(updates)
    end
  end

  # The dated holidays of the demo calendar: the same five days in the current
  # and the next year, so a range across the new year carries them too.
  def planner_calendar_holidays
    year = Date.current.year
    [Date.new(year, 1, 26), Date.new(year, 3, 3), Date.new(year, 11, 14),
     Date.new(year + 1, 1, 26), Date.new(year + 1, 5, 1)].map(&:to_s)
  end

  # True when the calendar row is still the plain one an earlier run of this task
  # wrote (no dated holiday, no non-working weekday, the single 12-25 recurring
  # rule), so the fuller demo calendar replaces it; a calendar the user edited
  # is left alone.
  def planner_calendar_seed_default?(calendar)
    calendar.holidays.empty? && calendar.non_working_weekdays.empty? &&
      calendar.recurring_holidays == ['12-25']
  end

  # The Gantt and Workload state the current code keeps outside the booking
  # rows: a pinned issue of the demo chain (the cascade holds it and reports a
  # pin conflict) and a per-person daily capacity in the shared planner setting.
  def seed_planner_gantt_state(users, stats, project, issues)
    PLANNER_GANTT_PINS.each do |subject|
      pinned = issues[subject]
      next if pinned.nil? || project.nil?
      if WkPlannerIssuePin.pinned?(pinned.id)
        WkPlannerIssuePin.where(:issue_id => pinned.id).update_all(:project_id => pinned.project_id)
      else
        WkPlannerIssuePin.pin(pinned, users.first)
        stats[:planner_gantt_pins] += 1
      end
    end

    return if users.last.nil?
    settings = Setting.plugin_erpmine || {}
    stored = settings['wktime_gantt_capacity']
    stored = stored.is_a?(Hash) ? stored.stringify_keys : {}
    overrides = { users.last.id => PLANNER_CAPACITY_HOURS }
    second = users[2]
    overrides[second.id] = PLANNER_CAPACITY_SECOND_HOURS if second.present? && second.id != users.last.id
    changed = false
    overrides.each do |user_id, hours|
      next if stored[user_id.to_s].to_f == hours
      stored[user_id.to_s] = hours
      changed = true
    end
    return unless changed
    Setting.plugin_erpmine = settings.merge('wktime_gantt_capacity' => stored)
    stats[:planner_capacity_overrides] += 1
  end

  # The projects the planner demo hangs off: every active project that has the
  # issue tracking module (the planner reads issues through Issue.visible, so a
  # project without it shows nothing), else the first active project.
  def planner_demo_projects
    active = Project.active.order(:id).to_a
    tracked = active.select { |project| project.module_enabled?(:issue_tracking) }
    tracked.any? ? tracked : active.first(1)
  end

  # Every demo issue of the planner, with all its detail: tracker, status,
  # priority, author, assignee, dates, estimate, progress and description.
  # They live in the first active project; an issue of that subject is reused
  # when there is one (and brought back to the demo dates on a re-run).
  def seed_planner_issues(users, project, stats)
    tracker = project&.trackers&.order(:id)&.first || Tracker.order(:id).first
    return {} if project.nil? || tracker.nil?
    monday = Date.current.beginning_of_week
    open_status = IssueStatus.where(:is_closed => false).order(:id).first || IssueStatus.order(:id).first
    closed_status = IssueStatus.where(:is_closed => true).order(:id).first || open_status
    default_priority = IssuePriority.where(:is_default => true).first || IssuePriority.order(:id).first
    created = {}

    PLANNER_ISSUES.each_with_object({}) do |attrs, out|
      issue = created[attrs[:subject]] ||
              Issue.where(:subject => attrs[:subject], :project_id => project.id).order(:id).first
      if issue.nil?
        issue = Issue.new(:project => project, :tracker => tracker, :author => User.current,
                          :subject => attrs[:subject])
        issue.save(:validate => false)
        stats[:planner_issues] += 1
      end
      next if issue.id.nil?
      created[attrs[:subject]] = issue

      status = attrs[:closed] ? closed_status : open_status
      priority = IssuePriority.where(:name => attrs[:priority]).first || default_priority
      assignee = attrs[:seat].nil? ? nil : users[attrs[:seat] % users.size]
      parent = attrs[:parent].present? ? created[attrs[:parent]] : nil
      start = monday + attrs[:day]
      Issue.where(:id => issue.id).update_all(
        :project_id => project.id,
        :tracker_id => tracker.id, :status_id => status&.id,
        :priority_id => priority&.id, :assigned_to_id => assignee&.id,
        :parent_id => parent&.id,
        :start_date => start, :due_date => start + attrs[:days] - 1,
        :estimated_hours => attrs[:hours], :done_ratio => attrs[:done],
        :description => attrs[:description].to_s
      )
      out[attrs[:subject]] = issue
    end
  end

  # Leave types (Redmine issues registered in leave_settings, the format the
  # leave admin screen writes), one balance row per demo user and a pending and
  # an approved request, so My leave and Approvals carry rows.
  # A reporting line between the demo users: the second user manages the
  # first, and everyone else reports to the first, so the profile page has a
  # supervisor chain and direct reports.
  def seed_reporting_line(users, stats)
    return if users.size < 2
    manager = users.first
    users.each_with_index do |user, index|
      next if user.id == manager.id
      next if User.where(:id => user.id).where.not(:parent_id => nil).exists?
      user.update_column(:parent_id, manager.id)
      stats[:reporting_lines] += 1
    end
    # The head of the demo tenant sits at the top: the scrap's profile card
    # shows "Manager: —".
    manager.update_column(:parent_id, nil) if manager.parent_id.present?
  end

  def seed_onboarding_templates(stats)
    ONBOARDING_TEMPLATES.each do |attrs|
      template = WkOnboardingTemplate.find_or_initialize_by(:name => attrs[:name])
      next unless template.new_record?
      template.kind = attrs[:kind]
      template.tasks = attrs[:tasks].join("\n")
      template.active = true
      template.save!
      stats[:onboarding_templates] += 1
    end
  end


  def seed_leave(users, stats)
    return if users.empty?
    issues = LEAVE_TYPES.map do |attrs|
      issue = Issue.where(:subject => attrs[:name]).order(:id).first
      if issue.nil?
        project = Project.active.order(:id).first
        tracker = project&.trackers&.order(:id)&.first || Tracker.order(:id).first
        next nil if project.nil? || tracker.nil?
        issue = Issue.new(:project => project, :tracker => tracker, :author => User.current,
                          :subject => attrs[:name], :status => IssueStatus.order(:id).first,
                          :priority => IssuePriority.order(:id).first)
        issue.save(:validate => false)
        stats[:leave_types] += 1
      end
      next nil unless issue&.id.present?
      register_leave_type(issue.id, attrs)
      setting = WkLeaveTypeSetting.find_or_initialize_by(:issue_id => issue.id)
      if setting.new_record?
        setting.code = attrs[:code]
        setting.color = attrs[:colour]
        setting.save!
        stats[:leave_type_settings] += 1
      end
      [issue, attrs]
    end.compact
    return if issues.empty?

    users.each do |user|
      issues.each do |issue, attrs|
        row = WkUserLeave.find_or_initialize_by(:user_id => user.id, :issue_id => issue.id,
                                               :accrual_on => Date.current.beginning_of_year)
        next unless row.new_record?
        row.balance = attrs[:opening]
        row.accrual = 0
        row.used = 0
        row.save!
        stats[:leave_balances] += 1
      end
    end

    annual = (issues.detect { |_issue, attrs| attrs[:code] == 'ANNUAL' } || issues.first).first
    sick = (issues.detect { |_issue, attrs| attrs[:code] == 'SICK' } || issues.first).first

    # The demo tenant's leave requests are written by this task, so an earlier
    # run's rows are cleared before the demo set goes in (the scrap's "My
    # leave" and dashboard lists two waiting requests for the signed in user
    # and one report's request waiting for their approval).
    WkLeaveReq.where(:user_id => users.map(&:id)).destroy_all

    week_start = Date.current.beginning_of_week
    [[annual.id, week_start, week_start + 2], [annual.id, Date.current - 35, Date.current - 35]].each do |leave_type_id, from, to|
      request = WkLeaveReq.new(:user_id => users.first.id, :leave_type_id => leave_type_id,
                               :start_date => from.beginning_of_day, :end_date => to.end_of_day)
      request.save!
      request.wkstatus.create!(:status_for_type => 'WkLeaveReq', :status => 'S',
                               :status_date => Time.current, :status_by_id => users.first.id)
      stats[:leave_requests] += 1
    end

    return if users.size < 2
    flow = seed_leave_flow(users.first, stats)
    overdue_day = (Date.current - 34).beginning_of_day
    overdue = WkLeaveReq.new(:user_id => users[1].id, :leave_type_id => sick.id,
                             :start_date => overdue_day, :end_date => overdue_day.end_of_day)
    overdue.save!
    overdue.wkstatus.create!(:status_for_type => 'WkLeaveReq', :status => 'S',
                             :status_date => Time.current, :status_by_id => users[1].id)
    stats[:leave_requests] += 1
    WkLeaveApprovalEngine.start(overdue) if flow.present?
  end

  # One single step flow that routes a demo request to the employee's manager,
  # so the Approvals card shows a step and a due time.
  def seed_leave_flow(user, stats)
    flow = WkLeaveFlow.find_or_initialize_by(:name => 'Demo leave approval')
    return nil unless flow.new_record? || flow.steps.exists?
    if flow.new_record?
      flow.purpose = 'request'
      flow.priority = 1
      flow.status = 'active'
      flow.allow_self_approval = false
      flow.save!
      stats[:leave_flows] += 1
    end
    unless flow.steps.exists?
      WkLeaveFlowStep.create!(:flow_id => flow.id, :position => 1, :approver_kind => 'manager',
                              :decision_rule => 'any', :escalate_after_hours => 48)
      stats[:leave_flow_steps] += 1
    end
    flow
  end

  # Registers a leave type issue in the leave_settings list with its monthly
  # accrual, the same "issue|accrual|accrualAfter|resetMonth|code|multiplier"
  # string the leave settings dialog writes.
  def register_leave_type(issue_id, attrs)
    setting = WkSetting.where(:name => 'leave_settings').first || WkSetting.new(:name => 'leave_settings')
    entries = []
    if setting.value.present?
      begin
        entries = JSON.parse(setting.value)
      rescue JSON::ParserError
        entries = []
      end
    end
    entry = "#{issue_id}|#{attrs[:accrual]}|0|1|#{attrs[:code]}|1"
    existing = entries.index { |row| row.to_s.split('|').first.to_i == issue_id.to_i }
    if existing.nil?
      entries << entry
    else
      return if entries[existing].to_s == entry
      entries[existing] = entry
    end
    setting.value = entries.to_json
    setting.save
  end

  # Expense claims behind the Expenses page: a submitted, an approved and a
  # draft claim, so the stat cards and both claim lists carry rows.
  def seed_expense_claims(users, stats)
    return if users.empty?
    policy = seed_expense_policy(stats)

    EXPENSE_CLAIMS.each_with_index do |attrs, index|
      report = WkExpenseReport.find_or_initialize_by(:user_id => (users[1] || users.first).id, :title => attrs[:title])
      next unless report.new_record?
      report.reference = "DEMO-EXP-#{index + 1}"
      report.purpose = attrs[:purpose]
      report.total = attrs[:total]
      report.outstanding = attrs[:status] == 'draft' ? 0 : attrs[:total]
      report.status = attrs[:status]
      report.save!
      stats[:expense_claims] += 1
    end

    # One line per claim, the conference ticket above the policy limit, so the
    # policy finding pill has a claim to sit on.
    EXPENSE_CLAIMS.each_with_index do |attrs, index|
      user = users[1] || users.first
      report = WkExpenseReport.find_by(:user_id => user.id, :title => attrs[:title])
      next if report.nil?
      next if WkExpenseClaimLine.where(:report_id => report.id).exists?
      line = WkExpenseClaimLine.new(:report_id => report.id, :description => attrs[:title],
                                    :spent_on => Date.current - (index + 1),
                                    :amount => attrs[:total], :currency => currency_unit)
      line.save!
      WkExpenseClaimLine.rollup(report.id)
      stats[:expense_claim_lines] += 1
    end
    policy
  end

  # A global expense policy with a per item limit below the conference ticket,
  # so the seeded claim carries a policy finding.
  def seed_expense_policy(stats)
    policy = WkExpensePolicy.find_or_initialize_by(:name => 'Demo expense policy')
    if policy.new_record?
      policy.scope_kind = 'global'
      policy.priority = 1
      policy.status = 'active'
      policy.description = 'Seeded policy: receipts above 50, single items capped at 5,000.'
      policy.save!
      stats[:expense_policies] += 1
    end
    if policy.rules.empty?
      WkExpensePolicyRule.create!(:policy_id => policy.id, :per_item_limit => 5000,
                                  :receipt_above => 50, :enforcement => 'warn')
      stats[:expense_policy_rules] += 1
    end
    policy
  end

  # The currency the expense form defaults to, from the locale.
  def currency_unit
    l('number.currency.format.unit')
  rescue StandardError
    '$'
  end

  def seed_requests_and_audit(users, stats)
    return if users.empty?

    request = WkTimesheetRequest.find_or_initialize_by(:user_id => users.first.id,
                                                      :from_date => Date.current.beginning_of_month,
                                                      :to_date => Date.current.end_of_month)
    if request.new_record?
      request.state = 'pending'
      request.requested_at = Time.current - 1.day
      request.note = 'Demo timesheet approval request.'
      request.save!
      stats[:timesheet_requests] += 1
    end

    correction = WkAttendanceCorrection.find_or_initialize_by(:user_id => users.first.id,
                                                             :work_on => Date.current - 1)
    if correction.new_record?
      correction.clock_in = '09:00'
      correction.clock_out = '18:00'
      correction.reason = 'Forgot to clock out (demo).'
      correction.state = 'pending'
      correction.save!
      stats[:attendance_corrections] += 1
    end

    return if WkHrAuditLog.exists?(:action => 'demo.seeded')
    WkHrAuditLog.create!(:occurred_at => Time.current, :user_id => User.current&.id,
                         :action => 'demo.seeded', :employee_id => users.first.id,
                         :employee_number => users.first.wk_user&.employee_id,
                         :details => 'Demo data seeded by the sample_data task.')
    stats[:hr_audit_logs] += 1
  end

  def report(stats)
    puts 'ERPmine demo data seeded:'
    puts "  user details updated      : #{stats[:user_details]}"
    puts "  org fields assigned       : #{stats[:org_assigned]}"
    puts "  departments created       : #{stats[:enum_DP]}"
    puts "  positions created         : #{stats[:enum_PS]}"
    puts "  job grades created        : #{stats[:enum_JG]}"
    puts "  cost centers created      : #{stats[:enum_CC]}"
    puts "  training courses created  : #{stats[:courses]}"
    puts "  training assignments      : #{stats[:training_assignments]}"
    puts "  onboarding tasks created  : #{stats[:onboarding_tasks]}"
    puts "  onboarding task owners    : #{stats[:onboarding_task_owners]}"
    puts "  CRM accounts created      : #{stats[:crm_accounts]}"
    puts "  CRM contacts created      : #{stats[:crm_contacts]}"
    puts "  CRM leads created         : #{stats[:crm_leads]}"
    puts "  CRM opportunities created : #{stats[:crm_opps]}"
    puts "  CRM activities created    : #{stats[:crm_activities]}"
    puts "  CRM notes created         : #{stats[:crm_notes]}"
    puts "  CRM tags attached         : #{stats[:crm_tags]}"
    puts "  CRM saved filters created : #{stats[:crm_queries]}"
    puts "  CRM recent views created  : #{stats[:crm_recent_views]}"
    puts "  CRM project settings      : #{stats[:crm_project_settings]}"
    puts "  public holidays created   : #{stats[:public_holidays]} (#{stats[:holiday_occurrences]} occurrences)"
    puts "  holiday groups created    : #{stats[:holiday_groups]}"
    puts "  holiday categories        : #{stats[:holiday_categories]}"
    puts "  working calendars         : #{stats[:leave_calendars]}"
    puts "  employee work calendars   : #{stats[:employee_work_calendars]}"
    puts "  holiday calendars         : #{stats[:holiday_calendars]}"
    puts "  holiday assignments       : #{stats[:holiday_assignments]}"
    puts "  announcements created     : #{stats[:announcements]}"
    puts "  announcement acks         : #{stats[:announcement_acks]}"
    puts "  document categories       : #{stats[:document_categories]}"
    puts "  HR documents created      : #{stats[:hr_documents]}"
    puts "  performance cycles        : #{stats[:performance_cycles]}"
    puts "  performance goals         : #{stats[:performance_goals]}"
    puts "  performance reviews       : #{stats[:performance_reviews]}"
    puts "  performance plans         : #{stats[:performance_plans]}"
    puts "  recruitment stages        : #{stats[:recruitment_stages]}"
    puts "  recruitment requisitions  : #{stats[:recruitment_requisitions]}"
    puts "  recruitment candidates    : #{stats[:recruitment_candidates]}"
    puts "  recruitment applications  : #{stats[:recruitment_applications]}"
    puts "  compensation components   : #{stats[:compensation_components]}"
    puts "  compensation structures   : #{stats[:compensation_structures]}"
    puts "  compensation revisions    : #{stats[:compensation_revisions]}"
    puts "  payroll groups            : #{stats[:payroll_groups]}"
    puts "  payslip entities          : #{stats[:payslip_entities]}"
    puts "  payslip templates         : #{stats[:payslip_templates]}"
    puts "  payslip countries         : #{stats[:payslip_countries]}"
    puts "  payroll periods           : #{stats[:payroll_periods]}"
    puts "  payroll runs              : #{stats[:payroll_runs]}"
    puts "  payslips created          : #{stats[:payslips]}"
    puts "  payslip lines             : #{stats[:payslip_lines]}"
    puts "  HR access roles           : #{stats[:hr_roles]}"
    puts "  HR role assignments       : #{stats[:hr_role_assignments]}"
    puts "  HR webhooks               : #{stats[:hr_webhooks]}"
    puts "  attendance policies       : #{stats[:attendance_policies]}"
    puts "  policy grace/auto-close   : #{stats[:attendance_policy_updates]}"
    puts "  attendance assignments    : #{stats[:attendance_policy_assignments]}"
    puts "  attendance punches        : #{stats[:attendance_punches]}"
    puts "  recruitment interviews    : #{stats[:recruitment_interviews]}"
    puts "  recruitment offers        : #{stats[:recruitment_offers]}"
    puts "  timesheet requests        : #{stats[:timesheet_requests]}"
    puts "  attendance corrections    : #{stats[:attendance_corrections]}"
    puts "  audit log rows            : #{stats[:hr_audit_logs]}"
    puts "  branding logo             : #{stats[:branding_logo]}"
    puts "  workforce allocations     : #{stats[:workforce_allocations]}"
    puts "  planner bookings          : #{stats[:planner_bookings]}"
    puts "  planner leave queue       : #{stats[:planner_leave_requests]}"
    puts "  planner saved views       : #{stats[:planner_views]}"
    puts "  planner work issues       : #{stats[:planner_issues]}"
    puts "  planner plan tasks        : #{stats[:planner_plan_tasks]}"
    puts "  planner plan groups       : #{stats[:planner_plan_groups]}"
    puts "  planner pinned bookings   : #{stats[:planner_pinned_bookings]}"
    puts "  planner booking requests  : #{stats[:planner_requests]}"
    puts "  planner gantt links       : #{stats[:planner_gantt_links]}"
    puts "  planner gantt baselines   : #{stats[:planner_gantt_baselines]}"
    puts "  planner project calendars : #{stats[:planner_project_calendars]}"
    puts "  planner gantt pins        : #{stats[:planner_gantt_pins]}"
    puts "  planner capacity override : #{stats[:planner_capacity_overrides]}"
    puts "  expense claims            : #{stats[:expense_claims]} (#{stats[:expense_claim_lines]} lines)"
    puts "  expense policy            : #{stats[:expense_policies]} (#{stats[:expense_policy_rules]} rules)"
    puts "  leave types               : #{stats[:leave_types]} (#{stats[:leave_type_settings]} settings)"
    puts "  leave balances            : #{stats[:leave_balances]}"
    puts "  leave requests            : #{stats[:leave_requests]}"
    puts "  leave approval flows      : #{stats[:leave_flows]} (#{stats[:leave_flow_steps]} step(s))"
    puts "  leave approval decisions  : #{stats[:leave_decisions]}"
    puts "  reporting lines set       : #{stats[:reporting_lines]}"
    puts "  onboarding templates      : #{stats[:onboarding_templates]}"
    puts 'Existing records were left untouched (idempotent; only blank columns are filled).'
  end
end

namespace :redmine do
  namespace :wktime do
    desc 'Seed ERPmine demo data (HR details, org structure, courses, training, onboarding, HR operations and CRM)'
    task sample_data: :environment do
      WktimeSampleData.run
    end
  end
end
