# Resource Planner — User Manual

*Written for someone who has never seen the planner. Every screen, every button, in the order you meet them.*

---

## 1. What this is

The **Resource Planner** is the place in Redmine where you plan work before it happens:

- **Gantt** — turns issues with dates into a timeline, checks whether tasks can start when they say they will, tracks dependencies, critical path and baselines.
- **Resource Planner (grid)** — books people's hours onto projects, issues and tasks; warns about conflicts and overbooking.
- **Capacity Planning / Forecast / Balancing** — shows whether the team has too much or too little work, and suggests what to move.
- **Utilization, Allocations, Ghost bookings, Charts** — reports on the same data.
- **Leave / Requests / Plan Tasks / Dashboard** — leave requests and approvals, generic work requests, plan-level tasks and groups, and your own dashboard of widgets.

### Who may open it

You need one of these roles: **Planner (`A_PLANNER`)**, **Employee (`A_EMP`)** or **Attendance (`A_ATTEND`)**. A report-only role (`V_REPORT`) does **not** open the planner.

### Reading or writing

- **Reading** any planner screen needs only the role above.
- **Write** actions additionally need the ordinary Redmine permission for that project:
  - change dates / status / delete an issue → **Edit issues**
  - add a task or subtask → **Add issues**
  - create or delete a dependency link → **Manage issue relations**
  - edit the project calendar → a planner management role (planner booking rights)

If you can see a screen but buttons fail with "not authorised", that second permission is missing.

---

## 2. Getting around

Top bar of every planner screen has seven sections:

`Dashboard` · `Gantt` · `Resource Planner` · `Capacity Planning` · `Leave` · `Requests` · `Plan Tasks`

`/planner` (or `/wkplanner`) opens your **landing page**: Dashboard by default. You can change it — on the Dashboard there is a **Landing page** choice (Dashboard / Planner / Capacity / Leave); it is remembered for you personally. If you have never chosen, the plugin-wide setting decides, else Dashboard.

Every screen keeps the current **Project / User / Group** filters when you move around, so you do not have to re-select them.

---

## 3. The Gantt screen

This is the heart of the planner. It has a **filter card**, then **five tabs**: Timeline, Workload, Dependencies, Plan vs baseline, **Project calendar**.

### 3.1 The filter card (always on top)

The Gantt prints cleanly: **File → Print** (or Save as PDF) uses an A4 landscape page with the tab bar, filters,
toolbar and status panel hidden and the issue list and timeline kept side by side. **Export PNG** saves the timeline
canvas as an image. A plan with more than 60 rows scrolls inside the timeline body and the timeline is redrawn with
the rows in view, so a long plan stays responsive.

| Control | What it does |
|---|---|
| **Project** | Show only one project, or *All* |
| **User** | Show only issues assigned to one person, or *All* |
| **Start date / Due date** | The visible window of the timeline. Leave both empty and the planner uses the span of the issues (or the current month) |
| **Apply** | Re-read the data with the chosen filters |
| **Export PNG** | Saves the timeline canvas as an image |
| **Zoom** | Day / Week / Month scale of the timeline. Changing it re-reads the page |
| **Leaf issues only** | Hide parent issues; show only issues without children (on by default) |
| **Include closed** | Include closed issues (off by default) |
| **Show actual** | Show logged hours next to planned hours (on by default) |
| **Color by status** | Colour bars by issue status and show a legend |

Only issues that have **both a start date and a due date** appear in the Gantt. An issue with one date missing is invisible here. The screen shows at most **300 issues**; when the selection is cut, a note under the filter card says so — narrow the filters to see the rest.

### 3.2 Tab: Timeline

Left: the task list (issue id, subject, chips, dates). Right: the canvas timeline. The two scroll together.

**Chips on a row**

| Chip | Meaning |
|---|---|
| **Pinned** | The issue is pinned — automatic moving leaves it where it is |
| **Delayed** | Past its due date and not finished (not closed, less than 100 %) |
| **Critical** | On the critical path (only when the Critical path switch is on) |
| **A date like 12/29** | "Soonest start" — the first day it could start if its predecessors were respected |
| **+3d / −2d** | Due-date drift against the captured baseline (when baseline display is on) |

**Doing things on the timeline**

| Action | Result |
|---|---|
| **Click a bar** | Opens the **status panel** for that issue |
| **Drag a bar sideways** | Moves the issue; its successors follow automatically |
| **Drag the right edge of a bar** | Changes the due date only (start and estimate stay) |
| **Shift + drag a bar** | Moves **every issue of that project** by the same number of days |
| **Click a bar, then ← / →** | Moves the issue one **working** day |
| **Shift + ← / →** | Moves the due date one **working** day (resize) |
| **Enter or Space** | Opens the status panel |
| **Escape** | Closes the status panel |
| **Hover a bar** | Opens the **notes drawer** with the last three journal notes |

**The tool row above the timeline**

- **Sort** — Start date / Due date / Done ratio / Subject.
- **Show dependency arrows** — draw the links on the canvas.
- **No mail on moves** — do not send notification mail for the moves you are about to make.
- **Apply** — save those three choices.
- **New task subject + start + due + assignee + Add task** — creates an issue right here (needs *Add issues*).

**The status panel** (shown after clicking a bar)

```
#262 Warehouse schema
STATUS [New ▾]  NOTE [____________]  ☐ No mail on moves  [Save status and note] [Close] [Pin]
[Add subtask______] [Add subtask] [Delete task]
```

- **Save status and note** — sets the status and/or writes a journal note in one go.
- **Pin** — pins/unpins the issue (see "What a pin does" below).
- **Add subtask** — creates a child issue that copies the parent's dates (and, when you have the relation permission, links *blocks* the parent).
- **Delete task** — only enabled for a **pristine** task: no children and no history besides its creation journal. For anything with history the button is disabled (its tooltip says why) and the server refuses it too.

### 3.3 Tab: Workload

Who is loaded, on which day.

- **Cards on top**: Planned hours, Actual hours, Overallocated people, Shortage days.
- **Histogram / Heatmap** toggle (top right):
  - **Histogram** — a small bar per day per person (planned in teal, actual in orange).
  - **Heatmap** — one coloured cell per day: grey = non-working/empty, green = free, pale yellow = busy, orange = near capacity, red = over.
- **Table**: one row per person, one column per day, plus Planned total, Actual total (if *Show actual*), and Shortage days.
- **Capacity column** is editable — the daily hours this person can take before counting as overloaded. Blank means the default **8 h**.
- **Save** (bottom line) stores the capacities **for the whole planner** (they are shared, not personal), and only a planner manager may change them.

Rules behind the numbers:

- **Planned hours** = the issue's *estimated hours* spread evenly over the **working days** between its start and due date.
- **Actual hours** = time entries logged on those issues, on the day they were logged.
- An issue with **no assignee or no estimate** adds nothing to the workload.
- A day counts as **overloaded** when planned **or** actual exceeds the capacity.
- If the project sets heatmap thresholds (see Project calendar), the **whole pane follows the project's ceiling**: the heatmap colours *and* the Shortage-days / Overallocated cards count a day overloaded at that ceiling instead of the per-person capacity.

Under the table, if *Resource graph* was switched on, a **resource graph strip** shows the daily peak per person.

### 3.4 Tab: Dependencies

The planning side of the timeline.

- **Critical path** checkbox — switches the CPM analysis on. It submits itself immediately.
- **Lowest progress** checkbox — marks the issues whose progress is behind their elapsed schedule (the progress date
  `start + done% × span` is before today and the issue is still open). Each such row gets a violet **`n d behind`**
  chip and a violet ring on its bar; the **Lowest progress** table (Plan vs baseline tab) lists the issue, its % done,
  its dates and the days it is behind. The same list is available as JSON at
  `GET /planner/gantt/lowest_progress?project_id=…` (`{issues: […], count}`).
- **Reschedule project** — moves every issue that breaks a dependency to its soonest legal start, keeping its working-day duration. Only dates move; **pinned issues are left alone** and listed in the answer.
- **Recalculate delays** — rewrites the stored delay of every `precedes` link to the working-day distance between the
  predecessor's due date and the successor's start (the day a link already adds is not counted). The issues are **not**
  moved: this only makes the links agree with the dates. JSON: `POST /planner/gantt/recalculate_delays`.
- **Soonest starts** table (only when something can start later) — issue, current start, soonest possible start, days to move.
- **Schedule** table — the forward/backward pass per issue: Early start / Early finish / Late start / Late finish / **Float (days)** / Link state (*Critical* or *OK*).
- **Add link**: Predecessor · Successor · Link type (`precedes`, `follows`, `blocks`, `blocked`) · **Delay (working days)** → **Add link**.
  - `precedes` / `follows` are **scheduling** links: they move dates and drive the critical path.
  - `blocks` / `blocked` are **warning-only**: they show in the list but never move anything.
- **Dependencies** table — each link with an editable **Delay (working days)**, its computed **Earliest start**, and its state (*violated* when the successor starts too early). Saving a delay moves the successor; deleting a scheduling link frees the successor (and everything behind it) back to the earliest day the remaining predecessors allow.
- **Critical path** table (when the switch is on) — the CPM pass: earliest/latest start and finish, float, and the list of critical issues; the heading shows the critical length in days.

### 3.5 Tab: Plan vs baseline

- **Capture baseline** with an optional label — stores today's start, due date, estimate and progress of every issue on screen.
- **Baseline drift** table — per issue: baseline start, baseline due, **start drift**, **due drift**, **estimate drift** (plus done drift in the data). Positive = later than the baseline, negative = earlier.
- The latest baseline is what the timeline chips and drift column compare against.
- **Lowest progress** table (when the *Lowest progress* switch on the Dependencies tab is on) — the issues behind their
  schedule: issue, % done, start, due and the days each one is behind.

### 3.6 Tab: Project calendar (also reachable as the page `/planner/calendar`)

This tab edits the working calendar of the project selected in the filter card — the filter row is the project picker, so there is no second one. The same editor is also a page of its own at `/planner/calendar` (with its own project dropdown). It holds:

| Setting | Meaning |
|---|---|
| **Non-working weekdays** | ISO weekdays (1 = Monday … 7 = Sunday) the project does not work |
| **Holidays (dates)** | One `YYYY-MM-DD` per line |
| **Recurring holidays** | `MM-DD` rules, one per line; `02-29` is skipped in years without a 29 Feb |
| **Three heatmap thresholds** | Light ≤ / Normal ≤ / Ceiling — the colour bands of the heatmap (`> ceiling` = over) |
| **Inherit global calendar** | Deletes the project row; the project falls back to the employee calendar |

A project calendar, once saved, **completely replaces** the employee calendar for that project. Without one, the planner uses the plugin's employee calendar, and if that has no data, Monday–Friday.

---

## 4. Resource Planner (grid) — `/planner/grid`

The booking board: who does what, when.

- **View**: Day / Week / Month, with **← / →** navigation, **Today**, a **Jump to date** field and a month picker.
- **Scope / Metric**: `all` vs `me` (only my own row) and *availability* vs *spent*.
- **Filters**: Project, User, Group, Item type (booking / leave / holiday / training / allocation), and a free-text search.
- **Saved views** — save the current filter set under a name (optionally public), re-apply or delete it from the list.
- **New booking** — pick user, project/issue or plan task, title, **booking type**:
  - **Time** — a start and end date-time,
  - **Hours** — a number of hours,
  - **Percent** — a percentage of the day.
- **Recurring**: *Repeat weekly until …*, with *skip weekends* and *skip holidays*.
- **Conflicts**: if the booking collides with another booking or with the person's capacity, the planner **does not save** — it comes back with the conflict list and an **Override and save** button.
- **Edit / delete / split** existing bookings; a **locked** booking cannot be edited.
- **Series**: *Apply to all* spreads the booking over consecutive days; the result lists the created series.
- **Daily schedule** rows show the bookings of the day; **Workload** shows booked vs capacity.
- **CSV export** of the current view.
- Bookings created for someone else need a planner-management role; everyone else books only for themselves.

---

## 5. The other screens

### Capacity Planning — `/planner/capacity`
KPI totals and a per-employee table for a date range: Available, Planned, Utilization, Remaining (idle), Overtime, Shortage days. Colour bands: available / busy / near capacity / overbooked. CSV + JSON available.

### Forecast — `/planner/forecast`
Cards for the next **30 / 60 / 90 / 180** days plus a 3-month per-employee table and the 90-day shortage per person as of a chosen date.

### Balancing — `/planner/balancing`
Suggestions for overbooked people:
- **Level** mode may reassign or delay.
- **Smooth** mode may only reassign (delays are shown as *withheld*).
- Each **stretch offer** shows current days → stretch days, per-day hours before/after and the end-date delta; **Apply** accepts it.
- Days nothing can be proposed for are listed with the **reason**.

### Utilization — `/planner/utilization`
Utilization report per person over a range with the same colour bands, plus a note explaining the calculation.

### Allocations — `/planner/allocations`
The workforce allocations of the range per project/person with allocated hours and totals.

### Ghost bookings — `/planner/ghosts`
Bookings whose project/issue or task no longer justifies them (tagged), so they can be cleaned up. Note at the top explains the rule.

### Charts
- **Issues chart** — planned load per issue, flagging issues over their estimate.
- **Users chart** — planned, capacity, utilization, peak load, shortage days per person.
- **Task chart** — plan-task load per task, unassigned work included.

### Leave / Leave approvals / New leave
My leave requests (type, start, due, days, reason), the approvals queue with **Approve / Reject** + comments, and the request form.

### Requests
Generic booking requests: my requests, pending requests, the request form (requester, employee, project, item type, start/due, title, note) and an approvals queue with **Approve / Reject** + comments. An approved request can become a plan task.

### Plan tasks
Groups and tasks: create a group, create a task in a group (open/closed), see booked hours per task; a task's detail page lists the bookings by person, when it came from a request, and can be closed.

### Dashboard
Your personal set of widgets (planned, available, remaining, utilization, overallocated …). Add a widget, move it up/down, remove it. Also where you pick your **landing page**.

---

## 6. The maths, in plain words

- **Working day** = not in the project's non-working weekdays, not one of its holidays, not a recurring holiday. Else the employee calendar (leave rules/holidays). Else Monday–Friday.
- **Duration (days)** = number of working days from start to due date, inclusive, at least 1.
- **Planned hours per day** = estimate ÷ working days of the span. Days before/after the visible window are ignored.
- **Earliest start of a successor** = first working day after the predecessor's due date, plus the link's **delay in working days**.
- **Cascade**: when an issue moves, it keeps its working-day duration; every successor that would start too early is pushed to its earliest legal start, keeping its own duration. Successors are **never pulled earlier** by a move.
- **Pin**: a pinned issue is held at its saved dates; its successors are placed around it, and if a predecessor needs it later, a **pin conflict** is reported instead of moving it.
- **Float** = working days between earliest finish and latest finish. **Float ≤ 0 = critical**.
- **Critical path**: forward pass from each issue's current start (clamped by predecessors). The backward pass runs per connected chain: every chain is anchored on its own latest finish, so each chain's zero-float tasks are critical (a task with no links is critical on its own). The longest chain gives the critical length.
- **Overload** = planned **or** actual hours on a day above the person's capacity (default 8 h, or the project's heatmap thresholds for the heatmap colours).
- **Baseline drift** = current date − baseline date, in calendar days.

---

## 7. Recipes

1. *"I want a clean plan for one project"* → Gantt → Project = your project → Apply → Dependencies → Add links → **Reschedule project** → check the Critical path table.
2. *"Alice has too much on Friday"* → Workload → look at Alice's Friday cell → red = over → open the issue and move it, or use Balancing → *smooth* to get a reassignment suggestion.
3. *"Show me only my issues"* → filter User = you → Apply.
4. *"Start the project calendar with Saturdays off and 25 Dec off"* → Project calendar → tick Saturday, add `2025-12-25` → Save → Gantt (dates and durations now respect it).
5. *"Compare with the plan we agreed"* → Plan vs baseline → Capture baseline (label "Kick-off") → later open it and read **due drift**.
6. *"Add two days of delay between task A and task B"* → Dependencies → Add link: A, B, `precedes`, delay **2** → Add link. The two working days are stored on the link (as calendar days) and applied to every later move and to the critical path.
7. *"Book 4 h of Alice on the redesign on Tuesday"* → Resource Planner → New booking → user Alice, item = issue, **Hours** 4, date Tuesday → Save.
8. *"Bob is off next week"* → Leave → Request leave (or the Leave approvals queue for the manager).
9. *"A booking is in the way, but I need it anyway"* → the conflict screen → **Override and save**.
10. *"Who is overloaded over the next 90 days?"* → Forecast.

---

## 8. Troubleshooting

| Symptom | Cause / fix |
|---|---|
| An issue does not appear in the Gantt | It has no start date, no due date, or it is a parent (untick *Leaf issues only*) |
| A chip says *Soonest 12/29* but the bar is earlier | The issue starts before its predecessor allows — use Reschedule or move it |
| Pressing ← on a bar does nothing | The write needs *Edit issues*, and the browser must have refreshed after a server restart (the JS and the view are cached). |
| Workload shows a person I did not expect | Only people with planned or actual hours appear |
| Heatmap colours ignore my capacity numbers | The project has heatmap thresholds — the project thresholds win on the heatmap |
| A booking is refused | Conflict with another booking or with capacity — use Override and save |
| A task cannot be deleted | It has children or journal history ("not pristine") — the Delete button is disabled and says so on hover |

---

## 9. Glossary

**Anchor** · the first date a scheduling pass starts from. **Cascade** · automatic pushing of dependent issues. **Float** · slack in working days. **Critical path** · the chain with zero float. **Pin** · a frozen issue. **Baseline** · a saved snapshot of dates/estimate/progress. **Ghost booking** · a booking whose working item no longer explains it. **Pristine issue** · an issue with no children and no journal history beyond creation.
