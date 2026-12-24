// Resource Planner: the searchable filters. Every <select class="rp-ss-native">
// is wrapped in the scrap's rp-ss widget — a button that shows the current
// choice and a panel with a search field over the options. The native select
// stays in place (hidden) and carries the value the form submits.
(function () {
  function build(select) {
    if (select.dataset.rpSearchableReady === '1') return;
    if (select.parentNode && select.parentNode.classList && select.parentNode.classList.contains('rp-ss')) return;
    select.dataset.rpSearchableReady = '1';
    select.classList.add('rp-ss-native');
    select.setAttribute('tabindex', '-1');
    select.setAttribute('aria-hidden', 'true');

    var wrap = document.createElement('div');
    wrap.className = 'rp-ss';
    select.parentNode.insertBefore(wrap, select);
    wrap.appendChild(select);

    var button = document.createElement('button');
    button.type = 'button';
    button.className = 'rp-ss-button';
    button.setAttribute('aria-haspopup', 'listbox');
    button.setAttribute('aria-expanded', 'false');
    var text = document.createElement('span');
    text.className = 'rp-ss-text';
    button.appendChild(text);
    wrap.appendChild(button);

    var panel = document.createElement('div');
    panel.className = 'rp-ss-panel';
    panel.hidden = true;
    var search = document.createElement('input');
    search.type = 'search';
    search.className = 'rp-ss-search';
    search.placeholder = 'Search\u2026';
    search.setAttribute('aria-label', 'Search\u2026');
    var list = document.createElement('div');
    list.className = 'rp-ss-list';
    list.setAttribute('role', 'listbox');
    panel.appendChild(search);
    panel.appendChild(list);
    wrap.appendChild(panel);

    function currentText() {
      var option = select.options[select.selectedIndex];
      return option ? option.textContent.trim() : '';
    }

    function render(filter) {
      list.textContent = '';
      var needle = (filter || '').toLowerCase();
      Array.prototype.forEach.call(select.options, function (option) {
        var label = option.textContent.trim();
        if (needle && label.toLowerCase().indexOf(needle) === -1) return;
        var item = document.createElement('button');
        item.type = 'button';
        item.className = 'rp-ss-item' + (option.selected ? ' is-selected' : '');
        item.textContent = label;
        item.addEventListener('click', function () {
          select.value = option.value;
          select.dispatchEvent(new Event('change', { bubbles: true }));
          text.textContent = label;
          close();
        });
        list.appendChild(item);
      });
    }

    function open() {
      render('');
      search.value = '';
      panel.hidden = false;
      button.setAttribute('aria-expanded', 'true');
      search.focus();
    }

    function close() {
      panel.hidden = true;
      button.setAttribute('aria-expanded', 'false');
    }

    button.addEventListener('click', function () {
      if (panel.hidden) { open(); } else { close(); }
    });
    search.addEventListener('input', function () { render(search.value); });
    document.addEventListener('click', function (event) {
      if (!wrap.contains(event.target)) close();
    });

    text.textContent = currentText();
    select.addEventListener('change', function () { text.textContent = currentText(); });
  }

  // The date jump: the calendar button opens the hidden date field; picking a
  // date reloads the grid on that date.
  function initDateJump() {
    var button = document.getElementById('rp-open-calendar');
    var field = document.getElementById('rp-jump-date');
    var urlField = document.getElementById('rp-jump-url');
    if (!button || !field || !urlField) return;
    button.addEventListener('click', function () {
      field.hidden = false;
      if (field.showPicker) {
        try { field.showPicker(); } catch (e) { field.focus(); }
      } else {
        field.focus();
      }
    });
    field.addEventListener('change', function () {
      if (!field.value) return;
      window.location.href = urlField.value.replace('__DATE__', field.value);
    });
  }

  // The booking dialog: the New Booking button opens it, the backdrop and the
  // cancel link close it.
  function initBookingModal() {
    var modal = document.getElementById('rp-item-modal');
    if (!modal) return;
    function open() {
      modal.classList.add('is-open');
      modal.hidden = false;
      var first = modal.querySelector('select, input, textarea');
      if (first) first.focus();
    }
    function close() {
      modal.classList.remove('is-open');
      modal.hidden = true;
    }
    var createButton = document.getElementById('rp-create-item');
    if (createButton) {
      createButton.addEventListener('click', function () { open(); });
    }
    document.querySelectorAll('[data-rp-close-modal="true"]').forEach(function (closer) {
      closer.addEventListener('click', function () { close(); });
    });
    modal.addEventListener('click', function (event) {
      if (event.target === modal) close();
    });
    document.addEventListener('keydown', function (event) {
      if (event.key === 'Escape' && !modal.hidden) close();
    });
    if (window.location.hash === '#new-booking') open();
  }

  // The recurrence block opens when a repeat frequency is chosen, and the
  // weekday row only makes sense for a weekly repeat.
  function initRecurrence() {
    var select = document.getElementById('rp-recur-frequency');
    var details = document.getElementById('rp-recurrence-details');
    var weekdays = document.getElementById('rp-recur-weekdays-row');
    if (!select || !details) return;
    function sync() {
      var value = select.value;
      details.hidden = value === 'none';
      if (weekdays) weekdays.hidden = value !== 'weekly';
    }
    select.addEventListener('change', sync);
    sync();
  }

  // The per-day schedule: a booking that starts and ends on different days
  // shows one row per day with its own start and end time.
  function initDailySchedule() {
    var section = document.getElementById('rp-multi-day-section');
    var rows = document.getElementById('rp-daily-rows');
    var start = document.getElementById('rp-item-start');
    var end = document.getElementById('rp-item-end');
    var templateStart = document.getElementById('rp-tpl-start');
    var templateEnd = document.getElementById('rp-tpl-end');
    var applyAll = document.getElementById('rp-apply-time-all');
    if (!section || !rows || !start || !end) return;

    function dayDiff(a, b) {
      var d1 = new Date(a), d2 = new Date(b);
      if (isNaN(d1) || isNaN(d2)) return 0;
      var one = 24 * 60 * 60 * 1000;
      var first = new Date(d1.getFullYear(), d1.getMonth(), d1.getDate());
      var last = new Date(d2.getFullYear(), d2.getMonth(), d2.getDate());
      return Math.round((last - first) / one);
    }

    function sync() {
      var span = dayDiff(start.value, end.value);
      rows.textContent = '';
      section.hidden = span < 1;
      if (span < 1) return;
      var startTime = (start.value.split('T')[1] || '09:00');
      var endTime = (end.value.split('T')[1] || '17:00');
      for (var i = 0; i <= span; i++) {
        var day = new Date(start.value.slice(0, 10) + 'T00:00:00');
        day.setDate(day.getDate() + i);
        var iso = day.getFullYear() + '-' +
          String(day.getMonth() + 1).padStart(2, '0') + '-' + String(day.getDate()).padStart(2, '0');
        var row = document.createElement('div');
        row.className = 'rp-form-row rp-daily-row';
        var label = document.createElement('label');
        label.textContent = iso;
        var from = document.createElement('input');
        from.type = 'time'; from.name = 'daily[' + iso + '][start]'; from.value = startTime;
        var sep = document.createElement('span');
        sep.className = 'rp-daily-sep'; sep.textContent = 'to';
        var to = document.createElement('input');
        to.type = 'time'; to.name = 'daily[' + iso + '][end]'; to.value = endTime;
        row.appendChild(label); row.appendChild(from); row.appendChild(sep); row.appendChild(to);
        rows.appendChild(row);
      }
    }

    start.addEventListener('change', sync);
    end.addEventListener('change', sync);
    if (applyAll) {
      applyAll.addEventListener('click', function () {
        rows.querySelectorAll('input[type=time]').forEach(function (input, index) {
          input.value = index % 2 === 0 ? templateStart.value : templateEnd.value;
        });
      });
    }
    sync();
  }

  // The month calendar behind the calendar button: a day grid that jumps the
  // planner to the picked date.
  function initCalendarPopup() {
    var popup = document.getElementById('rp-calendar');
    var button = document.getElementById('rp-open-calendar');
    var urlField = document.getElementById('rp-jump-url');
    if (!popup || !button || !urlField) return;
    var shown = new Date();

    function pad(value) { return String(value).padStart(2, '0'); }
    function iso(date) {
      return date.getFullYear() + '-' + pad(date.getMonth() + 1) + '-' + pad(date.getDate());
    }

    function render() {
      popup.textContent = '';
      var head = document.createElement('div');
      head.className = 'rp-calendar-head';
      var prev = document.createElement('button');
      prev.type = 'button'; prev.className = 'rp-btn rp-btn-sm'; prev.textContent = '\u2039';
      prev.addEventListener('click', function () { shown = new Date(shown.getFullYear(), shown.getMonth() - 1, 1); render(); });
      var title = document.createElement('span');
      title.textContent = shown.toLocaleString(undefined, { month: 'long', year: 'numeric' });
      var next = document.createElement('button');
      next.type = 'button'; next.className = 'rp-btn rp-btn-sm'; next.textContent = '\u203a';
      next.addEventListener('click', function () { shown = new Date(shown.getFullYear(), shown.getMonth() + 1, 1); render(); });
      head.appendChild(prev); head.appendChild(title); head.appendChild(next);

      var grid = document.createElement('div');
      grid.className = 'rp-calendar-grid';
      var first = new Date(shown.getFullYear(), shown.getMonth(), 1);
      var start = new Date(first);
      start.setDate(first.getDate() - first.getDay());
      var today = iso(new Date());
      for (var i = 0; i < 42; i++) {
        var day = new Date(start);
        day.setDate(start.getDate() + i);
        var cell = document.createElement('button');
        cell.type = 'button';
        cell.className = 'rp-calendar-day' + (day.getMonth() === shown.getMonth() ? '' : ' is-outside') +
          (iso(day) === today ? ' rp-today' : '');
        cell.textContent = day.getDate();
        cell.addEventListener('click', function () {
          window.location.href = urlField.value.replace('__DATE__', iso(day));
        });
        grid.appendChild(cell);
      }
      popup.appendChild(head);
      popup.appendChild(grid);
    }

    button.addEventListener('click', function (event) {
      event.stopPropagation();
      if (popup.hidden) {
        popup.hidden = false;
        render();
      } else {
        popup.hidden = true;
      }
    });
    document.addEventListener('click', function (event) {
      if (!popup.hidden && !popup.contains(event.target)) popup.hidden = true;
    });
  }

  // The item hover card: the booking's title and time next to the pointer.
  function initHoverCard() {
    var card = document.querySelector('.rp-hover-card');
    if (!card) return;
    document.querySelectorAll('.rp-item').forEach(function (item) {
      item.addEventListener('mouseenter', function () {
        var title = item.querySelector('.rp-item-title');
        var time = item.querySelector('.rp-item-time');
        card.textContent = '';
        if (!title) return;
        var strong = document.createElement('strong');
        strong.textContent = title.textContent;
        card.appendChild(strong);
        if (time) {
          var span = document.createElement('span');
          span.textContent = time.textContent;
          card.appendChild(span);
        }
        var box = item.getBoundingClientRect();
        card.style.top = (window.scrollY + box.top + box.height) + 'px';
        card.style.left = (window.scrollX + box.left) + 'px';
        card.classList.add('is-visible');
      });
      item.addEventListener('mouseleave', function () { card.classList.remove('is-visible'); });
    });
  }

  function init() {
    document.querySelectorAll('select.rp-ss-native').forEach(build);
    initDateJump();
    initBookingModal();
    initRecurrence();
    initDailySchedule();
    initCalendarPopup();
    initHoverCard();
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
