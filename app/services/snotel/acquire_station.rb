# frozen_string_literal: true

module Snotel
  class AcquireStation < ApplicationService
    ELEMENTS = %w[SNWD WTEQ PREC TOBS].freeze
    INITIAL_WINDOW = 24.hours
    SNAPSHOT_FIELDS = %w[
  station_triplet
  metadata
  data_timezone_offset_minutes
  metadata_verified_at
].freeze

    attr_reader :station, :acquisition, :verified_station, :series, :window, :station_snapshot

    def initialize(station:)
      @station = station
    end

    def call
      return failed(code: "station_not_found") unless station.is_a?(SnotelStation) && station.persisted?

      with_acquisition_lock { acquire }
    end

    private

    def capture_station_snapshot
      station.attributes.slice(*SNAPSHOT_FIELDS)
    end

    def station_metadata_changed?
      capture_station_snapshot != station_snapshot
    end

    def with_acquisition_lock
      SnotelStation.connection_pool.with_connection do |connection|
        return failed(code: "acquisition_transaction_open") if connection.transaction_open?
        lock_key = advisory_lock_key
        return failed(code: "acquisition_busy") unless acquire_advisory_lock(connection, lock_key)

        begin
          yield
        ensure
          release_advisory_lock(connection, lock_key)
        end
      end
    end

    def advisory_lock_key
      Digest::SHA256.hexdigest("snotel:station:#{station.id}").first(15).to_i(16)
    end

    def acquire_advisory_lock(connection, lock_key)
      connection.uncached { connection.select_value("SELECT pg_try_advisory_lock(#{lock_key})") }
    end

    def release_advisory_lock(connection, lock_key)
      connection.uncached { connection.select_value("SELECT pg_advisory_unlock(#{lock_key})") }
    rescue StandardError
      connection.disconnect!
      raise
    end

    def acquire
      begin_attempt
      verification = verify_station
      return record_failure(stage: "verify_station", result: verification) if verification.failure?

      @verified_station = verification.value
      if station_offset_mismatch?
        return record_failure(stage: "verify_station", result: failed(code: "station_offset_mismatch"))
      end
      @station_snapshot = capture_station_snapshot
      @series = selected_series
      return record_failure(stage: "select_series", result: failed(code: "invalid_station_series")) unless series

      @window = request_window
      request = build_request
      return record_failure(stage: "build_request", result: request) if request.failure?

      response = fetch_observations(request.value)
      return record_failure(stage: "request", result: response) if response.failure?

      parsed = parse_response(response.value)
      return record_failure(stage: "parse", result: parsed) if parsed.failure?

      persist_response(parsed.value, received_at: response.value.fetch(:fetched_at))
    end

    def begin_attempt
      station.reload
      @acquisition = SnotelStationAcquisition.find_or_create_by!(snotel_station: station)
      acquisition.update!(last_attempt_at: Time.current)
    end

    def verify_station
      Nrcs::Awdb::VerifyStation.call(metadata: Helpers::StationMetadata.for_verification(station), triplet: station.station_triplet)
    end

    def station_offset_mismatch?
      station.data_timezone_offset_minutes && station.data_timezone_offset_minutes != verified_station.fetch(:offset_minutes)
    end

    def build_request
      Nrcs::Awdb::BuildDataRequest.call(triplets: [ station.station_triplet ], series: series,
                                        begin_date: window[:begin_date], end_date: window[:end_date])
    end

    def fetch_observations(request_parameters)
      Nrcs::Awdb::Request.call(path: "data", params: request_parameters)
    end

    def parse_response(response)
      Nrcs::Awdb::ParseData.call(body: response.fetch(:body), stations: [ verified_station ], series: series)
    end

    def selected_series
      candidates = hourly_element_candidates
      return unless all_elements_present?(candidates)
      return unless candidates.all? { |element| valid_series_identity?(element) }

      selected = candidates.map { |element| series_identity(element) }
      selected if selected.uniq == selected
    end

    def hourly_element_candidates
      verified_station.fetch(:metadata).fetch("stationElements").select do |element|
        ELEMENTS.include?(element["elementCode"]) && element["durationName"] == "HOURLY"
      end
    end

    def all_elements_present?(candidates)
      ELEMENTS.all? { |code| candidates.any? { |element| element["elementCode"] == code } }
    end

    def valid_series_identity?(element)
      ordinal = element["ordinal"]
      height_depth = element["heightDepth"]
      ordinal.is_a?(Integer) && ordinal.positive? &&
        (height_depth.nil? || height_depth.is_a?(Integer))
    end

    def series_identity(element)
      { element_code: element["elementCode"], ordinal: element["ordinal"], height_depth: element["heightDepth"] }
    end

    def request_window
      window_end = Time.at((Time.current.to_i / 60) * 60).utc
      window_start = window_end - INITIAL_WINDOW
      offset_seconds = verified_station.fetch(:offset_minutes) * 60
      {
        from: window_start,
        through: window_end,
        begin_date: window_start.getlocal(offset_seconds).strftime("%Y-%m-%d %H:%M"),
        end_date: window_end.getlocal(offset_seconds).strftime("%Y-%m-%d %H:%M")
      }
    end

    def persist_response(parsed, received_at:)
      station_outcome = parsed.fetch(:stations).first
      series_outcomes = station_outcome.fetch(:series)
      observations = returned_observations(series_outcomes)
      details = response_details(station_outcome, series_outcomes, observations, received_at)

      station.with_lock do
        if station_metadata_changed?
          record_failure(
            stage: "persist",
            result: failed(code: "station_metadata_changed"),
            details: details
          )
        else
          save_response(
            observations: observations,
            received_at: received_at,
            outcome: station_outcome,
            details: details
          )
        end
      end
    end

    def returned_observations(series_outcomes)
      series_outcomes.select { |series_outcome| series_outcome[:status] == "returned" }
                     .flat_map { |series_outcome| series_outcome.fetch(:observations) }
    end

    def response_details(station_outcome, series_outcomes, observations, received_at)
      {
        station_id: station.id,
        station_triplet: station.station_triplet,
        window: window,
        received_at: received_at,
        station_status: station_outcome.fetch(:status),
        series: series_outcomes.map { |series_outcome| series_outcome.except(:observations) },
        coverage_complete: false,
        observation_count: observations.size
      }
    end

    def save_response(observations:, received_at:, outcome:, details:)
      persisted = persist_observations(observations: observations, received_at: received_at)
      return record_failure(stage: "persist", result: persisted, details: details) if persisted.failure?

      completed_details = details.merge(persistence: persisted.value)
      return record_failure(stage: "parse", result: failed(code: "partial_response"), details: completed_details) unless outcome[:status] == "returned"

      record_success
      successful(completed_details.merge(code: "acquired"))
    end

    def persist_observations(observations:, received_at:)
      persisted = nil
      SnotelObservation.transaction(requires_new: true) do
        persisted = PersistObservations.call(station: station, observations: observations, received_at: received_at)
        raise ActiveRecord::Rollback if persisted.failure?
      end
      persisted
    end

    def record_success
      acquisition.reload.update!(last_success_at: Time.current, last_error_at: nil, last_error_code: nil, consecutive_failures: 0)
    end

    def record_failure(stage:, result:, details: {})
      error = result.value
      error_code = error.fetch(:code)
      acquisition.with_lock do
        acquisition.update!(last_error_at: Time.current, last_error_code: error_code,
                            consecutive_failures: acquisition.consecutive_failures + 1)
      end
      failed(details.merge(code: error_code, stage: stage, cause: error, station_id: station.id, coverage_complete: false))
    end
  end
end
