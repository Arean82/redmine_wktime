namespace :erpmine do
  desc 'Sync exchange rates according to ERPmine Currencies settings (pass FORCE=1 to ignore Enable Auto Sync toggle)'
  task sync_fx_rates: :environment do
    settings = Setting.plugin_erpmine || {}
    force = ENV['FORCE'].to_s == '1'
    unless force || settings['wktime_fx_auto_sync'].to_i == 1
      puts 'FX auto-sync is disabled (pass FORCE=1 to run anyway).'
      next
    end

    res = WkExCurrencyRate.sync_from_settings!
    if res[:ok]
      puts "FX sync complete: updated #{res[:updated]} rates (base #{res[:base]}). Next scheduled: #{res[:next_sync].presence || 'Not scheduled'}"
    else
      warn "FX sync failed: #{res[:error]}"
      exit 1
    end
  end
end