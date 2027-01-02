class WkPlannerGantt
  # The data of the planner Gantt screen: the issue rows of the timeline and the
  # workload pane. Planned effort is the issue estimate spread evenly over the
  # assignee's working days of its start-to-due range; actual effort is the time
  # entries logged against the issue, on the day they were logged.
  DEFAULT_THRESHOLD = 8.0
  MAX_ROWS = 300
  # Above this many rows the timeline switches to the windowed viewport: the canvas
  # is one viewport tall and repaints the rows in view, so a long plan stays
  # responsive.
  WINDOW_ROWS = 60
  TRUNCATED_KEY = :wk_planner_rows_truncated
  # The "Color by status" palette; a status takes the colour of its position.
  STATUS_COLORS = %w[#0d6e6e #2e7d32 #ef6c00 #5e35b1 #0891b2 #c62828 #6d4c41 #546e7a].freeze

  Row = Struct.new(:id, :subject, :project_id, :project_name, :start_date, :due_date,
                   :assigned_to_id, :status_id, :status_name, :closed, :done_ratio,
                   :parent_id, :leaf, :estimated_hours, :version_id, :version_name,
                   :version_due, :tracker_id, keyword_init: true)

  class << self
    # The issue rows of the timeline: visible issues with a start and a due date,
    # optionally narrowed to a project and an assignee. Leaf-only and the closed
    # filter follow the pane settings.
    def rows(project_id = nil, filters = {})
      filters = (filters || {}).symbolize_keys
      scope = Issue.visible(User.current).where.not(:start_date => nil).where.not(:due_date => nil)
      scope = scope.where(:project_id => project_id) if project_id.present?
      scope = scope.where(:assigned_to_id => filters[:user_id].to_i) if filters[:user_id].present?
      # the leaf and closed switches narrow the SQL so the row cap counts the
      # rows the caller asked for, not the ones it will drop afterwards
      if leaf_only?(filters)
        scope = scope.where.not(:id => Issue.where.not(:parent_id => nil).select(:parent_id))
      end
      unless include_closed?(filters)
        closed = IssueStatus.where(:is_closed => true).pluck(:id)
        scope = scope.where.not(:status_id => closed) if closed.any?
      end
      fetched = scope.order(:start_date, :id).limit(MAX_ROWS + 1).to_a
      Thread.current[TRUNCATED_KEY] = fetched.size > MAX_ROWS
      issues = fetched.first(MAX_ROWS)
      return [] if issues.empty?

      ids = issues.map(&:id)
      parents = Issue.where(:parent_id => ids).distinct.pluck(:parent_id)
      statuses = IssueStatus.where(:id => issues.map(&:status_id).uniq)
                            .pluck(:id, :name, :is_closed).to_h { |id, name, closed| [id, [name, closed]] }
      projects = Project.where(:id => issues.map(&:project_id).uniq).pluck(:id, :name).to_h
      versions = Issue.where(:id => ids).where.not(:fixed_version_id => nil)
                      .pluck(:id, :fixed_version_id)
                      .to_h
      version_rows = Version.where(:id => versions.values.uniq)
                            .pluck(:id, :name, :effective_date).to_h { |id, name, due| [id, [name, due]] }

      list = issues.map do |issue|
        status_name, closed = statuses[issue.status_id] || [issue.status.to_s, issue.closed?]
        version_id = versions[issue.id]
        version = version_id.present? ? version_rows[version_id] : nil
        Row.new(:id => issue.id, :subject => issue.subject.to_s,
                :project_id => issue.project_id, :project_name => projects[issue.project_id].to_s,
                :start_date => issue.start_date, :due_date => issue.due_date,
                :assigned_to_id => issue.assigned_to_id, :status_id => issue.status_id,
                :status_name => status_name.to_s, :closed => closed == true,
                :done_ratio => issue.done_ratio.to_i, :parent_id => issue.parent_id,
                :leaf => !parents.include?(issue.id),
                :estimated_hours => issue.estimated_hours.to_f,
                :version_id => version_id, :version_name => version&.at(0),
                :version_due => version&.at(1), :tracker_id => issue.tracker_id)
      end
      list
    end

    # True when the last rows() call had to cut the selection at MAX_ROWS.
    def rows_truncated?
      Thread.current[TRUNCATED_KEY] == true
    end

    def leaf_only?(filters)
      filters[:leaf_only].to_s != '0'
    end

    def include_closed?(filters)
      filters[:include_closed].to_s == '1'
    end

    # Planned hours per assignee and date: the issue estimate spread evenly over
    # the assignee's working days in the inclusive start-to-due range. An issue
    # without an assignee, without an estimate, with the start after the due date
    # or without a working day books nothing.
    def planned(rows, from, to)
      from = from.to_date
      to = to.to_date
      result = Hash.new { |hash, key| hash[key] = Hash.new(0.0) }
      rows.each do |row|
        next if row.assigned_to_id.blank? || row.estimated_hours.to_f <= 0
        next if row.start_date.blank? || row.due_date.blank?
        next if row.due_date.to_date < row.start_date.to_date
        days = (row.start_date.to_date..row.due_date.to_date)
               .select { |date| working_day?(row.assigned_to_id, date, row.project_id) }
        next if days.empty?
        per_day = row.estimated_hours.to_f / days.size
        days.each do |date|
          next if date < from || date > to
          result[row.assigned_to_id][date] += per_day
        end
      end
      result
    end

    # Actual hours per user and date from the time entries logged on the rows'
    # issues inside the range.
    def actual(rows, from, to)
      from = from.to_date
      to = to.to_date
      ids = rows.map(&:id)
      return {} if ids.empty?
      entries = TimeEntry.visible(User.current).where(:issue_id => ids, :spent_on => from..to)
                         .group(:user_id, :spent_on).sum(:hours)
      result = {}
      entries.each do |(user_id, spent_on), hours|
        date = spent_on.to_date
        (result[user_id] ||= {})[date] = (result[user_id][date] || 0.0) + hours.to_f
      end
      result
    end

    # The workload pane: planned and actual hours per employee and date, the
    # daily totals, the peaks, and who is over their capacity.
    #
    # +over_hours+ is the project's heatmap ceiling when the project sets one:
    # a day then counts overloaded on the same rule that colours the heatmap
    # red, so the cards, the table and the cells never disagree.
    def workload(rows, from, to, thresholds = {}, over_hours = nil)
      from = from.to_date
      to = to.to_date
      days = (from..to).to_a
      planned = planned(rows, from, to)
      actual = actual(rows, from, to)
      user_ids = (planned.keys + actual.keys).uniq
      names = User.where(:id => user_ids).pluck(:id, :firstname, :lastname)
                  .to_h { |id, first, last| [id, "#{first} #{last}".strip] }

      users = user_ids.map do |user_id|
        capacity = threshold_for(user_id, thresholds)
        limit = over_hours.to_f > 0 ? over_hours.to_f : capacity
        planned_days = planned[user_id] || {}
        actual_days = actual[user_id] || {}
        over_days = days.count do |date|
          planned_days[date].to_f > limit + 0.001 || actual_days[date].to_f > limit + 0.001
        end
        { :user_id => user_id, :name => names[user_id].to_s, :capacity => capacity,
          :over_limit => limit,
          :planned => days.map { |date| planned_days[date].to_f.round(2) },
          :actual => days.map { |date| actual_days[date].to_f.round(2) },
          :planned_total => planned_days.values.sum.round(2),
          :actual_total => actual_days.values.sum.round(2),
          :planned_peak => planned_days.values.max.to_f.round(2),
          :actual_peak => actual_days.values.max.to_f.round(2),
          :overloaded_days => over_days }
      end.sort_by { |row| [-row[:planned_total], row[:name]] }

      planned_by_day = days.map { |date| planned.values.sum { |bucket| bucket[date].to_f }.round(2) }
      actual_by_day = days.map { |date| actual.values.sum { |bucket| bucket[date].to_f }.round(2) }
      { :days => days, :users => users, :planned_by_day => planned_by_day,
        :actual_by_day => actual_by_day,
        :planned_total => planned_by_day.sum.round(2),
        :actual_total => actual_by_day.sum.round(2),
        :overloaded_days => users.sum { |row| row[:overloaded_days] },
        :overloaded_people => users.count { |row| row[:overloaded_days].to_i > 0 } }
    end

    # The hours a person may book on a day before they count as overloaded: the
    # per-assignee override, else the daily threshold.
    def threshold_for(user_id, thresholds = {})
      thresholds ||= {}
      value = thresholds[user_id.to_s] || thresholds[user_id]
      hours = value.to_f
      hours > 0 ? hours.round(2) : DEFAULT_THRESHOLD
    end

    # The legend of the "Color by status" mode: one entry per status with its
    # colour and how many rows carry it.
    def status_legend(rows)
      palette = {}
      rows.map(&:status_id).uniq.each_with_index { |status_id, index| palette[status_id] = STATUS_COLORS[index % STATUS_COLORS.size] }
      rows.group_by(&:status_id).map do |status_id, list|
        { :status_id => status_id, :name => list.first.status_name.to_s,
          :color => palette[status_id], :count => list.size }
      end.sort_by { |entry| [-entry[:count], entry[:name]] }
    end

    # The version deadline markers of the range: one per version with a due date
    # inside it.
    def version_markers(rows, from, to)
      from = from.to_date
      to = to.to_date
      rows.select { |row| row.version_id.present? && row.version_due.present? }
          .map { |row| { :version_id => row.version_id, :name => row.version_name.to_s,
                         :due_date => row.version_due.to_date } }
          .select { |marker| marker[:due_date] >= from && marker[:due_date] <= to }
          .uniq.sort_by { |marker| [marker[:due_date], marker[:name]] }
    end

    # ---------- Phase 4: the scheduling side of the timeline ----------

    # The rows in the order the task list shows them.
    def sort_rows(rows, sort = 'start')
      key = sort.to_s
      case key
      when 'due' then rows.sort_by { |row| [row.due_date.to_s, row.id] }
      when 'done' then rows.sort_by { |row| [-row.done_ratio.to_i, row.start_date.to_s, row.id] }
      when 'subject' then rows.sort_by { |row| [row.subject.to_s.downcase, row.id] }
      else rows.sort_by { |row| [row.start_date.to_s, row.id] }
      end
    end

    # The dependency graph of the rows: the scheduling links (precedes/follows,
    # which drive the dates and the critical path) and the blocking links
    # (blocks/blocked, which only warn). Every edge carries the delay in
    # working days and whether the successor breaks it.
    def relations(rows)
      ids = rows.map(&:id)
      return [] if ids.empty?
      by_id = rows.to_h { |row| [row.id, row] }
      links = IssueRelation.where(:issue_from_id => ids, :issue_to_id => ids).order(:id).to_a
      links.map do |link|
        kind, from_id, to_id = relation_direction(link)
        next nil if kind.nil?
        from_row = by_id[from_id]
        to_row = by_id[to_id]
        next nil if from_row.nil? || to_row.nil?
        delay = link.delay.to_i
        user_id = edge_user(to_row, from_row)
        working = delay_working_days(user_id, from_row.due_date, delay, to_row.project_id)
        earliest = earliest_start(user_id, from_row.due_date, working, to_row.project_id)
        { :id => link.id, :from_id => from_id, :to_id => to_id,
          :type => kind == 'blocking' ? 'blocks' : 'precedes', :kind => kind,
          :delay => delay, :delay_working_days => working,
          :earliest_start => earliest, :violated => to_row.start_date.to_date < earliest }
      end.compact
    end

    # 'scheduling' for precedes/follows, 'blocking' for blocks/blocked, nil for
    # the relations that are not a dependency (relates, duplicates, copies).
    def relation_direction(link)
      type = link.relation_type.to_s
      if type == IssueRelation::TYPE_PRECEDES
        ['scheduling', link.issue_from_id, link.issue_to_id]
      elsif type == IssueRelation::TYPE_FOLLOWS
        ['scheduling', link.issue_to_id, link.issue_from_id]
      elsif type == IssueRelation::TYPE_BLOCKS
        ['blocking', link.issue_from_id, link.issue_to_id]
      elsif type == IssueRelation::TYPE_BLOCKED
        ['blocking', link.issue_to_id, link.issue_from_id]
      end
    end

    # True when the dependency edges hold no cycle. Only the scheduling edges
    # drive the dates, but a cycle through a blocking link is a bad plan too,
    # so the check walks every edge.
    def cycle_free?(edges)
      ids = (edges.map { |edge| edge[:from_id] } + edges.map { |edge| edge[:to_id] }).uniq
      !topological_order_for(ids, edges).nil?
    end

    # The scheduling edges in dependency order (predecessor before successor);
    # nil when the edges form a cycle.
    def topological_order(rows, edges)
      topological_order_for(rows.map(&:id), edges)
    end

    def topological_order_for(ids, edges)
      outgoing = Hash.new { |hash, key| hash[key] = [] }
      incoming = Hash.new(0)
      ids.each { |id| incoming[id] += 0 }
      edges.each do |edge|
        outgoing[edge[:from_id]] << edge[:to_id]
        incoming[edge[:to_id]] += 1
      end
      queue = ids.select { |id| incoming[id].zero? }
      order = []
      until queue.empty?
        id = queue.shift
        order << id
        outgoing[id].each do |to_id|
          incoming[to_id] -= 1
          queue << to_id if incoming[to_id].zero?
        end
      end
      order.size == ids.size ? order : nil
    end

    # The critical path (CPM): the forward pass asks when an issue can start at
    # the earliest given its predecessors and their delays, the backward pass
    # asks how late it may finish before the project slips. An issue with no
    # float (earliest finish == latest finish) is on the critical path.
    #
    # The backward pass is anchored on the finish of the issue's OWN project (a
    # project whose tasks end early keeps slack, and one project never borrows
    # the deadline of another), and the critical length is the longest project
    # span of the selection.
    def critical_length(groups, earliest_finish, earliest_start)
      groups.map do |members|
        finish = members.map { |id| earliest_finish[id] }.compact.max
        start = members.map { |id| earliest_start[id] }.compact.min
        finish.nil? || start.nil? ? 0 : (finish - start).to_i + 1
      end.max.to_i
    end

    def critical_path(rows, edges)
      empty = { :issues => [], :critical_ids => [], :length_days => 0, :cycle => false }
      return empty if rows.empty?
      scheduling = edges.select { |edge| edge[:kind] == 'scheduling' }
      order = topological_order(rows, scheduling)
      return empty.merge(:cycle => true) if order.nil?
      by_id = rows.to_h { |row| [row.id, row] }
      preds = Hash.new { |hash, key| hash[key] = [] }
      succs = Hash.new { |hash, key| hash[key] = [] }
      scheduling.each do |edge|
        succs[edge[:from_id]] << edge
        preds[edge[:to_id]] << edge
      end

      earliest_start = {}
      earliest_finish = {}
      order.each do |id|
        row = by_id[id]
        start = row.start_date.to_date
        preds[id].each do |edge|
          finish = earliest_finish[edge[:from_id]]
          next if finish.nil?
          candidate = add_working_days(edge_user(row, by_id[edge[:from_id]]), finish,
                                       1 + edge[:delay_working_days].to_i, row.project_id)
          start = candidate if candidate > start
        end
        earliest_start[id] = start
        earliest_finish[id] = advance_working_days(user_for(row), start, duration_days(row) - 1, row.project_id)
      end

      groups = order.group_by { |id| by_id[id].project_id }.values
      anchor_finish = {}
      groups.each do |members|
        finish = members.map { |id| earliest_finish[id] }.compact.max
        members.each { |id| anchor_finish[id] = finish }
      end

      latest_start = {}
      latest_finish = {}
      order.reverse_each do |id|
        row = by_id[id]
        latest = anchor_finish[id]
        succs[id].each do |edge|
          successor_latest = latest_start[edge[:to_id]]
          next if successor_latest.nil?
          # the edge is measured on the successor's calendar, the way the forward
          # pass and the edge list measure it
          limit = add_working_days(edge_user(by_id[edge[:to_id]], row), successor_latest,
                                   -(1 + edge[:delay_working_days].to_i), by_id[edge[:to_id]].project_id)
          latest = limit if limit < latest
        end
        latest_finish[id] = latest
        latest_start[id] = advance_working_days(user_for(row), latest, -(duration_days(row) - 1), row.project_id)
      end

      issues = rows.map do |row|
        float = working_days_between(user_for(row), earliest_finish[row.id], latest_finish[row.id], row.project_id)
        { :id => row.id, :subject => row.subject.to_s,
          :earliest_start => earliest_start[row.id], :earliest_finish => earliest_finish[row.id],
          :latest_start => latest_start[row.id], :latest_finish => latest_finish[row.id],
          :duration_days => duration_days(row), :float_days => float,
          :critical => float <= 0 }
      end
      { :issues => issues,
        :critical_ids => issues.select { |entry| entry[:critical] }.map { |entry| entry[:id] },
        :length_days => critical_length(groups, earliest_finish, earliest_start), :cycle => false }
    end

    # When every issue could start at the earliest once its predecessors and
    # their delays are honoured: the "soonest start" marker of the timeline.
    def soonest_start(rows, edges)
      scheduling = edges.select { |edge| edge[:kind] == 'scheduling' }
      order = topological_order(rows, scheduling)
      return {} if order.nil?
      by_id = rows.to_h { |row| [row.id, row] }
      earliest_finish = {}
      result = {}
      order.each do |id|
        row = by_id[id]
        constraints = scheduling.select { |edge| edge[:to_id] == id }
                                .map do |edge|
          finish = earliest_finish[edge[:from_id]]
          next nil if finish.nil?
          add_working_days(edge_user(row, by_id[edge[:from_id]]), finish,
                           1 + edge[:delay_working_days].to_i, row.project_id)
        end.compact
        start = row.start_date.to_date
        start = constraints.max if constraints.any? && constraints.max > start
        result[id] = constraints.max if constraints.any?
        earliest_finish[id] = advance_working_days(user_for(row), start, duration_days(row) - 1, row.project_id)
      end
      result
    end

    # The issues that are past their due date and not finished.
    def delayed?(row, today = Date.current)
      return false if row.due_date.blank?
      return false if row.closed || row.done_ratio.to_i >= 100
      row.due_date.to_date < today.to_date
    end

    def delayed_issues(rows, today = Date.current)
      rows.select { |row| delayed?(row, today) }.map(&:id)
    end

    # One entry per project that holds a delayed issue.
    def delayed_projects(rows, today = Date.current)
      rows.select { |row| delayed?(row, today) }
          .group_by(&:project_id)
          .map do |project_id, list|
            { :project_id => project_id, :name => list.first.project_name.to_s, :count => list.size,
              :earliest_due => list.map { |row| row.due_date.to_date }.min,
              :latest_due => list.map { |row| row.due_date.to_date }.max }
          end
          .sort_by { |entry| [entry[:earliest_due].to_s, entry[:name]] }
    end

    # The progress of every project of the rows (weighted by the estimate when
    # there is one) and its least advanced issues.
    def project_progress(rows, lowest = 3)
      rows.group_by(&:project_id).map do |project_id, list|
        weights = list.map { |row| row.estimated_hours.to_f }
        total = weights.sum
        ratio = if total > 0
                  list.each_with_index.sum { |row, index| row.done_ratio.to_i * weights[index] } / total
                else
                  list.sum { |row| row.done_ratio.to_i }.to_f / list.size
                end
        lagging = list.sort_by { |row| [row.done_ratio.to_i, row.due_date.to_s, row.id] }.first(lowest)
        { :project_id => project_id, :name => list.first.project_name.to_s,
          :issues => list.size, :done_ratio => ratio.round.to_i,
          :lowest => lagging.map { |row| { :id => row.id, :subject => row.subject.to_s,
                                           :done_ratio => row.done_ratio.to_i,
                                           :due_date => row.due_date } } }
      end.sort_by { |entry| [entry[:done_ratio], entry[:name]] }
    end

    # The progress date of an issue: where its done percentage places it on its
    # own start..due span. nil when the span is unknown.
    def progress_date(row)
      return nil if row.start_date.blank? || row.due_date.blank?
      span = (row.due_date.to_date - row.start_date.to_date).to_i
      row.start_date.to_date + (span * row.done_ratio.to_i / 100)
    end

    # True when the calendar time the issue has used is ahead of the progress it
    # reports: the progress date sits behind today and the issue is still open.
    def behind_schedule?(row, today = Date.current)
      return false if row.closed || row.done_ratio.to_i >= 100
      date = progress_date(row)
      date.present? && date < today.to_date
    end

    # The issues whose progress lags the elapsed schedule, the most behind
    # first, with the days each one is behind: the lowest-progress list of the
    # Gantt, on the same progress date easy_gantt's lowest_progress_tasks uses.
    def lowest_progress(rows, today = Date.current)
      rows.select { |row| behind_schedule?(row, today) }
          .map do |row|
            date = progress_date(row)
            { :id => row.id, :subject => row.subject.to_s,
              :done_ratio => row.done_ratio.to_i,
              :start_date => row.start_date, :due_date => row.due_date,
              :progress_date => date, :lag_days => (today.to_date - date).to_i }
          end
          .sort_by { |entry| [entry[:progress_date], entry[:id]] }
    end

    # The ids of the rows above, the shape the highlight of the timeline reads.
    def lowest_progress_ids(rows, today = Date.current)
      lowest_progress(rows, today).map { |entry| entry[:id] }
    end

    # The resource graph strip: the daily load of every person of the workload
    # pane (the heavier of the planned and the actual hours) with its peak and
    # the days over capacity.
    def resource_graph(rows, from, to, thresholds = {}, over_hours = nil)
      data = workload(rows, from, to, thresholds, over_hours)
      users = data[:users].map do |user|
        load = user[:planned].each_with_index.map do |planned, index|
          [planned.to_f, user[:actual][index].to_f].max.round(2)
        end
        { :user_id => user[:user_id], :name => user[:name], :capacity => user[:capacity],
          :over_limit => user[:over_limit],
          :load => load, :peak => load.max.to_f.round(2),
          :overloaded_days => user[:overloaded_days] }
      end
      { :days => data[:days], :users => users,
        :total_by_day => data[:days].each_with_index.map do |_date, index|
          (data[:planned_by_day][index].to_f + data[:actual_by_day][index].to_f).round(2)
        end }
    end

    # The working days of the half open span (+from+, +to+]: the count is 0 when
    # the two are the same day and 1 when +to+ is the next working day after
    # +from+.
    def working_days_between(user_id, from_date, to_date, project_id = nil)
      return 0 if from_date.nil? || to_date.nil?
      from = from_date.to_date
      to = to_date.to_date
      return 0 if to <= from
      count = 0
      date = from
      guard = 0
      while date < to && guard < 3000
        guard += 1
        date += 1
        count += 1 if working_day?(user_id, date, project_id)
      end
      count
    end

    # The stretch proposals of the leveling screen: an issue whose estimate
    # spread over its working days alone overfills a person-day can be stretched
    # (its due date moved out, the same estimate spread over more days) when no
    # colleague is free. Smoothing (mode 'smooth') holds the end date fixed and
    # reports the stretch as withheld. Answers one entry per issue:
    # { issue_id, subject, user_id, current_days, stretch_days,
    #   end_date_delta_days, per_day_before, per_day_after, residual_over_hours,
    #   kind ('stretch' | 'stretch_withheld') }.
    def stretch_proposals(rows, from, to, hours_per_day = DEFAULT_THRESHOLD, mode = 'level')
      capacity = hours_per_day.to_f
      capacity = DEFAULT_THRESHOLD if capacity <= 0
      proposals = []
      rows.each do |row|
        next if row.assigned_to_id.blank? || row.estimated_hours.to_f <= 0
        next if row.start_date.blank? || row.due_date.blank?
        span = duration_days(row)
        next if span <= 0
        per_day = row.estimated_hours.to_f / span
        next if per_day <= capacity + 0.001
        ceil_days = (row.estimated_hours.to_f / capacity).ceil
        added = ceil_days - span
        next if added <= 0
        new_due = add_working_days(row.assigned_to_id, row.due_date.to_date, added, row.project_id)
        after = row.estimated_hours.to_f / ceil_days
        proposals << { :issue_id => row.id, :subject => row.subject.to_s,
                       :user_id => row.assigned_to_id, :current_days => span,
                       :stretch_days => added,
                       :end_date_delta_days => (new_due - row.due_date.to_date).to_i,
                       :per_day_before => per_day.round(2), :per_day_after => after.round(2),
                       :residual_over_hours => [after - capacity, 0.0].max.round(2),
                       :kind => mode.to_s == 'smooth' ? 'stretch_withheld' : 'stretch' }
      end
      proposals.sort_by { |entry| [-entry[:per_day_before], entry[:issue_id].to_i] }
    end

    # The working day count the stored calendar delay of a relation stands for.
    def delay_working_days(user_id, due_date, delay, project_id = nil)
      return 0 if due_date.nil? || delay.to_i <= 0
      working_days_between(user_id, due_date.to_date, due_date.to_date + delay.to_i, project_id)
    end

    # The calendar delay a number of working days stands for, the shape the
    # issue relation stores.
    def calendar_delay_for(user_id, due_date, working_days, project_id = nil)
      return 0 if due_date.nil? || working_days.to_i <= 0
      (add_working_days(user_id, due_date.to_date, working_days.to_i, project_id) - due_date.to_date).to_i
    end

    # The first day the successor of a link may start: the working day after the
    # predecessor's due date, advanced by the working-day delay.
    def earliest_start(user_id, due_date, working_delay = 0, project_id = nil)
      return nil if due_date.nil?
      add_working_days(user_id, due_date.to_date, 1 + working_delay.to_i, project_id)
    end

    # Adds (+count+) working days to a date; a negative count walks back. The
    # walk is capped so a calendar without working days cannot loop forever.
    def add_working_days(user_id, date, count, project_id = nil)
      return date if date.nil? || count.to_i.zero?
      step = count.to_i > 0 ? 1 : -1
      remaining = count.to_i.abs
      current = date.to_date
      guard = 0
      while remaining > 0 && guard < 3000
        guard += 1
        current += step
        remaining -= 1 if working_day?(user_id, current, project_id)
      end
      current
    end

    # The last working day of a span of +span+ working days starting on +start+.
    def advance_working_days(user_id, start, span, project_id = nil)
      add_working_days(user_id, start, span.to_i, project_id)
    end

    # The working days an issue covers (at least one).
    def duration_days(row)
      return 1 if row.start_date.blank? || row.due_date.blank?
      start = row.start_date.to_date
      due = row.due_date.to_date
      return 1 if due <= start
      count = working_days_between(row.assigned_to_id, start - 1, due, row.project_id)
      count < 1 ? 1 : count
    end

    # The prior working day on or before the given day (a backward calendar
    # skip), so a late constraint never lands on a non-working day.
    def prior_working_on_or_before(date, project_id = nil, user_id = nil)
      return nil if date.nil?
      current = date.to_date
      guard = 0
      while guard < 3000 && !working_day?(user_id, current, project_id)
        guard += 1
        current -= 1
      end
      current
    end

    # The signed count of working days from one day to another, both rounded to
    # a working day first: 0 when they are the same working day, positive when
    # the second is later, negative when earlier.
    def working_day_offset(from, to, project_id = nil, user_id = nil)
      return 0 if from.nil? || to.nil?
      a = next_working_on_or_after(from, project_id, user_id)
      b = next_working_on_or_after(to, project_id, user_id)
      return 0 if a == b
      if b > a
        working_days_between(user_id, a, b, project_id)
      else
        -working_days_between(user_id, b, a, project_id)
      end
    end

    # The next working day on or after the given day (a forward calendar skip).
    def next_working_on_or_after(date, project_id = nil, user_id = nil)
      return nil if date.nil?
      current = date.to_date
      guard = 0
      while guard < 3000 && !working_day?(user_id, current, project_id)
        guard += 1
        current += 1
      end
      current
    end

    # True when the day is a working day: the project calendar of the row when
    # that project has one (it overrides the employee calendar), else the
    # employee calendar (WkLeaveRule), else the Monday-to-Friday week.
    def working_day?(user_id, date, project_id = nil)
      return false if date.nil?
      calendar = project_calendar(project_id)
      return calendar.working?(date) unless calendar.nil?
      # the employee calendar check goes through the capacity cache: the leave
      # rule queries per call and the planner walks whole date ranges
      return WkPlannerCapacity.working_date?(user_id, date) if user_id.present?
      !WkLeaveRule.non_working_week_days.include?(date.cwday)
    end

    # The project calendar of the current thread, memoized per project id so a
    # page render reads the row once.
    def project_calendar(project_id)
      return nil if project_id.blank?
      store = (Thread.current[:wk_planner_project_calendars] ||= {})
      return store[project_id] if store.key?(project_id)
      store[project_id] = WkPlannerProjectCalendar.effective(project_id)
    end

    def reset_project_calendars!
      Thread.current[:wk_planner_project_calendars] = nil
    end

    # ---------- the per-project calendar, the reconciler and the scheduler ----------

    # The duration check of an issue: the hours the working-day span stands for
    # (working days x hours per day) against the estimate. A round-divergence is
    # a divergence unless an explicit tolerance (hours) says otherwise: with a
    # tolerance the two diverge only when the gap is larger than it.
    # reason: no_estimate (nothing to compare) > unscheduled (no dates) >
    # diverged > ok.
    def duration_verdict(row, hours_per_day = DEFAULT_THRESHOLD, tolerance = nil)
      hours = hours_per_day.to_f
      hours = DEFAULT_THRESHOLD if hours <= 0
      estimated = row.estimated_hours.to_f
      if estimated <= 0
        return { :diverged => false, :implied_hours => nil, :reason => 'no_estimate',
                 :tolerance => tolerance, :duration_days => nil }
      end
      if row.start_date.blank? || row.due_date.blank?
        return { :diverged => false, :implied_hours => nil, :reason => 'unscheduled',
                 :tolerance => tolerance, :duration_days => nil }
      end
      days = duration_days(row)
      implied = (days * hours).round(2)
      diverged = if tolerance.nil?
                   implied.round != estimated.round
                 else
                   (implied - estimated).abs > tolerance.to_f
                 end
      { :diverged => diverged, :implied_hours => implied,
        :reason => diverged ? 'diverged' : 'ok', :tolerance => tolerance,
        :duration_days => days }
    end

    # The forward and backward pass of the dependency graph from an anchor date
    # (PLAN FROM A START DATE): a source task starts on the anchor, a successor
    # on the first working day after its predecessor's finish plus the delay in
    # working days. An issue without a start or a due date - and, transitively,
    # every successor of it - is unscheduled and left out of the pass.
    def schedule(rows, edges, anchor = nil, fixed = {})
      empty = { :tasks => [], :critical_ids => [], :unscheduled => [], :anchor => nil, :cycle => false }
      return empty if rows.empty?
      scheduling = edges.select { |edge| edge[:kind] == 'scheduling' }
      order = topological_order(rows, scheduling)
      return empty.merge(:cycle => true) if order.nil?

      unscheduled = rows.select { |row| row.start_date.blank? || row.due_date.blank? }.map(&:id)
      changed = true
      while changed
        changed = false
        scheduling.each do |edge|
          next unless unscheduled.include?(edge[:from_id])
          next if unscheduled.include?(edge[:to_id])
          unscheduled << edge[:to_id]
          changed = true
        end
      end
      planned_rows = rows.reject { |row| unscheduled.include?(row.id) }
      return empty.merge(:unscheduled => unscheduled) if planned_rows.empty?

      by_id = planned_rows.to_h { |row| [row.id, row] }
      order = order.select { |id| by_id.key?(id) }
      start_date = (anchor.presence || planned_rows.map { |row| row.start_date.to_date }.min).to_date
      pinned = (fixed || {}).transform_keys(&:to_i)

      early_start = {}
      early_finish = {}
      order.each do |id|
        row = by_id[id]
        fixed_start = pinned[id]
        start = fixed_start.present? ? fixed_start.to_date : start_date
        unless fixed_start.present?
          scheduling.select { |edge| edge[:to_id] == id }.each do |edge|
            finish = early_finish[edge[:from_id]]
            next if finish.nil?
            candidate = add_working_days(edge_user(row, by_id[edge[:from_id]]), finish,
                                         1 + edge[:delay_working_days].to_i, row.project_id)
            start = candidate if candidate > start
          end
        end
        early_start[id] = start
        early_finish[id] = advance_working_days(user_for(row), start, duration_days(row) - 1, row.project_id)
      end

      # The backward pass runs per weakly connected component, each anchored at
      # the latest early finish of its own sinks (a component never pushes the
      # float of another one).
      components = weak_components(order, scheduling)
      anchor_finish = {}
      components.each do |members|
        finish = members.map { |id| early_finish[id] }.compact.max
        members.each { |id| anchor_finish[id] = finish }
      end

      late_start = {}
      late_finish = {}
      order.reverse_each do |id|
        row = by_id[id]
        latest = anchor_finish[id]
        scheduling.select { |edge| edge[:from_id] == id }.each do |edge|
          successor_late = late_start[edge[:to_id]]
          next if successor_late.nil?
          limit = add_working_days(edge_user(by_id[edge[:to_id]], row), successor_late,
                                   -(1 + edge[:delay_working_days].to_i), by_id[edge[:to_id]].project_id)
          latest = limit if limit < latest
        end
        late_finish[id] = latest
        late_start[id] = advance_working_days(user_for(row), latest, -(duration_days(row) - 1), row.project_id)
      end

      tasks = planned_rows.map do |row|
        float = working_days_between(user_for(row), early_finish[row.id], late_finish[row.id], row.project_id)
        { :id => row.id, :subject => row.subject.to_s, :early_start => early_start[row.id],
          :early_finish => early_finish[row.id], :late_start => late_start[row.id],
          :late_finish => late_finish[row.id], :duration_days => duration_days(row),
          :float_days => float, :critical => float <= 0 }
      end
      { :tasks => tasks, :critical_ids => tasks.select { |task| task[:critical] }.map { |task| task[:id] },
        :unscheduled => unscheduled, :anchor => start_date, :cycle => false,
        :end_date => early_finish.values.max, :components => components.size }
    end

    # The weakly connected components of the scheduling edges: the groups of
    # issues that push each other, so each group is anchored on its own.
    def weak_components(ids, edges)
      parent = {}
      ids.each { |id| parent[id] = id }
      find = lambda do |id|
        root = id
        root = parent[root] while parent[root] != root
        root
      end
      edges.each do |edge|
        next unless parent.key?(edge[:from_id]) && parent.key?(edge[:to_id])
        a = find.call(edge[:from_id])
        b = find.call(edge[:to_id])
        parent[a] = b unless a == b
      end
      ids.group_by { |id| find.call(id) }.values
    end

    # The dates a move of one issue pushes its successors to: the moved issue
    # keeps its working-day duration from the new start, every successor that
    # would start before its earliest start (the predecessor's finish plus the
    # working-day delay of the link) is pushed to that day with its own
    # duration kept. An issue whose dates already satisfy the link is left
    # alone. A PINNED member (pinned_ids) is held at its saved dates and the
    # dependents propagate from the held date; when the unclamped earliest start
    # of a pinned member lands strictly after its pin, the pin conflict is
    # collected. Answers { :updated => { issue_id => { start, due } },
    # :pin_conflicts => [{ predecessor, pinned_task, required_date, pinned_date }] }.
    def cascade_updates(rows, edges, moved_id, new_start, pinned_ids = [], new_due = nil)
      updated = {}
      conflicts = []
      by_id = rows.to_h { |row| [row.id, row] }
      row = by_id[moved_id]
      return { :updated => updated, :pin_conflicts => conflicts } if row.nil? || new_start.nil?
      pinned = Array(pinned_ids).map(&:to_i)
      start = new_start.to_date
      due = new_due.present? ? new_due.to_date :
                              advance_working_days(user_for(row), start, duration_days(row) - 1, row.project_id)
      updated[row.id] = { :start => start, :due => due }

      scheduling = edges.select { |edge| edge[:kind] == 'scheduling' }
      order = topological_order(rows, scheduling)
      return { :updated => updated, :pin_conflicts => conflicts } if order.nil?
      order.each do |id|
        next if id == row.id
        successor = by_id[id]
        next if successor.nil?
        constraints = scheduling.select { |edge| edge[:to_id] == id }.map do |edge|
          predecessor = updated[edge[:from_id]]
          if predecessor.nil?
            source = by_id[edge[:from_id]]
            predecessor = source && source.due_date.present? ? { :due => source.due_date.to_date } : nil
          end
          next nil if predecessor.nil? || predecessor[:due].nil?
          earliest_start(edge_user(successor, by_id[edge[:from_id]]), predecessor[:due],
                         edge[:delay_working_days], successor.project_id)
        end.compact
        next if constraints.empty?
        earliest = constraints.max
        if pinned.include?(id)
          if successor.start_date.present? && earliest > successor.start_date.to_date
            conflicts << { :predecessor => row.id, :pinned_task => id,
                           :required_date => earliest,
                           :pinned_date => successor.start_date.to_date }
          end
          next
        end
        next if successor.start_date.present? && successor.start_date.to_date >= earliest
        new_due = advance_working_days(user_for(successor), earliest, duration_days(successor) - 1,
                                       successor.project_id)
        updated[id] = { :start => earliest, :due => new_due }
      end
      { :updated => updated, :pin_conflicts => conflicts }
    end



    def user_for(row)
      row.assigned_to_id
    end

    # The calendar a scheduling edge is measured on: the successor's assignee,
    # else the predecessor's. Every place that turns an edge's stored calendar
    # delay into working days - the edge list, the CPM, the schedule pass, the
    # soonest start and the cascade - uses this one rule, so they always agree.
    def edge_user(successor, predecessor)
      successor.assigned_to_id || predecessor&.assigned_to_id
    end
  end
end
