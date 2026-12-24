(function () {
  function escapeHtml(value) {
    return String(value == null ? '' : value)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  // Translated UI text for the script. Keys are locale keys starting with
  // "rp_js_" (embedded by the rp_js_i18n_tag helper in the current Redmine
  // language). %{name} placeholders are filled from vars, like Rails' I18n.
  // The English fallback is only used if the page didn't embed the key.
  var I18N_CACHE = null;
  function t(key, fallback, vars) {
    if (I18N_CACHE === null) I18N_CACHE = parseJSONScript('rp-i18n-json', {});
    var text = Object.prototype.hasOwnProperty.call(I18N_CACHE, key) ? I18N_CACHE[key] : (fallback || key);
    if (vars) {
      Object.keys(vars).forEach(function (name) {
        text = text.split('%{' + name + '}').join(String(vars[name]));
      });
    }
    return text;
  }

  // Locale for dates/times: Redmine's current language (<html lang="xx">), not
  // the browser's. Falls back to the browser default if the tag is unsupported.
  var RP_LOCALE = (function () {
    var tag = (document.documentElement && document.documentElement.getAttribute('lang') || '').replace(/_/g, '-');
    if (!tag) return undefined;
    try {
      if (window.Intl && Intl.DateTimeFormat && Intl.DateTimeFormat.supportedLocalesOf(tag).length) return tag;
    } catch (e) { /* invalid language tag */ }
    return undefined;
  }());

  // Time-of-day options matching Redmine's 12/24-hour setting (see the
  // rp_js_i18n_tag helper); leaves non-time options untouched.
  function rpTimeOpts(opts) {
    if (I18N_CACHE === null) I18N_CACHE = parseJSONScript('rp-i18n-json', {});
    var out = {};
    Object.keys(opts || {}).forEach(function (k) { out[k] = opts[k]; });
    if (out.hour && typeof I18N_CACHE._hour12 === 'boolean') out.hour12 = I18N_CACHE._hour12;
    return out;
  }

  function parseJSONScript(id, fallback) {
    var node = document.getElementById(id);
    if (!node) return fallback;
    try {
      return JSON.parse(node.textContent || '{}');
    } catch (e) {
      return fallback;
    }
  }

  function toISODateTimeLocal(date) {
    var pad = function (n) { return String(n).padStart(2, '0'); };
    return date.getFullYear() + '-' + pad(date.getMonth() + 1) + '-' + pad(date.getDate()) + 'T' + pad(date.getHours()) + ':' + pad(date.getMinutes());
  }

  function toISODateLocal(date) {
    var pad = function (n) { return String(n).padStart(2, '0'); };
    return date.getFullYear() + '-' + pad(date.getMonth() + 1) + '-' + pad(date.getDate());
  }

  function toDateKeyLocal(date) {
    var pad = function (n) { return String(n).padStart(2, '0'); };
    return date.getFullYear() + '-' + pad(date.getMonth() + 1) + '-' + pad(date.getDate());
  }

  function isoParts(value) {
    var match = /^([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2})(?::([0-9]{2}))?/.exec(String(value || ''));
    if (!match) return null;
    return {
      year: Number(match[1]),
      month: Number(match[2]),
      day: Number(match[3]),
      hour: Number(match[4]),
      minute: Number(match[5]),
      second: Number(match[6] || 0)
    };
  }

  function startOfISODate(value, fallbackDate) {
    var p = isoParts(value);
    if (p) return new Date(p.year, p.month - 1, p.day, 0, 0, 0, 0);
    return startOfDay(fallbackDate || new Date(value));
  }

  function isoIsMidnight(value) {
    var p = isoParts(value);
    if (!p) return false;
    return p.hour === 0 && p.minute === 0 && p.second === 0;
  }

  function startOfDay(date) {
    return new Date(date.getFullYear(), date.getMonth(), date.getDate(), 0, 0, 0, 0);
  }

  function addDays(date, days) {
    var d = new Date(date.getTime());
    d.setDate(d.getDate() + days);
    return d;
  }

  // Label shown on planner bars/chips. For issue bookings the issue ID is always
  // shown (e.g. "#1234"), with any custom title appended. The issue subject is no
  // longer copied into the title, so an issue booking with no custom name shows
  // just "#1234".
  // Time label for narrow tiles (month view): drops ":00" on whole hours,
  // e.g. "09:00" -> "09", "9:00 AM" -> "9 AM", but keeps "09:30".
  function compactTime(date, opts) {
    var text = date.toLocaleTimeString(RP_LOCALE, rpTimeOpts(opts));
    return date.getMinutes() === 0 ? text.replace(/[:.]00(?!\d)/, '') : text;
  }

  // Whole-day bookings (e.g. approved leave: midnight to midnight) read better as
  // dates only — "Nov 2 – Nov 6" with an inclusive end — than as
  // "Nov 2 12:00 AM – Nov 7 12:00 AM". Returns null for timed bookings.
  function wholeDayLabel(item, start, end, dateOpts) {
    var midnight = function (d) { return d.getHours() === 0 && d.getMinutes() === 0; };
    if (!(item && (item.all_day || (midnight(start) && midnight(end))))) return null;
    var last = end > start ? addDays(end, -1) : start;
    var a = start.toLocaleDateString(RP_LOCALE, dateOpts);
    var b = last.toLocaleDateString(RP_LOCALE, dateOpts);
    return a === b ? a : a + ' – ' + b;
  }

  function itemLabel(item) {
    var title = (item && item.title != null ? String(item.title) : '').trim();
    if (item && item.issue_id) {
      var tag = '#' + item.issue_id;
      if (!title) return tag;
      // Avoid doubling when a legacy title already leads with the id.
      if (title.indexOf(tag) === 0 || title.indexOf('#' + item.issue_id + ' ') === 0) return title;
      return tag + ' · ' + title;
    }
    return title || '—';
  }

  // A booking stored as a share of the day ("50%") or as hours per day ("4 h")
  // is labelled with its value instead of its clock times.
  function bookingValueLabel(item) {
    if (!item || !item.booking_type) return null;
    var value = item.booking_value == null ? '' : String(item.booking_value);
    if (value === '') return null;
    return item.booking_type === 'percent' ? value + '%' : value + ' h';
  }

  function clampTime(date, min, max) {
    var t = date.getTime();
    if (t < min.getTime()) return new Date(min.getTime());
    if (t > max.getTime()) return new Date(max.getTime());
    return date;
  }

  function rangeLabel(start, end, view) {
    var opts = { month: 'short', day: 'numeric', year: 'numeric' };
    if (view === 'day') {
      return start.toLocaleDateString(RP_LOCALE, opts);
    }
    return start.toLocaleDateString(RP_LOCALE, opts) + ' - ' + addDays(end, -1).toLocaleDateString(RP_LOCALE, opts);
  }

  // Translated label for a booking's calendar sync state (badge title/aria-label).
  function calendarSyncLabel(state) {
    if (state === 'synced') return t('rp_js_calendar_synced', 'Synced to calendar');
    if (state === 'error') return t('rp_js_calendar_error', 'Calendar sync error');
    return t('rp_js_calendar_pending', 'Calendar sync pending');
  }

  function createToast(message, type) {
    var box = document.createElement('div');
    box.className = 'flash ' + (type === 'error' ? 'error' : 'notice');
    box.textContent = message;
    var holder = document.getElementById('content') || document.body;
    holder.prepend(box);
    setTimeout(function () {
      box.remove();
    }, 3500);
  }

  // ── Searchable select ──────────────────────────────────────────────────────
  // Progressive enhancement for long <select> lists (projects, users, groups):
  // a button that opens a panel with a search box and a filtered option list.
  // The native <select> stays in the DOM (hidden) as the source of truth, so
  // existing code that reads/sets select.value or listens for 'change' keeps
  // working. Call refresh() after setting select.value programmatically.
  var SS_MAX_RESULTS = 200;

  function SearchableSelect(select, opts) {
    this.select = select;
    this.opts = opts || {};
    this.activeIndex = -1;
    this.visible = [];
    select._rpSearchable = this;
    this.build();
    this.refresh();
  }

  SearchableSelect.prototype.build = function () {
    var self = this;
    var select = this.select;

    var wrap = document.createElement('div');
    wrap.className = 'rp-ss';
    select.parentNode.insertBefore(wrap, select);
    wrap.appendChild(select);
    select.classList.add('rp-ss-native');
    select.tabIndex = -1;
    select.setAttribute('aria-hidden', 'true');

    var button = document.createElement('button');
    button.type = 'button';
    button.className = 'rp-ss-button';
    button.setAttribute('aria-haspopup', 'listbox');
    button.setAttribute('aria-expanded', 'false');
    // Point the field's <label for=…> at the visible control.
    if (select.id) {
      button.id = select.id + '-ss';
      var label = document.querySelector('label[for="' + select.id + '"]');
      if (label) label.setAttribute('for', button.id);
    }
    var text = document.createElement('span');
    text.className = 'rp-ss-text';
    button.appendChild(text);

    var panel = document.createElement('div');
    panel.className = 'rp-ss-panel';
    panel.hidden = true;

    var search = document.createElement('input');
    search.type = 'search';
    search.className = 'rp-ss-search';
    search.placeholder = this.opts.placeholder || t('rp_js_search_placeholder', 'Search…');
    search.setAttribute('autocomplete', 'off');
    search.setAttribute('aria-label', search.placeholder);

    var list = document.createElement('div');
    list.className = 'rp-ss-list';
    list.setAttribute('role', 'listbox');
    if (select.id) list.id = select.id + '-ss-list';

    panel.appendChild(search);
    panel.appendChild(list);
    wrap.appendChild(button);
    wrap.appendChild(panel);

    this.wrap = wrap;
    this.button = button;
    this.text = text;
    this.panel = panel;
    this.search = search;
    this.list = list;

    button.addEventListener('click', function () {
      if (self.isOpen()) self.close(); else self.open();
    });
    button.addEventListener('keydown', function (ev) {
      if (ev.key === 'ArrowDown' || ev.key === 'ArrowUp' || ev.key === 'Enter' || ev.key === ' ') {
        ev.preventDefault();
        self.open();
      } else if (ev.key && ev.key.length === 1 && !ev.ctrlKey && !ev.metaKey && !ev.altKey) {
        // Typing on the closed control starts a search with that character.
        ev.preventDefault();
        self.open(ev.key);
      }
    });
    search.addEventListener('input', function () { self.render(search.value); });
    search.addEventListener('keydown', function (ev) {
      if (ev.key === 'ArrowDown') { ev.preventDefault(); self.move(1); }
      else if (ev.key === 'ArrowUp') { ev.preventDefault(); self.move(-1); }
      else if (ev.key === 'Enter') {
        ev.preventDefault();
        var opt = self.visible[self.activeIndex];
        if (opt) self.choose(opt.value);
      } else if (ev.key === 'Escape') { ev.preventDefault(); self.close(true); }
      else if (ev.key === 'Tab') { self.close(); }
    });
    // mousedown (not click) so the search box keeps focus until we choose.
    list.addEventListener('mousedown', function (ev) {
      var row = ev.target.closest('.rp-ss-option');
      if (!row) return;
      ev.preventDefault();
      self.choose(row.getAttribute('data-value'));
    });
    list.addEventListener('mousemove', function (ev) {
      var row = ev.target.closest('.rp-ss-option');
      if (row) self.setActive(Number(row.getAttribute('data-index')), false);
    });
    this._onDocDown = function (ev) {
      if (!self.wrap.contains(ev.target)) self.close();
    };
  };

  SearchableSelect.prototype.isOpen = function () { return !this.panel.hidden; };

  SearchableSelect.prototype.options = function () {
    return Array.prototype.map.call(this.select.options, function (o) {
      return { value: o.value, label: o.text };
    });
  };

  SearchableSelect.prototype.open = function (initialQuery) {
    if (this.select.disabled) return;
    this.panel.hidden = false;
    this.wrap.classList.add('rp-ss-open');
    this.button.setAttribute('aria-expanded', 'true');
    this.search.value = initialQuery || '';
    this.render(this.search.value);
    this.search.focus();
    document.addEventListener('mousedown', this._onDocDown, true);
  };

  SearchableSelect.prototype.close = function (refocus) {
    if (!this.isOpen()) return;
    this.panel.hidden = true;
    this.wrap.classList.remove('rp-ss-open');
    this.button.setAttribute('aria-expanded', 'false');
    document.removeEventListener('mousedown', this._onDocDown, true);
    if (refocus) this.button.focus();
  };

  SearchableSelect.prototype.render = function (query) {
    var q = String(query || '').trim().toLowerCase();
    var current = this.select.value;
    var all = this.options();
    // While searching, leave out the blank "All" entry — it isn't a match.
    var matches = q ? all.filter(function (o) { return o.value !== '' && o.label.toLowerCase().indexOf(q) !== -1; }) : all;
    var total = matches.length;
    this.visible = matches.slice(0, SS_MAX_RESULTS);

    var html = '';
    this.visible.forEach(function (o, i) {
      var label = escapeHtml(o.label);
      if (q) {
        var at = o.label.toLowerCase().indexOf(q);
        label = escapeHtml(o.label.slice(0, at)) + '<mark>' + escapeHtml(o.label.slice(at, at + q.length)) +
          '</mark>' + escapeHtml(o.label.slice(at + q.length));
      }
      html += '<div class="rp-ss-option' + (o.value === current ? ' rp-ss-selected' : '') +
        (o.value === '' ? ' rp-ss-all' : '') + '" role="option" data-index="' + i +
        '" data-value="' + escapeHtml(o.value) + '" aria-selected="' + (o.value === current) + '">' + label + '</div>';
    });
    if (!total) html = '<div class="rp-ss-empty">' + escapeHtml(t('rp_js_no_matches', 'No matches')) + '</div>';
    else if (total > this.visible.length) {
      html += '<div class="rp-ss-more">' + escapeHtml(t('rp_js_more_results', '%{count} more — keep typing to narrow down', { count: total - this.visible.length })) + '</div>';
    }
    this.list.innerHTML = html;

    // Highlight the current value when browsing, the first match when searching.
    var start = 0;
    if (!q) {
      for (var i = 0; i < this.visible.length; i++) {
        if (this.visible[i].value === current) { start = i; break; }
      }
    }
    this.setActive(this.visible.length ? start : -1, true);
  };

  SearchableSelect.prototype.setActive = function (index, scroll) {
    var rows = this.list.querySelectorAll('.rp-ss-option');
    if (this.activeIndex >= 0 && rows[this.activeIndex]) rows[this.activeIndex].classList.remove('rp-ss-active');
    this.activeIndex = index;
    var row = rows[index];
    if (!row) return;
    row.classList.add('rp-ss-active');
    if (scroll) {
      var top = row.offsetTop, bottom = top + row.offsetHeight;
      if (top < this.list.scrollTop) this.list.scrollTop = top;
      else if (bottom > this.list.scrollTop + this.list.clientHeight) this.list.scrollTop = bottom - this.list.clientHeight;
    }
  };

  SearchableSelect.prototype.move = function (delta) {
    if (!this.visible.length) return;
    var next = Math.max(0, Math.min(this.visible.length - 1, this.activeIndex + delta));
    this.setActive(next, true);
  };

  SearchableSelect.prototype.choose = function (value) {
    var changed = this.select.value !== value;
    this.select.value = value;
    this.close(true);
    this.refresh();
    if (changed) {
      var ev;
      try {
        ev = new Event('change', { bubbles: true });
      } catch (e) { // very old browsers
        ev = document.createEvent('HTMLEvents');
        ev.initEvent('change', true, false);
      }
      this.select.dispatchEvent(ev);
    }
  };

  // Sync the button label with the native select (call after setting .value).
  SearchableSelect.prototype.refresh = function () {
    var opt = this.select.options[this.select.selectedIndex];
    this.text.textContent = opt ? opt.text : '';
    // Tooltip only for a real choice (shows long names that are truncated).
    this.button.title = opt && opt.value ? opt.text : '';
    this.wrap.classList.toggle('rp-ss-has-value', !!this.select.value);
  };

  function ResourcePlanner(app) {
    this.app = app;
    this.grid = app.querySelector('#rp-grid');
    this.loading = app.querySelector('#rp-loading');
    this.rangeTitle = app.querySelector('#rp-range-title');
    this.form = app.querySelector('#rp-item-form');
    this.modal = app.querySelector('#rp-item-modal');
    this.deleteBtn = app.querySelector('#rp-delete-item');
    this.issueSearchTimer = null;
    this.issueOptions = [];
    this.issueActiveIndex = -1;
    this.userOptions = [];
    this.userActiveIndex = -1;
    this.projectOptions = [];
    this.projectActiveIndex = -1;
    this.selectingRange = null;

    this.users = parseJSONScript('rp-users-json', []);
    var rpDefaults = parseJSONScript('rp-defaults-json', {});
    this.defaultStartTime = rpDefaults.default_start_time || '09:00';
    this.defaultEndTime   = rpDefaults.default_end_time   || '17:00';
    this.projects = parseJSONScript('rp-projects-json', []);
    this.colors = parseJSONScript('rp-colors-json', {});
    this.textColors = parseJSONScript('rp-text-colors-json', {});
    this.auth = parseJSONScript('rp-auth-json', {});

    this.items = [];
    this.workload = { daily: {}, total: {} };
    this.settings = {
      daily_capacity_hours: parseFloat(app.dataset.dailyCapacity || '8'),
      allow_overlap: false,
      enable_conflict_warning: true
    };

    this.view = app.dataset.defaultView || 'week';
    this.cursor = startOfDay(new Date());
    this.filters = {};

    // Permission-driven UI flags (server-computed). canManage gates the booking
    // create affordances; landingView decides whether the planner opens on the
    // personal "Me" calendar ('me') or the multi-user board ('board').
    this.canManage = app.dataset.canManage !== '0';
    this.canSeeOthers = app.dataset.canSeeOthers === '1';
    this.landingView = app.dataset.landingView || 'me';

    // Project view: an optional mode (toggled by the "Project" button) that shows
    // a user → project (collapsible) → issue-rows tree instead of the stacked grid.
    this.projectMode = false;
    this.collapsedGroups = {};
    this.treeDefaultCollapsed = app.dataset.treeDefaultCollapsed === '1';

    this.dragState = null;

    this.weekendDays = [0, 6];
    this.holidays = {};
    this.hoverCard = null;
    this.availabilityMode = false;
    this.spentMode = false;
    this.spent = { by_user: {}, daily: {} };

    // "Me" mode: swaps the multi-user scheduler timeline for a personal month
    // calendar of just the current user's bookings. Scoped entirely to this mode
    // so the Day/Week/Month scheduler views are left exactly as they were.
    this.meMode = false;
    this._calYear = null;
    this._calMonth = null;
  }

  ResourcePlanner.prototype.init = function () {
    var self = this;
    this.weekendDays = parseJSONScript('rp-weekend-days-json', [0, 6]);
    this.holidays   = parseJSONScript('rp-holidays-json', {});
    this.ensureHoverCard();
    this.bindToolbar();
    this.bindFilters();
    this.bindModal();
    // Open on the personal "Me" calendar or the multi-user board, per the
    // server-resolved landing view (people who can't see others always get 'me').
    if (this.landingView === 'me') {
      this.activateMeMode();
    } else {
      this.resetRangeByView();
    }
    this.syncToolbarState();
    // Keep the sticky day-header usable: size the scroll region to the viewport
    // so rows scroll inside it (header pinned) instead of the whole page.
    window.addEventListener('resize', function () { self.adjustGridHeight(); });
    this.bindScrollPerformance();
    this.loadItems();
  };

  // Switch into personal "Me" mode: scope the data load to the current user and
  // show the month calendar. Shared by the initial landing view and the toolbar
  // toggle so both behave identically (this one does NOT trigger a reload — the
  // caller loads items when ready).
  // "Me" and "All" choose WHOSE bookings are shown; Day/Week/Month choose the
  // time scale and keep that choice. Me + Month is the personal month calendar;
  // Me + Day/Week is the normal timeline with only your row.
  ResourcePlanner.prototype.isCalendar = function () {
    return this.meMode && this.view === 'month';
  };

  ResourcePlanner.prototype.activateMeMode = function () {
    var myId = this.app.dataset.currentUserId;
    this.meMode = true;
    this.view = 'month'; // landing on Me opens the month calendar

    var meBtn = document.getElementById('rp-show-me');
    if (meBtn) {
      meBtn.classList.add('rp-btn-active');
      meBtn.setAttribute('aria-pressed', 'true');
    }

    var userFilter = document.getElementById('rp-filter-user');
    if (userFilter) userFilter.value = myId;

    this.filters.user_id = myId;
    this.availabilityMode = false;
    this.spentMode = false;
    this.projectMode = false;
    this.setPersonalCalendarRange();
  };

  // Leave the personal "Me" calendar and restore the multi-user board: clears the
  // me-only user filter and de-activates the Me button. Returns true if we were in
  // Me mode (so the caller knows to reload the full board data before rendering).
  ResourcePlanner.prototype.exitMeMode = function () {
    if (!this.meMode) return false;
    this.meMode = false;
    this.filters.user_id = '';
    var userFilter = document.getElementById('rp-filter-user');
    if (userFilter) userFilter.value = '';
    var meBtn = document.getElementById('rp-show-me');
    if (meBtn) {
      meBtn.classList.remove('rp-btn-active');
      meBtn.setAttribute('aria-pressed', 'false');
    }
    return true;
  };

  // While the grid scrolls, bookings slide under a stationary mouse pointer and
  // each one would fire its hover handlers (rebuilding/positioning the hover
  // card, hover lift animation) — that work made scrolling feel laggy and the
  // card flicker. Suspend pointer interaction during a scroll and restore it
  // shortly after the scroll stops.
  ResourcePlanner.prototype.bindScrollPerformance = function () {
    var self = this;
    var wrapper = this.app.querySelector('.rp-grid-wrapper');
    if (!wrapper) return;
    var idleTimer = null;
    wrapper.addEventListener('scroll', function () {
      if (!wrapper.classList.contains('rp-scrolling')) {
        wrapper.classList.add('rp-scrolling');
        clearTimeout(self._hoverHideTimer);
        self.hideHoverCard();
      }
      clearTimeout(idleTimer);
      idleTimer = setTimeout(function () { wrapper.classList.remove('rp-scrolling'); }, 150);
    }, { passive: true });
  };

  // Constrains the grid scroll container to the remaining viewport height so the
  // sticky header (position: sticky; top: 0) stays visible while rows scroll.
  ResourcePlanner.prototype.adjustGridHeight = function () {
    var wrapper = this.app.querySelector('.rp-grid-wrapper');
    if (!wrapper || wrapper.hidden) return;

    var top = wrapper.getBoundingClientRect().top;
    var available = window.innerHeight - top - 24; // small bottom breathing room
    if (available < 240) available = 240;          // stay usable on short viewports
    wrapper.style.maxHeight = available + 'px';
  };

  ResourcePlanner.prototype.ensureHoverCard = function () {
    if (this.hoverCard) return;
    var self = this;
    var card = document.createElement('div');
    card.className = 'rp-hover-card';
    card.addEventListener('mouseenter', function () {
      clearTimeout(self._hoverHideTimer);
    });
    card.addEventListener('mouseleave', function () {
      self.hideHoverCard();
    });
    this.app.appendChild(card);
    this.hoverCard = card;
  };

  ResourcePlanner.prototype.formatHours = function (value) {
    var n = Number(value);
    if (!isFinite(n)) return '-';
    return t('rp_js_hours_short', '%{hours}h', { hours: n.toFixed(2).replace(/\.00$/, '') });
  };

  // Display name of an item type key (e.g. 'meeting' -> "Meeting"), taken from
  // the server-rendered (translated) item type selects. Unknown keys are shown as-is.
  ResourcePlanner.prototype.typeLabel = function (type) {
    if (type == null || type === '') return '';
    if (!this._typeLabels) {
      var labels = {};
      ['rp-filter-item-type', 'rp-item-type'].forEach(function (id) {
        var select = document.getElementById(id);
        if (!select) return;
        Array.prototype.forEach.call(select.options, function (o) {
          if (o.value) labels[o.value] = o.text;
        });
      });
      this._typeLabels = labels;
    }
    return this._typeLabels[type] || String(type);
  };

  ResourcePlanner.prototype.holidayNameForUser = function (userId, dayKey) {
    var userHolidays = this.holidays[String(userId)] || this.holidays[userId] || {};
    return userHolidays[dayKey] || null;
  };

  ResourcePlanner.prototype.headerHolidayName = function (dayKey) {
    if (this.users.length !== 1) return null;
    return this.holidayNameForUser(this.users[0].id, dayKey);
  };

  ResourcePlanner.prototype.showHolidayCard = function (holidayName, day, event) {
    if (!this.hoverCard) return;
    clearTimeout(this._hoverHideTimer);

    var dateStr = day.toLocaleDateString(RP_LOCALE, {
      weekday: 'long', year: 'numeric', month: 'long', day: 'numeric'
    });
    var safeName = String(holidayName == null ? '' : holidayName);

    var card = this.hoverCard;
    card.innerHTML = '';
    var title = document.createElement('div');
    title.className = 'rp-hover-title';
    title.textContent = t('rp_js_holiday', 'Holiday');
    card.appendChild(title);
    card.appendChild(this.hoverRow(t('rp_js_name', 'Name'), safeName));
    card.appendChild(this.hoverRow(t('rp_js_date', 'Date'), dateStr));

    card.classList.add('visible');
    this.moveHoverCard(event);
  };

  // Small helper: a labelled "<label> <value>" row for the hover card.
  ResourcePlanner.prototype.hoverRow = function (label, value) {
    var row = document.createElement('div');
    row.className = 'rp-hover-row';
    var l = document.createElement('span');
    l.className = 'rp-hover-label';
    l.textContent = label;
    var v = document.createElement('span');
    v.textContent = value;
    row.appendChild(l);
    row.appendChild(v);
    return row;
  };

  ResourcePlanner.prototype.showHoverCard = function (item, event, plannedHours) {
    if (!this.hoverCard) return;
    // Cancel any pending hide so re-entering a plan (or moving to an adjacent one)
    // keeps the card up instead of letting a stale timer close it.
    clearTimeout(this._hoverHideTimer);

    var issueType = item.issue_tracker || this.typeLabel(item.item_type) || '-';
    var title = itemLabel(item);
    var html = '';
    if (item.url) {
      html += '<div class="rp-hover-title"><a href="' + item.url + '" target="_blank">' + title + '</a></div>';
    } else {
      html += '<div class="rp-hover-title">' + title + '</div>';
    }
    html += '<div class="rp-hover-row"><span class="rp-hover-label">' + escapeHtml(t('rp_js_type', 'Type')) + '</span><span>' + escapeHtml(issueType) + '</span></div>';
    if (item.issue_status) {
      html += '<div class="rp-hover-row"><span class="rp-hover-label">' + escapeHtml(t('rp_js_status', 'Status')) + '</span><span>' + item.issue_status + '</span></div>';
    }
    if (item.issue_assignee) {
      html += '<div class="rp-hover-row"><span class="rp-hover-label">' + escapeHtml(t('rp_js_assignee', 'Assignee')) + '</span><span>' + item.issue_assignee + '</span></div>';
    }
    if (item.created_by_name) {
      html += '<div class="rp-hover-row"><span class="rp-hover-label">' + escapeHtml(t('rp_js_author', 'Author')) + '</span><span>' + item.created_by_name + '</span></div>';
    }
    if (item.description) {
      html += '<div class="rp-hover-divider"></div>';
      html += '<div class="rp-hover-desc">' + item.description + '</div>';
    }
    html += '<div class="rp-hover-divider"></div>';
    var whenOpts = { month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit' };
    var whenFrom = new Date(item.start).toLocaleString(RP_LOCALE, rpTimeOpts(whenOpts));
    var whenTo = new Date(item.end).toLocaleString(RP_LOCALE, rpTimeOpts(whenOpts));
    html += '<div class="rp-hover-row"><span class="rp-hover-label">' + escapeHtml(t('rp_js_when', 'When')) + '</span><span>' + whenFrom + ' – ' + whenTo + '</span></div>';
    html += '<div class="rp-hover-row"><span class="rp-hover-label">' + escapeHtml(t('rp_js_planned', 'Planned')) + '</span><span>' + this.formatHours(plannedHours) + '</span></div>';
    html += '<div class="rp-hover-row"><span class="rp-hover-label">' + escapeHtml(t('rp_js_total_hours', 'Total hours')) + '</span><span>' + this.formatHours(item.estimated_hours) + '</span></div>';
    html += '<div class="rp-hover-row"><span class="rp-hover-label">' + escapeHtml(t('rp_js_spent_hours', 'Spent hours')) + '</span><span>' + this.formatHours(item.spent_hours) + '</span></div>';

    this.hoverCard.innerHTML = html;
    this.hoverCard.classList.add('visible');
    this.moveHoverCard(event);
  };

  ResourcePlanner.prototype.moveHoverCard = function (event) {
    if (!this.hoverCard || !this.hoverCard.classList.contains('visible')) return;
    // Still moving over the plan — keep the card alive.
    clearTimeout(this._hoverHideTimer);

    var card = this.hoverCard;
    var margin = 12;
    var left = event.clientX + margin;
    var top = event.clientY + margin;

    var maxLeft = window.innerWidth - card.offsetWidth - margin;
    var maxTop = window.innerHeight - card.offsetHeight - margin;
    if (left > maxLeft) left = Math.max(margin, event.clientX - card.offsetWidth - margin);
    if (top > maxTop) top = Math.max(margin, event.clientY - card.offsetHeight - margin);

    card.style.left = left + 'px';
    card.style.top = top + 'px';
  };

  ResourcePlanner.prototype.hideHoverCard = function () {
    if (!this.hoverCard) return;
    this.hoverCard.classList.remove('visible');
  };

  ResourcePlanner.prototype.bindToolbar = function () {
    var self = this;

    this.app.querySelectorAll('[data-rp-nav]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        var nav = btn.dataset.rpNav;
        if (nav === 'today') {
          self.cursor = startOfDay(new Date());
        } else if (nav === 'prev') {
          if (self.isCalendar()) self.cursor = new Date(self.cursor.getFullYear(), self.cursor.getMonth() - 1, 1);
          else self.shiftRange(-1);
        } else if (nav === 'next') {
          if (self.isCalendar()) self.cursor = new Date(self.cursor.getFullYear(), self.cursor.getMonth() + 1, 1);
          else self.shiftRange(1);
        }

        if (self.isCalendar()) self.setPersonalCalendarRange();
        else self.resetRangeByView();
        self.loadItems();
      });
    });

    this.app.querySelectorAll('[data-rp-view]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        self.view = btn.dataset.rpView;
        // Keep the current scope (All or Me); only the time scale changes.
        self.syncToolbarState();
        if (self.isCalendar()) self.setPersonalCalendarRange();
        else self.resetRangeByView();
        self.loadItems();
      });
    });

    var availabilityToggle = document.getElementById('rp-toggle-availability');
    var spentToggle = document.getElementById('rp-toggle-spent');
    var projectToggle = document.getElementById('rp-toggle-project');
    var syncModeButtons = function () { self.syncToolbarState(); };
    // These overlays are scheduler-board views. If invoked from the personal "Me"
    // calendar (where render() short-circuits), first exit Me mode and reload the
    // full board data, then render with the overlay — otherwise clicking them in
    // Me mode would do nothing.
    var applyBoardMode = function (wasMe) {
      syncModeButtons();
      if (wasMe) {
        self.resetRangeByView();
        self.loadItems(); // re-renders on completion
      } else {
        self.render();
      }
    };
    if (availabilityToggle) {
      availabilityToggle.addEventListener('click', function () {
        var wasMe = self.exitMeMode();
        self.availabilityMode = !self.availabilityMode;
        if (self.availabilityMode) { self.spentMode = false; self.projectMode = false; } // modes are mutually exclusive
        applyBoardMode(wasMe);
      });
    }
    if (spentToggle) {
      spentToggle.addEventListener('click', function () {
        var wasMe = self.exitMeMode();
        self.spentMode = !self.spentMode;
        if (self.spentMode) { self.availabilityMode = false; self.projectMode = false; }
        applyBoardMode(wasMe);
      });
    }
    if (projectToggle) {
      projectToggle.addEventListener('click', function () {
        var wasMe = self.exitMeMode();
        self.projectMode = !self.projectMode;
        if (self.projectMode) { self.availabilityMode = false; self.spentMode = false; }
        applyBoardMode(wasMe);
      });
    }

    // "Me" toggle: switch between the multi-user scheduler and a personal month
    // calendar of just the current user's bookings. Toggling back restores the
    // scheduler exactly as it was.
    var meBtn = document.getElementById('rp-show-me');
    var allBtn = document.getElementById('rp-show-all');
    if (meBtn) {
      meBtn.addEventListener('click', function () {
        var userFilter = document.getElementById('rp-filter-user');
        // Without an "All" button (people who only see themselves) Me toggles,
        // as before; with it, Me just selects "only me".
        if (self.meMode && !allBtn) {
          self.exitMeMode();
          self.resetRangeByView();
          self.syncToolbarState();
          self.loadItems();
          return;
        }
        if (self.meMode) return;
        var myId = self.app.dataset.currentUserId;
        self.meMode = true;
        self.filters.user_id = myId;
        if (userFilter) userFilter.value = myId;
        // The team overlays don't apply to one person.
        self.availabilityMode = false;
        self.spentMode = false;
        self.projectMode = false;
        if (self.isCalendar()) self.setPersonalCalendarRange();
        else self.resetRangeByView();
        self.syncToolbarState();
        self.loadItems();
      });
    }
    if (allBtn) {
      allBtn.addEventListener('click', function () {
        var wasMe = self.exitMeMode();
        var userFilter = document.getElementById('rp-filter-user');
        if (!wasMe && !self.filters.user_id) return;
        self.filters.user_id = '';
        if (userFilter) userFilter.value = '';
        self.resetRangeByView();
        self.syncToolbarState();
        self.loadItems();
      });
    }

    var createBtn = this.app.querySelector('#rp-create-item');
    if (createBtn) {
      createBtn.addEventListener('click', function () {
        self.openModal();
      });
    }

    var calendarBtn = this.app.querySelector('#rp-open-calendar');
    var jumpDateInput = this.app.querySelector('#rp-jump-date');
    if (calendarBtn && jumpDateInput) {
      calendarBtn.addEventListener('click', function () {
        jumpDateInput.value = toISODateLocal(self.cursor);
        if (typeof jumpDateInput.showPicker === 'function') {
          jumpDateInput.showPicker();
        } else {
          jumpDateInput.focus();
          jumpDateInput.click();
        }
      });

      jumpDateInput.addEventListener('change', function () {
        if (!jumpDateInput.value) return;
        self.cursor = startOfDay(new Date(jumpDateInput.value + 'T00:00:00'));
        if (self.isCalendar()) self.setPersonalCalendarRange();
        else self.resetRangeByView();
        self.loadItems();
      });
    }
  };

  ResourcePlanner.prototype.bindFilters = function () {
    var self = this;
    this.app.querySelectorAll('[data-filter]').forEach(function (field) {
      var eventName = field.tagName === 'INPUT' ? 'input' : 'change';
      field.addEventListener(eventName, function () {
        self.filters[field.dataset.filter] = field.value;
        // Picking someone else (or "all") in the User filter leaves "Me".
        if (field.dataset.filter === 'user_id' && self.meMode &&
            String(field.value) !== String(self.app.dataset.currentUserId)) {
          var wasCalendar = self.isCalendar();
          self.meMode = false;
          var meBtn = document.getElementById('rp-show-me');
          if (meBtn) { meBtn.classList.remove('rp-btn-active'); meBtn.setAttribute('aria-pressed', 'false'); }
          if (wasCalendar) self.resetRangeByView();
          self.syncToolbarState();
        }
        if ((field.dataset.filter === 'date_start' || field.dataset.filter === 'date_end') && !self.isCalendar()) {
          self.applyCustomRangeFromFilters();
        }
        self.loadItems();
      });
    });
    this.bindCustomFieldFilters();

    // Long lists get a search box. (Item type stays a plain select — it only
    // has a handful of options.)
    ['rp-filter-project', 'rp-filter-user', 'rp-filter-group'].forEach(function (id) {
      var select = document.getElementById(id);
      if (select && !select._rpSearchable) new SearchableSelect(select);
    });
  };

  // Operators that don't take a value (mirrors Redmine's operators_without_value).
  var CF_OPERATORS_WITHOUT_VALUE = ['!*', '*', 't', 'ld', 'w', 'lw', 'l2w', 'm', 'lm',
    'y', 'o', 'c', '*o', '!o', 'nd', 'nw', 'nm'];

  ResourcePlanner.prototype.cfOperatorNeedsValue = function (op) {
    return !!op && CF_OPERATORS_WITHOUT_VALUE.indexOf(op) === -1;
  };

  ResourcePlanner.prototype.bindCustomFieldFilters = function () {
    var self = this;
    this.app.querySelectorAll('.rp-cf-filter').forEach(function (row) {
      var op = row.querySelector('.rp-cf-op');
      var valWrap = row.querySelector('.rp-cf-value-wrap');
      var val = row.querySelector('.rp-cf-val');

      var syncVisibility = function () {
        if (valWrap) valWrap.hidden = !self.cfOperatorNeedsValue(op.value);
      };
      syncVisibility();

      if (op) {
        op.addEventListener('change', function () {
          syncVisibility();
          self.loadItems();
        });
      }
      if (val) {
        var eventName = val.tagName === 'INPUT' ? 'input' : 'change';
        val.addEventListener(eventName, function () { self.loadItems(); });
      }
    });
  };

  // Build the active custom-field filters to send with the items request.
  ResourcePlanner.prototype.collectCfFilters = function () {
    var self = this;
    var out = [];
    this.app.querySelectorAll('.rp-cf-filter').forEach(function (row) {
      var op = row.querySelector('.rp-cf-op');
      if (!op || !op.value) return;

      var operator = op.value;
      var values = [];
      if (self.cfOperatorNeedsValue(operator)) {
        var val = row.querySelector('.rp-cf-val');
        if (val && val.multiple) {
          Array.prototype.forEach.call(val.selectedOptions, function (o) {
            if (o.value !== '') values.push(o.value);
          });
        } else if (val && val.value !== '') {
          values.push(val.value);
        }
        // Value-required operator with nothing chosen yet: not active.
        if (values.length === 0) return;
      }

      out.push({
        scope: row.dataset.cfScope,
        id: Number(row.dataset.cfId),
        operator: operator,
        values: values
      });
    });
    return out;
  };

  ResourcePlanner.prototype.bindModal = function () {
    var self = this;

    this.app.querySelectorAll('[data-rp-close-modal="true"]').forEach(function (el) {
      el.addEventListener('click', function () {
        self.closeModal();
      });
    });

    this.form.addEventListener('submit', function (e) {
      e.preventDefault();
      self.submitModal();
    });

    this.deleteBtn.addEventListener('click', function () {
      var id = document.getElementById('rp-item-id').value;
      if (!id) return;

      var scope = 'occurrence';
      if (self._editingSeriesId) {
        // Recurring booking: let the user choose the delete scope.
        // The answer words are translatable; the English ones always work too.
        var wordAll = t('rp_js_delete_scope_all', 'all');
        var wordFuture = t('rp_js_delete_scope_future', 'future');
        var choice = window.prompt(
          t('rp_js_delete_series_prompt',
            'This booking repeats. Type "%{all}" to delete the whole series, "%{future}" for this and later, or leave blank for just this one. (Cancel aborts.)',
            { all: wordAll, future: wordFuture }), '');
        if (choice === null) return; // aborted
        var v = (choice || '').trim().toLowerCase();
        var isAll = v === 'all' || v === 'series' || v === String(wordAll).trim().toLowerCase();
        var isFuture = v === 'future' || v === String(wordFuture).trim().toLowerCase();
        scope = isAll ? 'series' : (isFuture ? 'future' : 'occurrence');
      } else if (!window.confirm(t('rp_js_confirm_delete_item', 'Delete this planning item?'))) {
        return;
      }

      var url = self.itemsURL() + '/' + id + (scope !== 'occurrence' ? '?scope=' + scope : '');
      self.request(url, { method: 'DELETE' })
        .then(function () {
          self.closeModal();
          self.loadItems();
          createToast(t('rp_js_item_deleted', 'Planner item deleted'), 'notice');
        })
        .catch(function (error) {
          createToast(error.message || t('rp_js_delete_failed', 'Delete failed'), 'error');
        });
    });

    var recurFreq = document.getElementById('rp-recur-frequency');
    if (recurFreq) {
      recurFreq.addEventListener('change', function () { self.updateRecurrenceUI(); });
    }

    var itemTypeField = document.getElementById('rp-item-type');
    var userSearchField = document.getElementById('rp-item-user-query');
    var userSelectField = document.getElementById('rp-item-user-id');
    var projectSearchField = document.getElementById('rp-item-project-query');
    var projectField = document.getElementById('rp-item-project-id');
    var issueSearchField = document.getElementById('rp-item-issue-query');
    var issueSelectField = document.getElementById('rp-item-issue-id');

    this.userOptions = this.users.map(function (user) {
      return { id: String(user.id), label: user.name };
    });
    // Projects only — no synthetic "none" row, so the picker mirrors the issue
    // box (searchable results; an empty input just shows the placeholder).
    this.projectOptions = this.projects.map(function (project) {
      return { id: String(project.id), label: project.name };
    });

    itemTypeField.addEventListener('change', function () {
      self.toggleIssueField(self.typeUsesIssue(itemTypeField.value));

      if (self.typeUsesIssue(itemTypeField.value)) {
        self.loadIssueOptions(issueSearchField.value, issueSelectField.value);
      } else {
        self.closeIssueDropdown();
      }
    });

    projectField.addEventListener('change', function () {
      self.syncSearchFieldFromSelect('rp-item-project-id', 'rp-item-project-query');
      if (self.typeUsesIssue(itemTypeField.value)) {
        // Project changed: clear stale issue query/selection before reloading.
        if (issueSearchField) issueSearchField.value = '';
        if (issueSelectField) {
          issueSelectField.innerHTML = '<option value="">-</option>';
          issueSelectField.value = '';
        }
        self.issueOptions = [];
        self.issueActiveIndex = -1;
        self.loadIssueOptions('', '', '');
      }
    });

    userSearchField.addEventListener('input', function () {
      self.renderUserDropdown(userSearchField.value);
    });

    userSearchField.addEventListener('focus', function () {
      self.renderUserDropdown(userSearchField.value);
    });

    userSearchField.addEventListener('keydown', function (event) {
      self.handleUserSearchKeydown(event);
    });

    userSelectField.addEventListener('change', function () {
      self.syncSearchFieldFromSelect('rp-item-user-id', 'rp-item-user-query');
      if (self.typeUsesIssue(itemTypeField.value)) {
        if (issueSearchField) issueSearchField.value = '';
        if (issueSelectField) {
          issueSelectField.innerHTML = '<option value="">-</option>';
          issueSelectField.value = '';
        }
        self.issueOptions = [];
        self.issueActiveIndex = -1;
        self.loadIssueOptions('', '', '');
      }
    });

    projectSearchField.addEventListener('input', function () {
      self.renderProjectDropdown(projectSearchField.value);
    });

    projectSearchField.addEventListener('focus', function () {
      self.renderProjectDropdown(projectSearchField.value);
    });

    projectSearchField.addEventListener('keydown', function (event) {
      self.handleProjectSearchKeydown(event);
    });

    issueSearchField.addEventListener('input', function () {
      issueSelectField.value = '';
      if (self.issueSearchTimer) window.clearTimeout(self.issueSearchTimer);
      self.issueSearchTimer = window.setTimeout(function () {
        self.loadIssueOptions(issueSearchField.value, issueSelectField.value, '', true);
      }, 220);
    });

    issueSearchField.addEventListener('focus', function () {
      if (self.typeUsesIssue(itemTypeField.value)) {
        self.loadIssueOptions(issueSearchField.value, issueSelectField.value, '', true);
      }
    });

    issueSearchField.addEventListener('keydown', function (event) {
      self.handleIssueSearchKeydown(event);
    });

    issueSelectField.addEventListener('change', function () {
      self.applyIssueSelectionDefaults();
    });

    document.addEventListener('click', function (event) {
      if (!event.target.closest('#rp-issue-combobox')) {
        self.closeIssueDropdown();
      }
      if (!event.target.closest('#rp-user-combobox')) {
        self.closeUserDropdown();
      }
      if (!event.target.closest('#rp-project-combobox')) {
        self.closeProjectDropdown();
      }
    });

    var applyAllBtn = document.getElementById('rp-apply-time-all');
    if (applyAllBtn) {
      applyAllBtn.addEventListener('click', function () {
        var startTime = (document.getElementById('rp-tpl-start') || {}).value || '09:00';
        var endTime   = (document.getElementById('rp-tpl-end')   || {}).value || '17:00';
        self.applyTimeToAllDays(startTime, endTime);
      });
    }
  };

  ResourcePlanner.prototype.applyCustomRangeFromFilters = function () {
    var start = this.filters.date_start;
    var end = this.filters.date_end;
    if (!start || !end) return;

    this.view = 'custom';
    this.rangeStart = startOfDay(new Date(start));
    this.rangeEnd = addDays(startOfDay(new Date(end)), 1);
  };

  // An issue can be linked for every bookable type except leave (required for the
  // built-in "issue" type, optional for meeting/training and any custom types).
  ResourcePlanner.prototype.typeUsesIssue = function (type) {
    return type !== 'leave';
  };

  ResourcePlanner.prototype.toggleIssueField = function (show) {
    var row = document.getElementById('rp-issue-id-row');
    if (!row) return;
    row.style.display = show ? 'flex' : 'none';
    if (!show) {
      this.closeIssueDropdown();
    }
  };

  ResourcePlanner.prototype.loadIssueOptions = function (query, selectedId, selectedLabel, shouldOpen) {
    var self = this;
    var issueSelect = document.getElementById('rp-item-issue-id');
    var issueSearch = document.getElementById('rp-item-issue-query');
    var projectId = document.getElementById('rp-item-project-id').value || this.app.dataset.projectId;
    var userId = document.getElementById('rp-item-user-id').value;

    if (!issueSelect) return;

    var params = new URLSearchParams();
    if (projectId) params.set('project_id', projectId);
    if (userId) params.set('assigned_to_id', userId);
    if (query) params.set('q', query);

    this.request(this.app.dataset.issuesUrl + '?' + params.toString(), { method: 'GET' })
      .then(function (payload) {
        var issues = payload.issues || [];
        if (selectedId && !issues.some(function (issue) { return String(issue.id) === String(selectedId); })) {
          issues.unshift({ id: selectedId, label: selectedLabel || ('#' + selectedId) });
        }

        self.issueOptions = issues;
        self.issueActiveIndex = issues.length > 0 ? 0 : -1;
        self.renderIssueDropdown();
        if (shouldOpen) self.openIssueDropdown();

        if (selectedId) {
          var selectedIssue = null;
          for (var i = 0; i < issues.length; i += 1) {
            if (String(issues[i].id) === String(selectedId)) {
              selectedIssue = issues[i];
              break;
            }
          }
          if (selectedIssue) {
            self.setIssueSelection(selectedIssue, false);
          }
        } else {
          issueSelect.value = '';
        }

        if (issueSearch && !query && !selectedId && issues.length > 0) {
          issueSearch.placeholder = t('rp_js_issue_search_placeholder', 'Search issue by subject');
        }
      })
      .catch(function () {
        issueSelect.innerHTML = '<option value="">-</option>';
        self.issueOptions = [];
        self.issueActiveIndex = -1;
        self.renderIssueDropdown();
        if (shouldOpen) self.openIssueDropdown();
      });
  };

  ResourcePlanner.prototype.renderIssueDropdown = function () {
    var self = this;
    var results = document.getElementById('rp-issue-results');
    var query = document.getElementById('rp-item-issue-query');
    if (!results || !query) return;

    results.innerHTML = '';
    if (this.issueOptions.length === 0) {
      var empty = document.createElement('li');
      empty.className = 'rp-combobox-empty';
      empty.textContent = t('rp_js_no_issues_found', 'No issues found');
      results.appendChild(empty);
      return;
    }

    this.issueOptions.forEach(function (issue, index) {
      var option = document.createElement('li');
      option.className = 'rp-combobox-option';
      if (index === self.issueActiveIndex) option.classList.add('active');
      option.textContent = issue.label;
      option.dataset.issueId = String(issue.id);
      option.addEventListener('mousedown', function (event) {
        event.preventDefault();
        self.setIssueSelection(issue, true);
      });
      results.appendChild(option);
    });
  };

  ResourcePlanner.prototype.openIssueDropdown = function () {
    var results = document.getElementById('rp-issue-results');
    var query = document.getElementById('rp-item-issue-query');
    if (results) results.hidden = false;
    if (query) query.setAttribute('aria-expanded', 'true');
  };

  ResourcePlanner.prototype.closeIssueDropdown = function () {
    var results = document.getElementById('rp-issue-results');
    var query = document.getElementById('rp-item-issue-query');
    if (results) results.hidden = true;
    if (query) query.setAttribute('aria-expanded', 'false');
  };

  ResourcePlanner.prototype.handleIssueSearchKeydown = function (event) {
    if (event.key === 'ArrowDown') {
      event.preventDefault();
      if (this.issueOptions.length === 0) return;
      this.issueActiveIndex = (this.issueActiveIndex + 1) % this.issueOptions.length;
      this.renderIssueDropdown();
      return;
    }

    if (event.key === 'ArrowUp') {
      event.preventDefault();
      if (this.issueOptions.length === 0) return;
      this.issueActiveIndex = (this.issueActiveIndex - 1 + this.issueOptions.length) % this.issueOptions.length;
      this.renderIssueDropdown();
      return;
    }

    if (event.key === 'Enter') {
      if (this.issueOptions.length === 0 || this.issueActiveIndex < 0) return;
      event.preventDefault();
      this.setIssueSelection(this.issueOptions[this.issueActiveIndex], true);
      return;
    }

    if (event.key === 'Escape') {
      this.closeIssueDropdown();
    }
  };

  ResourcePlanner.prototype.setIssueSelection = function (issue, closeDropdown) {
    var issueSelect = document.getElementById('rp-item-issue-id');
    var issueSearch = document.getElementById('rp-item-issue-query');
    if (!issueSelect || !issueSearch || !issue) return;

    issueSelect.innerHTML = '<option value="">-</option>';
    var option = document.createElement('option');
    option.value = String(issue.id);
    option.textContent = issue.label;
    option.selected = true;
    issueSelect.appendChild(option);

    issueSearch.value = issue.label;
    this.applyIssueSelectionDefaults();
    if (closeDropdown) this.closeIssueDropdown();
  };

  // Intentionally a no-op: selecting an issue no longer copies its subject into
  // the title field. Issue bookings display the issue ID on the planner (see
  // itemLabel); the title stays free for an optional custom name.
  ResourcePlanner.prototype.applyIssueSelectionDefaults = function () {};

  ResourcePlanner.prototype.syncSearchFieldFromSelect = function (selectId, queryId) {
    var select = document.getElementById(selectId);
    var query = document.getElementById(queryId);
    if (!select || !query) return;
    var selected = select.options[select.selectedIndex];
    // An empty-valued selection (e.g. no project) leaves the search input blank so
    // its placeholder shows, instead of echoing a "None" label.
    query.value = selected && selected.value ? selected.textContent : '';
  };

  ResourcePlanner.prototype.filterLocalOptions = function (options, query) {
    var q = (query || '').toLowerCase();
    if (!q) return options.slice();
    return options.filter(function (opt) {
      return (opt.label || '').toLowerCase().indexOf(q) !== -1;
    });
  };

  ResourcePlanner.prototype.renderLocalDropdown = function (cfg) {
    var self = this;
    var results = document.getElementById(cfg.resultsId);
    var query = document.getElementById(cfg.queryId);
    if (!results || !query) return;

    var options = this.filterLocalOptions(cfg.options, query.value || '');
    cfg.activeIndexRef.value = options.length > 0 ? Math.min(cfg.activeIndexRef.value, options.length - 1) : -1;
    if (cfg.activeIndexRef.value < 0 && options.length > 0) cfg.activeIndexRef.value = 0;

    results.innerHTML = '';
    if (options.length === 0) {
      var empty = document.createElement('li');
      empty.className = 'rp-combobox-empty';
      empty.textContent = t('rp_js_no_matches_found', 'No matches found');
      results.appendChild(empty);
      results.hidden = false;
      query.setAttribute('aria-expanded', 'true');
      cfg.lastRenderedOptions = [];
      return;
    }

    options.forEach(function (opt, index) {
      var option = document.createElement('li');
      option.className = 'rp-combobox-option';
      if (index === cfg.activeIndexRef.value) option.classList.add('active');
      option.textContent = opt.label;
      option.dataset.optionId = opt.id;
      option.addEventListener('mousedown', function (event) {
        event.preventDefault();
        cfg.onSelect(opt);
        if (cfg.closeOnSelect !== false) {
          results.hidden = true;
          query.setAttribute('aria-expanded', 'false');
        }
      });
      results.appendChild(option);
    });

    cfg.lastRenderedOptions = options;
    results.hidden = false;
    query.setAttribute('aria-expanded', 'true');
  };

  ResourcePlanner.prototype.renderUserDropdown = function (query) {
    var queryInput = document.getElementById('rp-item-user-query');
    if (queryInput && typeof query === 'string') queryInput.value = query;
    var self = this;
    this.renderLocalDropdown({
      resultsId: 'rp-user-results',
      queryId: 'rp-item-user-query',
      options: this.userOptions,
      activeIndexRef: {
        get value() { return self.userActiveIndex; },
        set value(v) { self.userActiveIndex = v; }
      },
      onSelect: function (opt) {
        self.setUserSelection(opt, true);
      }
    });
  };

  ResourcePlanner.prototype.renderProjectDropdown = function (query) {
    var queryInput = document.getElementById('rp-item-project-query');
    if (queryInput && typeof query === 'string') queryInput.value = query;
    var self = this;
    this.renderLocalDropdown({
      resultsId: 'rp-project-results',
      queryId: 'rp-item-project-query',
      options: this.projectOptions,
      activeIndexRef: {
        get value() { return self.projectActiveIndex; },
        set value(v) { self.projectActiveIndex = v; }
      },
      onSelect: function (opt) {
        self.setProjectSelection(opt, true);
      }
    });
  };

  ResourcePlanner.prototype.setUserSelection = function (opt, closeDropdown) {
    var select = document.getElementById('rp-item-user-id');
    var query = document.getElementById('rp-item-user-query');
    if (!select || !query || !opt) return;
    select.value = String(opt.id);
    query.value = opt.label;
    select.dispatchEvent(new Event('change'));
    if (closeDropdown) this.closeUserDropdown();
  };

  ResourcePlanner.prototype.setProjectSelection = function (opt, closeDropdown) {
    var select = document.getElementById('rp-item-project-id');
    var query = document.getElementById('rp-item-project-query');
    if (!select || !query || !opt) return;
    select.value = String(opt.id);
    query.value = opt.label;
    select.dispatchEvent(new Event('change'));
    if (closeDropdown) this.closeProjectDropdown();
  };

  ResourcePlanner.prototype.closeUserDropdown = function () {
    var results = document.getElementById('rp-user-results');
    var query = document.getElementById('rp-item-user-query');
    if (results) results.hidden = true;
    if (query) query.setAttribute('aria-expanded', 'false');
  };

  // In "Me" mode the booking user is forced to the logged-in user and the picker
  // is disabled so no one else can be selected. Outside Me mode it is left
  // editable (subject to which users the current user is allowed to see).
  ResourcePlanner.prototype.applyMeUserLock = function () {
    var userQuery = document.getElementById('rp-item-user-query');
    var userSelect = document.getElementById('rp-item-user-id');

    if (this.meMode) {
      var myId = String(this.app.dataset.currentUserId);
      if (userSelect) userSelect.value = myId;
      this.syncSearchFieldFromSelect('rp-item-user-id', 'rp-item-user-query');
      this.closeUserDropdown();
      if (userQuery) {
        userQuery.disabled = true;
        userQuery.setAttribute('aria-disabled', 'true');
        userQuery.title = t('rp_js_user_locked_me', 'Locked to you in Me view');
      }
    } else if (userQuery) {
      userQuery.disabled = false;
      userQuery.removeAttribute('aria-disabled');
      userQuery.removeAttribute('title');
    }
  };

  ResourcePlanner.prototype.closeProjectDropdown = function () {
    var results = document.getElementById('rp-project-results');
    var query = document.getElementById('rp-item-project-query');
    if (results) results.hidden = true;
    if (query) query.setAttribute('aria-expanded', 'false');
  };

  ResourcePlanner.prototype.handleUserSearchKeydown = function (event) {
    var options = this.filterLocalOptions(this.userOptions, (document.getElementById('rp-item-user-query') || {}).value || '');
    if (event.key === 'ArrowDown') {
      event.preventDefault();
      if (options.length === 0) return;
      this.userActiveIndex = (this.userActiveIndex + 1 + options.length) % options.length;
      this.renderUserDropdown();
      return;
    }
    if (event.key === 'ArrowUp') {
      event.preventDefault();
      if (options.length === 0) return;
      this.userActiveIndex = (this.userActiveIndex - 1 + options.length) % options.length;
      this.renderUserDropdown();
      return;
    }
    if (event.key === 'Enter') {
      if (options.length === 0 || this.userActiveIndex < 0) return;
      event.preventDefault();
      this.setUserSelection(options[this.userActiveIndex], true);
      return;
    }
    if (event.key === 'Escape') this.closeUserDropdown();
  };

  ResourcePlanner.prototype.handleProjectSearchKeydown = function (event) {
    var options = this.filterLocalOptions(this.projectOptions, (document.getElementById('rp-item-project-query') || {}).value || '');
    if (event.key === 'ArrowDown') {
      event.preventDefault();
      if (options.length === 0) return;
      this.projectActiveIndex = (this.projectActiveIndex + 1 + options.length) % options.length;
      this.renderProjectDropdown();
      return;
    }
    if (event.key === 'ArrowUp') {
      event.preventDefault();
      if (options.length === 0) return;
      this.projectActiveIndex = (this.projectActiveIndex - 1 + options.length) % options.length;
      this.renderProjectDropdown();
      return;
    }
    if (event.key === 'Enter') {
      if (options.length === 0 || this.projectActiveIndex < 0) return;
      event.preventDefault();
      this.setProjectSelection(options[this.projectActiveIndex], true);
      return;
    }
    if (event.key === 'Escape') this.closeProjectDropdown();
  };

  ResourcePlanner.prototype.shiftRange = function (delta) {
    if (this.view === 'day') this.cursor = addDays(this.cursor, delta);
    else if (this.view === 'week') this.cursor = addDays(this.cursor, delta * 7);
    else if (this.view === 'month') this.cursor = new Date(this.cursor.getFullYear(), this.cursor.getMonth() + delta, 1);
    else {
      var spanDays = Math.max(Math.round((this.rangeEnd.getTime() - this.rangeStart.getTime()) / 86400000), 1);
      this.rangeStart = addDays(this.rangeStart, delta * spanDays);
      this.rangeEnd = addDays(this.rangeEnd, delta * spanDays);
    }
  };

  ResourcePlanner.prototype.resetRangeByView = function () {
    if (this.view === 'custom') return;

    if (this.view === 'day') {
      this.rangeStart = startOfDay(this.cursor);
      this.rangeEnd = addDays(this.rangeStart, 1);
    } else if (this.view === 'week') {
      var day = this.cursor.getDay();
      var mondayShift = day === 0 ? -6 : 1 - day;
      this.rangeStart = addDays(startOfDay(this.cursor), mondayShift);
      this.rangeEnd = addDays(this.rangeStart, 7);
    } else {
      this.rangeStart = new Date(this.cursor.getFullYear(), this.cursor.getMonth(), 1);
      this.rangeEnd = new Date(this.cursor.getFullYear(), this.cursor.getMonth() + 1, 1);
    }
  };

  ResourcePlanner.prototype.itemsURL = function () {
    return this.app.dataset.itemsUrl;
  };

  // ── Personal "Me" calendar ──────────────────────────────────────────────────

  // Range covering the whole month the cursor is in, padded out to full weeks
  // (Monday-first) so every visible cell has its bookings loaded.
  ResourcePlanner.prototype.setPersonalCalendarRange = function () {
    var year = this.cursor.getFullYear();
    var month = this.cursor.getMonth();
    var first = new Date(year, month, 1);
    var startDow = first.getDay(); // 0=Sun .. 6=Sat
    var mondayShift = startDow === 0 ? -6 : 1 - startDow;
    this.rangeStart = addDays(startOfDay(first), mondayShift);

    var last = new Date(year, month + 1, 0); // last day of the month
    var endDow = last.getDay();
    var sundayShift = endDow === 0 ? 0 : 7 - endDow;
    this.rangeEnd = addDays(startOfDay(last), sundayShift + 1); // exclusive

    this._calYear = year;
    this._calMonth = month;
  };

  ResourcePlanner.prototype.renderPersonalCalendar = function () {
    var self = this;
    var root = document.getElementById('rp-calendar');
    if (!root) return;

    if (this._calYear == null || this._calMonth == null) this.setPersonalCalendarRange();
    var year = this._calYear;
    var month = this._calMonth;
    var myId = String(this.app.dataset.currentUserId);
    var capacity = Number(this.settings.daily_capacity_hours) || 8;
    var myWorkload = (this.workload.daily && (this.workload.daily[myId] || this.workload.daily[Number(myId)])) || {};

    if (this.rangeTitle) {
      this.rangeTitle.textContent = new Date(year, month, 1)
        .toLocaleDateString(RP_LOCALE, { month: 'long', year: 'numeric' });
    }

    // Ordered day list across the padded month grid.
    var days = [];
    var cur = new Date(this.rangeStart.getTime());
    while (cur < this.rangeEnd) { days.push(new Date(cur.getTime())); cur = addDays(cur, 1); }

    // Bucket the current user's bookings onto each calendar day they cover.
    var byDay = {};
    this.items.forEach(function (item) {
      if (String(item.user_id) !== myId) return;
      var start = new Date(item.start);
      var end = new Date(item.end);
      var d = startOfDay(start);
      var guard = 0;
      if (!(d < end)) { // zero/negative length: pin to the start day
        (byDay[toDateKeyLocal(d)] = byDay[toDateKeyLocal(d)] || []).push(item);
        return;
      }
      while (d < end && guard < 400) {
        var key = toDateKeyLocal(d);
        (byDay[key] = byDay[key] || []).push(item);
        d = addDays(d, 1);
        guard++;
      }
    });

    root.innerHTML = '';
    var cal = document.createElement('div');
    cal.className = 'rp-cal';

    // Weekday header, localized, derived from the first (Monday-first) week.
    var head = document.createElement('div');
    head.className = 'rp-cal-head';
    days.slice(0, 7).forEach(function (d) {
      var h = document.createElement('div');
      h.className = 'rp-cal-hcell';
      if (self.weekendDays.indexOf(d.getDay()) !== -1) h.classList.add('rp-weekend');
      h.textContent = d.toLocaleDateString(RP_LOCALE, { weekday: 'short' });
      head.appendChild(h);
    });
    cal.appendChild(head);

    var body = document.createElement('div');
    body.className = 'rp-cal-body';
    var todayKey = toDateKeyLocal(startOfDay(new Date()));

    days.forEach(function (day, dayIndex) {
      var key = toDateKeyLocal(day);
      var cell = document.createElement('div');
      cell.className = 'rp-cal-cell';
      cell.dataset.calIndex = String(dayIndex);
      if (day.getMonth() !== month) cell.classList.add('rp-cal-out');
      if (self.weekendDays.indexOf(day.getDay()) !== -1) cell.classList.add('rp-weekend');
      if (key === todayKey) cell.classList.add('rp-cal-today');

      var holidayName = self.holidayNameForUser(myId, key);
      if (holidayName) cell.classList.add('rp-cal-holiday');

      var cellHead = document.createElement('div');
      cellHead.className = 'rp-cal-cellhead';

      var dnum = document.createElement('div');
      dnum.className = 'rp-cal-daynum';
      dnum.textContent = String(day.getDate());
      cellHead.appendChild(dnum);

      // Assigned (planned) hours for this day — same workload figures the
      // scheduler board uses, so the two views agree. Overbooked days are flagged.
      var dayData = myWorkload[key] || { hours: 0, capacity: capacity, overbooked: false };
      if (Number(dayData.hours) > 0) {
        var hoursBadge = document.createElement('span');
        hoursBadge.className = 'rp-cal-hours';
        if (dayData.overbooked || Number(dayData.hours) > Number(dayData.capacity || capacity)) {
          hoursBadge.classList.add('rp-cal-hours-over');
        }
        hoursBadge.textContent = self.formatHours(dayData.hours);
        hoursBadge.title = t('rp_js_assigned_of_capacity', 'Assigned %{hours} / %{capacity}', {
          hours: self.formatHours(dayData.hours),
          capacity: self.formatHours(dayData.capacity || capacity)
        });
        cellHead.appendChild(hoursBadge);
      }
      cell.appendChild(cellHead);

      if (holidayName) {
        var hchip = document.createElement('div');
        hchip.className = 'rp-cal-holiday-chip';
        hchip.style.background = self.colors.holiday || '#37474f';
        hchip.style.color = self.textColors.holiday || '#ffffff';
        hchip.textContent = holidayName;
        hchip.title = t('rp_js_holiday_named', 'Holiday: %{name}', { name: holidayName });
        cell.appendChild(hchip);
      }

      var list = document.createElement('div');
      list.className = 'rp-cal-events';
      var events = (byDay[key] || []).slice().sort(function (a, b) {
        return new Date(a.start).getTime() - new Date(b.start).getTime();
      });
      events.forEach(function (item) {
        var chip = document.createElement('button');
        chip.type = 'button';
        chip.className = 'rp-cal-event';
        chip.style.background = item.color || self.colors[item.item_type] || 'var(--rp-primary)';
        chip.style.color = self.textColors[item.item_type] || '#ffffff';
        var fmtTime = function (iso) {
          return new Date(iso).toLocaleTimeString(RP_LOCALE, rpTimeOpts({ hour: '2-digit', minute: '2-digit' }));
        };
        var timeRange = item.all_day ? '' : (fmtTime(item.start) + '–' + fmtTime(item.end) + ' ');
        var typeName = self.typeLabel(item.item_type);
        chip.textContent = timeRange + (item.title || typeName);
        chip.title = (item.all_day ? '' : fmtTime(item.start) + '–' + fmtTime(item.end) + '  ') +
          (item.title || typeName) + ' (' + typeName + ')';
        chip.addEventListener('click', function (ev) {
          ev.stopPropagation();
          self.openModal(item);
        });
        list.appendChild(chip);
      });
      cell.appendChild(list);

      // Creation is handled by drag-selection wired on the calendar body below
      // (a plain click selects a single day; dragging spans several).

      body.appendChild(cell);
    });

    cal.appendChild(body);
    root.appendChild(cal);

    // Remember the ordered day list so the drag-selection can map cell indices
    // back to dates, then wire up single-click + multi-day drag creation.
    this._calDays = days;
    this.bindCalendarSelection(body, myId);
  };

  // Click a day (single) or drag across several days (multi) in the personal
  // "Me" calendar to create a booking — mirrors the board's drag-to-select. A
  // single-day click routes to openModalForDate; a multi-day drag pre-fills the
  // per-day schedule via the same modal path the board uses.
  ResourcePlanner.prototype.bindCalendarSelection = function (body, userId) {
    var self = this;
    if (!body) return;

    var cells = Array.prototype.slice.call(body.querySelectorAll('.rp-cal-cell'));

    body.addEventListener('mousedown', function (event) {
      if (event.button !== 0) return;
      if (!self.canManage) return;
      // Clicking an existing event / holiday chip opens that item — not a new booking.
      if (event.target.closest('.rp-cal-event') || event.target.closest('.rp-cal-holiday-chip')) return;

      var cell = event.target.closest('.rp-cal-cell');
      if (!cell || !body.contains(cell)) return;

      event.preventDefault();
      var startIndex = Number(cell.dataset.calIndex);
      self._calSelecting = { startIndex: startIndex, endIndex: startIndex };
      body.classList.add('rp-cal-selecting-active');
      self.highlightCalendarSelection(cells);

      var move = function (moveEvent) {
        if (!self._calSelecting) return;
        var overCell = moveEvent.target && moveEvent.target.closest
          ? moveEvent.target.closest('.rp-cal-cell')
          : null;
        if (!overCell || !body.contains(overCell)) return;
        self._calSelecting.endIndex = Number(overCell.dataset.calIndex);
        self.highlightCalendarSelection(cells);
      };

      var up = function () {
        document.removeEventListener('mousemove', move);
        document.removeEventListener('mouseup', up);
        body.classList.remove('rp-cal-selecting-active');
        cells.forEach(function (c) { c.classList.remove('rp-cal-selecting'); });

        var sel = self._calSelecting;
        self._calSelecting = null;
        if (!sel) return;

        var lo = Math.min(sel.startIndex, sel.endIndex);
        var hi = Math.max(sel.startIndex, sel.endIndex);
        var days = self._calDays || [];
        var startDay = days[lo];
        var endDay = days[hi];
        if (!startDay || !endDay) return;

        if (lo === hi) {
          self.openModalForDate(startDay, userId);
        } else {
          self.openModalForDateRange(userId, startDay, endDay);
        }
      };

      document.addEventListener('mousemove', move);
      document.addEventListener('mouseup', up);
    });
  };

  ResourcePlanner.prototype.highlightCalendarSelection = function (cells) {
    if (!this._calSelecting) return;
    var lo = Math.min(this._calSelecting.startIndex, this._calSelecting.endIndex);
    var hi = Math.max(this._calSelecting.startIndex, this._calSelecting.endIndex);
    cells.forEach(function (cell) {
      var idx = Number(cell.dataset.calIndex);
      cell.classList.toggle('rp-cal-selecting', idx >= lo && idx <= hi);
    });
  };

  // New booking prefilled for a given calendar day using the configured default
  // working hours (used by the personal calendar's click-empty-day-to-create).
  ResourcePlanner.prototype.openModalForDate = function (dateObj, userId) {
    var sParts = (this.defaultStartTime || '09:00').split(':');
    var eParts = (this.defaultEndTime || '17:00').split(':');
    var start = startOfDay(dateObj);
    start.setHours(Number(sParts[0]) || 9, Number(sParts[1]) || 0, 0, 0);
    var end = startOfDay(dateObj);
    end.setHours(Number(eParts[0]) || 17, Number(eParts[1]) || 0, 0, 0);
    if (end <= start) end = new Date(start.getTime() + 60 * 60 * 1000);

    this.openModal({
      user_id: userId || this.app.dataset.currentUserId,
      item_type: 'issue',
      start: start.toISOString(),
      end: end.toISOString(),
      color: this.colors.issue || '#2e7d32'
    });
  };

  // New multi-day booking from a personal-calendar drag across days. Builds the
  // per-day schedule for every selected day at the configured working hours and
  // opens the modal in multi-day mode (same contract as the board's drag-select).
  ResourcePlanner.prototype.openModalForDateRange = function (userId, startDay, endDay) {
    var dayDates = [];
    var cur = startOfDay(startDay);
    var last = startOfDay(endDay);
    var guard = 0;
    while (cur.getTime() <= last.getTime() && guard < 400) {
      dayDates.push(toDateKeyLocal(cur));
      cur = addDays(cur, 1);
      guard++;
    }

    var sParts = (this.defaultStartTime || '09:00').split(':');
    var eParts = (this.defaultEndTime || '17:00').split(':');
    var start = startOfDay(startDay);
    start.setHours(Number(sParts[0]) || 9, Number(sParts[1]) || 0, 0, 0);
    var end = startOfDay(endDay);
    end.setHours(Number(eParts[0]) || 17, Number(eParts[1]) || 0, 0, 0);
    if (end <= start) end = new Date(start.getTime() + 60 * 60 * 1000);

    this.openModal({
      user_id: userId || this.app.dataset.currentUserId,
      item_type: 'issue',
      start: start.toISOString(),
      end: end.toISOString(),
      all_day: false,
      color: this.colors.issue || '#2e7d32',
      _multiDayRange: dayDates.length > 1,
      _dayDates: dayDates
    });
  };

  ResourcePlanner.prototype.loadItems = function () {
    var self = this;
    this.loading.hidden = false;

    var params = new URLSearchParams();
    params.set('start', this.rangeStart.toISOString());
    params.set('end', this.rangeEnd.toISOString());
    Object.keys(this.filters).forEach(function (key) {
      if (self.filters[key]) params.set(key, self.filters[key]);
    });

    // In a project context the board is scoped to that one project (there is no
    // project filter shown), so pass its numeric id explicitly. The URL routes
    // are project-agnostic session endpoints; project_id rides as a query param.
    if (this.app.dataset.projectId && !params.get('project_id')) {
      params.set('project_id', this.app.dataset.projectId);
    }

    var cfFilters = this.collectCfFilters();
    if (cfFilters.length) params.set('cf_filters', JSON.stringify(cfFilters));

    this.request(this.app.dataset.itemsUrl + '?' + params.toString(), { method: 'GET' })
      .then(function (payload) {
        self.items = payload.items || [];
        // Rows follow the filtered user list so selecting a project shows only
        // its members. Fall back to the full list when none is returned.
        if (Array.isArray(payload.users)) self.users = payload.users;
        self.spent = payload.spent || { by_user: {}, daily: {} };
        self.workload = payload.workload || { daily: {}, total: {} };
        self.settings = payload.settings || self.settings;
        self.render();
      })
      .catch(function (error) {
        createToast(error.message || t('rp_js_load_failed', 'Unable to load planner items'), 'error');
      })
      .finally(function () {
        self.loading.hidden = true;
      });
  };

  ResourcePlanner.prototype.request = function (url, options) {
    var opts = options || {};
    opts.headers = opts.headers || {};
    opts.headers['X-CSRF-Token'] = this.auth.csrf;
    opts.headers['Content-Type'] = 'application/json';
    opts.headers['Accept'] = 'application/json';
    opts.credentials = 'same-origin';

    return fetch(url, opts).then(function (resp) {
      return resp.text().then(function (text) {
        var json = {};
        if (text && text.trim().length > 0) {
          try {
            json = JSON.parse(text);
          } catch (e) {
            json = {};
          }
        }

        if (!resp.ok) {
          var message = (json.errors || [resp.statusText || t('rp_js_request_failed', 'Request failed')]).join(', ');
          var err = new Error(message);
          // Booking conflicts are flagged by the server (409 + conflict: true), so
          // they can be recognised whatever language the message is in.
          err.conflict = resp.status === 409 || json.conflict === true;
          throw err;
        }
        return json;
      });
    });
  };

  // Highlights every toolbar toggle from the current state, so the buttons always
  // match what is on screen: Day/Week/Month show the active scheduler view (none
  // while in the personal "Me" calendar or a custom date range), and Me /
  // Availability / Spent Time / Project show whether their mode is on.
  ResourcePlanner.prototype.syncToolbarState = function () {
    var self = this;
    var setActive = function (btn, on) {
      if (!btn) return;
      btn.classList.toggle('rp-btn-active', !!on);
      btn.setAttribute('aria-pressed', on ? 'true' : 'false');
    };
    this.app.querySelectorAll('[data-rp-view]').forEach(function (btn) {
      setActive(btn, btn.dataset.rpView === self.view);
    });
    setActive(document.getElementById('rp-show-me'), this.meMode);
    setActive(document.getElementById('rp-show-all'), !this.meMode && !this.filters.user_id);
    setActive(document.getElementById('rp-toggle-availability'), !this.meMode && this.availabilityMode);
    setActive(document.getElementById('rp-toggle-spent'), !this.meMode && this.spentMode);
    setActive(document.getElementById('rp-toggle-project'), !this.meMode && this.projectMode);
    // Filter selects can be changed in code (e.g. "Me" sets the user filter);
    // keep their searchable buttons showing the right label.
    this.app.querySelectorAll('select.rp-ss-native').forEach(function (select) {
      if (select._rpSearchable) select._rpSearchable.refresh();
    });
  };

  ResourcePlanner.prototype.render = function () {
    var self = this;
    this.syncToolbarState();

    // Personal "Me" calendar: render a month grid of the current user's bookings
    // and hide the scheduler surfaces. Everything below this guard is the normal
    // multi-user board and is only reached when not in Me mode.
    var calEl = document.getElementById('rp-calendar');
    if (this.isCalendar()) {
      var gwHide = this.app.querySelector('.rp-grid-wrapper');
      if (gwHide) gwHide.hidden = true;
      var apHide = document.getElementById('rp-availability');
      if (apHide) apHide.hidden = true;
      var spHide = document.getElementById('rp-spent');
      if (spHide) spHide.hidden = true;
      var heatLegend = this.app.querySelector('.rp-heatmap-legend');
      if (heatLegend) { heatLegend.hidden = true; heatLegend.setAttribute('aria-hidden', 'true'); }
      var typeLegendMe = this.app.querySelector('.rp-type-legend');
      if (typeLegendMe) typeLegendMe.hidden = false;
      if (calEl) calEl.hidden = false;
      this.renderPersonalCalendar();
      return;
    }
    if (calEl) calEl.hidden = true;

    this.rangeTitle.textContent = rangeLabel(this.rangeStart, this.rangeEnd, this.view);

    // The workload legend is only relevant when the heatmap is visible; the
    // item-type color legend is shown the rest of the time.
    var workloadLegend = this.app.querySelector('.rp-heatmap-legend');
    if (workloadLegend) {
      workloadLegend.hidden = !this.availabilityMode;
      workloadLegend.setAttribute('aria-hidden', this.availabilityMode ? 'false' : 'true');
    }
    var typeLegend = this.app.querySelector('.rp-type-legend');
    if (typeLegend) typeLegend.hidden = this.availabilityMode || this.spentMode;

    // Toggle grid / availability / spent-time panel visibility up front so the
    // grid is laid out (non-zero widths) before renderItems() measures cell
    // positions. Otherwise items measured against a display:none grid get
    // left:0 / full width.
    var gridWrapEl = this.app.querySelector('.rp-grid-wrapper');
    var availPanelEl = document.getElementById('rp-availability');
    var spentPanelEl = document.getElementById('rp-spent');
    var showGrid = !this.availabilityMode && !this.spentMode;
    if (gridWrapEl) gridWrapEl.hidden = !showGrid;
    if (availPanelEl) availPanelEl.hidden = !this.availabilityMode;
    if (spentPanelEl) spentPanelEl.hidden = !this.spentMode;

    var days = [];
    var cur = new Date(this.rangeStart.getTime());
    while (cur < this.rangeEnd) {
      days.push(new Date(cur.getTime()));
      cur = addDays(cur, 1);
    }

    // Index leave bookings per user/day so the per-day badge can show "Leave"
    // instead of an hours number on those days.
    var leaveByUserDay = {};
    this.items.forEach(function (item) {
      if (item.item_type !== 'leave') return;
      var lc = startOfDay(new Date(item.start));
      var lstop = new Date(item.end);
      while (lc < lstop) {
        leaveByUserDay[String(item.user_id) + '|' + toDateKeyLocal(lc)] = true;
        lc = addDays(lc, 1);
      }
    });

    this.grid.innerHTML = '';

    var header = document.createElement('div');
    header.className = 'rp-header';

    var headerResource = document.createElement('div');
    headerResource.className = 'rp-header-resource';
    headerResource.textContent = t('rp_js_user', 'User');

    var headerTimeline = document.createElement('div');
    headerTimeline.className = 'rp-header-timeline';
    headerTimeline.style.gridTemplateColumns = 'repeat(' + days.length + ', minmax(75px, 1fr))';

    days.forEach(function (day) {
      var dayKey = toDateKeyLocal(day);
      var c = document.createElement('div');
      c.className = 'rp-header-cell';
      if (self.weekendDays.indexOf(day.getDay()) !== -1) c.classList.add('rp-weekend');
      if (startOfDay(day).getTime() === startOfDay(new Date()).getTime()) c.classList.add('rp-today');
      var headerHolidayName = self.headerHolidayName(dayKey);
      if (headerHolidayName) c.classList.add('rp-holiday');
      c.textContent = day.toLocaleDateString(RP_LOCALE, { weekday: 'short', month: 'short', day: 'numeric' });
      if (headerHolidayName) {
        var holidaySpan = document.createElement('span');
        holidaySpan.className = 'rp-holiday-name';
        holidaySpan.textContent = headerHolidayName;
        c.appendChild(holidaySpan);
      }
      headerTimeline.appendChild(c);
    });

    if (this.view === 'day') this.expandHeaderToHours(headerTimeline);

    header.appendChild(headerResource);
    header.appendChild(headerTimeline);
    this.grid.appendChild(header);

    this.users.forEach(function (user) {
      // In project view, hide users with no project bookings — their tree would
      // be empty, so show nothing rather than a bare user row.
      if (self.projectMode && !self.userHasProjectEntries(user.id)) return;

      var row = document.createElement('div');
      row.className = 'rp-row';
      row.dataset.userId = String(user.id);

      var timeline = document.createElement('div');
      timeline.className = 'rp-timeline-track';
      timeline.dataset.userId = String(user.id);
      timeline.style.minWidth = (days.length * 75) + 'px';

      var resource = document.createElement('div');
      resource.className = 'rp-resource-cell';

      var name = document.createElement('span');
      name.className = 'rp-resource-name';
      name.textContent = user.name;

      var rawTotal = self.workload.total ? self.workload.total[user.id] : null;
      if (rawTotal == null && self.workload.total) rawTotal = self.workload.total[String(user.id)];

      var totalMap = {
        hours: 0,
        capacity: Number(self.settings.daily_capacity_hours) || 8
      };

      // Accept both backend payload shapes: numeric total hours or { hours, capacity }.
      if (typeof rawTotal === 'number') {
        totalMap.hours = Number(rawTotal);
      } else if (rawTotal && typeof rawTotal === 'object') {
        totalMap.hours = Number(rawTotal.hours);
        if (rawTotal.capacity != null) totalMap.capacity = Number(rawTotal.capacity);
      }

      if (!isFinite(totalMap.hours)) totalMap.hours = 0;
      if (!isFinite(totalMap.capacity) || totalMap.capacity <= 0) {
        totalMap.capacity = Number(self.settings.daily_capacity_hours) || 8;
      }
      var capacityClass = 'ok';
      if (totalMap.hours > totalMap.capacity * 1.2) capacityClass = 'over';
      else if (totalMap.hours >= totalMap.capacity) capacityClass = 'warn';

      var cap = document.createElement('span');
      cap.className = 'rp-capacity ' + capacityClass;
      cap.textContent = t('rp_js_hours_short', '%{hours}h', { hours: totalMap.hours });

      resource.appendChild(name);
      resource.appendChild(cap);

      var cells = document.createElement('div');
      cells.className = 'rp-row-cells';
      cells.style.gridTemplateColumns = 'repeat(' + days.length + ', minmax(75px, 1fr))';
      cells.style.minWidth = (days.length * 75) + 'px';

      days.forEach(function (day) {
        var dayKey = toDateKeyLocal(day);
        var holidayName = self.holidayNameForUser(user.id, dayKey);
        var dailyMap = (self.workload.daily && self.workload.daily[user.id]) || {};
        var dayData = dailyMap[dayKey] || { hours: 0, capacity: self.settings.daily_capacity_hours || 8, overbooked: false };

        var cell = document.createElement('div');
        cell.className = 'rp-timeline-cell';
        if (self.weekendDays.indexOf(day.getDay()) !== -1) cell.classList.add('rp-weekend');
        if (holidayName) {
          // "Holiday" is a calendar-only item type: it can't be booked from the
          // form, it just paints the day in the configured holiday color and
          // shows the holiday's name.
          cell.classList.add('rp-holiday');
          var holidayLabel = document.createElement('span');
          holidayLabel.className = 'rp-holiday-name rp-cell-holiday-name rp-holiday-chip';
          // Render as a solid chip using the configured holiday colors so the name
          // stays readable whatever background/text colors are chosen.
          holidayLabel.style.background = self.colors.holiday || '#37474f';
          holidayLabel.style.color = self.textColors.holiday || '#fff';
          holidayLabel.textContent = t('rp_js_holiday_named', 'Holiday: %{name}', { name: holidayName });

          // Hover card showing the holiday name and full date. Bound to the chip
          // (which re-enables pointer events) so the rest of the day cell stays
          // free for drag-to-create.
          (function (hname, hday) {
            holidayLabel.addEventListener('mouseenter', function (ev) {
              self.showHolidayCard(hname, hday, ev);
            });
            holidayLabel.addEventListener('mousemove', function (ev) {
              self.moveHoverCard(ev);
            });
            holidayLabel.addEventListener('mouseleave', function () {
              self._hoverHideTimer = setTimeout(function () { self.hideHoverCard(); }, 600);
            });
          }(holidayName, day));

          cell.appendChild(holidayLabel);
        }

        // Workload heatmap colors are only shown in availability mode. Otherwise
        // the cells stay neutral so the item-type colors on the bars stand out.
        if (self.availabilityMode) {
          if (dayData.overbooked) cell.classList.add('rp-day-over');
          else if (dayData.hours >= dayData.capacity * 0.85) cell.classList.add('rp-day-warn');
          else if (dayData.hours > 0) cell.classList.add('rp-day-ok');

          cell.classList.add('rp-heat-' + self.heatLevel(dayData.hours, dayData.capacity));
        }

        // Per-day badge at the top of the cell: holidays show nothing, leave days
        // are labelled "Leave", and working days show the planned hours so the
        // daily load is visible at a glance without opening each booking.
        var isLeaveDay = !!leaveByUserDay[String(user.id) + '|' + dayKey];
        if (holidayName) {
          // no badge on holidays
        } else if (isLeaveDay) {
          var leaveLabel = document.createElement('span');
          leaveLabel.className = 'rp-cell-hours rp-cell-hours-leave';
          leaveLabel.textContent = t('rp_js_leave', 'Leave');
          cell.appendChild(leaveLabel);
        } else if (Number(dayData.hours) > 0) {
          var hoursLabel = document.createElement('span');
          hoursLabel.className = 'rp-cell-hours';
          if (dayData.overbooked || Number(dayData.hours) > Number(dayData.capacity)) {
            hoursLabel.classList.add('rp-cell-hours-over');
          }
          hoursLabel.textContent = self.formatHours(dayData.hours);
          cell.appendChild(hoursLabel);
        }

        cell.title = day.toLocaleDateString(RP_LOCALE) + ' | ' +
          t('rp_js_hours_short', '%{hours}h', { hours: dayData.hours }) + ' / ' +
          t('rp_js_hours_short', '%{hours}h', { hours: dayData.capacity }) +
          (holidayName ? ' | ' + t('rp_js_holiday_named', 'Holiday: %{name}', { name: holidayName }) : '');
        cells.appendChild(cell);
      });
      if (self.view === 'day') self.expandToHourCells(cells);

      timeline.appendChild(cells);

      self.enableRangeSelection(timeline, user.id);
      row.appendChild(resource);
      row.appendChild(timeline);

      if (self.projectMode) {
        // Project view (toggled by the "Project" button): collapsible project
        // group + one row per issue below the user. The user's rows share a
        // wrapper so its (sticky) user row stays pinned only while scrolling
        // through that user's own projects.
        var userGroup = document.createElement('div');
        userGroup.className = 'rp-user-group';
        userGroup.appendChild(row);
        self.grid.appendChild(userGroup);
        self.appendUserProjectTree(user, days, userGroup);
      } else {
        self.grid.appendChild(row);
      }
      // Default view: just the user's summary row — no per-user project grouping.
    });

    this.markConflicts();
    this.renderItems();
    this.renderAvailability(days);
    this.renderSpent(days);
    this.adjustGridHeight();
    this.updateStickyOffsets();
    this.renderNowLine();
    this.scrollDayToWorkingHours();
  };

  // Project view pins the date header, then the user row, then the project row.
  // Their heights vary (user rows grow with stacked bookings), so measure them
  // and hand the offsets to the CSS sticky rules as custom properties.
  ResourcePlanner.prototype.updateStickyOffsets = function () {
    if (!this.grid) return;
    var header = this.grid.querySelector('.rp-header');
    this.grid.style.setProperty('--rp-head-h', (header ? header.offsetHeight : 0) + 'px');
    this.grid.querySelectorAll('.rp-user-group').forEach(function (group) {
      var userRow = group.firstElementChild;
      group.style.setProperty('--rp-user-h', (userRow ? userRow.offsetHeight : 0) + 'px');
    });
  };

  ResourcePlanner.prototype.groupKey = function (userId, projectId) {
    return String(userId) + '::' + projectId;
  };

  ResourcePlanner.prototype.isGroupCollapsed = function (key) {
    if (Object.prototype.hasOwnProperty.call(this.collapsedGroups, key)) {
      return this.collapsedGroups[key];
    }
    return this.treeDefaultCollapsed;
  };

  ResourcePlanner.prototype.toggleGroup = function (key) {
    var collapsed = !this.isGroupCollapsed(key);
    this.collapsedGroups[key] = collapsed;
    this.grid.querySelectorAll('[data-collapse-key="' + key + '"]').forEach(function (row) {
      if (row.classList.contains('rp-issue-row')) {
        row.style.display = collapsed ? 'none' : '';
      } else if (row.classList.contains('rp-project-row')) {
        row.classList.toggle('rp-collapsed', collapsed);
        var t = row.querySelector('.rp-project-toggle');
        if (t) t.setAttribute('aria-expanded', collapsed ? 'false' : 'true');
      }
    });
  };

  // True when the user has at least one booking tied to a project — i.e. a row
  // that would actually appear in the project view's tree.
  ResourcePlanner.prototype.userHasProjectEntries = function (userId) {
    var uid = String(userId);
    return this.items.some(function (item) {
      return String(item.user_id) === uid && item.project_id != null && item.project_id !== '';
    });
  };

  // Background grid layer of empty day cells. Their right borders draw the
  // vertical day separators, and their measured offsets let renderProjectBars
  // position bars precisely (same mechanism the user rows use).
  // ── Day view: a horizontal timeline of 24 one-hour columns ─────────────────
  var HOUR_COL_MIN_PX = 56;

  // Working hours from the plugin settings (default 09:00–17:00), used to shade
  // off-hours and to scroll the day view to the start of the working day.
  ResourcePlanner.prototype.workingHours = function () {
    var parse = function (value, fallback) {
      var parts = String(value || '').split(':');
      var h = parseInt(parts[0], 10);
      var m = parseInt(parts[1], 10) || 0;
      return isNaN(h) ? fallback : h + m / 60;
    };
    var start = parse(this.defaultStartTime, 9);
    var end = parse(this.defaultEndTime, 17);
    if (end <= start) { start = 9; end = 17; }
    return { start: start, end: end };
  };

  // Replace a one-day cell row with 24 hour cells. The day's state (weekend /
  // holiday / availability heat classes and its tooltip) carries over to every
  // hour; the day's badges (holiday chip, hours / leave label) move to the hour
  // where the working day starts so they're visible on arrival.
  ResourcePlanner.prototype.expandToHourCells = function (cells) {
    var dayCell = cells.firstElementChild;
    var work = this.workingHours();
    var badgeHour = Math.floor(work.start);
    cells.innerHTML = '';
    cells.classList.add('rp-hour-cells');
    cells.style.gridTemplateColumns = 'repeat(24, minmax(' + HOUR_COL_MIN_PX + 'px, 1fr))';
    cells.style.minWidth = (24 * HOUR_COL_MIN_PX) + 'px';
    for (var h = 0; h < 24; h++) {
      var cell = document.createElement('div');
      cell.className = dayCell ? dayCell.className : 'rp-timeline-cell';
      cell.classList.add('rp-hour-cell');
      if (h < work.start || h >= work.end) cell.classList.add('rp-offhours');
      if (dayCell && dayCell.title) cell.title = dayCell.title;
      if (dayCell && h === badgeHour) {
        while (dayCell.firstChild) cell.appendChild(dayCell.firstChild);
      }
      cells.appendChild(cell);
    }
    return cells;
  };

  // Header equivalent of expandToHourCells: "00:00" … "23:00".
  ResourcePlanner.prototype.expandHeaderToHours = function (headerTimeline) {
    var dayCell = headerTimeline.firstElementChild;
    var work = this.workingHours();
    var base = new Date(this.rangeStart.getTime());
    headerTimeline.innerHTML = '';
    headerTimeline.style.gridTemplateColumns = 'repeat(24, minmax(' + HOUR_COL_MIN_PX + 'px, 1fr))';
    for (var h = 0; h < 24; h++) {
      var c = document.createElement('div');
      c.className = dayCell ? dayCell.className : 'rp-header-cell';
      c.classList.add('rp-hour-head');
      if (h < work.start || h >= work.end) c.classList.add('rp-offhours');
      base.setHours(h, 0, 0, 0);
      c.textContent = base.toLocaleTimeString(RP_LOCALE, rpTimeOpts({ hour: '2-digit', minute: '2-digit' }));
      headerTimeline.appendChild(c);
    }
  };

  // Red "now" marker on each row when the day view shows today.
  ResourcePlanner.prototype.renderNowLine = function () {
    if (this.view !== 'day') return;
    var now = Date.now();
    var startMs = this.rangeStart.getTime();
    var endMs = this.rangeEnd.getTime();
    if (now < startMs || now >= endMs) return;
    var pct = ((now - startMs) / (endMs - startMs)) * 100;
    this.grid.querySelectorAll('.rp-timeline-track').forEach(function (track) {
      var line = document.createElement('div');
      line.className = 'rp-now-line';
      line.style.left = pct.toFixed(3) + '%';
      track.appendChild(line);
    });
  };

  // When a day is first shown, scroll horizontally to the start of the working
  // day (re-renders of the same day, e.g. after filtering, keep the position).
  ResourcePlanner.prototype.scrollDayToWorkingHours = function () {
    if (this.view !== 'day') { this._dayScrollKey = null; return; }
    var key = this.rangeStart.getTime();
    if (this._dayScrollKey === key) return;
    this._dayScrollKey = key;
    var wrapper = this.app.querySelector('.rp-grid-wrapper');
    var heads = this.grid.querySelectorAll('.rp-hour-head');
    var hour = Math.max(Math.floor(this.workingHours().start) - 1, 0);
    var target = heads[hour];
    if (!wrapper || !target) return;
    var gridLeft = this.grid.getBoundingClientRect().left;
    var resourceCol = this.grid.querySelector('.rp-header-resource');
    var offset = target.getBoundingClientRect().left - gridLeft - (resourceCol ? resourceCol.offsetWidth : 0);
    wrapper.scrollLeft = Math.max(offset, 0);
  };

  ResourcePlanner.prototype.buildGridCells = function (days) {
    var self = this;
    var cells = document.createElement('div');
    cells.className = 'rp-row-cells';
    cells.style.gridTemplateColumns = 'repeat(' + days.length + ', minmax(75px, 1fr))';
    cells.style.minWidth = (days.length * 75) + 'px';
    var today = startOfDay(new Date()).getTime();
    days.forEach(function (day) {
      var cell = document.createElement('div');
      cell.className = 'rp-timeline-cell';
      if (self.weekendDays.indexOf(day.getDay()) !== -1) cell.classList.add('rp-weekend');
      if (startOfDay(day).getTime() === today) cell.classList.add('rp-today');
      cells.appendChild(cell);
    });
    if (self.view === 'day') self.expandToHourCells(cells);
    return cells;
  };

  // Build the project (collapsible) and issue rows under a user's summary row.
  // Issue bars themselves are placed later by renderItems into each issue track.
  ResourcePlanner.prototype.appendUserProjectTree = function (user, days, host) {
    var self = this;
    host = host || this.grid;
    var uid = String(user.id);
    var order = [];
    var groups = {};

    this.items.forEach(function (item) {
      if (String(item.user_id) !== uid) return;
      // Skip bookings with no project: the project view groups real projects
      // only, so a user with no project shows no project rows at all.
      if (item.project_id == null || item.project_id === '') return;
      var pid = String(item.project_id);
      var pname = item.project_name || '#' + pid;
      if (!groups[pid]) { groups[pid] = { id: pid, name: pname, items: [] }; order.push(pid); }
      groups[pid].items.push(item);
    });

    var minWidth = (days.length * 75) + 'px';

    order.forEach(function (pid) {
      var group = groups[pid];
      var key = self.groupKey(uid, pid);
      var collapsed = self.isGroupCollapsed(key);

      // Project header + its issue rows share a wrapper so the (sticky) project
      // row is pinned only while its own issues scroll past.
      var pGroup = document.createElement('div');
      pGroup.className = 'rp-project-group';
      host.appendChild(pGroup);

      // --- project header row ---
      var pRow = document.createElement('div');
      pRow.className = 'rp-row rp-project-row' + (collapsed ? ' rp-collapsed' : '');
      pRow.dataset.collapseKey = key;

      var pCell = document.createElement('div');
      pCell.className = 'rp-resource-cell rp-project-cell';

      var toggle = document.createElement('button');
      toggle.type = 'button';
      toggle.className = 'rp-project-toggle';
      toggle.setAttribute('aria-expanded', collapsed ? 'false' : 'true');
      toggle.innerHTML = '<span class="rp-project-caret">▸</span>';

      var pName = document.createElement('span');
      pName.className = 'rp-project-name';
      pName.textContent = group.name;

      var pCount = document.createElement('span');
      pCount.className = 'rp-project-count';
      pCount.textContent = group.items.length;

      pCell.appendChild(toggle);
      pCell.appendChild(pName);
      pCell.appendChild(pCount);

      var pTimeline = document.createElement('div');
      pTimeline.className = 'rp-timeline-track rp-project-track';
      pTimeline.style.minWidth = minWidth;
      pTimeline.appendChild(self.buildGridCells(days));

      pRow.appendChild(pCell);
      pRow.appendChild(pTimeline);
      pGroup.appendChild(pRow);

      pCell.addEventListener('click', function () { self.toggleGroup(key); });

      // --- one row per issue/booking ---
      group.items.forEach(function (item) {
        var iRow = document.createElement('div');
        iRow.className = 'rp-row rp-issue-row';
        iRow.dataset.itemId = String(item.id);
        iRow.dataset.collapseKey = key;
        if (collapsed) iRow.style.display = 'none';

        var iCell = document.createElement('div');
        iCell.className = 'rp-resource-cell rp-issue-cell';

        var chip = document.createElement('span');
        chip.className = 'rp-issue-chip';
        chip.style.background = item.color || self.colors[item.item_type] || '#546e7a';
        chip.style.color = self.textColors[item.item_type] || '#fff';
        chip.textContent = itemLabel(item);
        chip.title = itemLabel(item);
        chip.addEventListener('click', function () { self.openModal(item); });
        iCell.appendChild(chip);

        var iTimeline = document.createElement('div');
        iTimeline.className = 'rp-timeline-track rp-issue-track';
        iTimeline.dataset.itemId = String(item.id);
        iTimeline.style.minWidth = minWidth;
        iTimeline.appendChild(self.buildGridCells(days));

        iRow.appendChild(iCell);
        iRow.appendChild(iTimeline);
        pGroup.appendChild(iRow);
      });
    });
  };

  // Spent-time report rendered as a per-user × per-day matrix, mirroring the
  // availability view. Issue days show planned/used hours (user cell shows the
  // Booked / Estimated / Spent totals); holiday and leave days show their name
  // instead. Meeting/training contribute no time and aren't labelled.
  ResourcePlanner.prototype.renderSpent = function (days) {
    var self = this;
    var panel = document.getElementById('rp-spent');
    if (!panel) return;
    if (!this.spentMode) { panel.innerHTML = ''; return; }

    var byUser = (this.spent && this.spent.by_user) || {};
    var daily = (this.spent && this.spent.daily) || {};
    var fmt = function (h) { return self.formatHours(h); };
    var fmtEst = function (h) { return Number(h) > 0 ? self.formatHours(h) : '—'; };

    // Index leave bookings per user/day so leave days can be labelled in the matrix.
    var leaveByUserDay = {};
    this.items.forEach(function (item) {
      if (item.item_type !== 'leave') return;
      var c = startOfDay(new Date(item.start));
      var stop = new Date(item.end);
      while (c < stop) {
        leaveByUserDay[String(item.user_id) + '|' + toDateKeyLocal(c)] = item.title || t('rp_js_leave', 'Leave');
        c = addDays(c, 1);
      }
    });

    var dayKeys = days.map(function (d) { return toDateKeyLocal(d); });
    var hasAbsence = function (user) {
      var uid = String(user.id);
      for (var i = 0; i < dayKeys.length; i += 1) {
        if (leaveByUserDay[uid + '|' + dayKeys[i]]) return true;
        if (self.holidayNameForUser(user.id, dayKeys[i])) return true;
      }
      return false;
    };

    // Show users with issue time/bookings, plus anyone with leave or a holiday in
    // range (so leave/holiday names are visible even without logged time).
    var rows = this.users.filter(function (user) {
      var totals = byUser[String(user.id)];
      if (totals && (Number(totals.booked) > 0 || Number(totals.spent) > 0 || Number(totals.estimated) > 0)) return true;
      return hasAbsence(user);
    });

    var html = '<div class="rp-avail-head">';
    html += '<div class="rp-avail-corner"><span class="rp-spent-cell-planned">' + escapeHtml(t('rp_js_planned', 'Planned')) +
      '</span> / <span class="rp-spent-cell-used">' + escapeHtml(t('rp_js_used', 'Used')) + '</span></div>';
    days.forEach(function (day) {
      var cls = 'rp-avail-daycol';
      if (self.weekendDays.indexOf(day.getDay()) !== -1) cls += ' rp-weekend';
      html += '<div class="' + cls + '">' +
        day.toLocaleDateString(RP_LOCALE, { weekday: 'short', month: 'short', day: 'numeric' }) + '</div>';
    });
    html += '</div>';

    if (rows.length === 0) {
      html += '<div class="rp-spent-empty">' + escapeHtml(t('rp_js_spent_empty', 'No bookings, leave or holidays in this range.')) + '</div>';
    } else {
      rows.forEach(function (user) {
        var uid = String(user.id);
        var totals = byUser[uid] || { booked: 0, estimated: 0, spent: 0 };
        var perDay = daily[uid] || {};
        var booked = Number(totals.booked) || 0;
        var spent = Number(totals.spent) || 0;
        var hasIssueData = booked > 0 || spent > 0 || Number(totals.estimated) > 0;
        var pct = booked > 0 ? Math.round((spent / booked) * 100) : 0;
        var barW = booked > 0 ? Math.min(spent / booked, 1) * 100 : 0;
        var over = booked > 0 && spent > booked;
        html += '<div class="rp-avail-row">';
        html += '<div class="rp-avail-user">' +
          '<span class="rp-spent-user-name">' + escapeHtml(user.name) + '</span>' +
          (hasIssueData
            ? '<small class="rp-spent-user-meta">' +
              escapeHtml(t('rp_js_spent_of_planned', 'Spent %{spent} / Planned %{planned}', { spent: fmt(spent), planned: fmt(booked) })) +
              (booked > 0 ? ' · ' + pct + '%' : '') + '</small>' +
              '<small class="rp-spent-user-meta">' + escapeHtml(t('rp_js_estimated_short', 'Est %{hours}', { hours: fmtEst(totals.estimated) })) + '</small>' +
              '<div class="rp-spent-bar" title="' +
              escapeHtml(t('rp_js_spent_of_planned_title', 'Spent %{spent} of planned %{planned}', { spent: fmt(spent), planned: fmt(booked) })) + '">' +
              '<div class="rp-spent-bar-fill' + (over ? ' rp-spent-bar-over' : '') + '" style="width:' + barW.toFixed(0) + '%"></div></div>'
            : '') +
          '</div>';
        days.forEach(function (day) {
          var dayKey = toDateKeyLocal(day);
          var holidayName = self.holidayNameForUser(user.id, dayKey);
          var leaveName = leaveByUserDay[uid + '|' + dayKey];
          var isWeekend = self.weekendDays.indexOf(day.getDay()) !== -1;
          var cell = perDay[dayKey] || { planned: 0, spent: 0 };
          var plannedH = Number(cell.planned) || 0;
          var usedH = Number(cell.spent) || 0;
          var cls = 'rp-avail-cell';
          var inner = '';
          var title = user.name + ' · ' + day.toLocaleDateString(RP_LOCALE);

          if (holidayName) {
            cls += ' rp-spent-off';
            inner = '<span class="rp-spent-cell-note">' + escapeHtml(holidayName) + '</span>';
            title += ' · ' + t('rp_js_holiday_named', 'Holiday: %{name}', { name: holidayName });
          } else if (leaveName) {
            cls += ' rp-spent-leave';
            inner = '<span class="rp-spent-cell-note">' + escapeHtml(leaveName) + '</span>';
            title += ' · ' + leaveName;
          } else if (plannedH > 0 || usedH > 0) {
            cls += ' rp-spent-has';
            inner = '<span class="rp-spent-cell-planned" title="' + escapeHtml(t('rp_js_planned', 'Planned')) + '">' + fmt(plannedH) + '</span>' +
              '<span class="rp-spent-cell-used" title="' + escapeHtml(t('rp_js_used', 'Used')) + '">' + fmt(usedH) + '</span>';
            title += ' · ' + t('rp_js_planned_hours', 'Planned %{hours}', { hours: fmt(plannedH) }) +
              ' · ' + t('rp_js_used_hours', 'Used %{hours}', { hours: fmt(usedH) });
          } else if (isWeekend) {
            cls += ' rp-weekend';
          }

          html += '<div class="' + cls + '" title="' + escapeHtml(title) + '">' + inner + '</div>';
        });
        html += '</div>';
      });
    }

    panel.innerHTML = html;
    // Same column template as the availability matrix so headers align with cells.
    var dayColWidth = 96;
    var template = '160px repeat(' + days.length + ', minmax(' + dayColWidth + 'px, 1fr))';
    var rowMinWidth = 160 + (days.length * dayColWidth);
    panel.querySelectorAll('.rp-avail-head, .rp-avail-row').forEach(function (rowEl) {
      rowEl.style.gridTemplateColumns = template;
      rowEl.style.minWidth = rowMinWidth + 'px';
    });
  };

  // Map a day's planned load to a heatmap intensity level 0..5.
  ResourcePlanner.prototype.heatLevel = function (hours, capacity) {
    var cap = Number(capacity) > 0 ? Number(capacity) : (Number(this.settings.daily_capacity_hours) || 8);
    var ratio = (Number(hours) || 0) / cap;
    if (ratio <= 0) return 0;
    if (ratio < 0.5) return 1;
    if (ratio < 0.85) return 2;
    if (ratio < 1) return 3;
    if (ratio <= 1.2) return 4;
    return 5;
  };

  // Availability view: a compact free/busy/leave/holiday matrix per user per day,
  // derived entirely from data already loaded (workload, items, holidays, weekends).
  ResourcePlanner.prototype.renderAvailability = function (days) {
    var self = this;
    var panel = document.getElementById('rp-availability');
    if (!panel) return;

    // Panel/grid visibility is handled up-front in render(); here we only build
    // (or clear) the availability content.
    if (!this.availabilityMode) {
      panel.innerHTML = '';
      return;
    }

    // Pre-index leave bookings per user/day for an "on leave" status.
    var leaveByUserDay = {};
    this.items.forEach(function (item) {
      if (item.item_type !== 'leave') return;
      var cur = startOfDay(new Date(item.start));
      var stop = new Date(item.end);
      while (cur < stop) {
        var k = String(item.user_id) + '|' + toDateKeyLocal(cur);
        leaveByUserDay[k] = true;
        cur = addDays(cur, 1);
      }
    });

    var html = '';
    html += '<div class="rp-avail-head">';
    html += '<div class="rp-avail-corner">' + escapeHtml(t('rp_js_availability', 'Availability')) + '</div>';
    days.forEach(function (day) {
      var cls = 'rp-avail-daycol';
      if (self.weekendDays.indexOf(day.getDay()) !== -1) cls += ' rp-weekend';
      html += '<div class="' + cls + '">' +
        day.toLocaleDateString(RP_LOCALE, { weekday: 'short', month: 'short', day: 'numeric' }) + '</div>';
    });
    html += '</div>';

    this.users.forEach(function (user) {
      var dailyMap = (self.workload.daily && (self.workload.daily[user.id] || self.workload.daily[String(user.id)])) || {};
      html += '<div class="rp-avail-row">';
      html += '<div class="rp-avail-user">' + escapeHtml(user.name) + '</div>';
      days.forEach(function (day) {
        var dayKey = toDateKeyLocal(day);
        var cap = Number(self.settings.daily_capacity_hours) || 8;
        var dayData = dailyMap[dayKey] || { hours: 0, capacity: cap };
        var hours = Number(dayData.hours) || 0;
        var capacity = Number(dayData.capacity) > 0 ? Number(dayData.capacity) : cap;
        var free = Math.max(capacity - hours, 0);

        var status = 'free';
        var label = t('rp_js_hours_free', '%{hours} free', { hours: self.formatHours(free) });
        var holidayName = self.holidayNameForUser(user.id, dayKey);
        var isWeekend = self.weekendDays.indexOf(day.getDay()) !== -1;
        var isLeave = leaveByUserDay[String(user.id) + '|' + dayKey];

        if (holidayName) { status = 'holiday'; label = holidayName; }
        else if (isLeave) { status = 'leave'; label = t('rp_js_on_leave', 'On leave'); }
        else if (isWeekend) { status = 'off'; label = t('rp_js_non_working', 'Non-working'); }
        else if (hours >= capacity * 1.2) { status = 'over'; label = t('rp_js_overbooked_hours', 'Overbooked %{hours}', { hours: self.formatHours(hours) }); }
        else if (hours >= capacity) { status = 'full'; label = t('rp_js_full_hours', 'Full %{hours}', { hours: self.formatHours(hours) }); }
        else if (hours > 0) { status = 'partial'; label = t('rp_js_hours_free', '%{hours} free', { hours: self.formatHours(free) }); }

        html += '<div class="rp-avail-cell rp-avail-' + status + '" title="' +
          escapeHtml(user.name + ' · ' + day.toLocaleDateString(RP_LOCALE) + ' · ' + label) +
          '"><span>' + escapeHtml(label) + '</span></div>';
      });
      html += '</div>';
    });

    panel.innerHTML = html;
    panel.style.gridTemplateColumns = '';
    // Identical template + min-width on every row so the date header columns line
    // up exactly with the body cells (each row is an independent grid).
    var dayColWidth = 96;
    var template = '160px repeat(' + days.length + ', minmax(' + dayColWidth + 'px, 1fr))';
    var rowMinWidth = 160 + (days.length * dayColWidth);
    panel.querySelectorAll('.rp-avail-head, .rp-avail-row').forEach(function (rowEl) {
      rowEl.style.gridTemplateColumns = template;
      rowEl.style.minWidth = rowMinWidth + 'px';
    });
  };

  ResourcePlanner.prototype.markConflicts = function () {
    var grouped = {};
    this.items.forEach(function (item) {
      grouped[item.user_id] = grouped[item.user_id] || [];
      grouped[item.user_id].push(item);
    });

    Object.keys(grouped).forEach(function (userId) {
      var list = grouped[userId].sort(function (a, b) {
        return new Date(a.start).getTime() - new Date(b.start).getTime();
      });

      for (var i = 0; i < list.length; i += 1) {
        var a = list[i];
        a._conflict = false;
        for (var j = i + 1; j < list.length; j += 1) {
          var b = list[j];
          if (new Date(b.start) >= new Date(a.end)) break;
          if (true) {
            a._conflict = true;
            b._conflict = true;
          }
        }
      }
    });
  };

  ResourcePlanner.prototype.renderItems = function () {
    if (this.projectMode) this.renderProjectBars();
    else this.renderStackedBars();
  };

  // Default view: all of a user's bookings stacked (lane-packed) in their single
  // timeline row.
  ResourcePlanner.prototype.renderStackedBars = function () {
    var self = this;
    var rangeMs = this.rangeEnd.getTime() - this.rangeStart.getTime();
    var totalDays = Math.max(
      Math.round(
        (Date.UTC(this.rangeEnd.getFullYear(), this.rangeEnd.getMonth(), this.rangeEnd.getDate()) -
         Date.UTC(this.rangeStart.getFullYear(), this.rangeStart.getMonth(), this.rangeStart.getDate())) / 86400000
      ),
      1
    );
    // Every view (day included) stacks overlapping bookings into lanes.
    var nonDayStack = true;
    // Tiles are 42px tall (.rp-item, border-box); 48px lanes leave a 6px gap.
    var laneHeight = 48;
    var laneTop = 22;
    var laneBottomPadding = 10;
    var grouped = {};

    this.items.forEach(function (item) {
      var key = String(item.user_id);
      grouped[key] = grouped[key] || [];
      grouped[key].push(item);
    });

    Object.keys(grouped).forEach(function (userId) {
      var track = self.grid.querySelector('.rp-row[data-user-id="' + userId + '"] .rp-timeline-track');
      if (!track) return;

      var row = track.closest('.rp-row');
      var laneCount = 0;
      var laneEndTimes = [];
      var list = grouped[userId].sort(function (a, b) {
        return new Date(a.start).getTime() - new Date(b.start).getTime();
      });

      list.forEach(function (item) {
        var rawStart = new Date(item.start);
        var rawEnd = new Date(item.end);

        var renderStart = rawStart;
        var renderEnd = rawEnd;

        if (self.view !== 'day') {
          renderStart = startOfISODate(item.start, rawStart);
          if (isoIsMidnight(item.end)) {
            renderEnd = startOfISODate(item.end, rawEnd);
          } else {
            renderEnd = addDays(startOfISODate(item.end, rawEnd), 1);
          }
          if (renderEnd <= renderStart) {
            renderEnd = addDays(renderStart, 1);
          }
        }

        var start = clampTime(renderStart, self.rangeStart, self.rangeEnd);
        var end = clampTime(renderEnd, self.rangeStart, self.rangeEnd);
        if (end <= self.rangeStart || start >= self.rangeEnd) return;

        var left;
        var width;
        var leftStyle;
        var widthStyle;
        var rightStyle = null;
        if (self.view === 'day') {
          // Hour timeline: position by exact time, with a 2px gap each side so
          // back-to-back bookings (09–17, 17–20) don't visually merge.
          left = ((start.getTime() - self.rangeStart.getTime()) / rangeMs) * 100;
          width = Math.max(((end.getTime() - start.getTime()) / rangeMs) * 100, 1.5);
          leftStyle = 'calc(' + left.toFixed(4) + '% + 2px)';
          widthStyle = 'calc(' + width.toFixed(4) + '% - 4px)';
        } else {
          var startDayUtc = Date.UTC(start.getFullYear(), start.getMonth(), start.getDate());
          var endDayUtc = Date.UTC(end.getFullYear(), end.getMonth(), end.getDate());
          var rangeStartUtc = Date.UTC(self.rangeStart.getFullYear(), self.rangeStart.getMonth(), self.rangeStart.getDate());
          var leftDays = Math.max(Math.floor((startDayUtc - rangeStartUtc) / 86400000), 0);
          var endDays = Math.min(Math.ceil((endDayUtc - rangeStartUtc) / 86400000), totalDays);
          var dayCells = track.querySelectorAll('.rp-row-cells .rp-timeline-cell');
          if (dayCells.length === totalDays) {
            var leftPx = dayCells[leftDays] ? dayCells[leftDays].offsetLeft : 0;
            var rightPx = endDays >= dayCells.length ? track.clientWidth : dayCells[endDays].offsetLeft;
            leftStyle = (leftPx + 3) + 'px';
            rightStyle = Math.max(track.clientWidth - rightPx + 3, 0) + 'px';
            widthStyle = 'auto';
          } else {
            var spanDays = Math.max(endDays - leftDays, 1);
            left = (leftDays / totalDays) * 100;
            width = (spanDays / totalDays) * 100;
            width = Math.min(width, 100 - left);
            leftStyle = left.toFixed(4) + '%';
            widthStyle = 'calc(' + width.toFixed(4) + '% - 8px)';
          }
        }
        var lane = 0;
        if (nonDayStack) {
          var startMs = start.getTime();
          lane = -1;
          for (var li = 0; li < laneEndTimes.length; li += 1) {
            if (startMs >= laneEndTimes[li]) {
              lane = li;
              break;
            }
          }
          if (lane === -1) {
            lane = laneEndTimes.length;
            laneEndTimes.push(0);
          }
          laneEndTimes[lane] = end.getTime();
          laneCount = Math.max(laneCount, lane + 1);
        }

        var el = document.createElement('div');
        el.className = 'rp-item';
        if (item._conflict) el.classList.add('rp-conflict');
        if (item.ghost) el.classList.add('rp-ghost');
        el.dataset.id = String(item.id);
        el.style.left = leftStyle;
        el.style.width = widthStyle;
        el.style.right = rightStyle || '';
        el.style.top = (laneTop + (lane * laneHeight)) + 'px';
        el.style.background = item.color || self.colors[item.item_type] || '#546e7a';
        el.style.color = self.textColors[item.item_type] || '#fff';
        var title = document.createElement('div');
        title.className = 'rp-item-title';
        title.textContent = itemLabel(item);

        if (item.calendar_sync) {
          var syncGlyph = { synced: '✓', pending: '↻', error: '!' };
          var syncBadge = document.createElement('span');
          syncBadge.className = 'rp-sync-badge rp-sync-' + item.calendar_sync;
          syncBadge.textContent = syncGlyph[item.calendar_sync] || '↻';
          var syncLabel = calendarSyncLabel(item.calendar_sync);
          syncBadge.setAttribute('aria-label', syncLabel);
          syncBadge.title = syncLabel;
          title.appendChild(syncBadge);
        }

        var time = document.createElement('span');
        time.className = 'rp-item-time';
        var plannedHours = item.planned_hours != null
          ? Number(item.planned_hours)
          : Math.max((new Date(item.end).getTime() - new Date(item.start).getTime()) / 3600000, 0);

        var labelStart = new Date(item.start);
        var labelEnd   = new Date(item.end);
        var timeOpts = { hour: '2-digit', minute: '2-digit' };
        var dateOpts = { month: 'short', day: 'numeric' };
        var sameDay = labelStart.getFullYear() === labelEnd.getFullYear() &&
          labelStart.getMonth() === labelEnd.getMonth() &&
          labelStart.getDate() === labelEnd.getDate();
        var wholeDay = wholeDayLabel(item, labelStart, labelEnd, dateOpts);
        if (wholeDay) {
          time.textContent = wholeDay;
        } else if (sameDay) {
          time.textContent = self.view === 'month'
            ? compactTime(labelStart, timeOpts) + '–' + compactTime(labelEnd, timeOpts)
            : labelStart.toLocaleTimeString(RP_LOCALE, rpTimeOpts(timeOpts)) + '–' + labelEnd.toLocaleTimeString(RP_LOCALE, rpTimeOpts(timeOpts));
        } else {
          time.textContent = labelStart.toLocaleDateString(RP_LOCALE, dateOpts) + ' ' +
            labelStart.toLocaleTimeString(RP_LOCALE, rpTimeOpts(timeOpts)) + ' – ' +
            labelEnd.toLocaleDateString(RP_LOCALE, dateOpts) + ' ' +
            labelEnd.toLocaleTimeString(RP_LOCALE, rpTimeOpts(timeOpts));
        }
        var valueLabel = bookingValueLabel(item);
        if (valueLabel) time.textContent = valueLabel;

        var leftHandle = document.createElement('span');
        leftHandle.className = 'rp-item-handle left';
        var rightHandle = document.createElement('span');
        rightHandle.className = 'rp-item-handle right';

        el.appendChild(title);
        el.appendChild(time);
        el.appendChild(leftHandle);
        el.appendChild(rightHandle);

        el.addEventListener('click', function (ev) {
          ev.stopPropagation();
          self.hideHoverCard();
          if (item._skipNextClickOpen) {
            item._skipNextClickOpen = false;
            return;
          }
          self.openModal(item);
        });

        el.addEventListener('dblclick', function (ev) {
          ev.stopPropagation();
          self.hideHoverCard();
          if (item.url) window.location.href = item.url;
        });

        // Keyboard operation: the chip is a button in the tab order. Enter or
        // Space opens it, the arrow keys walk the chips, Escape closes the card.
        el.tabIndex = 0;
        el.setAttribute('role', 'button');
        el.setAttribute('aria-label', itemLabel(item));
        el.addEventListener('keydown', function (ev) {
          if (ev.key === 'Enter' || ev.key === ' ' || ev.key === 'Spacebar') {
            ev.preventDefault();
            ev.stopPropagation();
            self.hideHoverCard();
            self.openModal(item);
            return;
          }
          if (ev.key === 'Escape') {
            self.hideHoverCard();
            return;
          }
          if (ev.key === 'ArrowRight' || ev.key === 'ArrowLeft' || ev.key === 'ArrowDown' || ev.key === 'ArrowUp') {
            var chips = Array.prototype.slice.call(self.grid.querySelectorAll('.rp-item'));
            var index = chips.indexOf(el);
            var offset = (ev.key === 'ArrowRight' || ev.key === 'ArrowDown') ? 1 : -1;
            var next = chips[index + offset];
            if (next) {
              ev.preventDefault();
              next.focus();
            }
          }
        });

        el.addEventListener('mouseenter', function (ev) {
          self.showHoverCard(item, ev, plannedHours);
        });

        el.addEventListener('mousemove', function (ev) {
          self.moveHoverCard(ev);
        });

        el.addEventListener('mouseleave', function () {
          self._hoverHideTimer = setTimeout(function () { self.hideHoverCard(); }, 600);
        });

        self.enableDragResize(el, item);
        track.appendChild(el);
      });

      if (nonDayStack && row) {
        var usedLanes = Math.max(laneCount, 1);
        var minHeight = laneTop + (usedLanes * laneHeight) + laneBottomPadding;
        row.style.minHeight = minHeight + 'px';
        track.style.minHeight = minHeight + 'px';
      }
    });
  };

  // Project view: one bar per issue row (bars placed in each issue row's track).
  ResourcePlanner.prototype.renderProjectBars = function () {
    var self = this;
    var rangeMs = this.rangeEnd.getTime() - this.rangeStart.getTime();
    var totalDays = Math.max(
      Math.round(
        (Date.UTC(this.rangeEnd.getFullYear(), this.rangeEnd.getMonth(), this.rangeEnd.getDate()) -
         Date.UTC(this.rangeStart.getFullYear(), this.rangeStart.getMonth(), this.rangeStart.getDate())) / 86400000
      ),
      1
    );
    this.items.forEach(function (item) {
      var track = self.grid.querySelector('.rp-issue-track[data-item-id="' + item.id + '"]');
      if (!track) return;
      // Clear only previously-rendered bars, keeping the background grid cells
      // (rp-row-cells) that draw the vertical day lines and drive positioning.
      track.querySelectorAll('.rp-item').forEach(function (bar) { bar.remove(); });
        var rawStart = new Date(item.start);
        var rawEnd = new Date(item.end);

        var renderStart = rawStart;
        var renderEnd = rawEnd;

        // For week/month/custom views, draw by day blocks (not by partial hours).
        if (self.view !== 'day') {
          // Use ISO date/time components from payload to avoid timezone-induced day shifts.
          renderStart = startOfISODate(item.start, rawStart);

          if (isoIsMidnight(item.end)) {
            renderEnd = startOfISODate(item.end, rawEnd);
          } else {
            renderEnd = addDays(startOfISODate(item.end, rawEnd), 1);
          }

          if (renderEnd <= renderStart) {
            renderEnd = addDays(renderStart, 1);
          }
        }

        var start = clampTime(renderStart, self.rangeStart, self.rangeEnd);
        var end = clampTime(renderEnd, self.rangeStart, self.rangeEnd);
        if (end <= self.rangeStart || start >= self.rangeEnd) return;

        var left;
        var width;
        var leftStyle;
        var widthStyle;
        var rightStyle = null;
        if (self.view === 'day') {
          left = ((start.getTime() - self.rangeStart.getTime()) / rangeMs) * 100;
          width = Math.max(((end.getTime() - start.getTime()) / rangeMs) * 100, 1.5);
          leftStyle = left.toFixed(4) + '%';
          widthStyle = width.toFixed(4) + '%';
        } else {
          // Convert to calendar-day indexes to avoid DST/timezone drift from raw milliseconds.
          var startDayUtc = Date.UTC(start.getFullYear(), start.getMonth(), start.getDate());
          var endDayUtc = Date.UTC(end.getFullYear(), end.getMonth(), end.getDate());
          var rangeStartUtc = Date.UTC(self.rangeStart.getFullYear(), self.rangeStart.getMonth(), self.rangeStart.getDate());
          var leftDays = Math.max(Math.floor((startDayUtc - rangeStartUtc) / 86400000), 0);
          var endDays = Math.min(Math.ceil((endDayUtc - rangeStartUtc) / 86400000), totalDays);
          var dayCells = track.querySelectorAll('.rp-row-cells .rp-timeline-cell');
          if (dayCells.length === totalDays) {
            var leftPx = dayCells[leftDays] ? dayCells[leftDays].offsetLeft : 0;
            var rightPx = endDays >= dayCells.length ? track.clientWidth : dayCells[endDays].offsetLeft;
            leftStyle = (leftPx + 3) + 'px';
            rightStyle = Math.max(track.clientWidth - rightPx + 3, 0) + 'px';
            widthStyle = 'auto';
          } else {
            var spanDays = Math.max(endDays - leftDays, 1);
            left = (leftDays / totalDays) * 100;
            width = (spanDays / totalDays) * 100;
            width = Math.min(width, 100 - left);
            leftStyle = left.toFixed(4) + '%';
            widthStyle = 'calc(' + width.toFixed(4) + '% - 8px)';
          }
        }
        var el = document.createElement('div');
        el.className = 'rp-item rp-issue-bar';
        if (item._conflict) el.classList.add('rp-conflict');
        if (item.ghost) el.classList.add('rp-ghost');
        el.dataset.id = String(item.id);
        el.style.left = leftStyle;
        el.style.width = widthStyle;
        el.style.right = rightStyle || '';
        el.style.top = '5px';
        el.style.background = item.color || self.colors[item.item_type] || '#546e7a';
        el.style.color = self.textColors[item.item_type] || '#fff';
        var title = document.createElement('div');
        title.className = 'rp-item-title';
        title.textContent = itemLabel(item);

        if (item.calendar_sync) {
          var syncGlyph = { synced: '✓', pending: '↻', error: '!' };
          var syncBadge = document.createElement('span');
          syncBadge.className = 'rp-sync-badge rp-sync-' + item.calendar_sync;
          syncBadge.textContent = syncGlyph[item.calendar_sync] || '↻';
          var syncLabel = calendarSyncLabel(item.calendar_sync);
          syncBadge.setAttribute('aria-label', syncLabel);
          syncBadge.title = syncLabel;
          title.appendChild(syncBadge);
        }

        var time = document.createElement('span');
        time.className = 'rp-item-time';
        var plannedHours = item.planned_hours != null
          ? Number(item.planned_hours)
          : Math.max((new Date(item.end).getTime() - new Date(item.start).getTime()) / 3600000, 0);

        var labelStart = new Date(item.start);
        var labelEnd   = new Date(item.end);
        var timeOpts = { hour: '2-digit', minute: '2-digit' };
        var dateOpts = { month: 'short', day: 'numeric' };
        var sameDay = labelStart.getFullYear() === labelEnd.getFullYear() &&
          labelStart.getMonth() === labelEnd.getMonth() &&
          labelStart.getDate() === labelEnd.getDate();
        var wholeDay = wholeDayLabel(item, labelStart, labelEnd, dateOpts);
        if (wholeDay) {
          time.textContent = wholeDay;
        } else if (sameDay) {
          time.textContent = self.view === 'month'
            ? compactTime(labelStart, timeOpts) + '–' + compactTime(labelEnd, timeOpts)
            : labelStart.toLocaleTimeString(RP_LOCALE, rpTimeOpts(timeOpts)) + '–' + labelEnd.toLocaleTimeString(RP_LOCALE, rpTimeOpts(timeOpts));
        } else {
          // Multi-day booking: include the dates so the span is unambiguous.
          time.textContent = labelStart.toLocaleDateString(RP_LOCALE, dateOpts) + ' ' +
            labelStart.toLocaleTimeString(RP_LOCALE, rpTimeOpts(timeOpts)) + ' – ' +
            labelEnd.toLocaleDateString(RP_LOCALE, dateOpts) + ' ' +
            labelEnd.toLocaleTimeString(RP_LOCALE, rpTimeOpts(timeOpts));
        }
        var valueLabel = bookingValueLabel(item);
        if (valueLabel) time.textContent = valueLabel;

        var leftHandle = document.createElement('span');
        leftHandle.className = 'rp-item-handle left';
        var rightHandle = document.createElement('span');
        rightHandle.className = 'rp-item-handle right';

        el.appendChild(title);
        el.appendChild(time);
        el.appendChild(leftHandle);
        el.appendChild(rightHandle);

        el.addEventListener('click', function (ev) {
          ev.stopPropagation();
          self.hideHoverCard();
          if (item._skipNextClickOpen) {
            item._skipNextClickOpen = false;
            return;
          }
          self.openModal(item);
        });

        el.addEventListener('dblclick', function (ev) {
          ev.stopPropagation();
          self.hideHoverCard();
          if (item.url) window.location.href = item.url;
        });

        // Keyboard operation: the chip is a button in the tab order. Enter or
        // Space opens it, the arrow keys walk the chips, Escape closes the card.
        el.tabIndex = 0;
        el.setAttribute('role', 'button');
        el.setAttribute('aria-label', itemLabel(item));
        el.addEventListener('keydown', function (ev) {
          if (ev.key === 'Enter' || ev.key === ' ' || ev.key === 'Spacebar') {
            ev.preventDefault();
            ev.stopPropagation();
            self.hideHoverCard();
            self.openModal(item);
            return;
          }
          if (ev.key === 'Escape') {
            self.hideHoverCard();
            return;
          }
          if (ev.key === 'ArrowRight' || ev.key === 'ArrowLeft' || ev.key === 'ArrowDown' || ev.key === 'ArrowUp') {
            var chips = Array.prototype.slice.call(self.grid.querySelectorAll('.rp-item'));
            var index = chips.indexOf(el);
            var offset = (ev.key === 'ArrowRight' || ev.key === 'ArrowDown') ? 1 : -1;
            var next = chips[index + offset];
            if (next) {
              ev.preventDefault();
              next.focus();
            }
          }
        });

        el.addEventListener('mouseenter', function (ev) {
          self.showHoverCard(item, ev, plannedHours);
        });

        el.addEventListener('mousemove', function (ev) {
          self.moveHoverCard(ev);
        });

        el.addEventListener('mouseleave', function () {
          // Linger long enough to read the card after the cursor leaves the plan.
          self._hoverHideTimer = setTimeout(function () { self.hideHoverCard(); }, 600);
        });

        self.enableDragResize(el, item);
        track.appendChild(el);
      });
  };

  ResourcePlanner.prototype.enableDragResize = function (el, item) {
    var self = this;

    el.addEventListener('mousedown', function (ev) {
      var mode = 'move';
      if (ev.target.classList.contains('left')) mode = 'resize-left';
      if (ev.target.classList.contains('right')) mode = 'resize-right';

      var row = el.closest('.rp-row');
      var track = row.querySelector('.rp-timeline-track');
      var rect = track.getBoundingClientRect();
      var startMs = new Date(item.start).getTime();
      var endMs = new Date(item.end).getTime();
      var rangeMs = self.rangeEnd.getTime() - self.rangeStart.getTime();
      var originX = ev.clientX;
      var originY = ev.clientY;
      var targetUserId = Number(item.user_id);

      self.dragState = {
        item: item,
        mode: mode,
        rect: rect,
        startMs: startMs,
        endMs: endMs,
        originX: originX,
        originY: originY,
        rangeMs: rangeMs,
        targetUserId: targetUserId,
        moved: false
      };

      var move = function (moveEvent) {
        if (!self.dragState) return;

        var dx = moveEvent.clientX - self.dragState.originX;
        if (Math.abs(dx) > 2 || Math.abs(moveEvent.clientY - self.dragState.originY) > 2) {
          self.dragState.moved = true;
        }
        var deltaMs = self.snapDelta((dx / self.dragState.rect.width) * self.dragState.rangeMs);

        if (self.dragState.mode === 'move') {
          var testStart = new Date(self.dragState.startMs + deltaMs);
          var testEnd = new Date(self.dragState.endMs + deltaMs);
          el.style.left = (((testStart.getTime() - self.rangeStart.getTime()) / self.dragState.rangeMs) * 100) + '%';
          el.style.width = Math.max((((testEnd.getTime() - testStart.getTime()) / self.dragState.rangeMs) * 100), 1.5) + '%';

          var hoveredRow = document.elementFromPoint(moveEvent.clientX, moveEvent.clientY);
          var rowNode = hoveredRow && hoveredRow.closest('.rp-row[data-user-id]');
          if (rowNode) {
            self.dragState.targetUserId = Number(rowNode.dataset.userId);
          }
        }

        if (self.dragState.mode === 'resize-left') {
          var resizedStart = new Date(self.dragState.startMs + deltaMs);
          if (resizedStart.getTime() < self.dragState.endMs - 15 * 60 * 1000) {
            el.style.left = (((resizedStart.getTime() - self.rangeStart.getTime()) / self.dragState.rangeMs) * 100) + '%';
            el.style.width = Math.max((((self.dragState.endMs - resizedStart.getTime()) / self.dragState.rangeMs) * 100), 1.5) + '%';
          }
        }

        if (self.dragState.mode === 'resize-right') {
          var resizedEnd = new Date(self.dragState.endMs + deltaMs);
          if (resizedEnd.getTime() > self.dragState.startMs + 15 * 60 * 1000) {
            el.style.width = Math.max((((resizedEnd.getTime() - self.dragState.startMs) / self.dragState.rangeMs) * 100), 1.5) + '%';
          }
        }
      };

      var up = function (upEvent) {
        document.removeEventListener('mousemove', move);
        document.removeEventListener('mouseup', up);

        if (!self.dragState) return;

        // A plain click (no actual drag) must NOT save — it just opens the edit
        // modal via the click handler. Only persist when the item was moved/resized.
        if (!self.dragState.moved) {
          self.dragState = null;
          return;
        }

        item._skipNextClickOpen = true;

        var dx = upEvent.clientX - self.dragState.originX;
        var deltaMs = self.snapDelta((dx / self.dragState.rect.width) * self.dragState.rangeMs);

        // Send local wall-clock (not UTC) so the planned day/time is preserved
        // regardless of how the browser and server time zones differ.
        var payload = {
          user_id: self.dragState.targetUserId,
          start_datetime: toISODateTimeLocal(new Date(self.dragState.startMs)),
          end_datetime: toISODateTimeLocal(new Date(self.dragState.endMs))
        };

        if (self.dragState.mode === 'move') {
          payload.start_datetime = toISODateTimeLocal(new Date(self.dragState.startMs + deltaMs));
          payload.end_datetime = toISODateTimeLocal(new Date(self.dragState.endMs + deltaMs));
        } else if (self.dragState.mode === 'resize-left') {
          payload.start_datetime = toISODateTimeLocal(new Date(self.dragState.startMs + deltaMs));
        } else if (self.dragState.mode === 'resize-right') {
          payload.end_datetime = toISODateTimeLocal(new Date(self.dragState.endMs + deltaMs));
        }

        // Hold Ctrl/Alt/Meta while dragging to DUPLICATE instead of move: create a
        // copy at the drop position/user, leaving the original untouched.
        var duplicate = self.dragState.mode === 'move' && (upEvent.altKey || upEvent.ctrlKey || upEvent.metaKey);
        if (duplicate) {
          var copyBody = {
            planner_item: {
              item_type: item.item_type,
              title: item.title,
              user_id: payload.user_id,
              project_id: item.project_id || null,
              issue_id: item.issue_id || null,
              start_datetime: payload.start_datetime,
              end_datetime: payload.end_datetime,
              description: item.description || null,
              color: item.color || null,
              all_day: item.all_day || false
            }
          };
          self.request(self.itemsURL(), { method: 'POST', body: JSON.stringify(copyBody) })
            .then(function () { createToast(t('rp_js_booking_duplicated', 'Booking duplicated'), 'notice'); self.loadItems(); })
            .catch(function (error) { createToast(error.message || t('rp_js_duplicate_failed', 'Unable to duplicate booking'), 'error'); self.loadItems(); });
          self.dragState = null;
          return;
        }

        self.patchItem(item.id, payload)
          .then(function () {
            createToast(t('rp_js_item_updated', 'Planner item updated'), 'notice');
            self.loadItems();
          })
          .catch(function (error) {
            createToast(error.message || t('rp_js_item_update_failed', 'Unable to update planner item'), 'error');
            self.loadItems();
          });

        self.dragState = null;
      };

      document.addEventListener('mousemove', move);
      document.addEventListener('mouseup', up);
    });
  };

  ResourcePlanner.prototype.snapDelta = function (deltaMs) {
    var step;
    if (this.view === 'day') step = 15 * 60 * 1000;
    else if (this.view === 'week') step = 30 * 60 * 1000;
    else step = 60 * 60 * 1000;

    return Math.round(deltaMs / step) * step;
  };

  ResourcePlanner.prototype.stepMsForView = function () {
    if (this.view === 'day') return 15 * 60 * 1000;
    if (this.view === 'week') return 30 * 60 * 1000;
    return 60 * 60 * 1000;
  };

  ResourcePlanner.prototype.timeFromTrackX = function (track, clientX) {
    var rect = track.getBoundingClientRect();
    var ratio = (clientX - rect.left) / rect.width;
    ratio = Math.min(Math.max(ratio, 0), 0.9999);
    var exactMs = this.rangeStart.getTime() + ((this.rangeEnd.getTime() - this.rangeStart.getTime()) * ratio);
    var stepMs = this.stepMsForView();
    return Math.round(exactMs / stepMs) * stepMs;
  };

  ResourcePlanner.prototype.enableRangeSelection = function (timeline, userId) {
    var self = this;

    timeline.addEventListener('mousedown', function (event) {
      if (event.button !== 0) return;
      if (event.target.closest('.rp-item')) return;

      var startMs = self.timeFromTrackX(timeline, event.clientX);
      var overlay = document.createElement('div');
      overlay.className = 'rp-range-selection';
      timeline.appendChild(overlay);

      self.selectingRange = {
        timeline: timeline,
        userId: userId,
        startMs: startMs,
        currentMs: startMs,
        overlay: overlay
      };

      var move = function (moveEvent) {
        if (!self.selectingRange) return;
        self.selectingRange.currentMs = self.timeFromTrackX(timeline, moveEvent.clientX);
        self.renderSelectionOverlay();
      };

      var up = function (upEvent) {
        document.removeEventListener('mousemove', move);
        document.removeEventListener('mouseup', up);
        if (!self.selectingRange) return;

        self.selectingRange.currentMs = self.timeFromTrackX(timeline, upEvent.clientX);
        var selectedUserId = self.selectingRange.userId;
        var range = self.normalizedSelectionRange();
        self.clearSelectionOverlay();
        self.selectingRange = null;

        if (!range) return;

        self.openModalForRange(selectedUserId, range.startMs, range.endMs);
      };

      document.addEventListener('mousemove', move);
      document.addEventListener('mouseup', up);
      self.renderSelectionOverlay();
    });
  };

  ResourcePlanner.prototype.normalizedSelectionRange = function () {
    if (!this.selectingRange) return null;

    var a = this.selectingRange.startMs;
    var b = this.selectingRange.currentMs;
    var startMs = Math.min(a, b);
    var endMs = Math.max(a, b);
    var minDuration = Math.max(this.stepMsForView(), 60 * 60 * 1000);
    if (endMs <= startMs) {
      endMs = startMs + minDuration;
    }

    startMs = Math.max(startMs, this.rangeStart.getTime());
    endMs = Math.min(endMs, this.rangeEnd.getTime());
    if (endMs <= startMs) endMs = Math.min(startMs + minDuration, this.rangeEnd.getTime());

    return { startMs: startMs, endMs: endMs };
  };

  ResourcePlanner.prototype.renderSelectionOverlay = function () {
    if (!this.selectingRange) return;
    var range = this.normalizedSelectionRange();
    if (!range) return;

    var fullRangeMs = this.rangeEnd.getTime() - this.rangeStart.getTime();
    var left = ((range.startMs - this.rangeStart.getTime()) / fullRangeMs) * 100;
    var width = ((range.endMs - range.startMs) / fullRangeMs) * 100;

    this.selectingRange.overlay.style.left = left + '%';
    this.selectingRange.overlay.style.width = Math.max(width, 0.5) + '%';
  };

  ResourcePlanner.prototype.clearSelectionOverlay = function () {
    if (this.selectingRange && this.selectingRange.overlay && this.selectingRange.overlay.parentNode) {
      this.selectingRange.overlay.parentNode.removeChild(this.selectingRange.overlay);
    }
  };

  ResourcePlanner.prototype.openModalForRange = function (userId, startMs, endMs) {
    var start = new Date(startMs);
    var end   = new Date(endMs);

    // Build ordered list of date strings for each day in range
    var dayDates = [];
    var cur    = startOfDay(start);
    var endDay = startOfDay(new Date(endMs > startMs ? endMs - 1 : endMs));
    while (cur.getTime() <= endDay.getTime()) {
      dayDates.push(toDateKeyLocal(cur));
      cur = addDays(cur, 1);
    }

    // In week/month view the time-of-day from a horizontal selection is
    // meaningless, so default the booking to the configured working hours on the
    // selected day(s). Day view keeps the vertical (real-time) selection.
    if (this.view !== 'day') {
      var sParts = (this.defaultStartTime || '09:00').split(':');
      var eParts = (this.defaultEndTime || '17:00').split(':');
      start = startOfDay(start);
      start.setHours(Number(sParts[0]) || 9, Number(sParts[1]) || 0, 0, 0);
      end = startOfDay(new Date(endMs > startMs ? endMs - 1 : endMs));
      end.setHours(Number(eParts[0]) || 17, Number(eParts[1]) || 0, 0, 0);
      if (end <= start) end = new Date(start.getTime() + 60 * 60 * 1000);
    }

    this.openModal({
      user_id: userId,
      item_type: 'issue',
      start: start.toISOString(),
      end: end.toISOString(),
      all_day: false,
      color: this.colors.issue || '#2e7d32',
      _multiDayRange: dayDates.length > 1,
      _dayDates: dayDates
    });
  };

  ResourcePlanner.prototype.openModalFromCell = function (userId, event, timeline) {
    var rect = timeline.getBoundingClientRect();
    var ratio = (event.clientX - rect.left) / rect.width;
    ratio = Math.min(Math.max(ratio, 0), 0.999);
    var startMs = this.rangeStart.getTime() + ((this.rangeEnd.getTime() - this.rangeStart.getTime()) * ratio);
    var endMs = startMs + (60 * 60 * 1000);

    this.openModal({
      user_id: userId,
      item_type: 'issue',
      start: new Date(startMs).toISOString(),
      end: new Date(endMs).toISOString(),
      color: this.colors.issue || '#2e7d32'
    });
  };

  ResourcePlanner.prototype.openModal = function (item) {
    var isEdit = item && item.id;
    // Booking creation requires manage permission. The toolbar button is already
    // hidden server-side; this also blocks the empty-cell / drag-select paths.
    if (!isEdit && !this.canManage) return;

    this.clearModalError();
    document.getElementById('rp-modal-title').textContent = isEdit ? t('rp_js_edit_item', 'Edit planner item') : t('rp_js_new_item', 'New planner item');

    document.getElementById('rp-item-id').value = isEdit ? item.id : '';
    document.getElementById('rp-item-type').value = (item && item.item_type) || 'issue';
    document.getElementById('rp-item-title').value = (item && item.title) || '';
    document.getElementById('rp-item-user-id').value = (item && item.user_id) || (this.users[0] && this.users[0].id);
    document.getElementById('rp-item-project-id').value = (item && item.project_id) || this.app.dataset.projectId || '';
    this.syncSearchFieldFromSelect('rp-item-user-id', 'rp-item-user-query');
    this.syncSearchFieldFromSelect('rp-item-project-id', 'rp-item-project-query');
    // "Me" mode is the current user's own calendar, so a booking can only be for
    // them — lock the user picker to the logged-in user (and unlock it otherwise).
    this.applyMeUserLock();
    document.getElementById('rp-item-issue-query').value = item && item.issue_id ? (item.title || ('#' + item.issue_id)) : '';
    document.getElementById('rp-item-issue-id').innerHTML = '<option value="">-</option>';
    // New bookings default to the configured start/end time. Use today's date when
    // it falls inside the range currently in view, otherwise the first day of the
    // view, so the new booking is visible where the user is looking.
    var defBaseDate = new Date();
    if (defBaseDate < this.rangeStart || defBaseDate >= this.rangeEnd) {
      defBaseDate = new Date(this.rangeStart.getTime());
    }
    if (item && item.start) {
      document.getElementById('rp-item-start').value = toISODateTimeLocal(new Date(item.start));
    } else {
      var defDate = new Date(defBaseDate.getTime());
      var defParts = (this.defaultStartTime || '09:00').split(':');
      defDate.setHours(Number(defParts[0] || 9), Number(defParts[1] || 0), 0, 0);
      document.getElementById('rp-item-start').value = toISODateTimeLocal(defDate);
    }
    if (item && item.end) {
      document.getElementById('rp-item-end').value = toISODateTimeLocal(new Date(item.end));
    } else {
      var defEndDate = new Date(defBaseDate.getTime());
      var defEndParts = (this.defaultEndTime || '17:00').split(':');
      defEndDate.setHours(Number(defEndParts[0] || 17), Number(defEndParts[1] || 0), 0, 0);
      document.getElementById('rp-item-end').value = toISODateTimeLocal(defEndDate);
    }

    document.getElementById('rp-item-description').value = (item && item.description) || '';
    document.getElementById('rp-override-conflict').value = '0';
    var bookingTypeField = document.getElementById('rp-item-booking-type');
    if (bookingTypeField) {
      bookingTypeField.value = (item && item.booking_type) || '';
      document.getElementById('rp-item-booking-value').value =
        (item && item.booking_value != null) ? item.booking_value : '';
      bookingTypeField.dispatchEvent(new Event('change'));
    }

    this.toggleIssueField(this.typeUsesIssue(document.getElementById('rp-item-type').value));
    if (this.typeUsesIssue(document.getElementById('rp-item-type').value)) {
      this.loadIssueOptions('', item && item.issue_id ? String(item.issue_id) : '', item && item.title ? item.title : '');
    }

    this.deleteBtn.hidden = !isEdit;
    this.setupRecurrenceUI(isEdit, item);

    // Show the per-day schedule for a multi-day range — both when creating from a
    // drag selection and when editing an existing booking that spans >1 day.
    var multiDaySection = document.getElementById('rp-multi-day-section');
    var regularDates    = document.getElementById('rp-regular-dates');

    var dayDates = null;
    if (isEdit && item.start && item.end) {
      var spanDays = [];
      var dcur = startOfDay(new Date(item.start));
      var lastDay = startOfDay(new Date(new Date(item.end).getTime() - 1));
      while (dcur.getTime() <= lastDay.getTime()) {
        spanDays.push(toDateKeyLocal(dcur));
        dcur = addDays(dcur, 1);
      }
      if (spanDays.length > 1) dayDates = spanDays;
    } else if (item && item._multiDayRange && item._dayDates && item._dayDates.length > 0) {
      dayDates = item._dayDates;
    }

    var isMultiDay = !!dayDates;
    if (multiDaySection) multiDaySection.hidden = !isMultiDay;
    if (regularDates)    regularDates.hidden    = isMultiDay;
    // Recurrence and multi-day drag-select are mutually exclusive.
    var recurRow = document.getElementById('rp-recurrence-row');
    if (recurRow && isMultiDay) recurRow.hidden = true;
    if (isMultiDay) {
      var defaultStart;
      var defaultEnd;
      if (isEdit) {
        // Editing: seed each day with the booking's own start/end time.
        var startVal = document.getElementById('rp-item-start').value || '';
        var endVal = document.getElementById('rp-item-end').value || '';
        defaultStart = (startVal.indexOf('T') >= 0 ? startVal.split('T')[1].slice(0, 5) : '') || '';
        defaultEnd = (endVal.indexOf('T') >= 0 ? endVal.split('T')[1].slice(0, 5) : '') || '';
      }
      // New multi-day range: the time-of-day from a horizontal drag is meaningless,
      // so fall back to the configured working hours (matches the "Apply to all"
      // template) rather than arbitrary drag times.
      if (!defaultStart || defaultStart === '00:00') defaultStart = this.defaultStartTime || '09:00';
      if (!defaultEnd || defaultEnd === '00:00') defaultEnd = this.defaultEndTime || '17:00';
      this.buildDayRows(dayDates, defaultStart, defaultEnd);
    }

    this.modal.hidden = false;
  };

  ResourcePlanner.prototype.closeModal = function () {
    this.closeIssueDropdown();
    this.closeUserDropdown();
    this.closeProjectDropdown();
    this.modal.hidden = true;
  };

  ResourcePlanner.prototype.showModalError = function (message) {
    var box = document.getElementById('rp-modal-errors');
    if (!box) {
      createToast(message || t('rp_js_something_went_wrong', 'Something went wrong'), 'error');
      return;
    }
    box.textContent = message || t('rp_js_something_went_wrong', 'Something went wrong');
    box.hidden = false;
    var dialog = box.closest('.rp-modal-dialog');
    if (dialog) dialog.scrollTop = 0;
  };

  ResourcePlanner.prototype.clearModalError = function () {
    var box = document.getElementById('rp-modal-errors');
    if (box) {
      box.textContent = '';
      box.hidden = true;
    }
  };

  // Effective title to save. An "issue" booking may leave the name blank and
  // falls back to the issue reference ("#123"); other item types require a name.
  ResourcePlanner.prototype.resolveItemTitle = function () {
    var title = (document.getElementById('rp-item-title').value || '').trim();
    if (title) return title;
    var itemType = document.getElementById('rp-item-type').value;
    var issueId = document.getElementById('rp-item-issue-id').value;
    if (itemType === 'issue' && issueId) {
      // Use the picked issue's label ("#15 - Dark mode polish") so the booking
      // reads like the other issue bookings, not just "#15".
      var picked = (document.getElementById('rp-item-issue-query').value || '').trim();
      return picked.indexOf('#' + issueId) === 0 ? picked : '#' + issueId;
    }
    return '';
  };

  // Issue bookings must reference an issue. Returns true (and shows an error)
  // when the selection is missing so the caller can abort the save.
  ResourcePlanner.prototype.issueSelectionMissing = function (itemType) {
    if (itemType === 'issue' && !document.getElementById('rp-item-issue-id').value) {
      this.showModalError(t('rp_js_select_issue', 'Please select an issue.'));
      return true;
    }
    return false;
  };

  // Reset the recurrence controls for a fresh modal. Recurrence is create-only, so
  // the section is hidden when editing; a note is shown if the item is in a series.
  ResourcePlanner.prototype.setupRecurrenceUI = function (isEdit, item) {
    this._editingSeriesId = (item && item.series_id) || null;
    var freq = document.getElementById('rp-recur-frequency');
    var details = document.getElementById('rp-recurrence-details');
    var row = document.getElementById('rp-recurrence-row');
    var note = document.getElementById('rp-series-note');
    if (freq) freq.value = 'none';
    if (details) details.hidden = true;
    if (row) row.hidden = !!isEdit;
    if (note) note.hidden = !this._editingSeriesId;
  };

  ResourcePlanner.prototype.updateRecurrenceUI = function () {
    var freq = document.getElementById('rp-recur-frequency');
    if (!freq) return;
    var details = document.getElementById('rp-recurrence-details');
    var weekdaysRow = document.getElementById('rp-recur-weekdays-row');
    if (details) details.hidden = freq.value === 'none';
    if (weekdaysRow) weekdaysRow.hidden = freq.value !== 'weekly';
    if (freq.value === 'weekly' && !document.querySelector('.rp-recur-weekday:checked')) {
      var startVal = document.getElementById('rp-item-start').value;
      var wd = startVal ? new Date(startVal).getDay() : new Date().getDay();
      var box = document.querySelector('.rp-recur-weekday[value="' + wd + '"]');
      if (box) box.checked = true;
    }
  };

  // Collect recurrence params for the create request, or null when not repeating.
  ResourcePlanner.prototype.collectRecurrence = function () {
    var freqEl = document.getElementById('rp-recur-frequency');
    if (!freqEl || freqEl.value === 'none') return null;
    var el = function (id) { return document.getElementById(id) || {}; };
    var checked = function (id) { var e = document.getElementById(id); return e && e.checked ? '1' : '0'; };
    var rec = {
      frequency: freqEl.value,
      interval: el('rp-recur-interval').value || '1',
      count: el('rp-recur-count').value || '',
      ends_on: el('rp-recur-until').value || '',
      skip_weekends: checked('rp-recur-skip-weekends'),
      skip_holidays: checked('rp-recur-skip-holidays')
    };
    if (freqEl.value === 'weekly') {
      rec.weekdays = Array.prototype.slice.call(document.querySelectorAll('.rp-recur-weekday:checked'))
        .map(function (c) { return c.value; });
    }
    return rec;
  };

  ResourcePlanner.prototype.submitModal = function () {
    this.clearModalError();
    var multiDaySection = document.getElementById('rp-multi-day-section');
    if (multiDaySection && !multiDaySection.hidden) {
      if (document.getElementById('rp-item-id').value) {
        this.submitMultiDayEdit();
      } else {
        this.submitMultiDayModal();
      }
      return;
    }

    var self = this;
    var id = document.getElementById('rp-item-id').value;
    var itemType = document.getElementById('rp-item-type').value;
    if (self.issueSelectionMissing(itemType)) return;
    var titleVal = self.resolveItemTitle();
    if (!titleVal) { self.showModalError(t('rp_js_title_required', 'Title is required')); return; }

    var startInputValue = document.getElementById('rp-item-start').value;
    var endInputValue = document.getElementById('rp-item-end').value;
    var startDate = new Date(startInputValue);
    var endDate = new Date(endInputValue);

    var payload = {
      planner_item: {
        item_type: itemType,
        title: titleVal,
        user_id: document.getElementById('rp-item-user-id').value,
        project_id: document.getElementById('rp-item-project-id').value || null,
        issue_id: null,
        start_datetime: toISODateTimeLocal(startDate),
        end_datetime: toISODateTimeLocal(endDate),
        color: null,
        description: document.getElementById('rp-item-description').value,
        all_day: false,
        override_conflict: document.getElementById('rp-override-conflict').value,
        booking_type: (document.getElementById('rp-item-booking-type') || {}).value || null,
        booking_value: (document.getElementById('rp-item-booking-value') || {}).value || null
      }
    };

    if (this.typeUsesIssue(payload.planner_item.item_type)) {
      payload.planner_item.issue_id = document.getElementById('rp-item-issue-id').value || null;
    }

    // Recurring bookings apply only when creating a fresh booking.
    if (!id) {
      var recurrence = this.collectRecurrence();
      if (recurrence) payload.recurrence = recurrence;
    }

    var method = id ? 'PATCH' : 'POST';
    var url = id ? (this.itemsURL() + '/' + id) : this.itemsURL();

    this.request(url, {
      method: method,
      body: JSON.stringify(payload)
    })
      .then(function (saved) {
        self.closeModal();
        self.loadItems();
        createToast(t('rp_js_item_saved', 'Planner item saved'), 'notice');
        (saved && saved.warnings || []).forEach(function (message) {
          createToast(message, 'error');
        });
      })
      .catch(function (error) {
        if (error.conflict || /conflict/i.test(error.message)) {
          self.confirmConflict(error.message).then(function (override) {
            if (!override) return;
            document.getElementById('rp-override-conflict').value = '1';
            self.submitModal();
          });
          return;
        }

        self.showModalError(error.message || t('rp_js_item_save_failed', 'Unable to save planner item'));
      });
  };

  // Styled conflict-warning modal replacing the native confirm().
  // Resolves true when the user chooses to override, false otherwise.
  ResourcePlanner.prototype.confirmConflict = function (message) {
    var modal = document.getElementById('rp-conflict-modal');
    if (!modal) {
      // Fallback keeps the feature working even if markup is missing.
      return Promise.resolve(window.confirm(t('rp_js_conflict_override_confirm', '%{message}. Override conflict?', {
        message: message || t('rp_js_booking_conflict', 'Booking conflict')
      })));
    }

    var canOverride = modal.dataset.canOverride === '1';
    var msgEl = modal.querySelector('#rp-conflict-message');
    var overrideBtn = modal.querySelector('#rp-conflict-override');
    var cancelBtn = modal.querySelector('#rp-conflict-cancel');
    var backdrop = modal.querySelector('.rp-modal-backdrop');

    if (msgEl) msgEl.textContent = message || t('rp_js_conflict_default', 'This resource already has a booking in the selected range.');
    if (overrideBtn) overrideBtn.hidden = !canOverride;

    return new Promise(function (resolve) {
      function close(result) {
        modal.hidden = true;
        if (overrideBtn) overrideBtn.removeEventListener('click', onOverride);
        if (cancelBtn) cancelBtn.removeEventListener('click', onCancel);
        if (backdrop) backdrop.removeEventListener('click', onCancel);
        document.removeEventListener('keydown', onKey);
        resolve(result);
      }
      function onOverride() { close(true); }
      function onCancel() { close(false); }
      function onKey(e) { if (e.key === 'Escape') onCancel(); }

      if (overrideBtn) overrideBtn.addEventListener('click', onOverride);
      if (cancelBtn) cancelBtn.addEventListener('click', onCancel);
      if (backdrop) backdrop.addEventListener('click', onCancel);
      document.addEventListener('keydown', onKey);

      modal.hidden = false;
      if (cancelBtn) cancelBtn.focus();
    });
  };

  ResourcePlanner.prototype.buildDayRows = function (dates, defaultStartTime, defaultEndTime) {
    var list = document.getElementById('rp-daily-rows');
    if (!list) return;
    list.innerHTML = '';

    var startDefault = defaultStartTime || this.defaultStartTime || '09:00';
    var endDefault = defaultEndTime || this.defaultEndTime || '17:00';

    dates.forEach(function (dateStr) {
      var d = new Date(dateStr + 'T00:00:00');
      var row = document.createElement('div');
      row.className = 'rp-day-row';
      row.dataset.date = dateStr;

      var label = document.createElement('span');
      label.className = 'rp-day-label';
      label.textContent = d.toLocaleDateString(RP_LOCALE, { weekday: 'short', month: 'short', day: 'numeric' });

      var startInput = document.createElement('input');
      startInput.type      = 'time';
      startInput.className = 'rp-day-start';
      startInput.value     = startDefault;

      var sep = document.createElement('span');
      sep.className   = 'rp-day-sep';
      sep.textContent = '–';

      var endInput = document.createElement('input');
      endInput.type      = 'time';
      endInput.className = 'rp-day-end';
      endInput.value     = endDefault;

      row.appendChild(label);
      row.appendChild(startInput);
      row.appendChild(sep);
      row.appendChild(endInput);
      list.appendChild(row);
    });
  };

  ResourcePlanner.prototype.applyTimeToAllDays = function (startTime, endTime) {
    var rows = document.querySelectorAll('#rp-daily-rows .rp-day-row');
    rows.forEach(function (row) {
      var s = row.querySelector('.rp-day-start');
      var e = row.querySelector('.rp-day-end');
      if (s) s.value = startTime;
      if (e) e.value = endTime;
    });
  };

  ResourcePlanner.prototype.submitMultiDayModal = function () {
    var self = this;
    var rows = document.querySelectorAll('#rp-daily-rows .rp-day-row');
    if (!rows || rows.length === 0) return;

    var itemType = document.getElementById('rp-item-type').value;
    if (self.issueSelectionMissing(itemType)) return;
    var titleVal = self.resolveItemTitle();
    if (!titleVal) {
      self.showModalError(t('rp_js_title_required', 'Title is required'));
      return;
    }

    var base = {
      item_type:   document.getElementById('rp-item-type').value,
      title:       titleVal,
      user_id:     document.getElementById('rp-item-user-id').value,
      project_id:  document.getElementById('rp-item-project-id').value || null,
      issue_id:    null,
      color:       null,
      description: document.getElementById('rp-item-description').value,
      all_day:     false,
      override_conflict: '0'
    };
    if (self.typeUsesIssue(base.item_type)) {
      base.issue_id = document.getElementById('rp-item-issue-id').value || null;
    }

    var dayParts = [];
    rows.forEach(function (row) {
      var dateStr   = row.dataset.date;
      var startTime = (row.querySelector('.rp-day-start') || {}).value || '09:00';
      var endTime   = (row.querySelector('.rp-day-end')   || {}).value || '17:00';

      var startDt = new Date(dateStr + 'T' + startTime + ':00');
      var endDt   = new Date(dateStr + 'T' + endTime   + ':00');
      if (endDt.getTime() <= startDt.getTime()) {
        endDt = new Date(startDt.getTime() + 3600000);
      }

      dayParts.push({ dateStr: dateStr, startTime: startTime, endTime: endTime, startDt: startDt, endDt: endDt });
    });

    if (dayParts.length === 0) return;

    dayParts.sort(function (a, b) {
      return new Date(a.dateStr + 'T00:00:00').getTime() - new Date(b.dateStr + 'T00:00:00').getTime();
    });

    // Always create ONE booking per day — each day is its own block with its own
    // start/end time. We deliberately do NOT collapse same-time days into a single
    // continuous span (day-1 morning → day-N evening): that block would cover the
    // nights in between and overlap every day in the range, blocking any other
    // booking on those days. Per-day blocks keep the days independent.
    var payloads = dayParts.map(function (part) {
      var payload = {};
      Object.keys(base).forEach(function (k) { payload[k] = base[k]; });
      payload.start_datetime = toISODateTimeLocal(part.startDt);
      payload.end_datetime   = toISODateTimeLocal(part.endDt);
      return payload;
    });

    var finish = function (created) {
      self.closeModal();
      self.loadItems();
      createToast(created === 1
        ? t('rp_js_items_created_one', '%{count} planning item created', { count: created })
        : t('rp_js_items_created_other', '%{count} planning items created', { count: created }), 'notice');
    };

    // Post each day independently so a single conflicting day doesn't abort the rest.
    // Collect the conflicting days so we can offer one override for just those.
    var createDays = function (list, isOverride) {
      var created = 0;
      var conflicted = [];
      var conflictMsg = '';
      var chain = Promise.resolve();
      list.forEach(function (payload) {
        chain = chain.then(function () {
          var body = {};
          Object.keys(payload).forEach(function (k) { body[k] = payload[k]; });
          if (isOverride) body.override_conflict = '1';
          return self.request(self.itemsURL(), {
            method: 'POST',
            body: JSON.stringify({ planner_item: body })
          })
            .then(function () { created += 1; })
            .catch(function (error) {
              if (error.conflict || /conflict/i.test(error.message)) {
                conflicted.push(payload);
                if (!conflictMsg) conflictMsg = error.message;
              } else {
                throw error;
              }
            });
        });
      });
      return chain.then(function () {
        return { created: created, conflicted: conflicted, conflictMsg: conflictMsg };
      });
    };

    createDays(payloads, false)
      .then(function (result) {
        if (result.conflicted.length === 0) {
          finish(result.created);
          return;
        }
        return self.confirmConflict(result.conflictMsg).then(function (override) {
          if (!override) {
            if (result.created > 0) self.loadItems();
            self.showModalError(t('rp_js_conflicted_days_not_saved', '%{count} day(s) already had a booking and were not saved.', { count: result.conflicted.length }));
            return;
          }
          return createDays(result.conflicted, true).then(function (r2) {
            finish(result.created + r2.created);
          });
        });
      })
      .catch(function (error) {
        self.showModalError(error.message || t('rp_js_items_create_failed', 'Unable to create planning items'));
      });
  };

  // Save a multi-day booking that is being EDITED (the per-day schedule is shown).
  // Reads the per-day rows and persists them, mirroring how creation behaves:
  //  - same time every day  -> keep ONE booking, updated to span the whole range
  //  - different times       -> update the existing item to day 1, create the rest
  ResourcePlanner.prototype.submitMultiDayEdit = function () {
    var self = this;
    var id = document.getElementById('rp-item-id').value;
    if (!id) return;

    var rows = document.querySelectorAll('#rp-daily-rows .rp-day-row');
    if (!rows || rows.length === 0) return;

    var itemType = document.getElementById('rp-item-type').value;
    if (self.issueSelectionMissing(itemType)) return;
    var titleVal = self.resolveItemTitle();
    if (!titleVal) { self.showModalError(t('rp_js_title_required', 'Title is required')); return; }

    var base = {
      item_type:   document.getElementById('rp-item-type').value,
      title:       titleVal,
      user_id:     document.getElementById('rp-item-user-id').value,
      project_id:  document.getElementById('rp-item-project-id').value || null,
      issue_id:    null,
      color:       null,
      description: document.getElementById('rp-item-description').value,
      all_day:     false,
      override_conflict: document.getElementById('rp-override-conflict').value
    };
    if (self.typeUsesIssue(base.item_type)) {
      base.issue_id = document.getElementById('rp-item-issue-id').value || null;
    }

    var dayParts = [];
    rows.forEach(function (row) {
      var dateStr   = row.dataset.date;
      var startTime = (row.querySelector('.rp-day-start') || {}).value || '09:00';
      var endTime   = (row.querySelector('.rp-day-end')   || {}).value || '17:00';
      var startDt = new Date(dateStr + 'T' + startTime + ':00');
      var endDt   = new Date(dateStr + 'T' + endTime   + ':00');
      if (endDt.getTime() <= startDt.getTime()) endDt = new Date(startDt.getTime() + 3600000);
      dayParts.push({ dateStr: dateStr, startTime: startTime, endTime: endTime, startDt: startDt, endDt: endDt });
    });
    if (dayParts.length === 0) return;
    dayParts.sort(function (a, b) {
      return new Date(a.dateStr + 'T00:00:00').getTime() - new Date(b.dateStr + 'T00:00:00').getTime();
    });

    var firstStart = dayParts[0].startTime;
    var firstEnd = dayParts[0].endTime;
    var sameTimes = dayParts.every(function (p) { return p.startTime === firstStart && p.endTime === firstEnd; });

    if (sameTimes) {
      // One continuous booking spanning the whole range. Idempotent PATCH, so it
      // is safe to retry after a conflict override.
      var patchAttrs = {};
      Object.keys(base).forEach(function (k) { patchAttrs[k] = base[k]; });
      patchAttrs.start_datetime = toISODateTimeLocal(dayParts[0].startDt);
      patchAttrs.end_datetime   = toISODateTimeLocal(dayParts[dayParts.length - 1].endDt);

      var savePatch = function () {
        return self.request(self.itemsURL() + '/' + id, {
          method: 'PATCH',
          body: JSON.stringify({ planner_item: patchAttrs })
        })
          .then(function () {
            self.closeModal();
            self.loadItems();
            createToast(t('rp_js_item_updated', 'Planner item updated'), 'notice');
          })
          .catch(function (error) {
            if (error.conflict || /conflict/i.test(error.message)) {
              return self.confirmConflict(error.message).then(function (override) {
                if (!override) return;
                patchAttrs.override_conflict = '1';
                return savePatch();
              });
            }
            self.showModalError(error.message || t('rp_js_item_update_failed', 'Unable to update planner item'));
          });
      };
      savePatch();
      return;
    }

    // Different per-day times: update the existing item to day 1 and create the
    // remaining days as their own bookings. Not retried on conflict to avoid
    // duplicate creates — the user adjusts the times and saves again.
    var requests = dayParts.map(function (part, idx) {
      var attrs = {};
      Object.keys(base).forEach(function (k) { attrs[k] = base[k]; });
      attrs.start_datetime = toISODateTimeLocal(part.startDt);
      attrs.end_datetime   = toISODateTimeLocal(part.endDt);
      if (idx === 0) {
        return self.request(self.itemsURL() + '/' + id, { method: 'PATCH', body: JSON.stringify({ planner_item: attrs }) });
      }
      return self.request(self.itemsURL(), { method: 'POST', body: JSON.stringify({ planner_item: attrs }) });
    });

    Promise.all(requests)
      .then(function () {
        self.closeModal();
        self.loadItems();
        createToast(t('rp_js_booking_updated', 'Booking updated'), 'notice');
      })
      .catch(function (error) {
        self.showModalError(error.message || t('rp_js_booking_update_failed', 'Unable to update booking'));
        self.loadItems();
      });
  };

  ResourcePlanner.prototype.patchItem = function (id, attrs) {
    return this.request(this.itemsURL() + '/' + id, {
      method: 'PATCH',
      body: JSON.stringify({ planner_item: attrs })
    });
  };

  document.addEventListener('DOMContentLoaded', function () {
    // Other plugin pages (e.g. dashboards) opt in to searchable dropdowns with
    // <select data-rp-searchable>.
    document.querySelectorAll('select[data-rp-searchable]').forEach(function (select) {
      if (!select._rpSearchable) new SearchableSelect(select);
    });

    var app = document.getElementById('resource-planner-app');
    if (!app) return;

    var planner = new ResourcePlanner(app);
    planner.init();
    // The companions of the planner (booking values, split, saved views) reuse
    // its reload, modal and toast controls.
    app.planner = planner;
    window.rpPlannerToast = createToast;
  });
})();
