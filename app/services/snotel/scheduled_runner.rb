# frozen_string_literal: true

module Snotel
  class ScheduledRunner < ApplicationService
    DEFAULT_CADENCE = 1.hour
    INITIAL_RETRY = 15.minutes
    MAX_RETRY = 2.hours

    attr_reader :summary

    def initialize
      @summary = { candidate_count: 0, invoked_count: 0, successful_count: 0, failed_count: 0, skipped_count: 0, outcomes: [] }
    end

    def call
      candidates.each { |acquisition| process(acquisition) }
      summary[:failed_count].zero? ? successful(summary) : failed(summary)
    end

    private

    def candidates
      SnotelStationAcquisition.includes(:snotel_station).where(enabled: true)
        .where("next_check_at IS NULL OR next_check_at <= ?", Time.current).order(:id).to_a.tap do |records|
          summary[:candidate_count] = records.size
        end
    end

    def process(acquisition)
      station = acquisition.snotel_station
      outcome = Helpers::StationLock.with_lock(station: station) do
        run_if_due(acquisition, station)
      end
      outcome = lock_failure_outcome(acquisition, outcome) if outcome.is_a?(ServiceResult)
      add_outcome(outcome)
    rescue StandardError => error
      Rails.error.report(error, handled: true)
      add_outcome(base_outcome(acquisition).merge(status: "failed", code: "runner_error", error_class: error.class.name))
    end

    def lock_failure_outcome(acquisition, result)
      code = result.value.fetch(:code)
      return skipped_outcome(acquisition, code) if code == "acquisition_busy"

      base_outcome(acquisition).merge(status: "failed", code: code, invoked: false)
    end

    def run_if_due(acquisition, station)
      acquisition.reload
      station.reload
      return skipped_outcome(acquisition, "disabled") unless acquisition.enabled?
      return skipped_outcome(acquisition, "not_due") if acquisition.next_check_at && acquisition.next_check_at > Time.current
      return skipped_outcome(acquisition, "unverified_station") unless station.verified_for_acquisition?

      previous_next_check = acquisition.next_check_at
      result = acquire_station(station)
      return skipped_outcome(acquisition, "acquisition_busy") if result.value[:code] == "acquisition_busy"

      next_check = schedule_next(acquisition, result, previous_next_check)
      base_outcome(acquisition).merge(status: result.success? ? "successful" : "failed", code: result.value[:code],
        invoked: true, next_check_at: next_check, result: result.value)
    end

    def acquire_station(station)
      AcquireStation.call(station: station)
    rescue StandardError => error
      Rails.error.report(error, handled: true)
      failed(code: "unexpected_acquisition_error", error_class: error.class.name)
    end

    def schedule_next(acquisition, result, previous_next_check)
      acquisition.with_lock do
        if acquisition.enabled? && acquisition.next_check_at == previous_next_check
          acquisition.update!(next_check_at: next_check_at(acquisition, result))
        end
        acquisition.next_check_at
      end
    end

    def next_check_at(acquisition, result)
      completed_at = Time.current
      return completed_at + (acquisition.cadence_seconds || DEFAULT_CADENCE) if result.success?

      failures = [ acquisition.consecutive_failures, 1 ].max
      retry_delay = [ INITIAL_RETRY * (2**[ failures - 1, 3 ].min), MAX_RETRY ].min
      retry_at = completed_at + retry_delay
      provider_retry_at = result.value.dig(:cause, :retry_at)
      provider_retry_at && provider_retry_at > retry_at ? provider_retry_at : retry_at
    end

    def skipped_outcome(acquisition, code)
      base_outcome(acquisition).merge(status: "skipped", code: code, invoked: false)
    end

    def base_outcome(acquisition)
      { acquisition_id: acquisition.id, station_id: acquisition.snotel_station_id }
    end

    def add_outcome(outcome)
      summary[:outcomes] << outcome
      summary[:invoked_count] += 1 if outcome[:invoked]
      summary["#{outcome.fetch(:status)}_count".to_sym] += 1
    end
  end
end
