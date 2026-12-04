# frozen_string_literal: true

module WeatherMonitoring
  class AcquireAlerts < ApplicationService
    attr_reader :state, :clock, :policy

    UNEXPECTED = "unexpected_alert_acquisition_error"

    def initialize(acquisition:, clock: -> { Time.current }, policy: {})
      @state, @clock, @policy = acquisition, clock, policy
    end

    def call
      permission = acquire_alert_permission
      return permission if permission.failure?

      decision_values = permission.value
      @claim = decision_values

      result = acquire(decision_values: decision_values)
      complete(result: result, claim: @claim)
    rescue StandardError => error
      Rails.error.report(error, handled: true)

      result = failed(code: UNEXPECTED, error_class: error.class.name)

      @claim ? complete(result: result, claim: @claim) : result
    end

    private

    def acquire_alert_permission
      ClaimAlertAcquisition.call(acquisition: state, clock: clock, policy: policy)
    end

    def acquire(decision_values:)
      replayed = nil
      if decision_values[:pending_evidence]
        replayed = process_evidence(evidence: decision_values[:pending_evidence], claim: decision_values)
        return replayed if replayed.failure?
      end

      fetched = fetch_noaa_alert(query: decision_values.fetch(:query), window: decision_values.fetch(:window))
      return fetched if fetched.failure?

      checkpoint = CheckpointAlertEvidence.call(acquisition: state, claim: decision_values, collection: fetched.value, clock: clock)
      return checkpoint if checkpoint.failure?

      @claim = checkpoint.value.fetch(:claim)
      generated = process_evidence(evidence: @claim.fetch(:pending_evidence), claim: @claim)
      return generated if generated.failure?

      successful(generated.value.merge(replayed_observation_count: replayed&.value&.fetch(:observation_count, 0) || 0,
        replayed_created_count: replayed&.value&.fetch(:created_count, 0) || 0))
    end

    def fetch_noaa_alert(query:, window:, noaa_handler: Noaa::Alerts::Fetch)
      noaa_handler.call(
        latitude: query.fetch("latitude"),
        longitude: query.fetch("longitude"),
        active: false,
        since: window.fetch(:from),
        through: window.fetch(:through))
    end

    def process_evidence(evidence:, claim:)
      ProcessAlertEvidence.call(evidence: evidence, query: claim.fetch(:query), detected_at: clock.call.utc)
    end

    def complete(result:, claim:)
      CompleteAlertAcquisition.call(
        acquisition: state,
        claim: claim,
        result: result,
        clock: clock,
        policy: policy
      )
    end
  end
end
