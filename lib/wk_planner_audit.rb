module WkPlannerAudit
  # The planner audit trail: one structured line per planner mutation on the
  # Rails log, next to the Redmine journal the moved issues already carry (the
  # field history). There is no audit table: the journal is the record of the
  # dates, this is the operator log of who moved what and why.
  PREFIX = 'wk_planner event='.freeze

  module_function

  # Writes the event line; a logging failure never breaks the mutation.
  def record(event, payload = {})
    fields = payload.reject { |_key, value| value.nil? }
                    .map { |key, value| "#{key}=#{field(value)}" }.join(' ')
    Rails.logger.info("#{PREFIX}#{event} actor_id=#{User.current&.id} #{fields}".strip)
    true
  rescue StandardError
    false
  end

  def field(value)
    text = value.respond_to?(:to_date) && !value.is_a?(String) ? value.to_date.to_s : value.to_s
    text.include?(' ') ? '"' + text + '"' : text
  end
end
