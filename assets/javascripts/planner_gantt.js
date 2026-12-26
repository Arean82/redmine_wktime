// The planner Gantt timeline: one bar per issue row drawn on a canvas, with the
// day/week/month zoom, the today line and the version deadline markers. The
// rows come from the page's JSON blob; the task list on the left is server
// rendered, so the row height here must match the .rp-gantt-row height (34px).
(function () {
  var ROW_HEIGHT = 34;
  var HEADER_HEIGHT = 30;
  var BAR_HEIGHT = 18;
  var DAY_WIDTH = { day: 36, week: 20, month: 9 };
  var DEFAULT_COLOR = '#0d6e6e';
  var TODAY_COLOR = '#c62828';
  var VERSION_COLOR = '#1565c0';

  function parseJson(id, fallback) {
    var node = document.getElementById(id);
    if (!node) return fallback;
    try {
      var parsed = JSON.parse(node.textContent || 'null');
      return parsed == null ? fallback : parsed;
    } catch (e) {
      return fallback;
    }
  }

  function csrfToken() {
    var auth = parseJson('rp-auth-json', {});
    return auth.csrf || '';
  }

  function parseDate(text) {
    var parts = String(text || '').split('-');
    if (parts.length < 3) return null;
    var year = Number(parts[0]);
    var month = Number(parts[1]);
    var day = Number(parts[2]);
    if (!year || !month || !day) return null;
    return new Date(year, month - 1, day);
  }

  function dayIndex(date, from) {
    return Math.round((date.getTime() - from.getTime()) / 86400000);
  }

  function isoDate(date) {
    var pad = function (n) { return String(n).padStart(2, '0'); };
    return date.getFullYear() + '-' + pad(date.getMonth() + 1) + '-' + pad(date.getDate());
  }

  function exportPng() {
    var canvas = document.getElementById('rp-gantt-canvas');
    if (!canvas) return;
    var link = document.createElement('a');
    link.download = 'planner-gantt.png';
    link.href = canvas.toDataURL('image/png');
    link.click();
  }

  // The bar geometry of the last paint: the row index, the day span and the
  // project, so a drag on the canvas can tell which project row was pulled.
  var layout = { from: null, dayWidth: 0, rows: [] };

  // The dependency arrows: from the end of the predecessor bar to the start of
  // the successor bar. A violated link is drawn in red, dashed; a blocking link
  // carries no dates so it is drawn in grey with a diamond head.
  function drawLinks(ctx, data, dayWidth, totalDays) {
    var rows = data.rows || [];
    var index = {};
    rows.forEach(function (row, i) { index[row.id] = i; });
    (data.relations || []).forEach(function (edge) {
      var fromIndex = index[edge.from_id];
      var toIndex = index[edge.to_id];
      if (fromIndex === undefined || toIndex === undefined) return;
      var fromRow = rows[fromIndex];
      var toRow = rows[toIndex];
      var fromDue = parseDate(fromRow.due);
      var toStart = parseDate(toRow.start);
      if (!fromDue || !toStart) return;
      var x1 = Math.min(dayIndex(fromDue, layout.from), totalDays - 1) * dayWidth + dayWidth - 2;
      var x2 = Math.max(dayIndex(toStart, layout.from), 0) * dayWidth + 2;
      var offset = layout.scrollTop || 0;
      var y1 = HEADER_HEIGHT + fromIndex * ROW_HEIGHT + ROW_HEIGHT / 2 - offset;
      var y2 = HEADER_HEIGHT + toIndex * ROW_HEIGHT + ROW_HEIGHT / 2 - offset;
      var color = edge.violated ? '#c62828' : (edge.kind === 'blocking' ? '#8494a6' : '#355070');
      ctx.strokeStyle = color;
      ctx.fillStyle = color;
      if (edge.kind === 'blocking') ctx.setLineDash([2, 2]);
      ctx.beginPath();
      var midX = x1 + 8;
      ctx.moveTo(x1, y1);
      ctx.lineTo(midX, y1);
      ctx.lineTo(midX, y2);
      ctx.lineTo(x2, y2);
      ctx.stroke();
      ctx.setLineDash([]);
      ctx.beginPath();
      ctx.moveTo(x2, y2);
      ctx.lineTo(x2 - 5, y2 - 3);
      ctx.lineTo(x2 - 5, y2 + 3);
      ctx.closePath();
      ctx.fill();
    });
  }

  // The timeline fills the column it sits in. The fit is the wrap width divided by
  // the days shown: the week and month zooms are drawn at that fit, the day zoom at
  // 1.8x of it so zooming in still shows more detail and scrolls. A span whose own
  // day width is already wider than the fit (a long range) keeps its width.
  var FIT_RATIO = { day: 1.8, week: 1, month: 1 };

  function fittedDayWidth(canvas, totalDays, baseDayWidth, zoom) {
    var wrap = canvas.parentNode;
    var available = wrap && wrap.clientWidth ? wrap.clientWidth : 0;
    if (!available || totalDays <= 0) return baseDayWidth;

    var ratio = FIT_RATIO[zoom] || 1;
    return Math.max(baseDayWidth, (available / totalDays) * ratio);
  }

  function paint(app) {
    var data = parseJson('rp-gantt-json', null);
    var canvas = document.getElementById('rp-gantt-canvas');
    if (!data || !canvas) return;

    var rows = data.rows || [];
    var from = parseDate(data.from);
    var to = parseDate(data.to);
    if (!from || !to || rows.length === 0) return;

    var days = data.workload && data.workload.days ? data.workload.days : [];
    var totalDays = days.length > 0 ? days.length : dayIndex(to, from) + 1;
    var dayWidth = fittedDayWidth(canvas, totalDays, DAY_WIDTH[data.zoom] || DAY_WIDTH.week, data.zoom);
    var width = Math.max(totalDays * dayWidth, 600);
    var fullHeight = HEADER_HEIGHT + rows.length * ROW_HEIGHT;

    // A long plan paints one viewport of rows at a time: the wrapper keeps the
    // full height so the label list and the canvas scroll together, the canvas
    // is one viewport tall and is painted again with the rows that are in view.
    // A short plan keeps the single full-height canvas it always had.
    var scroller = document.querySelector('.rp-gantt-body-window');
    var wrap = canvas.parentNode;
    var scrollTop = scroller ? scroller.scrollTop : 0;
    var height = scroller ? Math.min(scroller.clientHeight, fullHeight) : fullHeight;
    if (scroller) {
      wrap.style.height = fullHeight + 'px';
      canvas.style.transform = 'translateY(' + scrollTop + 'px)';
    }
    var ratio = window.devicePixelRatio || 1;

    layout = { from: from, dayWidth: dayWidth, rows: [], windowed: !!scroller, scrollTop: scrollTop };

    canvas.width = width * ratio;
    canvas.height = height * ratio;
    canvas.style.width = width + 'px';
    canvas.style.height = height + 'px';

    var ctx = canvas.getContext('2d');
    ctx.setTransform(ratio, 0, 0, ratio, 0, 0);
    ctx.clearRect(0, 0, width, height);
    ctx.font = '11px -apple-system, "Segoe UI", Roboto, Helvetica, Arial, sans-serif';
    ctx.textBaseline = 'middle';

    // header
    ctx.fillStyle = '#f4f7fb';
    ctx.fillRect(0, 0, width, HEADER_HEIGHT);
    ctx.fillStyle = '#66768a';
    var labelEvery = data.zoom === 'month' ? 7 : (data.zoom === 'week' ? 3 : 1);
    for (var d = 0; d < totalDays; d += 1) {
      var date = new Date(from.getTime() + d * 86400000);
      var x = d * dayWidth;
      if (date.getDay() === 0 || date.getDay() === 6) {
        ctx.fillStyle = '#eef2f7';
        ctx.fillRect(x, HEADER_HEIGHT, dayWidth, height - HEADER_HEIGHT);
        ctx.fillStyle = '#66768a';
      }
      if (d % labelEvery === 0) {
        var label = data.zoom === 'month'
          ? (date.getDate() === 1 ? date.toLocaleDateString(undefined, { month: 'short' }) : String(date.getDate()))
          : date.getDate() + '/' + (date.getMonth() + 1);
        ctx.fillText(label, x + 3, HEADER_HEIGHT / 2);
      }
    }
    ctx.strokeStyle = '#e2e9f3';
    ctx.beginPath();
    ctx.moveTo(0, HEADER_HEIGHT);
    ctx.lineTo(width, HEADER_HEIGHT);
    ctx.stroke();

    // row separators
    ctx.strokeStyle = '#f1f5f9';
    for (var r = 0; r < rows.length; r += 1) {
      var y = HEADER_HEIGHT + r * ROW_HEIGHT - scrollTop;
      if (y < -ROW_HEIGHT || y > height + ROW_HEIGHT) continue;
      ctx.beginPath();
      ctx.moveTo(0, y + ROW_HEIGHT);
      ctx.lineTo(width, y + ROW_HEIGHT);
      ctx.stroke();
    }

    // baseline bars: a thin outline of the captured span, under the real bar
    if (data.show_baseline) {
      rows.forEach(function (row, index) {
        var base = row.baseline || {};
        var baseStart = parseDate(base.start);
        var baseDue = parseDate(base.due);
        if (!baseStart || !baseDue) return;
        var startIndex = Math.max(dayIndex(baseStart, from), 0);
        var endIndex = Math.min(dayIndex(baseDue, from), totalDays - 1);
        if (endIndex < startIndex) return;
        var bx = startIndex * dayWidth + 2;
        var bw = Math.max((endIndex - startIndex + 1) * dayWidth - 4, 6);
        var by = HEADER_HEIGHT + index * ROW_HEIGHT + ROW_HEIGHT - 6 - scrollTop;
        if (by < -ROW_HEIGHT || by > height + ROW_HEIGHT) return;
        ctx.strokeStyle = '#1565c0';
        ctx.setLineDash([3, 2]);
        ctx.strokeRect(bx, by, bw, 4);
        ctx.setLineDash([]);
      });
    }

    // bars
    rows.forEach(function (row, index) {
      var start = parseDate(row.start);
      var due = parseDate(row.due);
      if (!start || !due) return;
      var startIndex = Math.max(dayIndex(start, from), 0);
      var endIndex = Math.min(dayIndex(due, from), totalDays - 1);
      if (endIndex < startIndex) return;
      var x = startIndex * dayWidth + 2;
      var w = Math.max((endIndex - startIndex + 1) * dayWidth - 4, 6);
      var y = HEADER_HEIGHT + index * ROW_HEIGHT + (ROW_HEIGHT - BAR_HEIGHT) / 2 - scrollTop;
      if (y < -ROW_HEIGHT || y > height + ROW_HEIGHT) return;
      var color = data.color_by_status ? (row.status_color || DEFAULT_COLOR) : DEFAULT_COLOR;
      layout.rows.push({ id: row.id, project_id: row.project_id, x: x, y: y, w: w, h: BAR_HEIGHT });

      ctx.fillStyle = color;
      var radius = 4;
      ctx.beginPath();
      ctx.moveTo(x + radius, y);
      ctx.lineTo(x + w - radius, y);
      ctx.quadraticCurveTo(x + w, y, x + w, y + radius);
      ctx.lineTo(x + w, y + BAR_HEIGHT - radius);
      ctx.quadraticCurveTo(x + w, y + BAR_HEIGHT, x + w - radius, y + BAR_HEIGHT);
      ctx.lineTo(x + radius, y + BAR_HEIGHT);
      ctx.quadraticCurveTo(x, y + BAR_HEIGHT, x, y + BAR_HEIGHT - radius);
      ctx.lineTo(x, y + radius);
      ctx.quadraticCurveTo(x, y, x + radius, y);
      ctx.closePath();
      ctx.fill();

      var done = Number(row.done_ratio || 0);
      if (done > 0) {
        ctx.fillStyle = 'rgba(255, 255, 255, 0.35)';
        ctx.fillRect(x, y, Math.max(w * Math.min(done, 100) / 100, 2), BAR_HEIGHT);
      }

      // critical path: a dark ring around the bar
      if (data.critical && row.critical) {
        ctx.strokeStyle = '#8f1d12';
        ctx.lineWidth = 2;
        ctx.strokeRect(x, y, w, BAR_HEIGHT);
        ctx.lineWidth = 1;
      }

      // lowest progress: the violet ring of a task behind its schedule, the
      // colour of the chip of the list above the canvas
      if (data.show_lowest && row.lowest_progress) {
        ctx.strokeStyle = '#5b2a7a';
        ctx.lineWidth = 2;
        ctx.strokeRect(x - 1, y - 1, w + 2, BAR_HEIGHT + 2);
        ctx.lineWidth = 1;
      }

      // delayed: a red mark at the right end of the bar
      if (row.delayed) {
        ctx.fillStyle = '#c62828';
        ctx.beginPath();
        ctx.arc(x + w, y + BAR_HEIGHT / 2, 4, 0, Math.PI * 2);
        ctx.fill();
      }

      // soonest start: a diamond where the issue could start once its
      // predecessors are honoured
      var soonest = parseDate(row.soonest_start);
      if (soonest && soonest.getTime() !== start.getTime()) {
        var sx = Math.max(dayIndex(soonest, from), 0) * dayWidth + dayWidth / 2;
        ctx.fillStyle = '#1565c0';
        ctx.beginPath();
        ctx.moveTo(sx, y - 5);
        ctx.lineTo(sx + 5, y + 1);
        ctx.lineTo(sx, y + 7);
        ctx.lineTo(sx - 5, y + 1);
        ctx.closePath();
        ctx.fill();
      }

      if (w > 40) {
        ctx.fillStyle = '#ffffff';
        var text = '#' + row.id;
        ctx.fillText(text, x + 6, y + BAR_HEIGHT / 2);
      }
    });

    if (data.show_delays) drawLinks(ctx, data, dayWidth, totalDays);

    // version deadline markers
    (data.versions || []).forEach(function (marker) {
      var due = parseDate(marker.due_date);
      if (!due) return;
      var index = dayIndex(due, from);
      if (index < 0 || index >= totalDays) return;
      var x = index * dayWidth + dayWidth - 1;
      ctx.strokeStyle = VERSION_COLOR;
      ctx.setLineDash([4, 3]);
      ctx.beginPath();
      ctx.moveTo(x, HEADER_HEIGHT);
      ctx.lineTo(x, height);
      ctx.stroke();
      ctx.setLineDash([]);
      ctx.fillStyle = VERSION_COLOR;
      ctx.fillRect(x - 3, HEADER_HEIGHT - 5, 7, 7);
      if (data.zoom !== 'month') {
        ctx.fillText(marker.name || '', x + 4, 10);
      }
    });

    // today line
    var today = parseDate(isoDate(new Date()));
    var todayIndex = dayIndex(today, from);
    if (todayIndex >= 0 && todayIndex < totalDays) {
      var tx = todayIndex * dayWidth + dayWidth / 2;
      ctx.strokeStyle = TODAY_COLOR;
      ctx.beginPath();
      ctx.moveTo(tx, HEADER_HEIGHT);
      ctx.lineTo(tx, height);
      ctx.stroke();
      ctx.fillStyle = TODAY_COLOR;
      ctx.beginPath();
      ctx.arc(tx, HEADER_HEIGHT, 4, 0, Math.PI * 2);
      ctx.fill();
    }
  }

  // Dragging a bar moves the whole project row: the pointer travels a number of
  // day columns and the project is posted to /planner/gantt/drag with that day
  // delta. The days are calendar days, the same unit the server shifts by.
  function barAt(canvas, event) {
    var rect = canvas.getBoundingClientRect();
    var x = event.clientX - rect.left;
    var y = event.clientY - rect.top;
    var rowIndex = Math.floor((y - HEADER_HEIGHT) / ROW_HEIGHT);
    if (rowIndex < 0) return null;
    for (var i = 0; i < layout.rows.length; i += 1) {
      var bar = layout.rows[i];
      if (bar.x <= x && x <= bar.x + bar.w && bar.y <= y && y <= bar.y + bar.h) {
        var edge = 6;
        var zone = 'middle';
        if (x <= bar.x + edge) zone = 'left';
        else if (x >= bar.x + bar.w - edge) zone = 'right';
        return { bar: bar, zone: zone };
      }
    }
    return null;
  }

  function daysFromPixels(startX, endX, dayWidth) {
    return Math.round((endX - startX) / dayWidth);
  }

  function attachDrag(app) {
    var canvas = document.getElementById('rp-gantt-canvas');
    if (!canvas) return;
    var drag = null;
    canvas.addEventListener('mousedown', function (event) {
      var hit = barAt(canvas, event);
      if (!hit) return;
      drag = { bar: hit.bar, zone: hit.zone, startX: event.clientX };
      event.preventDefault();
    });
    canvas.addEventListener('mouseup', function (event) {
      if (!drag) return;
      var days = daysFromPixels(drag.startX, event.clientX, layout.dayWidth || DAY_WIDTH.week);
      var bar = drag.bar;
      var zone = drag.zone;
      drag = null;
      if (days === 0) {
        openStatusPanel(bar.id);
        return;
      }
      var target;
      if (event.shiftKey) target = projectDragUrl(bar, days);
      else if (zone === 'right') target = issueResizeUrl(bar, days);
      else if (zone === 'left') target = issueMoveUrl(bar, days);
      else target = issueMoveUrl(bar, days);
      postForm(target, null);
    });
  }

  // The bar drag moves the issue (its successors follow through the cascade);
  // a shift-drag moves the whole project row.
  function projectDragUrl(bar, days) {
    if (!bar.project_id) return null;
    var data = parseJson('rp-gantt-json', {}) || {};
    return { url: '/planner/gantt/drag', fields: {
      project_id: String(bar.project_id), days: String(days),
      silent: data.silent_mail ? '1' : '0', start: data.from || '', end: data.to || '',
      zoom: data.zoom || 'week'
    } };
  }

  function issueMoveUrl(bar, days) {
    var data = parseJson('rp-gantt-json', {}) || {};
    return { url: '/planner/gantt/issues/' + bar.id + '/move', fields: {
      id: String(bar.id), days: String(days), silent: data.silent_mail ? '1' : '0',
      start: data.from || '', end: data.to || '', zoom: data.zoom || 'week'
    } };
  }

  // The bar edge drag resizes the issue: the due date moves, the start stays.
  function issueResizeUrl(bar, days) {
    var data = parseJson('rp-gantt-json', {}) || {};
    return { url: '/planner/gantt/issues/' + bar.id + '/duration', fields: {
      id: String(bar.id), days: String(days), silent: data.silent_mail ? '1' : '0',
      start: data.from || '', end: data.to || '', zoom: data.zoom || 'week'
    } };
  }

  function postForm(target, fields) {
    if (!target) return;
    var body = new URLSearchParams();
    var source = fields || target.fields;
    Object.keys(source).forEach(function (key) { body.append(key, source[key]); });
    fetch(target.url, {
      method: 'POST',
      credentials: 'same-origin',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded', 'X-Requested-With': 'XMLHttpRequest',
                 'X-CSRF-Token': csrfToken() },
      body: body.toString()
    }).then(function () { window.location.reload(); }).catch(function () { window.location.reload(); });
  }

  // The inline status + note panel of a bar: the bar click opens it, the form
  // posts the status change and the journal note to the issue.
  function openStatusPanel(issueId) {
    var panel = document.getElementById('rp-gantt-status-panel');
    var form = document.getElementById('rp-gantt-status-form');
    if (!panel || !form) return;
    var data = parseJson('rp-gantt-json', {}) || {};
    var row = (data.rows || []).filter(function (entry) { return entry.id === issueId; })[0];
    if (!row) return;
    var title = document.getElementById('rp-gantt-status-issue');
    if (title) title.textContent = '#' + row.id + ' ' + (row.subject || '');
    var idField = document.getElementById('rp-gantt-status-id');
    if (idField) idField.value = String(row.id);
    form.action = '/planner/gantt/issues/' + row.id + '/status_note';
    var pinForm = document.getElementById('rp-gantt-pin-form');
    if (pinForm) pinForm.action = '/planner/gantt/issues/' + row.id + '/pin';
    var subtaskForm = document.getElementById('rp-gantt-subtask-form');
    if (subtaskForm) subtaskForm.action = '/planner/gantt/issues/' + row.id + '/subtasks';
    var deleteForm = document.getElementById('rp-gantt-task-delete-form');
    if (deleteForm) deleteForm.action = '/planner/gantt/issues/' + row.id;
    // the task may only be deleted while it has no children and no history
    var deleteButton = document.getElementById('rp-gantt-task-delete');
    if (deleteButton) {
      deleteButton.disabled = row.deletable === false;
      if (row.deletable === false) deleteButton.title = deleteButton.getAttribute('data-not-pristine') || '';
      else deleteButton.removeAttribute('title');
    }
    var pinButton = document.getElementById('rp-gantt-pin-toggle');
    if (pinButton) {
      pinButton.setAttribute('data-issue-id', String(row.id));
      pinButton.setAttribute('data-pinned', row.pinned ? '1' : '0');
      var label = row.pinned ? pinButton.getAttribute('data-unpin-label')
                             : pinButton.getAttribute('data-pin-label');
      if (label) pinButton.textContent = label;
    }
    var select = form.querySelector('select[name="status_id"]');
    if (select) select.value = String(row.status_id || '');
    panel.hidden = false;
    panel.scrollIntoView({ block: 'nearest' });
    form.onsubmit = function (event) {
      event.preventDefault();
      var body = new URLSearchParams();
      var status = select ? select.value : '';
      var noteField = document.getElementById('rp-gantt-status-note');
      var silentField = form.querySelector('input[name="silent"]');
      body.append('status_id', status);
      body.append('note', noteField ? noteField.value : '');
      body.append('silent', silentField && silentField.checked ? '1' : '0');
      fetch('/planner/gantt/issues/' + row.id + '/status_note', {
        method: 'POST',
        credentials: 'same-origin',
        headers: { 'Content-Type': 'application/x-www-form-urlencoded', 'X-Requested-With': 'XMLHttpRequest',
                   'X-CSRF-Token': csrfToken() },
        body: body.toString()
      }).then(function () { window.location.reload(); }).catch(function () { window.location.reload(); });
    };
  }

  // The keyboard editing of the bars: the accessible bar list next to the
  // canvas (one focusable entry per issue) answers the arrow keys with a cascade
  // move of one WORKING day of the row's calendar (Shift: the same step on the
  // due date, i.e. a resize), Enter with the status panel and Escape with
  // closing it.
  function attachBarKeyboard() {
    var list = document.getElementById('rp-gantt-bars');
    if (!list) return;
    list.addEventListener('keydown', function (event) {
      var bar = event.target;
      if (!bar || !bar.classList || !bar.classList.contains('rp-gantt-bar-a11y')) return;
      var issueId = bar.getAttribute('data-issue-id');
      if (event.key === 'Enter' || event.key === ' ') {
        event.preventDefault();
        openStatusPanel(Number(issueId));
        return;
      }
      if (event.key === 'Escape') {
        var panel = document.getElementById('rp-gantt-status-panel');
        if (panel) panel.hidden = true;
        return;
      }
      var step = 0;
      if (event.key === 'ArrowLeft') step = -1;
      if (event.key === 'ArrowRight') step = 1;
      if (step === 0 || !issueId) return;
      event.preventDefault();
      var data = parseJson('rp-gantt-json', {}) || {};
      // Shift resizes (the due date moves), a plain arrow moves the issue
      var url = event.shiftKey
        ? '/planner/gantt/issues/' + issueId + '/duration'
        : '/planner/gantt/issues/' + issueId + '/move';
      postForm({ url: url, fields: {
        id: String(issueId), days: String(step), unit: 'working', silent: data.silent_mail ? '1' : '0',
        start: data.from || '', end: data.to || '', zoom: data.zoom || 'week'
      } }, null);
    });
  }

  // The notes drawer: the last few journal notes of the issue the pointer rests
  // on (or the keyboard focus sits on).
  function showNotes(issueId) {
    var drawer = document.getElementById('rp-gantt-notes');
    var title = document.getElementById('rp-gantt-notes-issue');
    var list = document.getElementById('rp-gantt-notes-list');
    if (!drawer || !list) return;
    var data = parseJson('rp-gantt-json', {}) || {};
    var row = (data.rows || []).filter(function (entry) { return entry.id === issueId; })[0];
    if (!row) return;
    if (title) title.textContent = '#' + row.id + ' ' + (row.subject || '');
    list.innerHTML = '';
    var notes = row.notes || [];
    if (notes.length === 0) {
      var empty = document.createElement('li');
      empty.textContent = drawer.getAttribute('data-empty-label') || '';
      list.appendChild(empty);
    }
    notes.forEach(function (note) {
      var item = document.createElement('li');
      var meta = document.createElement('span');
      meta.className = 'rp-gantt-note-meta';
      meta.textContent = (note.author || '') + ' · ' + (note.created_on || '');
      item.appendChild(meta);
      item.appendChild(document.createElement('br'));
      item.appendChild(document.createTextNode(note.notes || ''));
      list.appendChild(item);
    });
    drawer.hidden = false;
  }

  function attachNotesHover() {
    var list = document.getElementById('rp-gantt-bars');
    if (!list) return;
    var handle = function (event) {
      var bar = event.target;
      if (!bar || !bar.classList || !bar.classList.contains('rp-gantt-bar-a11y')) return;
      showNotes(Number(bar.getAttribute('data-issue-id')));
    };
    list.addEventListener('mouseover', handle);
    list.addEventListener('focusin', handle);
  }

  function attachStatusClose() {
    var close = document.getElementById('rp-gantt-status-close');
    if (!close) return;
    close.addEventListener('click', function () {
      var panel = document.getElementById('rp-gantt-status-panel');
      if (panel) panel.hidden = true;
    });
  }

  // The windowed viewport of a long plan repaints with the rows that scrolled
  // into view, at most once per frame.
  function attachWindowScroll(app) {
    var scroller = document.querySelector('.rp-gantt-body-window');
    if (!scroller) return;
    var pending = false;
    scroller.addEventListener('scroll', function () {
      if (pending) return;
      pending = true;
      window.requestAnimationFrame(function () {
        pending = false;
        paint(app);
      });
    });
  }

  function boot() {
    var app = document.getElementById('rp-gantt-app');
    if (!app) return;
    paint(app);
    attachWindowScroll(app);
    var exportBtn = document.getElementById('rp-gantt-export');
    if (exportBtn) exportBtn.addEventListener('click', exportPng);
    attachDrag(app);
    attachStatusClose();
    attachBarKeyboard();
    attachNotesHover();
    window.addEventListener('resize', function () { paint(app); });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', boot);
  } else {
    boot();
  }
})();
