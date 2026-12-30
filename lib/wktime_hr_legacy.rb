# frozen_string_literal: true

# The HR screens that still have an ERPmine classic screen in the plugin. The
# Modern/Legacy switch of those screens travels between the two routes: the
# modern rhr screen and the ERPmine screen that renders the same feature.
#
# A screen only belongs here when both sides exist and render:
#   * the modern side is the rhr screen of the HR navigation;
#   * the legacy side is the ERPmine view shipped with the plugin.
module WktimeHrLegacy
  PAIRS = {
    '/wkattendance' => '/wkattendance/index_legacy',
    '/wkattendance/clockindex' => '/wkattendance/clockindex_legacy',
    '/wkpayroll' => '/wkpayroll/index_legacy',
    '/wkuser/directory' => '/wkuser',
    '/wkleaverequest/calendar' => '/wkleaverequest/calendar_legacy'
  }.freeze

  # Returns the legacy ERPmine URL paired with the given modern path.
  def self.legacy_url_for(modern_path, _user = nil)
    PAIRS[modern_path.to_s.chomp('/')]
  end

  # The modern screen of a legacy ERPmine screen, when it has one.
  def self.modern_for(legacy_path)
    PAIRS.key(legacy_path.to_s.chomp('/'))
  end

  def self.pair_for(path)
    key = path.to_s.chomp('/')
    key = key.delete_suffix('/index') if key.end_with?('/index') && PAIRS.value?(key.delete_suffix('/index'))
    return { :modern => key, :legacy => PAIRS[key] } if PAIRS.key?(key)

    modern = PAIRS.key(key)
    return { :modern => modern, :legacy => key } unless modern.nil?

    nil
  end
end
