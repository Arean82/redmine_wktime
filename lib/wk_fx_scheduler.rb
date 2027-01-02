# In-process background scheduler for ERPmine exchange-rate auto sync.
# Runs directly inside the Redmine web server process so admins can pick
# Every 15 min / Every 30 min / Hourly / Daily / Weekly / Custom Cron purely
# from Administration -> Plugins -> ERPmine -> Currencies without touching OS crontab.
module WkFxScheduler
  POLL_INTERVAL_SECONDS = 60

  def self.server_process?
    return false if Rails.env.test?
    return false if defined?(Rake) && Rake.respond_to?(:application) && Rake.application.top_level_tasks.any?
    return false if File.basename($PROGRAM_NAME.to_s) == 'rails' && (ARGV.include?('runner') || ARGV.include?('console'))
    defined?(::Puma) || defined?(::Rails::Server) || File.basename($PROGRAM_NAME.to_s).include?('puma')
  end

  def self.schedule_signature(cfg)
    [
      cfg['wktime_fx_auto_sync'].to_s,
      cfg['wktime_fx_frequency'].to_s,
      cfg['wktime_fx_fetch_time'].to_s,
      cfg['wktime_fx_cron'].to_s
    ].join('|')
  end

  def self.start!
    return if @started
    return unless server_process?
    @started = true

    Thread.new do
      sleep 15
      loop do
        begin
          tick!
        rescue StandardError => e
          Rails.logger.warn("[erpmine:fx_scheduler] #{e.class}: #{e.message}") if defined?(Rails) && Rails.logger
        end
        sleep POLL_INTERVAL_SECONDS
      end
    end
  end

  def self.tick!
    return unless ActiveRecord::Base.connected?
    lock_path = Rails.root.join('tmp', 'erpmine_fx_sync.lock')
    File.open(lock_path, File::RDWR | File::CREAT, 0o644) do |f|
      return unless f.flock(File::LOCK_EX | File::LOCK_NB)
      begin
        Setting.clear_cache if Setting.respond_to?(:clear_cache)
        cfg = (Setting.plugin_erpmine || {}).dup
        return unless cfg['wktime_fx_auto_sync'].to_i == 1

        now = Time.current
        sig = schedule_signature(cfg)
        stored_sig = cfg['wktime_fx_schedule_sig'].to_s
        next_at = cfg['wktime_fx_next_sync_at'].to_i

        # When the admin changes any schedule setting in the UI (or first run),
        # recalculate the next due timestamp immediately.
        if stored_sig != sig || next_at <= 0
          nxt = WkExCurrencyRate.next_scheduled_sync(cfg, now)
          cfg['wktime_fx_schedule_sig'] = sig
          cfg['wktime_fx_next_sync_at'] = nxt ? nxt.to_i : 0
          cfg['wktime_fx_next_sync'] = nxt ? nxt.strftime('%d %b %Y, %H:%M') : ''
          Setting.plugin_erpmine = cfg
          return
        end

        return if now.to_i < next_at

        res = WkExCurrencyRate.sync_from_settings!
        if res[:ok]
          Rails.logger.info("[erpmine:fx_scheduler] synced #{res[:updated]} rates (base #{res[:base]}), next: #{res[:next_sync]}")
        else
          Rails.logger.warn("[erpmine:fx_scheduler] sync failed: #{res[:error]}")
          # Avoid hammering a failing provider every minute; retry in 10 minutes.
          retry_cfg = (Setting.plugin_erpmine || {}).dup
          retry_at = now + 600
          retry_cfg['wktime_fx_next_sync_at'] = retry_at.to_i
          retry_cfg['wktime_fx_next_sync'] = retry_at.strftime('%d %b %Y, %H:%M')
          Setting.plugin_erpmine = retry_cfg
        end
      ensure
        f.flock(File::LOCK_UN)
      end
    end
  end
end