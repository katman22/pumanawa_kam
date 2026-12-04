# frozen_string_literal: true

module WeatherMonitoring
  class ProcessAlertEvidence < ApplicationService
    attr_reader :evidence, :query, :at

    OBSERVATION_IDS = "observation_ids"
    RECORDED_AT = "recorded_at"
    FROM = "from"
    QUERY = "query"
    THROUGH = "through"

    def initialize(evidence:, query:, detected_at:)
      @evidence, @query, @at = evidence, query, detected_at
    end

    def call
      return failed(code: "invalid_pending_alert_evidence") unless valid_evidence?

      parsed = parse_time_values
      return parsed if parsed.failure?

      recorded_at, from, through = parsed.value
      return failed(code: "invalid_pending_alert_evidence") unless from < through

      ProcessAlertCollection.call(
        observations: evidence.fetch(OBSERVATION_IDS),
        query: evidence.fetch(QUERY),
        detected_at: at,
        queried_at: recorded_at,
        since: from,
        through: through
      )
    end

    private

    def parse_time_values
      recorded_at = Time.iso8601(evidence.fetch(RECORDED_AT))
      from = Time.iso8601(evidence.fetch(FROM))
      through = Time.iso8601(evidence.fetch(THROUGH))

      successful([recorded_at, from, through])
    rescue KeyError, ArgumentError, TypeError
      failed(code: "invalid_pending_alert_evidence")
    end

    def valid_evidence?
      evidence.is_a?(Hash) && evidence["version"] == 1 && evidence[QUERY] == query &&
        evidence[QUERY].is_a?(Hash) && evidence[OBSERVATION_IDS].is_a?(Array) &&
        evidence[OBSERVATION_IDS].all? { |id| id.is_a?(Integer) && id.positive? }
    end
  end
end
