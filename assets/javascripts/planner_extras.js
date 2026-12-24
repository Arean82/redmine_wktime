// Planner additions: a booking stored as a share of the day or as hours per
// day, splitting a booking, and saved views. The grid itself is the planner's
// own script (planner.js); this file only adds these three controls around it.
(function () {
  function byId(id) {
    return document.getElementById(id);
  }

  function readJson(id) {
    var node = byId(id);
    if (!node) return {};
    try {
      var parsed = JSON.parse(node.textContent || '{}');
      return parsed && typeof parsed === 'object' ? parsed : {};
    } catch (e) {
      return {};
    }
  }

  var I18N = readJson('rp-extras-i18n-json');

  function toast(message, type) {
    if (typeof window.rpPlannerToast === 'function') {
      window.rpPlannerToast(message, type);
      return;
    }
    var box = document.createElement('div');
    box.className = 'flash ' + (type === 'error' ? 'error' : 'notice');
    box.textContent = message;
    var holder = document.getElementById('content') || document.body;
    holder.prepend(box);
    window.setTimeout(function () { box.remove(); }, 3500);
  }

  function csrfToken() {
    var auth = readJson('rp-auth-json');
    return auth.csrf || '';
  }

  function send(url, method, payload) {
    return fetch(url, {
      method: method,
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'X-CSRF-Token': csrfToken()
      },
      credentials: 'same-origin',
      body: payload === null ? undefined : JSON.stringify(payload)
    }).then(function (resp) {
      return resp.text().then(function (text) {
        var json = {};
        if (text && text.trim().length > 0) {
          try { json = JSON.parse(text); } catch (e) { json = {}; }
        }
        if (!resp.ok) {
          var errors = json.errors || [json.error || resp.statusText];
          throw new Error(errors.join(', '));
        }
        return json;
      });
    });
  }

  // ---------- booking value: percent of the day / hours per day ----------

  function syncBookingValue() {
    var typeField = byId('rp-item-booking-type');
    var row = byId('rp-item-booking-value-row');
    var label = byId('rp-item-booking-value-label');
    if (!typeField || !row) return;
    row.hidden = !typeField.value;
    if (label) {
      label.textContent = typeField.value === 'percent'
        ? (I18N.booking_value_percent || 'Percent of the day')
        : (I18N.booking_value_hours || 'Hours per day');
    }
  }

  function bindBookingValue() {
    var typeField = byId('rp-item-booking-type');
    if (!typeField) return;
    typeField.addEventListener('change', syncBookingValue);
    syncBookingValue();
  }

  // ---------- split ----------

  function splitDefaults() {
    // The middle of the booking, as the YYYY-MM-DD HH:MM the prompt asks for.
    var startField = byId('rp-item-start');
    var endField = byId('rp-item-end');
    if (!startField || !endField || !startField.value || !endField.value) return '';
    var start = new Date(startField.value);
    var end = new Date(endField.value);
    if (isNaN(start.getTime()) || isNaN(end.getTime()) || end <= start) return '';
    var mid = new Date(start.getTime() + Math.floor((end.getTime() - start.getTime()) / 2000) * 1000);
    var pad = function (n) { return String(n).padStart(2, '0'); };
    return mid.getFullYear() + '-' + pad(mid.getMonth() + 1) + '-' + pad(mid.getDate()) +
      ' ' + pad(mid.getHours()) + ':' + pad(mid.getMinutes());
  }

  function bindSplit() {
    var app = byId('resource-planner-app');
    var modal = byId('rp-item-modal');
    var splitBtn = byId('rp-split-item');
    var deleteBtn = byId('rp-delete-item');
    if (!app || !modal || !splitBtn) return;

    var syncVisibility = function () {
      if (deleteBtn) splitBtn.hidden = deleteBtn.hidden;
    };
    new MutationObserver(syncVisibility).observe(modal, { attributes: true, attributeFilter: ['hidden'] });
    syncVisibility();

    splitBtn.addEventListener('click', function () {
      var idField = byId('rp-item-id');
      var id = idField ? idField.value : '';
      if (!id) return;
      var at = window.prompt(I18N.split_prompt || 'Split this booking at (YYYY-MM-DD HH:MM):', splitDefaults());
      if (!at) return;
      splitBtn.disabled = true;
      send(app.dataset.itemsUrl + '/' + id + '/split', 'POST', { at: at.trim() })
        .then(function () {
          splitBtn.disabled = false;
          if (app.planner) {
            app.planner.closeModal();
            app.planner.loadItems();
          }
          toast(I18N.split_done || 'Booking split', 'notice');
        })
        .catch(function (error) {
          splitBtn.disabled = false;
          window.alert(error.message);
        });
    });
  }

  // ---------- saved views ----------

  // The filters the toolbar and the filter bar currently hold, as the planner's
  // own query parameters.
  function currentFilters() {
    var app = byId('resource-planner-app');
    var filters = {};
    var set = function (key, value) {
      if (value !== undefined && value !== null && String(value) !== '') filters[key] = String(value);
    };
    var field = function (id) { return byId(id); };
    set('date_start', (field('rp-filter-date-start') || {}).value);
    set('date_end', (field('rp-filter-date-end') || {}).value);
    set('project_id', (field('rp-filter-project') || {}).value);
    set('user_id', (field('rp-filter-user') || {}).value);
    set('group_id', (field('rp-filter-group') || {}).value);
    set('item_type', (field('rp-filter-item-type') || {}).value);
    set('q', (field('rp-filter-q') || {}).value);
    var active = function (id) {
      var node = field(id);
      return !!(node && node.classList.contains('rp-btn-active'));
    };
    var view = document.querySelector('[data-rp-view].rp-btn-active');
    return {
      filters: filters,
      view: view ? view.dataset.rpView : null,
      scope: active('rp-show-me') ? 'me' : 'all',
      metric: active('rp-toggle-spent') ? 'spent' : 'availability',
      date: (field('rp-jump-date') || {}).value || (app ? app.dataset.date : null)
    };
  }

  function bindSavedViews() {
    var app = byId('resource-planner-app');
    var select = byId('rp-saved-view-select');
    var saveBtn = byId('rp-save-view');
    var deleteBtn = byId('rp-delete-view');
    if (!app || !select || !saveBtn) return;

    var syncDelete = function () { if (deleteBtn) deleteBtn.hidden = !select.value; };
    select.addEventListener('change', function () {
      var option = select.options[select.selectedIndex];
      var url = option && option.dataset ? option.dataset.url : '';
      if (url) window.location.href = url;
      syncDelete();
    });
    syncDelete();

    saveBtn.addEventListener('click', function () {
      var name = window.prompt(I18N.save_view_name || 'Name of the saved view:', '');
      if (!name || !name.trim()) return;
      var shared = window.confirm(I18N.save_view_public || 'Share this view with everybody who may manage the planner?');
      var state = currentFilters();
      var payload = {
        planner_query: {
          name: name.trim(),
          is_public: shared,
          view: state.view,
          scope: state.scope,
          metric: state.metric,
          filters: state.filters
        }
      };
      send(app.dataset.queriesUrl, 'POST', payload)
        .then(function () {
          window.location.href = state.date
            ? '/planner?date=' + encodeURIComponent(state.date)
            : '/planner';
        })
        .catch(function (error) { window.alert(error.message); });
    });

    if (deleteBtn) {
      deleteBtn.addEventListener('click', function () {
        var id = select.value;
        if (!id) return;
        if (!window.confirm(I18N.delete_view_confirm || 'Delete this saved view?')) return;
        send(app.dataset.queriesUrl + '/' + id, 'DELETE', null)
          .then(function () { window.location.reload(); })
          .catch(function (error) { window.alert(error.message); });
      });
    }
  }

  function boot() {
    if (!byId('resource-planner-app')) return;
    bindBookingValue();
    bindSplit();
    bindSavedViews();
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', boot);
  } else {
    boot();
  }
})();
