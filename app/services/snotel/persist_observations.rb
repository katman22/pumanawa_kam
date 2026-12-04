# frozen_string_literal: true

# app/services/snotel/persist_observations.rb

module Snotel
  class PersistObservations < ApplicationService
    IDENTITY_FIELDS = %i[element_code ordinal height_depth observed_at duration period_ref].freeze
    EVIDENCE_FIELDS = %i[source_timestamp source_offset_minutes source_value value_status source_unit original_unit source_precision qc_flag qa_flag source_metadata].freeze
    REVISION_FIELDS = %i[source_value source_unit original_unit source_precision source_timestamp source_offset_minutes value_status qc_flag qa_flag quality reportable normalization_version].freeze
    REQUIRED_FIELDS = (
      IDENTITY_FIELDS + EVIDENCE_FIELDS + REVISION_FIELDS
    ).uniq.freeze

    attr_reader :station, :observations, :received_at, :counts

    def initialize(station:, observations:, received_at: Time.current)
      @station = station
      @observations = observations
      @received_at = received_at
      @counts = { observations_created: 0, revisions_created: 0, unchanged: 0 }
    end

    def call
      return failed(code: "invalid_observations") unless valid_observations?
      return failed(code: "station_mismatch") unless matching_station?

      entries = prepare_entries
      return failed(code: "conflicting_observations") unless entries

      station.with_lock do
        entries.each_value { |entry| persist(entry) }
      end

      successful(counts)
    rescue ActiveRecord::RecordInvalid => error
      failed(code: "invalid_observation", errors: error.record.errors.to_hash)
    end

    private

    def valid_observations?
      observations.is_a?(Array) &&
        observations.all? { |observation| observation.is_a?(Hash) }
    end

    def matching_station?
      observations.all? do |observation|
        observation.fetch(:station_triplet) == station.station_triplet
      end
    end

    def prepare_entries
      observations.each_with_object({}) do |row, entries|
        entry = build_entry(row)
        identity = entry[:identity]
        existing = entries[identity]
        return if existing && existing[:evidence] != entry[:evidence]

        entries[identity] ||= entry
      end
    end

    def build_entry(row)
      REQUIRED_FIELDS.each { |field| row.fetch(field) }
      {
        identity: row.slice(*IDENTITY_FIELDS),
        evidence: Helpers::CanonicalJson.generate(row.slice(*EVIDENCE_FIELDS)),
        row: row
      }
    end

    def persist(entry)
      observation = save_if_new(find_observation(identity: entry[:identity]))
      current = observation.current_revision
      if current && current.provider_evidence == entry[:evidence]
        counts[:unchanged] += 1
        return
      end

      create_revision(observation: observation, entry: entry, current: current)
      counts[:revisions_created] += 1
    end

    def save_if_new(observation)
      return observation unless observation.new_record?

      observation.save!
      counts[:observations_created] += 1
      observation
    end

    def create_revision(observation:, entry:, current:)
      row = entry[:row]
      evidence = entry[:evidence]
      canonical_value = row.fetch(:canonical_value)&.to_r

      observation.revisions.create!(
        row.slice(*REVISION_FIELDS).merge(
          sequence: current ? current.sequence + 1 : 1,
          provider_evidence: evidence,
          evidence_digest: Digest::SHA256.hexdigest(evidence),
          canonical_numerator: canonical_value&.numerator,
          canonical_denominator: canonical_value&.denominator,
          canonical_unit: row.fetch(:canonical_unit),
          received_at: received_at
        )
      )
    end

    def find_observation(identity:)
      height_depth = identity[:height_depth]
      height_depth_key = height_depth.nil? ? "none" : "in:#{height_depth}"

      station.snotel_observations.find_or_initialize_by(
        identity.merge(height_depth_key: height_depth_key)
      )
    end
  end
end
