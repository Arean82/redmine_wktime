# Webinar on ERPmine – CRM, November 24th, 2026, 11:30 AM GMT
 
Please click here to register if interested,
[https://us02web.zoom.us/meeting/register/7sTyE2jETw6c_qqEWkbOVA]
 
**Topics**:
-  Leads
-  Accounts
-  Contacts
-  Opportunities
-  Activities
-  Sales Quote
-  Reports
-  Mobile App
-----
# ERPmine

This Plugin has the following modules:

**Time and Expense**
- Submit Time & Expense Sheets
- Approve Time & Expense Sheets
- Print Time & Expense Sheets

**Attendance**
- Clock In / Clock Out
- Check Leave Status
- Leave Request
- Integrate with Attendance / Time clock devices
- Schedule Shifts
- Skills
- Referrals
- User Utilization Report

**PayRoll**
- Setup Payroll data
- Generate/Preview Salary
- Payroll Report
- Pay Slip Report
- Payroll Bank Report

**Billing**
- Setup Billable Projects
- Generate/Unbilled Invoices
- Payments
- Print Invoices
- Project profitability Report

**Accounting**
- Create Ledgers
- Post Financial Transaction
- Balance Sheet Report
- Profit & Loss A/c Report
- Trail Balance Report

**CRM**
- Create Leads, Accounts, Contacts, Opportunity and Activity
- Lead Conversion Report
- Sales Activity Report

**Purchasing**
- Create RFQ, Quote, Purchase Order,
- Create Supplier Invoice and Supplier Payments
- Purchasing cycle Report

**Inventory**
- Create Product, Items, Receipts, Assets and Depreciation
- Log Material and Asset Entries
- Stock and Asset Report

**Survey**
- Create Project, Account, Contact, User and General survey
- Recursive survey
- Survey Responses
- Survey Result

**Dashboards**
- Clock in users
- Expense for issues
- Lead generation vs conversion
- Invoice vs Payment
- Assets
- Profit and loss

For more information on features, please refer to the user guide

(https://erpmine.org/attachments/download/223/ERPmine-User-Guide_v4.7.pdf)
## Installation

- Unpack the zip file to the plugins folder of Redmine.

- Run the following command to install the rufus-scheduler gem
  ```sh
  bundle install
  ```

- Run the following command for db migration
  ```sh
  bundle exec rake redmine:plugins:migrate NAME=redmine_wktime RAILS_ENV=production
  ```

- Run the following command to load default data
  ```sh
  bundle exec rake erpmine:load_default_data RAILS_ENV=production
  ```

- Please make sure public/plugin_asset/redmine_wktime has proper access.

- For rufus-scheduler to work, the rails application should be up all the time.
  If an apache passenger module is used then make sure the following settings are made
    1. PassengerMinInstances 1
    2. RailsAppSpawnerIdleTime 0
    3. PassengerPreStart https://rails-app-url/

## Uninstallation

- When uninstalling the plugin, be sure to remove the db changes by running
  ```sh
  bundle exec rake redmine:plugins:migrate NAME=redmine_wktime VERSION=0 RAILS_ENV=production
  ```

## Compatibility Matrix

| **Redmine** | **ERPmine** |
|-------------|-------------|
| 7.0.0 | 5.0, 5.1, 5.1.1, 5.1.2 |
| 6.1.x | 4.9.1, 4.9.2, 4.9.3, 4.9.4 |
| 6.0.x | 4.8, 4.8.1, 4.8.2, 4.8.3, 4.8.4, 4.8.5, 4.9 |
| 5.1.x | 4.7.1, 4.7.2, 4.7.3, 4.7.4, 4.7.5, 4.7.6 |
| 5.0.x | 4.5.2, 4.6, 4.7 |
| 4.2.0 | 4.2.1, 4.3, 4.3.1, 4.4, 4.4.1, 4.5, 4.5.1 |
| 4.1.1 | 4.0.2, 4.0.3, 4.0.4, 4.1, 4.1.1, 4.2 |
| 4.1.0 | 3.9.1, 3.9.2, 3.9.3, 4.0 |
| 4.0.x | 3.4, 3.5, 3.6, 3.7, 3.8, 3.9 |
| 3.4.x | 2.9, 3.0, 3.1, 3.2, 3.3 |

## Release Notes for v5.1.2

- **Features**
  ```text
  - Added material bulk entry feature in new log page.
  - Added ERPmine MCP tools.
  ```
- **Bug fixes**
  ```text
  - Moved Devices tab to HR module.
  ```

## Patch Notes — 2026-12-21

Run the plugin migrations after updating:

```sh
bundle exec rake redmine:plugins:migrate NAME=redmine_wktime RAILS_ENV=production
```

Closing the scrap parity gaps that the full scan of the 982 scraped pages listed:

- **Access — including subdepartments:** `wk_hr_role_assignments.include_subdepartments` with the *including subdepartments* checkbox on a department grant (`POST /wkaccess/assignments`); `WkHrRoleAssignment#department_id_list` returns the granted department and its subdepartments, and the scope column says so.
- **Announcements — acknowledge again:** the edit form carries *Ask everyone to acknowledge again* (`reacknowledge=1`, `POST /wkannouncement/:id`). It moves the announcement to its next version (`wk_announcement_acknowledgements.version`); earlier acknowledgements stay in the history but no longer count in the acknowledgement status.
- **Attendance policy — timesheet period:** the form field is posted as `policy[period_kind]` (the stored column is `wk_attendance_policies.timesheet_period`; the old name is still accepted).
- **Attendance requests — back to the list you came from:** the *Withdraw* button carries `return_to=requests` and `view`, so withdrawing from the team view returns there.
- **Leave — first day portion:** `wk_leave_reqs.start_portion` with the *First day* select (full day / morning / afternoon) beside the existing *Last day* portion. `WkLeaveRule.request_days` takes half a day off for an afternoon first day and for a midday last day, and a single day with a portion is a half day; the request page lists the day rows with the half days marked.
- **Expense claims — payments and cancellation:** `wk_expense_payments` (amount, paid on, method, reference, idempotency key) and `POST /wkexpenseadmin/claims/:id/payments` (*Record payment*) with totals `paid_total`/`outstanding` and the statuses **Partly paid** and **Cancelled**; the idempotency key makes a double submit record one payment. `POST /wkexpenseadmin/claims/:id/cancel` keeps the reason (`wk_expense_reports.cancel_reason`, `cancelled_at`) and refuses a claim that already has a payment.
- **Onboarding — template items and anchor date:** template task rows use the scrap's `item[...]` names: `item_kind` (task, asset return, access revocation, probation review), `assignee_rule` (HR role covering the employee, line manager, the employee, department head, specific user), `assignee_role_id`, `assignee_user_id`, `due_offset_days` (negative allowed) and `description`; the task owner on the checklist is resolved from the rule. A checklist is started with `anchor_date` (`POST /wkonboarding/checklists`; `reference_date` is still accepted).
- **Payroll — period and run workflow:** a period is created from *Any day in the period* (`period_date`, `POST /wkpayrolladmin/periods` with `group_id`): the name and the dates follow the group's pay frequency (`WkPayrollGroup#period_bounds_for`); `POST /wkpayrolladmin/periods/:id/reopen` (*Reopen period*, reason kept in the audit trail, `WkPayrollPeriod` statuses `open`/`locked`/`closed`/`exported`), `POST /wkpayrolladmin/periods/:id/runs` (*Calculate payroll*), `POST /wkpayrolladmin/periods/:id/export` (*Create export*: CSV, JSON or mapped CSV, kept in `wk_payroll_exports` and listed on the period page), `POST /wkpayrolladmin/runs/:id/verify` (*Mark as verified* — `verified_at`/`verified_by_user_id`, run status `verified`), `POST /wkpayrolladmin/runs/:id/cancel` (*Cancel this run* with a reason), `POST /wkpayrolladmin/runs/:id/adjustments` (*Add adjustment*: a manual payslip line for one employee that survives a recalculation), `POST /wkpayrolladmin/runs/:id/retro` (*Calculate retroactive differences* from a date: earlier finalized periods are recalculated and the difference is added to the run) and `POST /wkpayrolladmin/runs/:id/reproduce` (*Check reproducibility*: recalculates every payslip without saving it and names any whose net no longer matches).
- **Payslip templates:** `POST /wkpayrolladmin/templates/:id/draft` (*Save as new version*) copies a published template into a new draft row (`published_version` 0, inactive) so issued payslips keep their version.
- **Payslip template sections:** `wk_payslip_templates.sections` / `section_order` with the *Sections* checkbox list on the template page (company, employee, statutory, period, earnings, deductions, totals, employer contributions, year-to-date, days and hours, payment details, custom fields, footer note; `WkPayslipTemplate::SECTIONS`); the new-template form's *Start from* select posts `template[copy_from_version_id]` (the old name is still accepted).
- **Payslip country settings:** `required_employee_fields`, `required_employer_fields` and `statutory_fields` on `wk_payslip_countries` with the matching checkbox groups and text area on the country form.
- **Payroll inputs filter:** the *Source* select of the payroll inputs posts `provider` (the stored filter stays `params[:source]`; both are read).
- **Payroll code mappings:** the mapping form posts `mapping[internal_code]`, `mapping[external_code]` and `mapping[excluded]` (mapped to `redmine_code`, `event_code`, `leave_out`; the old names are still accepted).
- **Holidays:** `GET /wkholidayadmin/export.csv` (calendar, year and status filter — the export form on the import page now downloads instead of re-rendering the page) and `POST /wkholidayadmin/holidays/:id/publish` (*Submit for approval*: publishes now, or schedules for the given publish time).
- **Performance reviews:** `POST /wkperformance/reviews/:id/add_attachment` (*Supporting files* card, stored as a Redmine attachment on the review, download at `GET /wkperformance/reviews/:id/attachments/:attachment_id`) and `PATCH /wkperformance/reviews/:id/self` (the employee's self-assessment answers, without submitting the review).
- **Training sessions and completions:** the session form posts `training_session[starts_at|ends_at|location_name|online_url|trainer_name|capacity|enrollment_deadline|trainer_user_id|notes]` (the old flat names are still accepted). The completion form posts the employee (`employee_id`; recording for someone else needs `A_EMP`) and submits to `completion_save` — it was posting to `update_assignment`, which has no record to update from that form and always answered 403.
- **Recruitment:** the requisition form posts `requisition[target_on]` (stored in `target_start`).
- **Employee page — assets:** an *Assets* card on `wkuser#show` with the assigned assets and *Assign an asset* (`asset[name]`, `asset[tag]`, `asset[serial_number]`, `asset[assigned_on]` → `POST /wkuser/:id/assets`; `wk_employee_assets.tag`).
- **Fresh install of the migrations:** `007_create_wk_crm.rb` inserted its CRM enumeration seed rows through the model, which now validates `kind` — a column added by a later migration — so migrating a database from scratch stopped there with `undefined method 'kind' for WkCrmEnumeration`. The seed rows are now written with `save(:validate => false)`.
- **Demo seeder message:** when tables are missing, `redmine:wktime:sample_data` now names the database it checked and prints the environment on the migrate command (`in the development database. Run: RAILS_ENV=development bundle exec rake …`), instead of a bare command that defaults to development.
- **Dashboard widget table heads:** the 38 hardcoded English column headings in the 28 dashboard widget partials (`app/views/wkdashboard/widgets/*.erb`) now come from locale keys (`label_wk_widget_col_*`), so no English literal is left in those views. Verified: `markup_hygiene_test` + `dashboard_widgets_test` (21 runs / 939 assertions / 0 failures).
- **Payslip country form — checkbox groups:** the three checkbox groups on `/wkpayrolladmin/countries/:id/edit` (*Details shown on the payslip*, *Required employee fields*, *Required employer fields*) render as an auto-filling grid (`.rps-check-grid` in `rhr.css`, `repeat(auto-fill, minmax(220px, 1fr))`, labels `.rps-inline`, one point larger than body text) so the boxes flow into as many rows and columns as the width allows. `test/hr/fixlist_gaps_test.rb` asserts the groups render.
- **Sidebar — Administration section:** the HR sidebar (and the top-layout tab strip) split into the employee entries and a separate *Administration* block (`div.rhr-nav-section#rhr-nav-admin`, `WktimeHrNav.admin_items`) holding the 17 setup pages (Leave setup → Branding). Each of those entries is gated by the permission of its own page (`A_EMP`, `A_ATTEND`, `A_PAYRL`, `M_BILL`), so a user without it neither sees the entry nor opens the page. `GET /wkpayroll` now requires `A_PAYRL` (the check only ran with `generate` before), `GET /wkonboarding/templates` requires `A_EMP`, and `GET /wktraining/admin` answers `403` without `A_EMP` instead of falling back to the employee tab. `test/hr/admin_section_test.rb` covers it.
- **Payslip forms rebuilt to the scrap layout:** the country form (3 fieldsets, 2 grids), payroll group form (3 fieldsets, 4 grids), payslip template page (Design / Sections / Texts), onboarding template form, leave request edit, training session form and access grant form now use the scrap's `rhr-fieldset` + `rhr-fields` grid markup. `test/hr/layout_fieldsets_test.rb` checks all 8 pages in both navigation layouts (left/topped).
- **Payslips page — New payslip dialog:** the inline *New payslip* form is now a `<dialog class="rhr-dialog" id="ps-new-dialog">` opened by the *New payslip* button (`data-wk-action="open-dialog"`, `assets/javascripts/wk_data_actions.js`), so the page keeps the scrap's h1 + tabs + filters + table. The templates list button column is end-aligned and the delete button carries the `:delete` method plus confirmation. The dialog's *Payroll periods* field is a select of the payroll periods (`WkPayrollPeriod`, newest first, the open period preselected, `required`) instead of free text, so a period that does not exist cannot be typed in; *Cancel* is a normal bordered button. `open-dialog`/`close-dialog` in `wk_data_actions.js` run only on real click events: closing a dialog hands focus back to the button that opened it, whose `focusin` used to trigger `open-dialog` again and reopen the dialog immediately, so Cancel looked dead.
- **Payslip API:** `accept_api_auth` on the payslip actions, JSON/XML at
  `GET /wkpayrolladmin/payslips` (list, `payslip[user_id|period_name|status|payroll_run_id]` filters), `GET /wkpayrolladmin/payslips/:id` (payslip with its lines),
  `POST /wkpayrolladmin/payslips` and `PATCH|PUT /wkpayrolladmin/payslips/:id` (`payslip[...]` attributes, `user_id` and `period_name` required on create),
  `DELETE /wkpayrolladmin/payslips/:id`, `POST /wkpayrolladmin/payslips/:id/reissue` (`revision`+1), `POST /wkpayrolladmin/payslips/:id/withdraw` (`reason`), plus
  `POST /wkpayrolladmin/payslips/:id/lines` and `DELETE /wkpayrolladmin/payslip_lines/:id` (totals recalculated from the lines). Requests need an API key
  (`X-Redmine-API-Key`) and `A_EMP`/`A_ATTEND`; without REST API enabled they answer 403. `WkPayslip::STATUSES` now includes `superseded` and `withdrawn`, so withdrawing
  a payslip actually saves. `test/hr/payslip_api_test.rb` covers the full round trip (8 tests).
- **Payslip revisions, references and SHA-256:** `wk_payslips.revision_of_id` and `wk_payslips.sha256` (migration `20261220000041_payslip_revision_chain.rb`). A payslip now gets a reference on save from the legal entity's pattern (`wk_payslip_entities.reference_pattern`, default `{ENTITY}-{YYYY}{MM}-{NUMBER:6}`, numbered per entity and month; `WkPayslip#assign_reference!`) and its SHA-256 (`WkPayslip#content_digest`). *Reissue* (`POST /wkpayrolladmin/payslips/:id/reissue`, API included) creates a **new revision row** with the current data and a `-R{n}` reference, links it to the root payslip (`revision_of_id`) and marks the previous row `superseded` — shown as **Replaced**; *Withdraw* sets the chosen revision to `withdrawn`. The payslip page follows the scrap: a `rhr-split` with the *Details* card (`rps-facts`, reference in `<code>`, status pill in the card head, the SHA-256 of the issued file as `rps-hash`) and the *Revisions* card (`rps-timeline` with reference · generated · status pill, the current revision in bold) carrying *Reissue* and *Withdraw* inside collapsed `<details class="rps-action">` blocks whose reason is a required `textarea` (maxlength 2000, `rhr-required` label, the reissue hint as `rhr-hint`, Withdraw as `rhr-btn--danger` with a confirm). The reason is required server-side too. `redmine:wktime:payslip_references` fills reference and SHA-256 for payslips issued before this change. `test/hr/payslip_page_test.rb` covers the markup, the reference/SHA on save and the required reason.
  A payslip now gets a reference on save from the legal entity's pattern (`wk_payslip_entities.reference_pattern`, default
  `{ENTITY}-{YYYY}{MM}-{NUMBER:6}`, numbered per entity and month; `WkPayslip#assign_reference!`), and its SHA-256 (`WkPayslip#content_digest`).
  `Reissue` (`POST /wkpayrolladmin/payslips/:id/reissue`, API included) now follows the scrap: it creates a **new revision row** with the current data and a
  `-R{n}` reference, links it to the root payslip (`revision_of_id`), and marks the previous row `superseded` — shown as **Replaced**. The payslip page lists the
  whole revision chain (reference · generated · status), shows the status pill and the SHA-256 of the issued file, and carries the reissue hint. `Withdraw`
  sets the chosen revision to `withdrawn`.

## Patch Notes — 2026-12-04

Run the plugin migrations after updating:

```sh
bundle exec rake redmine:plugins:migrate NAME=redmine_wktime RAILS_ENV=production
```

- **Leave status column:** added `wk_leave_reqs.status` (latest `wk_statuses.status`, kept in sync on every status change); existing rows are backfilled by the migration.
- **HR hub:** leave counters now use `WkLeaveReq`/`status`; team list reads `users.parent_id`. Company-wide counts and invoices are limited to `A_EMP`/`M_BILL` users.
- **Employee save:** success/error flash corrected and the edit redirect includes the user id.
- **Profile:** `wkuser/profile` route added; honours `user_id` (viewing others requires `A_EMP`).
- **Employee directory:** paginated; role name displayed correctly; restricted to `A_EMP`.
- **Public invoice:** `public_token` is generated for customer invoices and existing rows are backfilled; `GET /wkinvoice/public/:token` renders without login.
- **Exchange rates:** manual/Auto flag keyed by row (stable across add/delete); update is now `POST`; `sync_rates` requires `M_BILL`.
- **Bulk email:** requires CRM permission (`B_CRM_PRVLG` or `A_CRM_PRVLG`).

Hardening and HR screen cleanup (same wave):

- **Report type allow-list:** `wkreport#index` no longer builds a file path or class name from `params[:report_type]`; `WkReportController.report_module_for(name)` only accepts the report modules that exist under `app/views/wkreport/`, anything else is a 404.
- **Order parent allow-list:** `wkorderentity` only resolves the related record for `WkAccount`, `WkCrmContact` and `WkLead` (`order_parent_record`) instead of constantizing `params[:related_to]` / `parent_type`.
- **Filter sessions quoted in SQL:** stored filter values (location, status, employee, project, department ...) are quoted through `WkBaseController#sql_literal` (plus `sanitize_sql_like` for `LIKE` patterns) in the attendance, payroll, asset depreciation, contract, delivery, order entity, payment entity, product item and account-project queries, so a filter value cannot change the statement.
- **Survey type validation:** `WkSurvey` accepts only the `survey_for_type` values it renders for.
- **Legacy HR list pages on the rhr design:** `/wkattendance` (list + clock index), `/wkscheduling`, `/wkskill`, `/wkreferrals` and `/wkdevices` now use the `rhr-topbar` / `rhr-card` / `rhr-filters` / `rhr-table` markup (scoped `<th scope="col">` headers) instead of the old `<fieldset>` + `table.list` layout.
- **Markup hygiene:** every `<th>` in the plugin's views carries `scope="col"` or `scope="row"`, and no view emits an inline `on*` attribute — the 71 literal handlers and the 217 Ruby-hash handlers carry `data-wk-action` (with `data-wk-*` arguments) instead and are dispatched by the one delegated listener in `assets/javascripts/wk_data_actions.js`, included from `wkbase/_base_header.html.erb`. `test/hr/markup_hygiene_test.rb` fails on an unscoped header, an inline handler, or a `data-wk-action` that has no handler.
- **Public holidays:** the duplicate legacy filter block is merged into the single `rhr-filters` form (location, month, year, calendar, category, country, region, department, employee, search, Apply, Clear), the previous/next month links live on the month card, and the editable holiday table uses `rhr-table` with scoped headers.
- **One header band height:** Redmine pads `#header` by 2rem at the bottom only when the module tab
  strip is shown in it; the strip is hidden on the ERPmine pages (the sidebar is their navigation).
  `wk-modern.css` now reserves the same padding for the pages without the strip, so the band is the
  same height on every page at desktop widths (measured 90px on both kinds with the browser). The
  rule is limited to `min-width: 900px`: below that Redmine's mobile header is a fixed 64px bar with
  its own layout, and the padding would squeeze the widgets the header carries there.
- **Workload detail:** `GET /wkworkforce/workload/:id` no longer calls `Issue#remaining_hours` (not present on this Redmine); the overdue list shows the same remaining figure the rest of the page computes (`estimated_hours - spent_hours`, or Redmine's value when a plugin provides it).

Completing the "Added Enterprise Enhancements" items that were previously schema-only shells:

- **CRM Contact / CRM Company on issues:** `WkIssue` now has `crm_contact` / `crm_account` associations and `contact_id` / `account_id` are permitted; values render on the issue detail page.
- **Custom fields:** `WkInvoice`, `WkCrmContact` and `WkOpportunity` are now `acts_as_customizable`; `WkExpenseCustomField` values are included for expense entries. A shared form partial (`wkbase/_custom_field_values`) renders them on the invoice, contact and opportunity forms and their values are saved.
- **Recurring invoices:** `is_recurring` / `recurrence_interval` are editable on customer invoices; `WkInvoice#build_recurring_copy` and `WkInvoice#next_recurrence_date` are available. Generate due invoices with:
  ```sh
  bundle exec rake redmine:wktime:generate_recurring_invoices RAILS_ENV=production
  ```
- **Project recurring budget:** `recurring_budget` and `budget_alert_percent` are now saved via `WkProject` safe attributes; `WkProject#budget_alert_reached?` compares this month's expenses + customer invoices against the threshold.
- **Locked contracts:** `is_locked` is editable by `M_BILL` users and a locked contract rejects edits to its project/parent/dates (`error_wk_contract_locked`).
- **Invoice template:** `WkInvoice#render_template` replaces `{{invoice_number}}`, `{{client_name}}`, `{{total_amount}}`, `{{currency}}`, `{{due_date}}`, `{{invoice_date}}`, `{{status}}` (deterministic string replacement, no regex) and is used by the public invoice page.
- **Invoice calendar:** server-side month view at `GET /wkinvoice/calendar` (`wkinvoice#calendar`).
- **Kanban / CSV / vCard are server-side:** CSV uses the existing `format.csv` responses; contacts export as a real `.vcf` via `GET /wkcrmcontact/vcard`; opportunities render a real Kanban board via `GET /wkopportunity?view=kanban` using the same filtered query. The old DOM-scraping buttons were removed.
- **SSRF protection:** all outbound HTTP (exchange-rate providers and the CRM webhook) goes through `WkSafeHttp`, which allows only `http`/`https` to public addresses and blocks loopback, private, link-local, CGNAT and metadata ranges, credentials in URLs, and well-known service ports.

### HR module — real data pages (replaces earlier placeholder screens)

Run the plugin migrations to create the new tables/columns:

```sh
bundle exec rake redmine:plugins:migrate NAME=redmine_wktime RAILS_ENV=production
```

- **Organization** (`GET /wkuser/organization`, `A_EMP`): manage Departments (`DP`), Positions (`PS`), Job Grades (`JG`) and Cost Centers (`CC`) with inline create/update/delete; Locations and Skills show live data. Deleting an org unit that is assigned to employees is blocked. Employees are assigned position/job grade/cost center on the employee form (`wk_users.position_id`, `job_grade_id`, `cost_center_id`).
- **Org Chart** (`GET /wkuser/org_chart`, `A_EMP`): full recursive hierarchy from `users.parent_id` (previously two levels only), showing each person's role and department.
- **Training & Certifications** (`GET /wktraining`, five tabs: My training · Course catalogue · Team training · Compliance · Mandatory training): everything is backed by `wk_trainings`, `wk_training_sessions`, `wk_training_session_attendees`, `wk_training_assignments` and `wk_training_requirement_rules`. The catalogue filters by search / category / delivery and can show archived courses; a course page shows its upcoming sessions and an *About this course* block (code, delivery, duration, validity, enrolment approval). `A_EMP` users create and edit courses (`/wktraining/catalog/new`, `/wktraining/catalog/:id/edit`, incl. prerequisites, cost per participant, currency) and archive them, book sessions (`/wktraining/catalog/:id/sessions/new`, `/wktraining/sessions/:id/edit`: starts, ends, location, online link, trainer user or external trainer, seats, enrolment deadline, notes), open a session (`/wktraining/sessions/:id`: attendance, result, score, completed on, certificate per attendee; *Cancel session* / *Mark session as held*), and define mandatory-training rules (`/wktraining/admin/requirements/new`: due, days after hire, due date, repeat when the certification expires, department *including subdepartments*, position, location, employment type). Every employee can record a completion at `/wktraining/completions/new` (course, completed on, expires on, provider, score, certificate, notes) and sees their own assignments and tabs; the team tab lists direct reports with their mandatory-training status and `/wktraining/employees/:id` shows one employee's mandatory / upcoming / completed training.
- **Onboarding** (`GET /wkonboarding`): per-employee checklist backed by `wk_onboarding_tasks` with progress bar, add/complete/delete, and "generate from template" driven by the configurable `wktime_onboarding_template` setting (Attendance settings tab). Each task on `/wkonboarding/checklists/:id` carries a comment, a *Reason for skipping* and *Done* / *Skip* buttons (`wk_onboarding_tasks.comment`, `skip_reason`). A checklist can be started from a template at `/wkonboarding/checklists/new` (template, employee, reference date) and templates are managed at `/wkonboarding/templates` (new / edit: name, type, active, description, departments, locations, employment type, and per-task title, type, assigned to, role, Redmine login, due days after the reference date, description). Employees can complete their own tasks; `A_EMP` users manage any employee's checklist and the templates.
- **Search safety:** employee and scheduling name searches now use bound parameters, so an apostrophe (e.g. `O'Brien`) no longer errors and input cannot alter the SQL. The exchange-rate editor tolerates missing form parameters instead of raising.
- **AI Integration** (Settings → *AI Integration*): two ways in, neither naming an AI plugin. **Global** is the shared AI of the installation — an MCP endpoint whose `ai_chat` tool is called over JSON-RPC 2.0 (`tools/call`, `Authorization: Bearer`), set as `wktime_ai_mcp_url` + `wktime_ai_mcp_token`; the endpoint holds the model, the provider and the key. **Local** is ERPmine's own OpenAI-compatible endpoint — `wktime_ai_url` (`/chat/completions` is appended), `wktime_ai_model` and an optional `wktime_ai_api_key` that is stored encrypted (MessageEncryptor on `secret_key_base`, never echoed back into the form; leaving the field blank keeps the stored key, *Remove the stored key* clears it), for installs with no shared AI — loopback endpoints such as Ollama or LM Studio are allowed. The provider choice is **Auto** (global when configured, else local), **Global**, **Local** or **Disabled**; the table reports per way in whether the address, the token/key and the model are set, and **Verify Connection** performs a real round-trip reporting the reply, model, latency and any error verbatim (non-2xx, a JSON-RPC error object, `isError`, an empty answer or a timeout each surface their own message). The daily log records which way was used (`ai_provider`). The reverse direction is a Redmine hook (`:ai_context`), so an AI plugin pulls ERPmine context without being named in ERPmine. A separate read-only MCP panel reports whether `redmine_mcp` is installed and how many ERPmine endpoints are registered (156); MCP is a tool protocol, not an AI provider, so it cannot be verified here. **Import MCP configuration** takes the `<sensei-mcp version="1">` document the AI plugin exports: Preview shows what would be stored (endpoint, authentication kind, timeout, declared tools, model — the secret only as its length) and Apply saves it, setting the provider to *Global*. Both auth kinds of the document are understood: an API key, or an OAuth client (`client-id`, `client-secret`, `token-url`) exchanged at the token address and cached until shortly before `expires-in`, re-requested once on a 401. Secrets are encrypted on the way in, and a DOCTYPE in the document is refused (strict parse, no network).
- **AI access (MCP)** — the universal endpoint, same pattern as the Agile Redmine plugin: any MCP client (an AI plugin, a desktop assistant, a script) connects to `POST /wk_mcp` with `Authorization: Bearer <token>`. Enable it in Settings → *AI Integration* → *AI access (MCP)*; the token is generated on the first save and *Generate new token* (`POST /wk_mcp/token`, admin only) replaces it. The endpoint speaks JSON-RPC 2.0 (`initialize`, `ping`, `tools/list`, `tools/call`, batch, notifications) and exposes only read-only tools: `erpmine_dashboard_metrics`, `erpmine_employees`, `erpmine_leave_requests`, `erpmine_attendance`, `erpmine_timesheets`, `erpmine_expense_reports`, `erpmine_payroll_summary`, `erpmine_recruitment_pipeline`, `erpmine_performance_reviews`, `erpmine_training_compliance`, `erpmine_public_holidays`, `erpmine_crm_pipeline`. Nothing through the endpoint writes. Off means `403`, a missing or wrong token `401`, a GET `405`. If the AI endpoint is not configured or the call fails, the daily log still saves the raw activity (no AI summary) and records no provider/model.
- **Logout Configuration** (Settings → *Logout Configuration*): admin controls the logout prompt, the login gate, and the **questionnaire** (`wktime_logout_questions`, one question per line, append `|optional` to make a question non-mandatory; blank falls back to three defaults). On logout the user sees the activity Redmine already recorded for the day, then answers the questions.
- **Daily Work Log** (`GET /wkdailylog`): the optional logout prompt and the optional login gate are backed by `wk_daily_logs`. The gate checks only the **previous working day** (weekends and configured public holidays are skipped, days before the account was created are ignored) and treats a *missing* row the same as a skipped one, so it cannot be bypassed by closing the browser. It intercepts **full-page HTML GET navigation only** — POSTs, XHR, JSON, CSV, PDF and attachment downloads are never redirected. The lookup is memoised per request, uses the user's own timezone for "today", and visiting `/wkdailylog/pending` with nothing outstanding redirects home instead of showing a misleading page. Each answer is stored in `wk_daily_log_answers` with a snapshot of the question text (so editing the questionnaire later never rewrites history), and the objective record is kept in `wk_daily_logs.compiled_raw` alongside the AI-formatted `compiled_summary` for audit.
- **Old URLs kept working:** `GET /wkuser/training` and `GET /wkuser/onboarding` serve the real pages directly (same controllers as `/wktraining` and `/wkonboarding`), so existing bookmarks and links do not break and nothing 404s.

### HR rebuild (waves 1-5 and follow-up phases)

The HR side of the plugin was rebuilt on the ERPmine conventions (permission gates, `wk_*` tables, `wk-modern` UI kit). New tables are created by the migrations `20261208000002` ... `20261218000001`.

| Area | Screens / entry points | Notes |
|---|---|---|
| Leave | `GET /wkleaverequest` (detail, cancel with reason, `my_leave`, `calendar`, `approvals`, `delegations`), `GET /wkleaveadmin` (types, policies, flows, calendars, ledger, balance detail, accruals) | Approval flow engine `WkLeaveApprovalEngine` (multi-step, `any`/`all` decision rule, self-approval block, escalation mail), ledger entries + accrual generator, half-day requests, sensitive reason masking. Day maths in `WkLeaveRule` skips weekends, public holidays, the employee's own working week (`wk_employee_work_calendars`), optional holidays not selected (`wk_holiday_selections`), and honours per-employee overrides (`wk_holiday_overrides`) and holiday calendar assignments (`wk_holiday_assignments`). |
| Attendance | `GET /wkattendanceadmin` (policies, corrections, team), `GET /wkmyattendance` (own punches, correction requests) | `wk_attendance_policies` are resolved per employee location: grace minutes feed the late-arrival row of the `attendance_exceptions` report, `auto_close_hours` is applied by `rake wktime:close_open_attendance`; both are edited on the policy form (`/wkattendanceadmin/policies/new` · `/:id/edit`). |
| Payroll | `GET /wkpayrolladmin` (groups, identifiers, periods, runs, payslips, payslip detail, templates, countries, rule packs, assignments), `GET /wkmypayslip` | `WkPayrollCalculator` builds payslip lines: employees come from `wk_payroll_assignments`, components from the payroll group's **rule pack** (`wk_payroll_rule_packs` / `wk_payroll_rule_lines`) or, when no pack exists, from the employee's compensation structure. The synthetic `BASE` line is only added on the rule-pack path: a structure lists the whole package (its own basic earning included), so adding the base on top of it doubled the basic — the structure path now pays the structure's lines and uses the revision base only as the reference for percent components and the unpaid-leave day rate. Unpaid leave (`wk_leave_type_settings.is_paid = false`) is deducted as *base / working days of the period*. Country tax comes from `wk_payslip_countries` (resolved through `wk_payroll_groups.country_code`): **progressive bands** in `wk_payslip_tax_brackets` when configured, otherwise the flat `tax_rate`, always after deducting `tax_allowance`. Payslip totals are the sum of the payslip lines (`WkPayslip#recalculate_totals!`), so **manual lines** added on the payslip detail survive a recalculation. Payslips download as PDF (`ITCPDF`) or text, and employees see their own payslips in *My payslips*. |
| Training | `GET /wktraining` (courses, assignments, sessions, session attendees, completions, mandatory training rules) | `wk_training_session_attendees` is the roster (capacity enforced); `wk_training_requirement_rules` make a course required for matching employees in the `training_compliance` report. |
| Onboarding / documents / assets | `GET /wkonboarding`, `GET /wkhrdocument` (upload + versions + download), `GET /wkemployeeasset` | Documents store a Redmine attachment plus a `wk_hr_document_versions` row per upload. `GET /wkhrdocument/:id` is the document page: *Document details* (employee, category, status, confidentiality, visible to the employee, issued on, expires on, file with size, employee must acknowledge), an *Edit details* form, *Upload a new version* and the *Versions* timeline. Document categories are managed at `/wkhrdocument/categories` (list with actions) and `/wkhrdocument/categories/new` · `/:id/edit` (name, code, default confidentiality, default validity (months), sort order, status Active/Archived, visible to the employee, retention note). |
| Holidays | `GET /wpublicholiday` (optional flag), `GET /wkholidayadmin` (assignments, overrides, selections, employee working weeks), `GET /wkleaveadmin/calendars`, `GET /wkholidayadmin/occurrences/:id` (one holiday's occurrence: date for the year, repeat rule, calendars of the year, whom it applies to) | `wk_public_holidays.is_optional` marks optional holidays. |
| Announcements | `GET /wkannouncement` (inbox, manage, drafts, acknowledgements with timestamps) | Audience resolution by department/location/project/group/manager, optional e-mail, ack tracking. The form is split into the scrap sections *Announcement* / *Audience* / *Publication* (audience kind, department, location, projects, group, teams of; publish now or scheduled, expiry, acknowledgement, e-mail) with the *Archive* section on edit. The status page (`/wkannouncement/:id/status`) lists who has seen each announcement (Employee / Department / Status) and `/wkannouncement/status` lists all of them. |
| Expenses | `GET /wkexpenseadmin` (categories, policies, claims, claim lines, advances, finance) | A claim total is the sum of its `wk_expense_claim_lines`; a claim booked against an advance settles it on approval. `wk_expense_policies` resolve by scope (`global`/`department`/`location`/`job_grade`/`employee`), priority and effective dates; `block_duplicates` refuses a second claim with the same title for the same employee. |
| Performance | `GET /wkperformance` (cycles, reviews, goals, templates, plans, recommendations) | Review score = weighted average of the answers normalised to 0-100 by `max_rating` (`wk_performance_reviews.score`): numeric answers count at face value, a `yes_no` answer counts as the top of the scale for yes and zero for no, free text is not scored; templates decide which review kinds are spawned (`include_self` / `include_manager` / `include_peers`); a parent goal takes the **weighted** average of its children progress (weighted by `weightage`, plain average when none is set), capped at 100. **Review cycle page** (`/wkperformance/cycles/:id`): the *Review cycle* dl (Cycle type, Period, Workflow, Scoring, Template, Self-assessment due, Manager assessment due, Calibration due, Participants), the reviews table, the *Add a participant* form, *Complete and share* and *Cancel cycle*; the cycle form (`cycles/new`, `cycles/:id/edit`) has the Review cycle / Deadlines / Workflow / Scoring / 360-degree feedback / Participants fieldsets (`wk_performance_cycles`: description, template, kind quarterly / half_yearly / annual / custom, five due dates, department head review, final approval, goal and competency weights, score cap and rounding, feedback relations / anonymity / minimum responses, department and location participants, hired before). **Goal page** (`/wkperformance/goals/:id`): *Goal* (Employee, Type, Period, Measured by, Target value / Actual value, Weightage) and *Check-ins* (Progress (%), Status on track / at risk / off track / done / cancelled, Note, *Add check-in*); the goal form carries Type, Department (department goals), Start and End and the scraped measurement options (`progress`, `number`, `percentage`, `currency`, `yes_no`); the goals list shows the *Team goals* section. **Improvement plans** (`/wkperformance/plans/new`, `:id/edit`, `:id`): Manager, Reason, Start, End and two objective rows (Success criteria, Milestone date — `wk_performance_plan_objectives`); the plan page lists the objectives with their status (open / met / not met), the review dates (`wk_performance_plan_checkpoints`) with *Add review date*, and the actions *Extend plan*, *Close plan* (outcome successful / extended / unsuccessful) and *Cancel plan*. **Templates**: the list has an *Actions* head and *Add standard competency form* (creates the *Competency assessment* template with four competency questions); each question row of the form carries a *Remove* checkbox. **Review page** (`/wkperformance/reviews/:id`): Review steps, Employee / Reviewer / Period / Self-assessment due / Manager assessment due, *Self-assessment* (answers, rating, assessment fields), *Goals of the review period*, *Ask colleagues for feedback* (Colleague, Relation, *Ask for feedback*) and *Review actions* (Reviewer, *Save* — reassigns the reviewer). |
| Recruitment | `GET /wkrecruitment` (requisitions, candidates, applications, stages, interviews, approvals, job board) | `allow_internal_applications` / `allow_referrals` gate `application_add`; `approval_rule` `any`/`all` decides when a requisition opens; candidates carry a CV attachment; `/wkrecruitment/board` is the internal job board. Interviews are real rows in `wk_recruitment_interviews` (application, `scheduled_at`, `duration_minutes`, mode `video`/`phone`/`onsite`, room or link, interviewer, status `scheduled`/`completed`/`cancelled`/`no_show`, notes) booked on `GET /wkrecruitment/interviews` (`POST /wkrecruitment/interviews[/:id]`, `POST /wkrecruitment/interviews/:id/delete`, `A_EMP` to change); the recruitment hub and the dashboard *Upcoming interviews* card read the scheduled interviews still ahead of now, not the applications parked in an interview stage. |
| Compensation | `GET /wkcompensation` (components, structures, employees, revisions) | `WkCompensationComponent#amount_for` computes fixed / percent (of base, gross or another component) / formula (safe arithmetic evaluator, no `eval`) amounts with input codes, FTE proration and rounding; the employee page shows a pay preview; an approved revision can be applied to `wk_salaries`. |
| Expenses | `GET /wkexpense` (overview), `GET /wkexpenseadmin` (Expense setup), `/wkexpenseadmin/claims`, `/wkexpenseadmin/advances`, `/wkexpenseadmin/finance` | The five expense tabs sit on every expense page. Setup shows the categories table (code, name, type, ledger account, receipt required above, status), the policies list, the exchange rates to EUR (`wk_expense_rates`, `WkExpenseRate.rate_for` / `to_eur`, form + list + delete) and the approval chain. A policy is edited at `/wkexpenseadmin/config/policies/new|:id/edit` with its fields (scope, sub-departments, allowed currencies, mileage rate and unit, duplicates) and its *Limits and rates* grid (`wk_expense_policy_rules`: per item / day / month, receipt above, per-diem rate and country, enforcement); `WkExpenseClaimLine#policy_finding` reads the matching rule. The claim page (`/wkexpenseadmin/claims/:id`) has the *Summary* (employee, total, paid, revision, submitted), *Approval and history*, the items table with amounts in EUR and policy findings, and the payments. Claims list filters by Show / Status / Search. Categories, claims and advances have their own new/edit pages. |
| Leave | `GET /wkleaverequest` (my leave, request, approvals, delegations, calendar), `GET /wkleaveadmin` (types, policies, flows, calendars, balances) | My leave shows the balance cards (Entitled / Used / Pending / days available) and the request table; the balance ledger page (`/wkleaveadmin/balances/:id`) has the summary dl and the ledger (date, type, days, note, by). Leave policies are edited with proration, leave year start, carried-days expiry, negative balances and limit, locations and departments; flows with the purpose, leave types, minimum days, self-approval and a step grid (approver, decision, escalate-to, escalation role and user); calendars at `/wkleaveadmin/calendars/:id` (name, hours per day, working days, status, locations). The leave request form has First day / Last day with their portions (`wk_leave_reqs.end_portion`), Reason, a *Calculate days* button (`assets/javascripts/leaverequest.js`) and *Submit request*; delegations are split into *Delegate my approvals*, *Delegated by me* and *Delegated to me*; the calendar matrix uses row headers. |
| Workforce | `GET /wkworkforce` (allocations, availability, planning, conflicts, departments, projects, recommend, settings, timesheets) | The workforce tables carry the record as their row header (`<th scope="row">`): employee (+ department) on availability / timesheets / heatmaps / workforce reports, department (or month) on the departments comparison, utilization and monthly-trend tables, project on the workload table. Timesheets renders *Employees exceeding planned hours*, *Employees with low logged hours* (Employee / Allocated (h) / Logged (h), defaults 120 % / 60 %) and *Projects with insufficient logged time* (Project / Planned (h) / Actual (h), planned allocation based) as tables; the allocation row's remove button reads `Remove · <project> · <employee>`. The department utilization report groups by the department chain (`WkHrReport.dept_path`, `Northwind Labs › Engineering › Platform`).  `wktime_workforce_settings` drive the availability flags, overallocation tolerance, conflict lookahead, allocation membership and max-length guards, conflict mail, the `wf_*` reports and the *Recommend* weights. Conflict detectors cover **overallocation, leave conflict, milestone, low-logged, unallocated, over-hours and planner overbooking**; *Recommend* scores availability, position and recorded skills with configurable weights (default 40 / 40 / 20). |
| Qualifications / changes | `GET /wkqualifications`, `GET /wkemploymentchanges` | `wk_employee_qualifications`; `wk_employment_changes` is written by the `employment_changes` import (one row per changed field) and read by the report. |
| Resource planner | `GET /wkplanner` (day/week/month grid, bookings), `GET /wkplanner/capacity`, `/wkplanner/forecast`, `/wkplanner/balancing`, `/wkplanner/dashboard` | `WkPlannerCapacity` merges five booking sources (manual `wk_resource_bookings`, approved leave, public holidays, training sessions, `wk_workforce_allocations`) against the employee working calendar; day capacity is `hours_per_day × fte`, zero on non-working days and public holidays, and workload bands are Free ≤ 25 %, Light ≤ 50 %, Busy ≤ 80 %, Full ≤ 100 %, Overbooked above. A booking that overlaps another booking or pushes a day over capacity is shown back with the conflict list and an *Override and save* button. Balancing is advisory: each suggestion is a reassign to a colleague with room or a delay to the next free day, applied only to persisted bookings, and the target day is re-checked on apply (someone who filled up since the page loaded is refused with a message). The planner chrome follows the Resource Planner instance of the scrap: a **section nav** (Resource Planner · Capacity Planning · Leave · Dashboard, `wkplanner/_section_nav.html.erb`) and, on the three capacity screens, a second strip (Capacity Planning · Forecast · Balancing, `wkplanner/_capacity_tabs.html.erb`); the planned page titles follow the scrap: `Capacity Planning · <from> – <to>`, `Forecast · Forecast from <date>`, `Balancing · <from> – <to>`, `Dashboard`, `Leave`, `Leave Approvals`, `Request Leave` as `<h2>` titles after the nav (the planner index has no page title, as in the scrap), and the filter bar is ordered Project · Group · User · Start date · Due date (Forecast from on the forecast screen; the dashboard carries Project · Group · Start date · Due date) with `all` as the blank option. The planner index carries a *New Booking* button to the booking form and `start`/`due` date filters that clip the entries shown. The capacity legend uses the scrap wording (Available <50 % · Busy 50-80 % · Near capacity 80-100 % · Overbooked >100 %) and its rows are headed *User*; the balancing table head is rendered even when there is no suggestion. The planner URLs are `/planner`, `/planner/capacity|forecast|balancing|dashboards`, `/planner/leave`, `/planner/leave/approvals`, `/planner/leave/new` (the leave screens served by `WkplannerController#leave*`), plus `/wkplanner/dashboards`. The planner is gated by its own privilege `A_PLANNER` (*Admin Resource Planner Privilege*); `A_EMP`, `A_ATTEND` and `V_REPORT` still open it so existing installations keep working. Dashboard widgets are stored per user in `wk_planner_dashboard_widgets` (8 defaults, 3 optional) and the last widget cannot be removed. Daily booked hours are aggregated in a single pass over the entries (`daily_hours`), so the trend, heatmap and summary widgets do not rescan the entry list per employee and day, and the dashboard computes the shared summary once. The trend bars are labelled with their real first and last day when the range clips a week. The *Expiring Allocations* lookahead is the workforce setting `wf_expiring_allocation_days` (default 30). Every planner screen answers `GET .../…​.csv` as well (Redmine's standard export format, via `csv_export`); the scrap pages carry no Export button, so none is rendered. The planner also answers JSON (`WkplannerController` declares `accept_api_auth`, API key via `X-Redmine-API-Key`): `GET /wkplanner.json` (range, users, entries, per-employee-per-day `grid` with capacity/booked/band/chips), `GET /wkplanner/capacity.json` (summary + rows), `/wkplanner/forecast.json` (windows, months, monthly, shortage_days), `/wkplanner/balancing.json` (suggestions), `/wkplanner/dashboard.json` (widget keys + data), `POST /wkplanner/bookings.json` (201, 409 with the conflict list unless `override_conflict=1`, 422 with the booking errors), `DELETE /wkplanner/bookings/:id.json`, and the planner leave calls `GET /planner/leave.json`, `GET /planner/leave/approvals.json`, `GET /planner/leave/new.json` (the leave type list), `POST /planner/leave.json`, `POST /planner/leave/:id/approve.json` and `/reject.json`. The same permission gate (`canUseResourcePlanner`) applies to the JSON routes. |
| Reports | `GET /wkhrreport` (64 reports, CSV export), `GET /wkhrreport/:slug` | Registry in `WkHrReport`; every report has a filter set (`:as_of` or `:period`, plus Department / Location dims — the same combination the scrap page carries) and a fixed column list. The hub is the scrap's single flat `rhr-grid` in the scrap's order, each card an `h2` link plus its description truncated at 180 characters; the descriptions ("How the figures are calculated" on the page) live in `WkHrReportNotes::NOTES`. A report page prints the breadcrumb, `Export CSV`, the filter form (`rep-as-of` / `rep-from` / `rep-to` / `rep-dept` / `rep-loc`, blank option *All in my scope*), the *About this report* dl, `Records: N`, the table with a visually hidden caption (numeric columns carry `rhr-num`, body cells are `td`), the footer that sums numeric and percentage columns (a share column shows `100.0 %`; non-summable cells render `<span class="rhr-muted">—</span>`; a report may override its footer with `footer_label` / `footer` — the data quality report ends with *Current employees / count / —*), the `(1-N/N)` pagination, and the scrap's `rhr-empty` state when there are no rows. |
| Imports | `GET /wkhrimport` (37 import types, CSV template, preview, confirm) | Registry in `WkHrImport`; a CSV is parsed and validated before anything is written. `leave_types` creates the backing Redmine issue (in the project/tracker of the most recent existing leave-type issue) when none exists. Each import page carries the scrap's *How it works* section and the CSV hint. `GET /wkholidayadmin/import` is the holiday-specific import page (upload, template, export, history). |
| Holiday setup | `GET /wkholidayadmin` (overview, holiday calendars, categories, HR groups and members, approvals, leave recalculations, change log, employee settings, holidays, holiday detail, import) | `wk_holiday_groups` / `wk_holiday_group_members` assign employees to a holiday calendar; `wk_holiday_approvals` and `wk_holiday_recalculations` carry the approval and recalculation queues, `wk_holiday_change_logs` the history. `WkPublicHoliday.occurrence_in` expands repeating holidays into a date range. **Calendar page** (`/wkholidayadmin/calendars/:id`): the holidays of the year (Dates / Name / Category / Status), the calendar details dl (Code, Country / region, Working days, Optional holidays per person and year, Selection deadline, Managed by, Status) with *Archive calendar*, the assignments table (Assigned to / Type / Effective from / Effective to, with per-row *End* + end date) and the *Assign this calendar* form (target kind organization / country / region / location / department / HR group / employee, main or additional, effective dates, note). The calendar and category forms have their own new / edit pages; a category carries *Day off*, *Not counted as leave*, *Chosen by employees*, *Needs approval* and *Compensatory working day* (`wk_holiday_categories.needs_approval` / `compensatory`), a calendar carries its working week (`working_days`, `WkHolidayCalendar.working_day_list`) and the selection deadline in days. **Holiday detail** (`/wkholidayadmin/holidays/:id`): the details dl (Holiday calendar, Repeats, Number of days, If the date does not exist that year, Length, When it falls on a free day, Who gets this holiday, Published, Created by, Last changed by), *Next dates*, *Actions* (*Deactivate*, *Duplicate* with *Copy to calendar*, *Archive*), *Dates per year* with a per-year Start date / End date / Name this year editor and *Cancel this year*, *Add dates for a year*, *Change history*. The holiday form covers One time / Same date every year / Weekday rule every year / Date changes every year, Length and free days, Who gets this holiday (departments, locations, employment type, HR groups) and Publication (`publish_at`; status draft / pending_approval / scheduled / published / inactive / archived). `WkHolidayOccurrence` holds one year's dates (`wk_holiday_occurrences`), `WkPublicHoliday.occurrence_in` expands once / fixed_date / nth_weekday / per_year, and `WkHolidayAssignment` carries the role (main / additional) and the effective dates. **Per-person settings** (`/wkholidayadmin/employees/:user_id`): the calendars that apply (main calendar, additional calendars, department, location), *Holiday exceptions* with *Add an exception* (`wk_holiday_overrides`), the *Working week* form (`wk_employee_work_calendars`) and the person's HR groups. **HR group page** (`/wkholidayadmin/groups/:id`): members with effective dates + *End membership* and *Add member*, the calendars assigned to the group + *Assign calendar*, the holidays limited to the group + *Add holiday for this group*. **Import** (`/wkholidayadmin/import`): upload a CSV for row-by-row checking, the template, the column list, the export form (calendar, year, status) and the import history (`wk_hr_audit_logs` action `import.confirmed`). |
| Leave requests | `GET /wkleaverequest` (list, filters, CSV), `/wkleaverequest/new`, `/wkleaverequest/my_leave`, `/wkleaverequest/approvals`, `/wkleaverequest/:id/edit`, `POST /wkleaverequest/save`, `POST /wkleaverequest/:id/cancel`; the scrap planner's own leave screens are `GET /planner/leave` (My Leave), `/planner/leave/approvals`, `/planner/leave/new` and `POST /planner/leave`, `/planner/leave/:id/approve|reject` | The approvals list carries the scrap's columns **User · Type · Start date · Due date · Days · Reason · Decision**: under *Days* it shows the hours already booked for that employee on those days (`leave_conflict_hours`, read from `WkPlannerCapacity.entries`), and the *Decision* cell holds a comment field with **Approve** / **Reject** posting to `save` with `submit_A` / `submit_R` (the approval-flow engine decides the status). `WkLeaveReq.getEntry(id)` is a class method returning `nil` for an unknown id — a scope returning a single record yields `all` on a miss and handed the action a relation — and `show` answers **404** for an unknown id instead of crashing. |
| Attendance requests | `GET /wkattendance/requests` (My requests / Team requests, status, type, date filters, withdraw), `POST /wkattendance/periods/submit`, `GET /wkattendance/records/new` (Add attendance) | `wk_timesheet_requests` holds a submitted period (worked hours are the sum of `wk_attendances.hours` in the period, expected hours the scheduled shift hours); correction requests come from `wk_attendance_correction`. Team requests are the employees whose `users.parent_id` is the current user. Adding an attendance record accepts start/end (an end before the start is the next day, night shift) or hours alone, plus a note (`wk_attendances.note`). |
| HR access | `GET /wkaccess` (who has access, grant access, roles), `GET /wkaccess/roles/new`, `/wkaccess/roles/:id/edit`, `/wkaccess/webhooks` (and `/new`) | `wk_hr_roles` (name, description, permission list, `default_dashboard` — the dashboard the role opens first) and `wk_hr_role_assignments` (role, user or group, scope `all`/`department`/`location`, validity window) are the HR access model, separate from Redmine project roles. The permission catalogue is `WkaccessHelper::PERMISSIONS`; the 33 permissions that only make sense as a whole-organization grant are listed in `WkaccessHelper::ORG_ONLY` and carry the *Only for whole-organization grants* hint on the role form (which has the Role fieldset with Name and Description, the Permissions fieldset and *Create* / *Save*). The who-has-access table shows User or group / Role / Scope / Valid. The webhook screens are reachable under the scrap's `/wkaccess/webhooks` path as well. |
| Webhooks | `GET /wkwebhooks` (list, empty state, recent deliveries), `GET /wkwebhooks/new`, `/wkwebhooks/:id/edit` | `wk_hr_webhooks` (name, https URL, signing secret, active, events `employee.hired`, `employee.updated`, `employment.changed`, `employee.termination_recorded`, `employee.rehired`) and `wk_hr_webhook_deliveries`. Deliveries are JSON POSTs signed with HMAC-SHA256 over `timestamp.body` (`WkHrWebhook.sign`); events are queued by `WkHrWebhook.queue` only while the `wktime_hr_webhooks_enabled` setting is `1`, which the page reports as a warning when off. |
| Audit log | `GET /wkaudit` (action prefix, employee id, date filters) | `wk_hr_audit_logs` is written by `WkHrAuditLog.record!` (for example on holiday approvals, access role saves, webhook saves, payslip legal entity saves, job posting and rehire) and read with `expired_before`/`RETENTION_DAYS` (2555 days). |
| Payslip legal entities | `GET /wkpayrolladmin/entities`, `/wkpayrolladmin/entities/new`, `/wkpayrolladmin/entities/:id/edit` | `wk_payslip_entities`: name, legal name, code, country, region/state code, currency, address, registration numbers, contact e-mail, contact phone, payslip reference pattern (`{ENTITY}-{YYYY}{MM}-{NUMBER:6}` default), financial year start month, logo (PNG/JPEG up to 512 KB) and status. The payslip admin pages share the tabs *Payslips · Payslip templates · Legal entities · Countries*. |
| Rehire / dashboards | `GET /wkuser/:id/rehire`, `GET /wkdashboard/hr_hub` | Rehiring clears the termination date, sets the new join date and writes the `employee.rehired` audit row. The HR hub carries the performance and recruitment tabs with overdue counts. |
| Organisation master data | `GET /wkorg/departments`, `/wkorg/job_grades`, `/wkorg/positions`, `/wkorg/cost_centers`, `/wkorg/legal_entities`, `/wkorg/locations`, `/wkorg/skills` (list, `new`, `/:id/edit`, save, delete) | `WkorgController` over `WkCrmEnumeration` types `DP`, `JG`, `PS`, `CC`, `LE`, `SK` (the same rows the enumerations admin and the employee forms use); gated by `A_EMP`. Every page carries the same **Organization** tab strip (Departments, Positions, Locations, Job grades, Cost centers, Skills), the list has one head per type (positions: Title / Code / Department / Job grade / Status; job grades: Code / Rank; cost centers and skills: Code / Name / Status) and the `new` / `:id/edit` pages hold the form: departments have Code, Type (business unit / department / team), Parent, Head, Cost center and Sort order, job grades a Rank, positions a Title with Department and Job grade, and locations Name, Code, Country code, Time zone (`ActiveSupport::TimeZone`), Address and Status (`wk_locations.address`, `WkorgController#location_new|location_edit|location_save`). The scrap's separate `new` / `:id/edit` URLs exist for the pages whose form lives elsewhere too (`wkpublicholiday/calendars/new`, `wkpayrolladmin/groups/new`, `wkperformance/cycles/new`, … routes) |
| Role dashboards | `GET /wkdashboard/executive`, `/wkdashboard/finance`, `/wkdashboard/hr_admin`, `/wkdashboard/hr_operations`, `/wkdashboard/manager`, `/wkdashboard/my_dashboard`, `/wkdashboard/workforce`, `/wkdashboard/performance`, `/wkdashboard/recruitment`, plus `GET /wkdashboard/home` (the sidebar **Home**: the role's *Opens first* dashboard, else HR admin for `A_EMP`, else *My dashboard*). The nine dashboards carry the scrap's **110 cards** with the scrap widget keys (`WkDashboardLayout::WIDGETS`: hr_admin 17, employee 16, manager 13, finance 14, executive 13, hr_operations 10, performance 12, recruitment 11, workforce 4) | `WkDashboardMetrics` reads every figure from the HR tables: head count and trend, exits, turnover (exits ÷ average head count), retention, hires, workforce by department (groups under 6 combined), salary trend; payroll cost (gross + employer lines), gross/net, employee deductions, employer contributions, reimbursements to pay (approved expense reports), runs by status and runs waiting for approval; queue counts for leave, corrections, timesheets, requisitions, overdue reviews, checklist tasks, expiring documents and announcements; team and personal views. Period, department and location filters; the executive/finance/admin/operations dashboards need `A_EMP`, `My team` needs direct reports, `My dashboard` is open to everyone.  On the scraped dash layout (`.rhr-dash-grid`, `rhr-dash-card`, `rhr-dash-kpi`), charts rendered as server-side SVG (`WkRhrChartHelper`: horizontal bars with a *Show data* table, and trend charts with grid lines and axis labels), the period quick-select, and a CSV export of the measures. Every dashboard card body renders the scrap figure shape: `Category` plus one column per series in a *Show data* table with the category as a row header (multi-series cards use `rhr_multi_series_chart`: payroll trend Gross pay / Net pay / Employer contributions, expense claims by status, hiring trend Applications / Hires). Status vocabularies are shown in the scrap wording (payroll run processing → *Calculated*, completed → *Paid*; goal active → *On track*; review kind self → *Self review*; candidate source referral → *Employee referral*, website → *Job board*, agency → *Agency*; employee with a probation end date ahead → *On probation*). The manager, performance and recruitment dashboards carry the same period / from / to / department / location filter bar, and the team cards honour the department and location filters. The **Project & Workforce** dashboard (`/wkdashboard/workforce`) reads `WkPlannerCapacity` for the department/location filter: team utilization this week and the overallocated count, open leave conflicts (`WkWorkforceConflict` `leave_conflict`), the per-employee weekly load (allocated, over capacity, free, on leave) and the employees over capacity in the next four weeks. Every card is rendered by one wrapper, `wkdashboard/_dash_card.html.erb`, around its body partial `wkdashboard/widgets/_<key>.html.erb`, and carries the scraped card contract: `id="rhr-card-<key>"`, `data-widget`, `data-size`/`data-tablet`, the saved order and width as `--od/--ot/--d/--t/--om`, `aria-labelledby="rhr-cardh-<key>"`, its own `data-src="/wkdashboard/widgets/<dashboard>/<key>"`, `data-refresh="300"`, a Refresh button (`data-rhr-refresh`) and per-card CSV/PDF links to `/wkdashboard/widgets/:dashboard/:widget/export?fmt=csv|pdf`. The fragment endpoint returns the card's body partial (no wrapper); with `?page=` — or for a widget without a partial — it returns the rows table paged at 10 rows (`data-rhr-dash-page` links, `wkdashboard/_widget_pager.html.erb` shows the pager on the card). The rows come from the `WkDashboardWidgets` registry, which answers every key of `WkDashboardLayout::WIDGETS`. Every role dashboard carries the scraped **Customize** button: `?edit=1` turns the cards into a drag-and-drop grid (`rhr_dashboard.js`) with a **Remove card** on each card and an **Add a card** library of the hidden ones (`POST /wkdashboard/layout/toggle`, `add=0|1`) — a saved layout shows only the cards it lists — the order and widths are posted to `POST /wkdashboard/layout` and stored in `wk_dashboard_layouts` per user (`user_id`), **Reset layout** (`POST /wkdashboard/layout/reset`) goes back to the page order. Filters: period, from, to, department and location on every filterable dashboard (and on Project & Workforce) with **Apply**, **Clear** and **Save as my filters** — the latter posts to `POST /wkdashboard/filters` and stores the set per user and dashboard in `wk_dashboard_filters`, applied whenever the request carries no explicit filter; employment status (active / exited in period), employment type (`wk_users.employment_type`) and position (`wk_users.position_id`, `WkCrmEnumeration` `PS`) on HR admin; payroll period, currency and legal entity on Finance; currency on Executive; employment type and legal entity on HR operations (`WkDashboardMetrics` scopes `employee_scope` by all three). Legal entities are `WkCrmEnumeration` `LE` rows on `wk_users.legal_entity_id`, edited on `/wkorg/legal_entities` and on the employee form. The *Expiring contracts* card on HR operations reads `wk_users.contract_end_date` in the next 90 days (not `termination_date`) through `WkDashboardMetrics#expiring_contract_rows`; the *Upcoming interviews* card on Recruitment reads `wk_recruitment_interviews` rows that are still `scheduled` and still ahead of now. `GET /wkdashboard/admin` is the scraped *Default dashboards of access roles* page (the sidebar's **Dashboards** entry, gated by `ADM_ERP` or `A_EMP`): per `wk_hr_roles` row it sets **Opens first** (`wk_hr_roles.default_dashboard`, read by `/wkdashboard/home`) and offers **Edit default layout** chips that store a role default layout (`role_id` on the same table) used by members who have no layout of their own. Below it, **Dashboards built by an administrator** builds a new dashboard: a name and the cards it starts with (`POST /wkdashboard/admin/dashboards` → key derived from the name, definitions in the plugin setting `hr_dashboards`, catalogue read through `WkDashboardLayout.kinds` / `label_for` / `widgets_for`), opened at `GET /wkdashboard/view?kind=<key>` (cards rendered from `widgets_for`, same layout editor, filters and CSV/PDF as the built-in dashboards), listed with Edit and Delete (`POST /wkdashboard/admin/dashboards/:key/delete`), selectable as a role's **Opens first** and visible to that role (and to dashboard admins). |
| Permissions | `WktimeHelper#validateERPPermission` | Redmine administrators (`users.admin`) pass every ERP permission check, like they pass Redmine's own; other users keep the group-based `wk_group_permissions` grants. That is what makes the HR admin pages (and the HR admin dashboard) open to an administrator without adding them to an ERP group. |
| Onboarding checklist page | `GET /wkonboarding/checklists/:user_id`, `POST /wkonboarding/checklists/:user_id/cancel`, `POST /wkonboarding/task_update` | The scrap shape: a meta card (reference date, `N of M tasks finished (P%)`), one row per task with its status pill (*Overdue* when the due date has passed and the task is still open) and, for open tasks, a *Comment* + **Done** form and a *Skip* panel with a required *Reason for skipping*; **Cancel checklist** marks every open task `cancelled` (`WkOnboardingTask::STATUSES`) and writes an `onboarding.checklist_cancelled` audit row. Each task row shows **Owner: <name>** (or *Unassigned*) from `wk_onboarding_tasks.owner`, filled from the template row's *Assigned to* and editable on the new-task form. |
| Payslip country settings | `GET /wkpayrolladmin/payslip_countries`, `/countries/new`, `/countries/:id/edit`, `POST`/`DELETE` `/wkpayrolladmin/payslip_countries` | The country form carries the *Country* fieldset (country code, region, name, payslip language, payroll frequency, right-to-left), the *Numbers, currency and dates* fieldset and the *Payslip content* fieldset. The employee / employer fields shown on a payslip use their own labels (`label_wk_payslip_field_*`), so the payslip *Employee number* stays distinct from the employee-ID label on the audit and profile screens. |
| Employee edit / employment / termination | `GET /wkuser/:id/edit` (`POST`/`PATCH` `/wkuser/:id/save` with the `employee[...]` payload), `GET /wkuser/:id/employment` → `POST`, `GET /wkuser/:id/rehire` → `POST`, `GET /wkuser/:id/termination/new` → `POST /wkuser/:id/terminate` | The edit page is the scrap's Identity / Key dates / Personal details form (14 fields + Save) handled by `employee_update`: the Redmine user (first / last name, e-mail, login) and the `wk_users` row (employee number, preferred name, start / probation / contract dates, emergency contact) plus the `wk_addresses` row (work phone, personal e-mail / phone, home address). The employment page applies one change and writes a `wk_employment_changes` row per changed field (`change[...]`: effective from, reason, status, department, position, location, manager, employment type, FTE, job grade, cost center, note); termination records the last working day, `termination_reason_code` and `termination_note`; rehire clears the termination data, sets the employment status back to active and writes `employee.rehired`. |
| Compensation forms | `GET /wkcompensation/components/new`, `/:id/edit`, `/structures/new`, `/:id/edit`, `/employees/:id`, `/revisions` | The component form carries the scrap's 22 fields (code, name, kind, calculation, default amount, percent, percent of, formula, input code, rate, tags, rounding, decimals, order on the payslip, country, valid from / until, status, recurring, prorate by payable days, payslip labels, note). The structure form is the Salary structure fieldset plus the *Components of the structure* grid (Use / Pay component / Amount / Percent / Formula) with one row per pay component; saving keeps only the ticked ones. `load_example_components` seeds the scrap's eight components (BASIC, HOUSING, COMMUTE, PENSION, HEALTH, TAX, ER_PENSION, UNPAID). The employee page shows Compensation history (applied revisions), Salary revisions and the New salary revision form with the eight revision reasons (`WkCompensationRevision::REASONS`), Salary structure and Payroll group. |
| Recruitment forms | `GET /wkrecruitment/requisitions/new`, `/:id/edit`, `/:id`, `/applications/:id`, `/candidates/:id`, `/candidates/new`, `/:id/edit`, `/candidates`, `/approvals` | The requisition form has the Requisition fieldset and the *Internal job board* fieldset (internal posting, everyone with an employee record, HR groups, people, project members, departments, referrals, self-application). A requisition page is the summary dl (department, position, location, employment type, openings, hiring manager, recruiters, target start, internal job board), the close form (reason for closing) and a stage board with one card per application carrying "Move <name> to stage". An application page carries the move / reject / withdraw actions, the interview panel (type, date and time, duration, place, interviewers) and offers (`wk_recruitment_offers`). An offer runs through a small workflow — *New offer* creates a `draft`, then `Send offer` (`draft → sent`), `Mark accepted` / `Mark declined` (`sent → accepted|declined`) and `Withdraw offer` (`draft|sent → withdrawn`) post to `POST /wkrecruitment/offers/:id/transition` (`WkRecruitmentOffer::EVENTS`; an impossible step is refused with a message) and write a `recruitment.offer_<event>` audit row. A candidate can be anonymised (`candidate_anonymize`, A_EMP). |
| Attendance admin forms | `GET /wkattendanceadmin/policies`, `/policies/:id/edit`, `GET /wkattendanceadmin/team`, `GET /wkmyattendance/import`, `GET /wkmyattendance/corrections/new`, `GET /wkattendance/records/new` | The policy form is the scrap shape (name, code, timesheet period, rounding, overtime after, automatic break after, break length, Redmine time entries mode, browser clock-in, timesheet approval, description) with *Create* on new and *Save* on edit. The team roster lists every active employee for an attendance admin, one `<th scope="row">` name per row, filtered by search and department. The attendance import page posts to the `attendance` import type (`wk_hr_imports`). A correction request carries the change kind, start / end (night shifts roll over) or hours, and a reason. |
| New employee | `GET /wkuser/new`, `POST /wkuser/create` | The scraped form (Identity, Employment, Key dates, Personal details → 22 fields). An employee is a Redmine user plus a `wk_users` row: an existing login can be picked, otherwise an account is created from the work e-mail; the employee number is unique; phones, personal e-mail and home address go to `wk_addresses`, the manager to `users.parent_id`, and the creation writes the `employee.created` audit row. |

**Page sections (scrap parity, wave 2).** The scrap's section headings are now rendered on these pages, each over its own table:

| Page | Sections |
|---|---|
| `/wkleaverequest/my_leave` | My leave balances, Leave requests |
| `/wkmyattendance` | Today · date, Previous timesheet, Current timesheet, month heading (punches) |
| `/wkleaverequest/approvals` | Waiting for my approval (n), My recent decisions (`wk_leave_approval_decisions`) |
| `/wkexpense` | My claims, Team claims waiting for approval |
| `/wkmypayslip` | History |
| `/wkworkforce` | Workforce utilization trend, Planned vs actual hours, Department-wise allocation, Project-wise resource utilization, Employee availability calendar, Overallocated employees, Upcoming leave conflicts, Project resource distribution (all read from `WkPlannerCapacity` and `WkWorkforceConflict`) |
| `/wkannouncement` | For me, All announcements |
| `/wkattendanceadmin/team` | Clock-ins without clock-out, Today (search + department filters) |
| `/wkperformance` | Reviews I write, My reviews, My goals |
| `/wktraining` | Mandatory training, Upcoming sessions, Completed training (my tab); Training compliance by department, Overdue (n), Due soon (n), Completed training waiting for approval, Upcoming sessions, Manage Courses, Assign a Course (admin tab); tabs My training / Course catalogue / Team training / Compliance / Mandatory training on every training page |
| `/wkhrreport` | every report title is an `h2` link in the flat report grid, with its description line |
| `/wkholidayadmin` | Holiday calendars, Next 60 days |
| `/wkattendanceadmin` | Attendance policies, Where policies apply, Assign a policy |
| `/wkrecruitment/stages` | Pipeline stages, New stage |
| `/wkexpenseadmin/finance` | Claims to pay, Travel advances, Approved spend by department in year, Claims with policy findings, Expense reports |
| `/wkpayroll` | Payroll groups, Late changes (`WkPayrollPeriod.late_changes`); each group heading is the group name linked to its page plus `code · Frequency · CSV (standard columns)` (`WkPayrollGroup#index_detail`) |
| `/wkcompensation` | Pay of an employee, Open salary revisions (n), Pay components, Salary structures |
| `/wkhrimport` | the 11 scrap import categories + My recent imports (from `wk_hr_audit_logs` action `import.confirmed`) |

Still open from the scrap: the `Access roles` heading wording on `/wkaccess` (the rest of `/hr/training`, `/hr/onboarding` and the payroll group headings are closed — `wk_training_assignments.approval_state` holds the approval state and `wk_payroll_groups` carries code, frequency and export format).

### HR design system (rhr-*)

**Navigation stays as Redmine renders it.** Redmine's `#top-menu` and `#header` are never hidden. The two navigation layouts expose the same links — only the placement differs:

- **`left` (HR sidebar):** the scraped HR nav (41 pages) plus the ERPmine module entries (Dashboards · Time & Expense · HR · CRM · Billing · Accounting · Purchasing · Inventory · Survey · Reports · Settings, read from `wktime_menu` with the same `allowed?` gating) and the gated legacy HR pages (Leave, Leave Request, Clock, Scheduling, Skills, Referrals, Devices — shown only when their module/permission is active) are rendered in the sidebar. The module strip (`#main-menu`) and the `render_tabs time_expense_tabs` module tab bars are not rendered.
- **`top` (Redmine top menu):** the ERPmine module strip is rendered in `#main-menu` and the HR pages are rendered as a tab strip (`wkbase/_rhr_tabs.html.erb`, `#rhr-hr-tabs`) inside every HR page, including `/wkdashboard/hr_hub` and `/wkdashboard`. Non-HR modules keep their `render_tabs time_expense_tabs` tab bars.

Both lists come from one source: `lib/wktime_hr_nav.rb` (`WktimeHrNav.items` for the HR pages, `WktimeHrNav.module_items` for the module entries) and `wkbase/_rhr_nav.html.erb` / `wkbase/_rhr_tabs.html.erb`, so they cannot drift apart. The module entries are read from the `:wktime_menu` the top layout renders, so the left sidebar carries the same Dashboards · Time & Expense · HR · CRM · Billing · Accounting · Purchasing · Inventory · Survey · Reports · Settings entries under a **Modules** section with the same `:if` gates; the HR list also carries the module-gated **Skills**, **Referrals**, **Shift scheduling** and **Devices** pages. A test asserts the sidebar link set equals the module strip + HR tab link set.

#### Planner
- **Routes & Landing:** One page family on `/planner` (and `/wkplanner`) with section nav **Dashboard · Resource Planner · Capacity Planning · Leave** (`wkplanner/_section_nav.html.erb`). Default landing is Dashboard; grid lives on `/planner/grid`.
- **User/Admin Landing Preference:** Per-user via `POST /planner/landing` (`wk_planner_landing`: `dashboard`, `planner`, `capacity`, `leave`), falling back to plugin setting `wktime_planner_landing`.
- **Menu Position:** Top-menu entry **Planner** controlled by `wktime_planner_menu` (`top`, `admin`, `hide`).
- **Layout & Assets:** Renders on Redmine's `#main.nosidebar` layout (no ERPmine shell, HR tabs, `wk-modern`, or `rhr_*`). Uses `assets/stylesheets/wk-planner.css`, `assets/javascripts/planner.js`, server-rendered `.rp-ss` filters (`rp_searchable_select`), `rp-combobox` dialog, and bootstrap JSON tags (`rp-i18n-json`, `rp-holidays-json`, `rp-users-json`, `rp-projects-json`, `rp-colors-json`, `rp-text-colors-json`, `rp-auth-json`, `rp-weekend-days-json`).
- **Bookings API (`GET|POST /planner/items`, `GET /planner/issues`):**
  - Payload includes `items` (with `spent_hours`, `booking_type`, `booking_value`, `planned_hours`), `users`, `workload`, `spent`, and `settings`.
  - Returns `409` `{conflicts: [...]}` unless `override_conflict=1`.
  - Supports **recurring series** (`series_id`, migration `20261224000001_planner_booking_series_id`; `DELETE .../items/:id?scope=future|series`), **per-day times** (`daily[YYYY-MM-DD][start|end]`), and **value bookings** (`booking_type: percent|hours`, `booking_value`, migration `20261224000002_planner_booking_value`).
  - **Split booking:** `POST /planner/items/:id/split` with `at` returns `{booking, created}`.
  - **Advisory warnings:** Returned on save (closed issue, past due date, over estimate) without blocking.
  - **Notifications:** Mails employee (CC planner) via `WkMailer#planner_booking_notification`; controlled by `wk_resource_bookings.notify` (migration `20261224000004_planner_booking_notify`).
  - **Issue page & Activity:** Shows `Allocated: N h (M booking(s))` (`wkplanner/_issue_allocations.html.erb`) and logs `wk_planner_bookings` activity events.
- **Leave (`/planner/leave`):**
  - Screens: **My Leave**, **Leave Approvals**, **Request Leave**.
  - Approvals show `User · Type · Start date · Due date · Days · Reason · Decision` with booked-hours note and `Approve / Reject` (`POST /planner/leave/:id/approve|reject`).
  - Types: `Vacation`, `Sick`, `Personal`, `Unpaid`, `Other` (seeded as leave-type issues).
- **Reports (HTML, JSON, CSV — `wkplanner/_capacity_tabs.html.erb`):**
  - `GET /planner/allocations` — employee × project hours with row/column totals.
  - `GET /planner/issues_chart` — booked vs `estimated_hours` per issue.
  - `GET /planner/utilization` — employee × calendar week utilization bands.
  - `GET /planner/ghosts` — bookings with neither issue nor project (`ghost: true`, `.rp-ghost`).
- **Saved Views (`wk_planner_queries`, migration `20261224000003_planner_queries`):** `GET|POST /planner/queries`, `DELETE /planner/queries/:id`. Public views require planner manager to save and owner to delete.
- **MCP & JSON Routes (`lib/erpmine_mcp_hook.rb`):**
  - Core: `POST /planner/landing.json`, `GET /wkplanner/grid.json`, `GET|POST /planner/items.json`, `POST /planner/items/:id/split.json`, `GET /planner/issues.json`, `POST /wkplanner/bookings.json`.
  - Capacity & Dashboards: `GET /wkplanner/capacity.json`, `/wkplanner/forecast.json`, `/wkplanner/balancing.json`, `/wkplanner/dashboard.json`, `POST /wkplanner/dashboard/widgets.json` (`/:widget_key/move.json`), `POST /planner/balancing/stretch.json`.
  - Reports: `GET /planner/allocations.json`, `/planner/issues_chart.json`, `/planner/utilization.json`, `/planner/ghosts.json`, `/planner/users_chart.json`, `/planner/task_chart.json`.
  - Gantt & Calendar: `GET /planner/gantt.json`, `POST /planner/gantt/capacity.json`, `POST /planner/gantt/baseline.json`, `POST /planner/gantt/reschedule.json`, `POST /planner/gantt/issues.json`, `POST /planner/gantt/issues/:id/{move,status_note,pin,subtasks,duration,dates}.json`, `DELETE /planner/gantt/issues/:id.json`, `POST /planner/gantt/drag.json`, `POST|DELETE /planner/gantt/relations(/:id).json`, `GET|POST|DELETE /planner/calendar.json`.
  - Leave, Views & Plans: `GET|POST /planner/requests.json`, `POST /planner/requests/:id/{approve,reject}.json`, `GET|POST /planner/queries.json`, `GET|POST /planner/plan_tasks.json`, `GET /planner/plan_tasks/:id.json`, `POST /planner/plan_tasks/:id/toggle.json`, `GET|POST /planner/plan_groups.json`, `POST /planner/plan_groups/:id/toggle.json`.

#### Planner Gantt (`GET /planner/gantt`)
- **Four tabs (`tab=timeline|workload|dependencies|baseline`, `#rp-gantt-tabs`):**
  - **Timeline:** Filters, zoom (`day`/`week`/`month`), export PNG, sort (`start|due|done|subject`), inline add-task, legend (`color=status`), task list, and canvas (`assets/javascripts/planner_gantt.js`, `WkPlannerGantt.rows`).
  - **Workload:** Planned effort (`WkPlannerGantt.planned`, `WkLeaveRule.working_date?`) vs actual `time_entries` (`WkPlannerGantt.actual`), histogram/heatmap, per-user capacity override (`wk_gantt_capacity`, default `8 h/day`). Fixed layout table with pinned columns (`USER`, `CAPACITY`, `PLANNED`, `ACTUAL`).
  - **Dependencies:** `precedes`/`follows` scheduling links and `blocks`/`blocked` warnings (`WkPlannerGantt.relations`), cycle detection (`cycle_free?`/`topological_order`), CPM critical path (`WkPlannerGantt.critical_path`, default via `wktime_gantt_critical_path`), `soonest_start`, forward/backward schedule table (`WkPlannerGantt.schedule`).
  - **Plan vs baseline:** Snapshot capture (`wk_gantt_baselines`, migration `20261224000007_planner_gantt_advanced`, `WkGanttBaseline.capture`), signed drift (`drift`), delayed issues/projects, weighted project progress, and duration reconciler (`duration_verdict`, tolerance via `wktime_gantt_duration_tolerance`).
- **Project Calendar (`GET|POST|DELETE /planner/calendar`):** Per-project non-working weekdays, holidays, recurring `MM-DD` rules, and heatmap load bands (`wk_planner_project_calendars`, migration `20261224000008_planner_project_calendar`). Overrides `WkLeaveRule` when present.
- **Cascade, Drag & Audit:**
  - Dragging a bar moves the issue with calendar-aware cascade (`WkPlannerGantt.cascade_updates`, `POST /planner/gantt/issues/:id/move`); shift-drag moves the project row (`POST /planner/gantt/drag`).
  - Redmine's after-save cascade is suppressed during planner writes via `WkPlannerCascadeGuard.with_suppressed`.
  - Clicking a bar opens inline status + note editor (`POST /planner/gantt/issues/:id/status_note`); mail silencer controlled by `silent=1` or `wktime_gantt_mail_silencer`.
  - Every planner mutation logs one `wk_planner event=...` line via `WkPlannerAudit.record`.
page loads the scrap's own `assets/javascripts/planner.js` (its `data-items-url` / `data-issues-url` /
`data-create-url` pointed at `GET|POST /planner/items` and `GET /planner/issues`), together with the
bootstrap JSON tags (`rp-i18n-json` = the scrap's `rp_js_*` strings, `rp-holidays-json`, `rp-users-json`,
`rp-projects-json`, `rp-colors-json`, `rp-text-colors-json`, `rp-auth-json`, `rp-weekend-days-json`).
The scrap JS payload carries `items`, `users`, `workload`, `spent` and `settings` in the shapes the script
reads; each item carries `spent_hours` (logged hours on its issue inside the range) for the hover card.
`POST /planner/items` answers **409** with `{conflicts: […]}` unless `override_conflict=1` (the scrap's
conflict dialog), creates the recurrence series when the payload carries `recurrence`, and a recurring series
shares one `series_id` (migration `20261224000001_planner_booking_series_id`) so `DELETE …/items/:id?scope=future|series`
removes this and later occurrences or the whole series. The endpoint reads the scrap JS filter parameter names
(`start`/`end` range, `date_start`/`date_end`, `project_id`, `user_id`, `group_id`, `item_type`, `q`).
Bookings can repeat (daily · weekly · monthly with interval, occurrences, weekdays, until, skip weekends / holidays —
`create_recurring_bookings`) and a multi-day booking can carry one start/end time per day (`daily[YYYY-MM-DD][start|end]`
— `daily_rows` / `create_daily_bookings`). The Leave entry opens the planner's own leave
screens on `/planner/leave` (My Leave, **Leave Approvals**, **Request Leave**): the approvals table carries
the scrap's columns User · Type · Start date · Due date · Days · Reason · Decision with the *N h already booked on
these days* note under Days and a Comments field with **Approve** / **Reject** per row
(`POST /planner/leave/:id/approve|reject`); *Request Leave* posts to `POST /planner/leave` with the
scrap's field names (`planner_leave_request[leave_type|start_date|end_date|reason]`) and creates the request
as submitted through the leave rules and the approval-flow engine. Its **Type** dropdown offers the scrap's five
types in the scrap's order — Vacation, Sick, Personal, Unpaid, Other — each resolved to the configured leave type of
that name (`<name>` or `<name> leave`); the demo seeder creates the three that the HR demo set does not carry
(Vacation, Personal, Other) as leave-type issues, so a seeded install lists all five.
The booking form also takes a **Booking in** choice besides the clock range: **Percent of the day** or **Hours per day**
(`wk_resource_bookings.booking_type` `percent`|`hours` and `booking_value`, migration
`20261224000002_planner_booking_value`; blank keeps the booking time based). Such a booking books its value instead of
its start/end span — `value` hours, or `value / 100 ×` the day's capacity on every working day it covers
(`WkPlannerCapacity.booking_hours_on`, so capacity, forecast, balancing, the dashboards and the conflict check all read
the same hours) — and its chip is labelled `50%` / `4 h` instead of the clock times; the items payload carries
`booking_type`, `booking_value` and `planned_hours` (the hours the item books inside the range, used by the hover card).
The planner reports answer HTML, JSON and CSV each: **Allocation table** (`GET /planner/allocations`, `.json`, `.csv` —
`WkPlannerCapacity.allocation_table`: per employee x per project hours from the project bookings and the workforce
allocations, with row and column totals), **Issues chart** (`/planner/issues_chart` — `issue_load`: booked hours per
issue against `estimated_hours`, with the people on it and the estimate percentage), **Utilization report**
(`/planner/utilization` — `utilization_report`: per employee x calendar week utilisation with its band), and **Ghost
bookings** (`/planner/ghosts` — `ghost_bookings` / `ghost_entry?`: bookings with neither an issue nor a project, also
marked `rp-ghost` on the grid chip and `ghost: true` in the items payload). The four sit in the capacity tab strip
(`wkplanner/_capacity_tabs.html.erb`), share the same permission gate, and the planner JSON catalogue is kept in
`lib/erpmine_mcp_hook.rb` (planner block: landing, grid, items, split, issues, capacity, forecast, balancing, dashboard,
dashboard widgets, gantt, gantt capacity, the four reports, leave and saved views — every `accept_api_auth` planner
action except the deletes). The planner JSON routes: `POST /planner/landing.json` (landing preference),
`GET /wkplanner/grid.json`, `GET|POST /planner/items.json`, `POST /planner/items/:id/split.json`,
`GET /planner/issues.json`, `GET /wkplanner/capacity.json`, `/wkplanner/forecast.json`, `/wkplanner/balancing.json`,
`/wkplanner/dashboard.json`, `POST /wkplanner/dashboard/widgets.json` (`/:widget_key/move.json`),
`GET /planner/gantt.json`, `POST /planner/gantt/capacity.json`, `GET /planner/allocations.json`,
`/planner/issues_chart.json`, `/planner/utilization.json`, `/planner/ghosts.json`, `GET /planner/queries.json`,
`POST /planner/queries.json`, `POST /wkplanner/bookings.json`, `GET|POST /planner/requests.json`,
`POST /planner/requests/:id/approve.json` (`/:id/reject.json`), `GET|POST /planner/plan_tasks.json`,
`POST /planner/plan_tasks/:id/toggle.json`, `POST /planner/gantt/relations/:id.json`,
`POST /planner/gantt/baseline.json`, `POST /planner/gantt/reschedule.json`,
`POST /planner/gantt/issues.json`, `POST /planner/gantt/issues/:id/move.json`,
`POST /planner/gantt/issues/:id/status_note.json`, `POST /planner/gantt/drag.json`,
`GET|POST|DELETE /planner/calendar.json`, `GET|POST /planner/plan_groups.json`,
`POST /planner/plan_groups/:id/toggle.json`, `GET /planner/plan_tasks/:id.json`, `GET /planner/users_chart.json`,
`GET /planner/task_chart.json`, `POST /planner/gantt/issues/:id/pin.json`, `POST /planner/gantt/issues/:id/subtasks.json`,
`DELETE /planner/gantt/relations/:id.json`, `DELETE /planner/gantt/issues/:id.json`,
`POST /planner/balancing/stretch.json`, `POST /planner/gantt/issues/:id/duration.json`,
`POST /planner/gantt/issues/:id/dates.json`, `POST /planner/gantt/relations.json` and the planner leave calls below.

The planner **Gantt** screen (`GET /planner/gantt`, `GET /planner/gantt.json`, `POST /planner/gantt/capacity`) is split
into four tabs, the way the Leave screen splits its screens (`tab=timeline|workload|dependencies|baseline`, the pill
strip `#rp-gantt-tabs` under the section nav): **Timeline** (the default: filters, zoom, export, sort/arrows/silencer
tools, inline add-task, legend, task list and canvas), **Workload** (the workload pane, the capacity overrides and the
resource graph strip), **Dependencies** (the critical path toggle, the soonest starts, the dependency table with the
delay inputs and the critical path table) and **Plan vs baseline** (capture baseline, the drift table, the delayed
issues/projects and the project progress). Every tab link keeps the scope and the switches (`gantt_tab_path`), the tabs
other than Timeline carry the scope strip `#rp-gantt-scope` with a *Change filters* link back, and only one panel is
rendered at a time. The screen draws the
issue timeline of a project: `WkPlannerGantt.rows` collects the visible issues with a start and a due date (leaf issues
only unless `leaf_only=0`, closed issues only with `include_closed=1`, narrowed by `project_id`, `user_id` and the
`start`/`end` range, which defaults to the span of the issues), `assets/javascripts/planner_gantt.js` paints one bar per
row on a canvas with the day/week/month zoom (`zoom`), the today line, the done-ratio fill and the version deadline
markers (`WkPlannerGantt.version_markers`, versions due inside the range), and draws the rows by issue status with a
legend when `color=status` (palette `WkPlannerGantt::STATUS_COLORS`). The **workload** pane (on the Workload tab) pairs
planned effort — the issue estimate spread evenly over the assignee's working days of the inclusive start-to-due range
(`WkPlannerGantt.planned`, `WkLeaveRule.working_date?`), an issue without an assignee, an estimate or a working day
booking nothing — with actual effort from the `time_entries` logged on those issues (`WkPlannerGantt.actual`, on the
day they were logged, `TimeEntry.visible`), shows the histogram or the heatmap (`pane=histogram|heatmap`), and flags a
person-day as overloaded only when it exceeds the capacity (default 8 h/day, `WkPlannerGantt::DEFAULT_THRESHOLD`;
`capacities[<user_id>]` stores a per-assignee override in the user preference `wk_gantt_capacity`). `actual=0` hides the
actual series, **Export PNG** saves the canvas. The canvas fills the column it sits in: the fit is the wrap width divided
by the days shown, the week and month zooms are drawn at that fit and the day zoom at 1.8x of it (`FIT_RATIO` in
`planner_gantt.js`, `fittedDayWidth`), redrawn on resize. The workload table uses `table-layout: fixed` with a `colgroup`
(user 150 px, the three label columns 80 px, shortage days 80 px, the days sharing the rest) and a computed `min-width`
(label block plus 24 px per day), so the day columns take the remaining width, the table scrolls only when the days do
not fit, and the four label columns — USER, CAPACITY, PLANNED, ACTUAL — stay pinned at the left while it scrolls
(`position: sticky`, offsets 0/150/230/310 matching the `colgroup`). Its headers wrap at the spaces and a month band
(`<th colspan>`) names the month above the day numbers.

The **scheduling** side of the Gantt (Phase 4). `WkPlannerGantt.relations` builds the dependency graph of the rows from
`issue_relations`: a `precedes`/`follows` link is a *scheduling* link (it drives the dates and the critical path), a
`blocks`/`blocked` link is a *blocking* link (it only warns); other relation types are ignored. Each edge carries the
delay of the relation in **working days** (`WkPlannerGantt.delay_working_days`, counted on the `WkLeaveRule` calendar,
calendar delay from a relation or working-day delay from the form), the earliest start it allows
(`WkPlannerGantt.earliest_start`: the next working day after the predecessor's due date, advanced by the delay) and
whether the successor breaks it (`violated`). `cycle_free?`/`topological_order` refuse a graph with a cycle and the page
shows the warning instead of a made up order. `WkPlannerGantt.critical_path` is the CPM: the forward pass moves each
earliest start to the latest constraint of its predecessors, the backward pass pulls each latest finish back to the
earliest successor, `float_days` is the working-day slack and an issue with zero float is **critical** (the zero-float
chain, `critical_ids`, `length_days`); `critical=1` turns it on, the plugin setting `wktime_gantt_critical_path` (UI
preferences) makes it the default. `WkPlannerGantt.soonest_start` marks where a constrained issue could start.
The **baseline** (`wk_gantt_baselines`, migration `20261224000007_planner_gantt_advanced`, `WkGanttBaseline.capture`)
snaps the start, due, estimate and progress of the rows with a label; `WkGanttBaseline.drift` reports the signed drift
in days (positive = later), hours and progress, and the page shows the drift column when `baseline=1`.
`WkPlannerGantt.delayed_issues`/`delayed_projects` flag the issues past their due date that are not finished, and
`WkPlannerGantt.project_progress` weights the progress by the estimate and names the lagging tasks.
**PMBOK-lite scheduling completion.** The **project calendar** (`wk_planner_project_calendars`, migration
`20261224000008_planner_project_calendar`, `WkPlannerProjectCalendar`) gives a project its own working days: the
non-working weekdays (ISO 1=Monday..7=Sunday), the holidays and the recurring month-day holidays (`MM-DD`; an impossible
rule such as `02-30` is refused, and `02-29` lands only on leap years via `WkPlannerProjectCalendar.concrete_date`),
plus three workload heatmap thresholds (`green_light_max`, `green_normal_max`, `green_ceiling`, banded by
`load_band`). A project without a row inherits the employee calendar (`WkLeaveRule`); with one, it overrides it, and
`WkPlannerGantt.working_day?` / `duration_days` / `earliest_start` / `delay_working_days` / `add_working_days` all take
the row's `project_id` and read through it (memoized per request by `project_calendar`, cleared with
`reset_project_calendars!`). The editor is `GET /planner/calendar` (link *Project calendar* on the Timeline tab):
`POST /planner/calendar` saves, `DELETE /planner/calendar` makes the project inherit again,
`GET|POST|DELETE /planner/calendar.json` are the API.
The **duration reconciler** (`WkPlannerGantt.duration_verdict`): the working-day span of an issue times 8 h against the
estimate, `reason` = `no_estimate` > `unscheduled` > `diverged` > `ok`, with an explicit tolerance in hours
(`tolerance=` or the plugin setting `wktime_gantt_duration_tolerance`) under which only a larger gap diverges. The
verdict rides on every row of `GET /planner/gantt.json` (`duration_check`) and is the **Duration check** table of the
*Plan vs baseline* tab.
The **scheduler** (`WkPlannerGantt.schedule(rows, edges, anchor)`) is the forward and backward pass from a start date:
a source starts on the anchor, a successor on the first working day after its predecessor's finish plus the delay in
working days; an issue without dates — and, transitively, its successors — is `unscheduled` and left out; every task
carries early/late start and finish, the float in working days and `critical` (zero float). `cycle` reports a graph
that cannot be scheduled. It is the **Schedule from a start date** table of the *Dependencies* tab and the `schedule`
block of the JSON.
The **cascade** (`WkPlannerGantt.cascade_updates`): moving an issue keeps its working-day duration and pushes every
successor that would start before its earliest start (predecessor finish + the working-day delay), leaving the
satisfied ones alone — `POST /planner/gantt/issues/:id/move` (`start_date` or `days`). While the planner writes those
dates Redmine's own after-save cascade is suppressed (`WkPlannerCascadeGuard.with_suppressed`, prepended onto `Issue#reschedule_following_issues` and `#reschedule_on!`; the thread-local set is cleared on every exit), so the
calendar-aware dates stand instead of Redmine's calendar-blind `successor_soonest_start`. Dragging a bar moves the
issue with that cascade; shift-dragging moves the whole project row.
The **inline status + note** (`POST /planner/gantt/issues/:id/status_note`): clicking a bar opens the status panel
(status, note, mail silencer); the save moves the issue to the status and writes the journal note. Every planner
mutation also writes one `wk_planner event=...` line on the Rails log (`WkPlannerAudit.record`).
The **tools bar** carries the task-list sort (`sort=start|due|done|subject`, `WkPlannerGantt.sort_rows`), the toggles
(critical path, dependencies, baseline, resource graph), the **mail silencer** (`silent=1`, or the plugin setting
`wktime_gantt_mail_silencer`, sets `Issue#notify = false` on the moves so no mail goes out), the **inline add-task**
(`POST /planner/gantt/issues` creates the issue of the project), **Capture baseline**
(`POST /planner/gantt/baseline`), **Reschedule project** (`POST /planner/gantt/reschedule` moves the breaking successors
to their soonest start) and the drag of a project row (`POST /planner/gantt/drag` shifts every issue of the project by
the same calendar days). The delay of a link is edited from the dependency table (`POST /planner/gantt/relations/:id`
posts `delay_working_days`; Redmine moves the successor, the mail stays quiet with `silent=1`). The **resource graph**
strip (`resource_graph=1`, `WkPlannerGantt.resource_graph`) draws the daily load of every person of the workload pane
with its peak and its overloaded days. The JSON of the screen carries the same data: `relations`, `cycle`,
`critical_path`, `delayed`, `delayed_projects`, `progress`, `resource_graph` and the per-row `delayed`, `critical`,
`float_days`, `soonest_start` and `baseline` drift.
`POST /planner/items/:id/split` with `at` splits a booking into `[start, at]` and `[at, end]` (same employee, project,
issue and series; a per-day value is halved between the two halves of the same day) and answers
`{booking: …, created: …}` — the modal's **Split** button asks for the date and time. Saving a booking on an issue
returns advisory `warnings` next to the saved booking (issue closed, due date passed, bookings above the issue estimate)
that the modal shows without blocking the save. A booking is mailed to its employee, copying the planner who made it when
that is somebody else (`WkMailer#planner_booking_notification`), on create and when the time or the person changes; the
booking's `notify` flag turns the mail off. The issue page carries the hours the planner books against the issue
*Allocated: N h (M booking(s))* (`wkplanner/_issue_allocations.html.erb`, on `view_issues_show_details_bottom`, only for
users who may use the planner). Planner bookings are an activity (`wk_planner_bookings`, events of the bookings that
carry a project, visible with the planner privilege). Saved views — a name plus the grid's view, scope, metric and
filters — live in `wk_planner_queries` (migration `20261224000003_planner_queries`): `GET|POST /planner/queries`,
`DELETE /planner/queries/:id`; the toolbar offers **Save view**, **Delete view** and a selector that applies a view, and
a public view is offered to everybody (only a planner manager may save one, and only the owner may delete it). The
booking mail opt-out column is `wk_resource_bookings.notify` (migration `20261224000004_planner_booking_notify`).

**Pinning, plan tasks and booking requests** (migrations `20261224000005_planner_pin_and_tasks` and
`20261224000006_planner_requests`). A booking carries `pinned` (the grid chips show a `rp-pinned` marker and the
balancing plan leaves the booking alone), `plan_task_id` and `request_id`. Plan tasks are named work items of a
project with an owner and an open state (`wk_plan_tasks`, `WkPlanTask`), listed and managed on
`/planner/plan_tasks` (`GET|POST /planner/plan_tasks`, `POST /planner/plan_tasks/:id/toggle`) and selectable in the
booking modal. A booking request (`wk_planner_requests`, `WkPlannerRequest`) is raised on `/planner/requests`
(`GET|POST /planner/requests`): the caller sees their own requests, a planner manager also sees the pending queue and
approves (`POST /planner/requests/:id/approve` — the booking is created) or rejects
(`POST /planner/requests/:id/reject`) it. A booking created from a request is locked for its employee
(`WkResourceBooking#locked_for?`): only a planner manager may move it, and a pinned booking cannot be unpinned by
anyone else. Levelling offers two modes — `level` (move the surplus to a colleague with a free day) and `smooth`
(reassign only, never shorten) — and reports why a booking could not be moved (`pinned`, `no_colleague`, `no_free_day`)
in the `#rp-balancing-unresolved` table of the balancing screen. The grid chips are keyboard reachable
(`tabindex`, `role="button"`, `aria-label`: Enter/Space opens the booking, Escape closes the card, the arrow keys move
between chips).

**Bar interaction (the pulse_plan editing surface).** The canvas bars are drag-editable: drag the **middle** of a bar
to move the issue (with the cascade) and drag its **right edge** to resize it — only the due date moves, the start and
the estimate stay (`POST /planner/gantt/issues/:id/duration`, `due_date` or `days`; the successors follow; 422 when the
due would land before the start). Shift-drag moves the whole project row. The keyboard does the same on the focusable
bar list: **Arrow** moves the issue one day, **Shift+Arrow** resizes it (due ±1 day), **Enter** opens the status panel,
**Escape** closes it. The **notes drawer** (`#rp-gantt-notes`) shows the last three journal notes of the issue the
pointer rests on (or the keyboard focus sits on): the rows of `GET /planner/gantt.json` carry
`notes: [{id, author, created_on, notes}]`, newest first. The **dependency picker** on the *Dependencies* tab
(`#rp-gantt-relation-form`) creates a link — predecessor, successor, type (`precedes|follows|blocks|blocked`) and the
delay in working days — through `POST /planner/gantt/relations` (`from_id`, `to_id`, `relation_type`,
`delay_working_days`): a scheduling link moves the successor to the earliest start the link allows on the project
calendar (the pins respected, the successors behind it cascade), a closure link only warns; the same issue on both
sides is refused. The **issue page panel** now edits both dates (`POST /planner/gantt/issues/:id/dates`,
`start_date` + `due_date`, 201/422 with the due before the start) in addition to *Move to soonest start*, so the
planner is editable from the issue page as well as from the Gantt.

**Pins, quick-add subtask, link and task deletion, stretch proposals** (migration `20261224000010_planner_issue_pins`).
An **issue pin** (`wk_planner_issue_pins`, `WkPlannerIssuePin`, toggled by `POST /planner/gantt/issues/:id/pin` or the
status panel's *Pin* button) holds an issue at its saved dates during a cascade move: its successors propagate from the
held date, and when the unclamped earliest start of a pinned member lands strictly after its pin the move answers
`pin_conflicts` (`predecessor`, `pinned_task`, `required_date`, `pinned_date`) and logs a `pin_cascade_conflict` event.
`WkPlannerGantt.cascade_updates(rows, edges, moved_id, new_start, pinned_ids)` returns `{ updated, pin_conflicts }`.
`WkPlannerGantt.schedule(rows, edges, anchor, fixed)` anchors the backward pass **per weakly connected component**
(`weak_components`, each component on the latest early finish of its own sinks, so one component never eats the float
of another) and takes a `fixed` map (`id => date`) that holds a task at a given start whatever its predecessors say —
the pinned issues of the project are passed that way. The **quick-add subtask**
(`POST /planner/gantt/issues/:id/subtasks`, `subject`) creates a child of the source issue that inherits the source's
dates and, best effort, blocks the parent (a `blocks` relation, child → parent; needs :manage_issue_relations).
`DELETE /planner/gantt/relations/:id` removes a link: a scheduling link (precedes/follows) **frees its successor**
back to the earliest day its remaining predecessors allow and cascades from there, a closure link (blocks/blocked) is
removed without touching any issue. `DELETE /planner/gantt/issues/:id` deletes a **pristine** task only (no children,
just the creation journal); anything with history answers 409. `WkPlannerGantt.working_day_offset(from, to)` is the
signed working-day ordinal and `prior_working_on_or_before(date)` the backward calendar skip.
The leveling screen's **stretch proposals** (`WkPlannerGantt.stretch_proposals`): an issue whose estimate over its
working days alone overfills a person-day gets a stretch — the due date moved out, the same estimate spread over more
days — reported with `stretch_days`, `end_date_delta_days`, `per_day_before`/`per_day_after` and
`residual_over_hours`; `smooth` mode holds the end date fixed and reports the stretch as `stretch_withheld`. They are
the `#rp-balancing-stretch` table of the balancing screen and the `stretch` block of `GET /planner/balancing.json`.
`POST /planner/balancing/stretch` (`issue_id`) applies one: the issue keeps its start and estimate, its due date moves
out by the working days asked for and the successors follow through the cascade (the *Apply stretch* button; refused
with 422 in smooth mode, which holds the end date, and when the issue needs no stretch). The Gantt controls carry
their own markup tests: the pin button flips `Pin`/`Unpin` from the row state, and *Delete task* and *Remove link*
ask for confirmation (`data-confirm`).

**Plan groups, plan task details and the load charts** (migration `20261224000009_planner_plan_groups`). A **plan
group** (`wk_plan_groups`, `WkPlanGroup`: name, project, owner, position, open state) groups plan tasks of a project;
`WkPlanGroup#booked_hours` rolls the hours of the bookings that point at its tasks up and `open_task_count` counts the
open ones, and `WkPlanTask#plan_group` is the link (`wk_plan_tasks.plan_group_id`). `/planner/plan_tasks` shows a
group section (`#rp-plan-groups`, one `#rp-plan-group-tasks-<id>` table per group, a group toggle, and a create group
form `#rp-plan-group-form`), the ungrouped tasks below it, and the new-task form carries a group select. The API is
`GET|POST /planner/plan_groups.json` and `POST /planner/plan_groups/:id/toggle.json`. Every plan task links to
`GET /planner/plan_tasks/:id` (`GET /planner/plan_tasks/:id.json`): the task's cards (project, owner, group, booked
hours, booking count), the hours per employee (`#rp-plan-task-users`), the bookings that point at it
(`#rp-plan-task-bookings`, a badge when the booking came from a request) and the requests behind them
(`#rp-plan-task-requests`).
Two load charts complete the capacity strip (both HTML + JSON + CSV, both on the *capacity* tab strip): the **user load
chart** `GET /planner/users_chart` (`WkPlannerCapacity.user_load_chart`: booked hours per employee day by day, their
day capacity, the peak, the overloaded days and the utilisation; page `#rp-users-chart-table` with the `rp-users-bar`
bars) and the **task load chart** `GET /planner/task_chart` (`WkPlannerCapacity.task_load_report`: the booked hours per
plan task, per issue when the booking carries no plan task, else the unassigned bucket, with the bookings count and the
people on it; page `#rp-task-chart-table`).
The **planner panel of the issue page** (`WktimeHelper#planner_issue_panel`, rendered by
`wkplanner/_issue_allocations.html.erb` next to *Allocated: N h*, planner privilege only, nothing when the issue has no
dates): the start/due span with its working-day duration, the duration verdict (a `wk-planner-flag-diverged` flag when
the estimate diverges), the critical flag and the float on the project calendar, the soonest start with a *Move to
soonest start* button (posts `/planner/gantt/issues/:id/move` with `return_to=issue` and lands back on the issue), the
dependency links both ways with the working-day delay (and the violation flag), and a *Open in planner Gantt* link.
The Gantt bars are editable from the keyboard: `#rp-gantt-bars` holds one focusable entry per row
(`tabindex="0"`, `role="button"`, `aria-label` with the issue and its dates); the arrow keys move the focused issue one
day through the cascade move (Shift: a week), Enter opens the status panel and Escape closes it.
`gantt` JSON carries the heatmap `banding` block (`source` = `project` when the selected project has thresholds, else
`capacity`) and the workload heatmap bands by `WkPlannerProjectCalendar#load_band` when the project set thresholds.

**Navigation layout.** The plugin settings page (*UI preferences*) carries a **Navigation layout** choice:
`Left-nav (HR sidebar)` (the scraped app shell, default) or `Top-nav (Redmine top menu)` (the legacy ERPmine
layout – no sidebar shell is built and the page keeps Redmine's own top navigation and the ERPmine module menu).
The choice is the plugin setting `wktime_navigation_layout`; the sidebar nav partial is only rendered for `left`,
the ERPmine module strip and the HR tab strip only for `top`.

**Modern / Legacy switch.** Each user picks the interface per screen: the `Modern | Legacy` pair of buttons is
rendered in the page topbar (sidebar layout) or at the end of the HR tab strip (top layout) on the screens that
have both an rhr screen and an ERPmine classic screen. The choice is stored per user in `UserPreference`
(`wk_ui_mode`, default `modern`). The pairs live in `WktimeHrLegacy::PAIRS` (`/wkdashboard/my_dashboard ↔
/wkdashboard/employee_dashboard`, `/wkmyattendance ↔ /wktime`, `/wkattendance ↔ /wkattendance/edit`,
`/wkattendance/clockindex ↔ /wkattendance/clockedit`, `/wkleaveadmin ↔ /wkattendance/leavesettings`,
`/wkhrimport ↔ /wk_attendances/new`, `/wkpayroll ↔ /wkpayroll/usrsettingsindex`, `/wkuser/directory ↔ /wkuser`,
`/wkleaverequest/calendar ↔ /wkleaverequest/calendar_legacy`, `/wkhrreport ↔ /wkreport`); `WkUiModeHelper`
(`wk_ui_pair`, `wk_ui_mode_path`) resolves the two sides and `WkbaseController#ui_mode` saves the choice and
redirects to the paired URL. `WktimeHrLegacy.legacy_url_for` adds the parameters the classic screens need
(`user_id`, `accrual_on`, `date`). Screens with no classic screen carry no switch.

The two layouts are exclusive on **every** ERPmine page, not only the HR pages: the shell controller list is
`WktimeHrNav::SHELL_CONTROLLERS` (all plugin page controllers except the MCP endpoints) and it drives
`WktimeHelper#rhrDesignControllers`, the `body_top`/`body_bottom` partial gates (`wkbase/_rhr_shell.html.erb`,
`wkbase/_rhr_assets.html.erb`), the hidden module strip (`erpmine_hide_main_menu?` in `init.rb`) and the JS match
list (`WktimeHrNav::SHELL_PATH_TOKENS`, matched against URL segments so project-scoped routes such as
`/projects/:id/wkskill` are covered). In `left`: no `#main-menu` and no `render_tabs time_expense_tabs` module tab
bar on any ERPmine page (the legacy `_render_*_tabs` partials render only when `WktimeHrNav.top_layout?`), and the
page is wrapped in the `.rhr-app` shell with the sidebar. In `top`: no sidebar anywhere, the module strip and the
module tab bars stay. Product-module pages (CRM, Billing, Accounting, Purchasing, Inventory, Survey, Reports,
Settings) therefore open inside the sidebar layout with the sidebar, exactly like the HR pages.

**Attendance clock.** *UI preferences → Attendance clock* chooses the clock of the whole site (plugin setting
`wktime_attendance_clock`): `Legacy ERPmine header clock` (the `clockINOUT` widget in the Redmine header, default),
`Modern floating clock (HR dock)` (the scraped `rhr-dock` pill) or `Both clocks`. With `modern` the HR shell renders
the dock and the legacy header widget is left out on HR shell pages; with `legacy` the dock is not rendered at all;
with `both` the header clock and the dock are both shown. A clock in/out from the header clock reloads the page, so the
dock's state and button match it. The *UI preferences* tab is split into blocks — Employee directory, Dashboards,
Display, Attendance clock, Navigation, Webhooks — one heading per block.

**Webhooks switch.** The same settings page carries the **Webhooks** box (plugin setting `wktime_hr_webhooks`).
Off means events are not queued and the webhook page shows the scraped warning; an installation that still has
the older `wk_setting` row `wktime_hr_webhooks_enabled` keeps working until the box is saved.

The HR screens use the `rhr-*` design taken from the modified HR plugin: the stylesheets and scripts live in
`assets/stylesheets/rhr/` and `assets/javascripts/rhr/`, the icon sprite in `app/views/wkbase/_rhr_sprite.html.erb`
and the sidebar in `app/views/wkbase/_rhr_aside.html.erb` (the scraped HR items from `WktimeHrNav`, with `aria-current`
on the page being viewed).

**The app shell is rendered on the server.** `app/views/layouts/rhr_app.html.erb` is a copy of Redmine's
`layouts/base.html.erb` whose `#content` wraps the view in `<div class="rhr-app">` + the sidebar + `<main class="rhr-main"
id="rhr-main">`, so the scraped markup is in the HTML the browser receives. `WktimeHelper#rhr_app_layout` picks that
layout for the `WktimeHrNav::SHELL_CONTROLLERS` pages in the left navigation layout and Redmine's own `base` for
everything else (and for the top layout); `WkbaseController` and `WkgrouppermissionController` declare it. The HR views
no longer carry a `<main class="rhr-main">` element of their own — the layout supplies it, and there is exactly one.
`app/views/wkbase/_rhr_shell.html.erb` is rendered on `view_layouts_base_body_top` for the shell controllers and emits
the icon sprite. What is left for the browser (`app/views/wkbase/_rhr_assets.html.erb`) is the `.rhr-topbar` for legacy
views that have none and the light/dark/auto theme toggle.

`rhr_bridge.css` (166 lines, scoped under `.rhr-app`) maps the remaining ERPmine tables, buttons and inputs onto
the same look. It is kept on purpose: 344 of the 546 view files under the `WktimeHrNav::SHELL_CONTROLLERS`
directories carry no `rhr-*` class of their own, and those partials are shared with the non-HR ERPmine pages, so
converting them would churn shared markup for a purely visual result.

### Tests

The suite is split in two, so the ERPmine pages and the Resource Planner are
handled (and run in CI) separately:

```sh
RAILS_ENV=test bundle exec rake wktime:test:erpmine   # test/hr without the planner files
RAILS_ENV=test bundle exec rake wktime:test:planner   # planner_*_test.rb and the planner parity test
RAILS_ENV=test bundle exec rails test plugins/redmine_wktime/test/hr   # both at once
```

`lib/tasks/wktime_test.rake` defines the two tasks: `erpmine` runs `test/hr/*_test.rb`
minus `planner_*` plus nothing else, `planner` runs `test/hr/planner_*_test.rb` and
`test/hr/resource_planner_parity_test.rb`. Both `exec bundle exec rails test <files>` from
the Redmine root.

`.github/workflows/ci.yml` runs the same two tasks as two separate jobs
(`suite: [erpmine, planner]`) against Redmine 7.0-stable on Ruby 3.3 with a
PostgreSQL 16 service: it checks out Redmine, links the plugin into
`redmine/plugins/redmine_wktime`, writes `config/database.yml` for postgres,
installs the gems (Redmine's Gemfile loads `plugins/*/Gemfile`, so the plugin's own gems
come along), runs `db:create db:migrate` then `redmine:plugins:migrate NAME=redmine_wktime`,
and finally `rake wktime:test:<suite>`.

`RAILS_ENV=test` is required: the plugin's helper boots `config/environment`, which otherwise boots the development
database (no `users.parent_id`, so every user fixture raises `NameError`).

The HR tests live in `test/hr` and use their own helper `test/wktime_test_helper.rb`, because Redmine's `test/test_helper.rb` requires
`mocha` (the bundle is configured with `BUNDLE_WITHOUT=test`).

The test database is rebuilt with the standard rake tasks, exactly like Redmine's own CI (`lib/tasks/ci.rake`):

```sh
RAILS_ENV=test bundle exec rake wktime:test_db:prepare
```

`db:drop`, `db:create` and `db:migrate` do the work; `db:migrate` loads `db/schema.rb`, which already holds the plugin tables.
Because those tables arrive from the schema dump, the plugin migration versions are recorded afterwards as
`wktime:test_db:mark_migrated` does (they are stored as `<version>-redmine_wktime`, the same rows production has), so
`RAILS_ENV=test bundle exec rake redmine:plugins:migrate NAME=redmine_wktime` is a no-op instead of failing on `DuplicateTable`.
`pgroonga` must already be installed in the cluster (a superuser creates it once); without it `db:migrate` fails on
`CREATE EXTENSION`.

ERPmine patches Redmine core classes from `lib/load_patch` and `lib/send_patch`. `init.rb` logs
`ERPmine: patch <file> not applied` and keeps booting, so after a Redmine upgrade verify them explicitly:

```sh
bundle exec rake wktime:patches:check RAILS_ENV=production
```

## Customization

For any Customization/Support, please contact us, our consulting team will be happy to help you

Adhi Software Pvt Ltd
12/B-35, 6th Cross Road
SIPCOT IT Park, Siruseri
Chengalpattu Dist
Tamilnadu - 603103
India

Website: [https://www.adhisoftware.co.in](https://www.adhisoftware.co.in)
Email: info@adhisoftware.co.in
Phone: +91 44 46612534

Here are the Customizations we have done for our clients:
1. Monthly Calendar - Puny Human
2. Supervisor Approvals - Fotonation
3. Hide Modules and Limit Non Submission Mail - Lyra Network

Please provide your rating at [https://www.redmine.org/plugins/wk-time](https://www.redmine.org/plugins/wk-time)

## Resources

**User guide**:

- [http://erpmine.org/attachments/download/115/ERPmine-User-Guide_v4.5.pdf](http://erpmine.org/attachments/download/115/ERPmine-User-Guide_v4.5.pdf)

**Overview presentation in open office format**:

- [https://erpmine.org/documents/1](https://erpmine.org/documents/1)

**Training Videos**:

- [https://www.youtube.com/watch?v=CUsSOdnNq70](https://www.youtube.com/watch?v=CUsSOdnNq70)
- [https://www.youtube.com/watch?v=hTgDepFzGXY](https://www.youtube.com/watch?v=hTgDepFzGXY)
- [https://www.youtube.com/watch?v=5IgBbhrVF4k](https://www.youtube.com/watch?v=5IgBbhrVF4k)
- [https://www.youtube.com/watch?v=ik4jgTMtbvU](https://www.youtube.com/watch?v=ik4jgTMtbvU)
- [https://www.youtube.com/watch?v=weZk70ReZXA]

**For more**:

- [http://erpmine.org/projects/erpmine/wiki/Resources](http://erpmine.org/projects/erpmine/wiki/Resources)

---

## Added Enterprise Enhancements

- **Users → General Details Fieldset:** Displays `Join date`, `Termination date`, `Birth date`, `Billing rate`, `Billing currency`, `Gender`, `Location`, and `Department` directly on Redmine's **Users → General** form (`view_users_form`).
- **Configurable Currencies Tab:** Dedicated **Currencies** tab in plugin settings (`wktime_custom_currencies`) with automatic deduplication.
- **CRM & Deals:**
  - `Toggle Kanban View` (pipeline & cards) on `/wkopportunity` and `/wkcrm`
  - `Export CSV` and `Export vCard` buttons
  - Live `Quick filter...` + `Save Filter Preset` / `Load Preset`
  - **CRM Contact** & **CRM Company** fields on Redmine issues (`wk_issues.contact_id`, `account_id`)
  - `Bulk Email` UI (`POST /wkcrm/bulk_email`, `WkCrmMailer`) & `WkWebhook` (`CRM Webhook URL` in CRM settings)
  - `WkCrmContactCustomField` & `WkOpportunityCustomField`
  - **CRM notes / timeline** (`wk_crm_notes`, `POST /wkcrmnotes`, `DELETE /wkcrmnotes/:id`) on lead, account, contact and
    opportunity; a **private** note is visible only to its author and to `A_CRM_PRVLG`
  - **Contact ↔ issue links** (`wk_crm_contact_issues`, `POST/DELETE /wkcrmcontactissues`); only issues the viewer can see are listed
  - **Saved list filters** (`wk_crm_queries`, `POST /wkcrmqueries`, `GET /wkcrmqueries/:id/apply`, `DELETE /wkcrmqueries/:id`):
    the filter hash is the same one the list keeps in `session[controller_name]`, so applying a query is a session write; filters are
    private or **shared** with every CRM reader
  - **Duplicate detection + merge** (`GET /wkcrmduplicates`, `POST /wkcrmduplicates/merge`): contacts grouped by e-mail or name,
    accounts by name; merging keeps the survivor and moves activities, opportunities, notes, issue links, invoices, contracts and
    spend entries; only `A_CRM_PRVLG` may merge
  - **Bulk actions** (`POST /wkcrmbulk`, `kind` = `lead` / `opportunity` / `contact`): the lead, opportunity and contact
    lists carry a checkbox column and a bulk bar (assign owner, change lead status, delete, or send an email to the
    selected records through `WkCrmMailer`); bulk delete requires `A_CRM_PRVLG`. `WkCrmMailer` now derives from
    `ActionMailer::Base` — Redmine's `Mailer` requires a `User` as the first argument of every action and raised
    `ArgumentError` for the address-based mail. The same helper serves the existing `POST /wkcrm/bulk_email` endpoint.
  - **Sales funnel report** (`report_sales_funnel` in the Reports screen, CSV/PDF export): one row per sales stage with
    opportunity count, amount and probability-weighted amount for the opportunities closing inside the date range
  - **CSV / vCard import** (`GET /wkcrmimport`, `POST /wkcrmimport`): contacts and accounts from a CSV, contacts from a
    `.vcf`; the CSV reader and the vCard reader are deterministic string parsers (no regex)
  - **Activity reminders** (`wk_crm_activities.reminder_on` / `reminder_done`, `GET /wkcrmreminders`,
    `POST /wkcrmreminders/:id/done`): a reminder date can be set on the activity form, due and upcoming (30 days)
    reminders are listed on the Reminders tab, and changing the date reopens a completed reminder
  - **Tags** (`wk_crm_tags`, `wk_crm_taggings`, `POST /wkcrmtags`, `DELETE /wkcrmtags/:id`, `GET /wkcrmtags`): a tag
    panel on the lead, account, contact and opportunity pages; names are shared case-insensitively, a record carries a tag
    once, `WkCrmTaggable#tagged_with` filters a list by tag, and only `A_CRM_PRVLG` may delete a tag everywhere
  - **Contact photo** (`wk_crm_contacts.photo_data` / `photo_content_type` / `photo_file_name`, `POST /wkcrmphotos`,
    `GET /wkcrmphotos/:id`, `DELETE /wkcrmphotos/:id`): PNG / JPEG / GIF up to 1 MB, served inline from the row, shown as
    a panel on the contact page and as a 32 px thumbnail in the contact list
  - **Recently viewed** (`wk_crm_recent_views`, `GET /wkcrmrecentviews`): opening a lead, account, contact or opportunity
    edit page upserts one row per user and record; the page lists the last 20 records by view time
  - **Per-project CRM settings** (`wk_crm_project_settings`, `GET/POST /wkcrmprojectsettings`): `A_CRM_PRVLG` can switch
    `tags`, `reminders`, `import` and `duplicates` off per project; with a `project_id` in the request the CRM tab bar
    drops the tabs of the disabled features (`WktimeHelper#crmFeatureEnabled`), without one every feature stays on
  - CRM entities take part in Redmine **search** and the **activity** feed: `WkCrmContact`, `WkAccount`, `WkLead` and
    `WkOpportunity` declare `acts_as_searchable` / `acts_as_event` / `acts_as_activity_provider` (types `wk_crm_contacts`,
    `wk_accounts`, `wk_leads`, `wk_opportunities`, registered in `init.rb`). Visibility goes through `WkCrmSearchable.visible(user)`,
    which checks the ERPmine CRM permissions (`A_CRM_PRVLG` / `B_CRM_PRVLG`) rather than Redmine roles.
    Note: when the `redmine_full_text_search` plugin is installed it replaces the search screen and only lists the types it
    maintains (issues, news, documents, files, wiki, messages, projects, changesets, changes), so the CRM results appear on a
    Redmine without that plugin (or when it is disabled); the activity feed always shows them.
- **Invoices, Expenses & Project Billing:**
  - Payment status badges (`Paid`, `Overdue`, `Draft`), `Print / Save PDF`, and `Invoice Calendar` view
  - Recurring invoices (`is_recurring`, `recurrence_interval`), `WkInvoiceMailer`, and secure public view (`GET /wkinvoice/public/:token`)
  - Token-based invoice template setting (`wktime_invoice_template`, `{{token}}` placeholders — not Liquid), `WkInvoiceCustomField`, and `WkExpenseCustomField`
  - Recurring monthly budget & alert threshold (`wk_projects.recurring_budget`, `budget_alert_percent`)
- **Resource & Planning:**
  - **My Resource Bookings (ERPmine)** widget for **My Page**
  - Server-backed **Resource Planner** pages (`/wkplanner`, `/wkplanner/capacity|forecast|balancing|dashboards`, and the planner leave screens under `/planner/leave`)
  - Planner **Gantt** (`/planner/gantt`, five tabs: Timeline · Workload · Dependencies · Plan vs baseline ·
    Project calendar), the four
    reports (`/planner/allocations|issues_chart|utilization|ghosts`), the two load charts
    (`/planner/users_chart|task_chart`), plan groups and plan task details (`/planner/plan_tasks/:id`), booking
    requests (`/planner/requests`), the per-project working calendar (`/planner/calendar`) and the planner panel of the
    issue page (`planner_issue_panel`)
- **Planner Gantt scheduling helpers** (`/planner/gantt`):
  - **Lowest progress** — `GET /planner/gantt/lowest_progress` (JSON: `{issues: [{id, subject, done_ratio,
    start_date, due_date, progress_date, lag_days}], count}`) lists the open issues whose progress date
    (`start + done% × span`) is behind today; the *Lowest progress* switch on the Dependencies tab highlights
    their bars on the canvas and their rows with a chip and, on the Plan vs baseline tab, prints the table with
    the days each issue is behind.
  - **Recalculate delays** — `POST /planner/gantt/recalculate_delays` (JSON: `{updated: [{id, from_id, to_id, delay,
    delay_working_days}], count, denied}`) rewrites every `precedes` link delay to the working-day distance
    between the predecessor's due date and the successor's start (the issues themselves are not moved); the button
    sits next to *Reschedule project*.
  - **Print / PDF** — the Gantt carries an `@media print` block (A4 landscape, no tabs/filters/tools/status panel,
    the label list and the timeline kept side by side); *Export PNG* saves the canvas.
  - **Long plans** — above `WkPlannerGantt::WINDOW_ROWS` (60) rows the timeline body scrolls in a viewport and the
    canvas, one viewport tall, repaints only the rows in view (the label list and the canvas share the scroller).
  - `WkplannerController` is split into concerns under `app/controllers/concerns/wkplanner_*.rb` (Gantt actions,
    calendar editor, Gantt writes, planning actions, leave, grid actions, CSV exports, plan/Gantt helpers); the
    controller keeps the filters' defaults, the permission checks, the layout and the grid loading.
- **Sample Data Rake Task:**
  ```bash
  bundle exec rake redmine:wktime:sample_data RAILS_ENV=production
  ```
  Idempotent — safe to re-run. The per-employee rows (documents, onboarding checklists, leave
  requests, performance goals) are attached to the existing active users (up to five), so create
  the employees first; with fewer than two active users the task prints a warning naming that and
  seeds the rest. Seeds demo data so the HR and CRM pages are not empty:
  HR user details (join/birth date, billing rate, currency, gender, employee id),
  Departments (`DP`), Positions (`PS`), Job Grades (`JG`), Cost Centers (`CC`) with
  employee assignment, 5 training courses (code, delivery, none mandatory, so the
  mandatory-training and compliance screens start empty as in the scrap), the four
  scrap leave types (Casual, Annual, Sick, Unpaid with their colour bands) plus the
  three further names the Resource Planner scrap's Request Leave form lists
  (Vacation, Personal, Other), two open
  requisitions that are not on the internal job board (REQ-0101, REQ-0102), published
  announcements awaiting acknowledgement, a clock-in without a clock-out for the team
  attendance review card, and an onboarding checklist per employee (taken from `wktime_onboarding_template` when set; each
  task's owner is the team its category names, and a task whose owner is blank is filled
  back in on a re-run);
  CRM sales stages (`SS`), 3 accounts plus a same-name duplicate (so the Duplicates tab
  has a group), 6 contacts with addresses, 2 leads, 3 opportunities with a sales stage,
  2 activities carrying a due and an upcoming reminder, 2 notes (one private), the tags
  `vip` / `renewal`, one shared saved lead filter, 2 recently viewed records and the
  CRM project settings rows for the first project.
  HR operations: the Germany – Berlin holiday calendar (New Year’s Day, International
  Women’s Day, Labour Day, German Unity Day, Christmas Day, Second Day of Christmas as
  yearly holidays, Good Friday / Easter Monday / Ascension Day as per-year occurrences for
  the current and next year, plus the four-day Year-end office closure), the holiday
  categories (Public, National, Regional, Company, Optional, Restricted), holiday
  groups/calendars with a global assignment, the 5 announcements of the demo tenant
  (two awaiting acknowledgement; rows written by an earlier seeder are replaced),
  document categories and one employment contract on three employees (never on the signed
  in user, whose My documents card stays empty), a performance cycle
  `H2 <year> review` (1 July – 31 December) with a self review for the signed in user
  plus goals/reviews/improvement plans, recruitment stages (Applied, Screening, Interview,
  Assessment, Offer, Hired, Rejected) + an open requisition with five candidates spread over
  the board, a scheduled video interview and a draft offer, 4 structure pay components
  (BASIC, HRA, TAX, PF) plus the 6 example components (HOUSING, COMMUTE, PENSION, HEALTH,
  ER_PENSION, UNPAID) with their tags / prorate / recurring / payslip-label fields, a
  structure with lines and revisions, a payroll group/legal entity/template/country (the
  country carries the payslip-content fields), payroll entity `RKDE` (RedmineKit Demo GmbH),
  the three locked periods the demo payslips belong to (August, September and October),
  the previous month left unlocked (the scrap's "Ended - not locked" pill) and the open
  current month, each locked period with a run and 3 issued payslips per employee
  (4 lines each; the signed in user's slips carry the scrap references
  RKDE-202608-000001 / RKDE-202609-000015 / RKDE-202610-000029 and print the period as a
  date range), the demo leave state (Annual leave 25 entitled with two requests waiting:
  this week Monday–Wednesday and 18 November; the other leave types carry no balance) and
  one report's sick day of 19 November still waiting for approval,
  an attendance policy (`DEMO-STD`: monthly timesheets,
  5-minute rounding, 30-minute break after 6 hours, 10-minute grace, 12-hour auto-close --
  both are filled back in on a policy seeded before those fields existed) assigned to the
  whole organization with
  clocked days for two team members (not the signed in user, whose My attendance card
  reads 0 h), joining dates spread over the year (the second seat joined 13 January seven
  years ago, the work anniversary the scrap's Upcoming events card shows) and the demo
  tenant's head in the `Chief Executive Officer` position of `Northwind Labs` with no
  manager, the HR Administrator (all 115 permissions) and
  Recruiter access roles with an assignment, a demo webhook, a pending timesheet request, a
  pending attendance correction, one audit-log row, the Resource Planner demo seeded in **every**
  active project that has the Issue tracking module (the planner reads issues through `Issue.visible`, so a
  project without that module shows nothing and is skipped) — the same set in each of them: 23 work issues
  spanning the three weeks before and the four after the demo week (parents, a closed one, an overdue one,
  priorities, estimates, progress, descriptions), a booking grid that runs across those seven weeks (7 work
  items on the demo week per employee — #16 - Dark mode polish (issue),
  Sprint planning (meeting), #25 - Macro library clean-up (issue), #38 - Warehouse schema
  (issue), Sprint review and demo (meeting) — plus one booking stored as 50 % of the day
  (Support rota (half day)) and one as 2 h a day (Course reading (2 h a day)) — the other six weeks carry
  3-4 bookings per person each: issue work, meetings, support and training), two saved
  planner views (a public *This week - issues* filter set and a private *This week - my
  bookings* one), two planner plan tasks (Sprint 12 delivery, Warehouse migration) that the
  matching issue bookings point at, two plan groups (Delivery holding *Sprint 12 delivery*,
  Infrastructure holding *Warehouse migration*), Sprint review and demo pinned (three demo issues pinned in all: Dark mode polish, Supplier portal,
  Barcode scanner roll-out), one pending
  booking request (Customer warehouse review), the Gantt demo (five precedes links with their working-day delays and three blocks
  links, a *Demo baseline*
  snapshot — refreshed on a re-run when the snapshot covers fewer rows than the project's Gantt, with the
  dates of three issues a few days earlier so the drift table is not all zeros — three pinned issues and two
  capacity overrides (6 h and 4 h a day) in the shared planner setting, and a project calendar: Saturday and
  Sunday as the non-working weekdays, five dated holidays across the current and the next year, the five
  recurring month-day holidays 01-01 / 05-01 / 08-15 / 10-02 / 12-25 and the 4/6/8 heatmap thresholds, per
  project — a calendar edited by hand is left alone, only the plain row an earlier run wrote is replaced) and 6 requests waiting in Leave Approvals:
  Personal 11/13/2026 "School event.", Vacation 11/16–19/2026 "Autumn holiday.",
  Vacation 12/28–31/2026 "Year-end break.", Vacation 01/11–15/2027 "Ski week.",
  Unpaid 02/15–19/2027 "Personal project.", Vacation 03/08–12/2027 "Spring trip.";
  a re-run removes the rows the previous run wrote before inserting them) and a branding logo (a navy tile with the letters RK, built pixel by pixel by
  the task — a re-run refreshes it while a logo you uploaded is left alone — and stored the way the Branding page stores it, in the `hr_branding` plugin
  setting, so *Remove the logo* and the sidebar logo work on a fresh install; the logo is
  drawn in the sidebar brand while the plugin setting *Show the company logo on HR pages*
  (`wktime_show_logo`, Settings → General) is on, which is the default).
  It aborts with a clear message if the plugin migrations have not been run.
