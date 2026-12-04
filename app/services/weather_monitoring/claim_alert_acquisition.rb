# services/weather_monitoring/claim_alert_acquisition.rb
# frozen_string_literal: true

module WeatherMonitoring
  class ClaimAlertAcquisition < ApplicationService
    RECORD_OPEN = "acquisition_transaction_open"
    FAILED = "failed"
    ALERT_ERROR = "alert_acquisition_persistence_error"
    NOT_DUE = "not_due"
    DISABLED = "disabled"
    LEASED = "leased"
    CLAIMED = "claimed"

    attr_reader :state, :clock, :policy, :result

    def initialize(acquisition:, clock: -> { Time.current }, policy: {})
      @state, @clock, @policy = acquisition, clock, policy
      @result = nil
    end

    def call
      return transaction_failure if transaction_open?

      state.with_lock do
        at = clock.call.utc
        ineligible_reason = ineligibility_reason(at: at)
        next failed({ code: ineligible_reason }) if ineligible_reason

        alert_policy = acquisition_policy(at: at)
        next alert_policy if alert_policy.failure?

        reclaimed = state.lease_token.present?
        update_state!(at: at, alert_policy: alert_policy)
        successful(decision_values(alert_policy:alert_policy, reclaimed: reclaimed))
      end
    rescue ActiveRecord::ActiveRecordError => error
      failed(code: ALERT_ERROR, error_class: error.class.name)
    end

    private

    def decision_values(alert_policy:, reclaimed:)
      {
        disposition: CLAIMED,
        acquisition_id: state.id,
        token: state.lease_token,
        version: state.lock_version,
        reclaimed: reclaimed,
        query: state.query.deep_dup,
        pending_evidence: state.pending_evidence&.deep_dup,
        window: alert_policy.value.slice(
        :from, :through, :coverage_gap, :coverage_status)
      }
    end

    def transaction_open?
      WeatherAlertAcquisition.connection_pool.with_connection(&:transaction_open?)
    end

    def transaction_failure
      failed({ code: RECORD_OPEN })
    end

    def ineligibility_reason(at:)
      return DISABLED unless state.enabled?
      return LEASED if state.leased?(at: at)
      return if state.due?(at: at)

      NOT_DUE
    end

    def acquisition_policy(policy_class: AlertAcquisitionPolicy, at:)
      policy_class.call(
        at: at,
        watermark: state.covered_through_at,
        initial_window_start_at: state.initial_window_start_at,
        policy: policy
      )
    end

    def update_state!(alert_policy:, at:)
      state.update!(lease_token: SecureRandom.uuid, lease_expires_at: alert_policy.value[:lease_expires_at], last_attempt_at: at,
                    initial_window_start_at: state.initial_window_start_at || alert_policy.value[:from])
    end
  end
end
