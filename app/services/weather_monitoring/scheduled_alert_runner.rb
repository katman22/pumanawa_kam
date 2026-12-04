# app/services/weather_monitoring/scheduled_alert_runner.rb
# frozen_string_literal: true

module WeatherMonitoring
  class ScheduledAlertRunner < ApplicationService
    SKIP_CODES = %w[disabled not_due leased].freeze

    def call
      summary = { configured_count: 0, inspected_count: 0, candidate_count: 0, invoked_count: 0,
        successful_count: 0, skipped_count: 0, failed_count: 0, outcomes: [] }
      states = WeatherAlertAcquisition.order(:id).to_a
      summary[:configured_count] = states.size
      summary[:candidate_count] = WeatherAlertAcquisition.where(enabled: true, provider: "noaa", scope_key: WeatherAlertAcquisition::PILOT_SCOPE)
        .where("next_check_at IS NULL OR next_check_at <= ?", Time.current).count
      states.each do |state|
        result = inspect_scope(state)
        summary[:inspected_count] += 1
        summary[:outcomes] << outcome_hash(result)
        summary[outcome_key(result)] += 1
      end
      summary[:failed_count].zero? ? successful(summary) : failed(summary)
    rescue StandardError => error
      failed(summary.merge(code: "alert_scheduler_error", error_class: error.class.name))
    end

    private

    def outcome_hash(result)
      {
        success: result.success?,
        value: result.value,
        metadata: result.metadata
      }
    end

    def inspect_scope(state)
      result = AcquireAlerts.call(acquisition: state)

      metadata = result.metadata.merge(
        acquisition_id: state.id,
        provider: state.provider,
        scope_key: state.scope_key
      )

      ServiceResult.new(
        success: result.success?,
        value: result.value,
        error: result.error,
        errors: result.errors,
        metadata: metadata
      )
    rescue StandardError => error
      failure(
        error: error,
        message: "alert_scope_execution_error",
        metadata: {
          acquisition_id: state.id,
          provider: state.provider,
          scope_key: state.scope_key,
          error_class: error.class.name
        }
      )
    end

    def outcome_key(result)
      return :successful_count if result.success?
      if result.value.is_a?(Hash) && SKIP_CODES.include?(result.value[:code])
        return :skipped_count
      end

      :failed_count
    end
  end
end
