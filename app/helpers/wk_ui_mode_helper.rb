# Modern / legacy rendering switch: the choice is stored per user in the
# database (Redmine UserPreference), defaulting to the modern rhr screens.
module WkUiModeHelper
  def wk_ui_mode
    pref = User.current&.preference
    value = pref.present? ? pref[:wk_ui_mode] : nil
    value.to_s == 'legacy' ? 'legacy' : 'modern'
  end

  def wk_ui_modern?
    wk_ui_mode == 'modern'
  end

  # The modern/legacy pair of the screen being rendered, nil when the screen
  # has no ERPmine classic counterpart.
  def wk_ui_pair
    WktimeHrLegacy.pair_for(request.path)
  end

  # Keep the user on the same URL/menu/sub-tab when toggling Modern / Legacy
  # so paired actions swap their partial in place. When clicking Modern from an
  # explicit legacy-only URL (e.g. /wkattendance/leavesettings), move to its
  # canonical modern URL so the switch always renders the requested mode.
  def wk_ui_mode_path(mode)
    if mode.to_s == 'modern'
      modern = WktimeHrLegacy.modern_for(request.path)
      return modern if modern.present?
    end
    request.fullpath
  end
end
