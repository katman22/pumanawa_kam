# frozen_string_literal: true

module Snotel
  class RegisterStation < ApplicationService
    attr_reader :triplet, :location_description, :expected_fingerprint

    def initialize(triplet:, location_description: nil, expected_fingerprint: nil)
      @triplet, @location_description, @expected_fingerprint = triplet, location_description, expected_fingerprint
    end

    def call
      return failed(code: "station_already_registered") if SnotelStation.exists?(station_triplet: triplet)

      discovery = Nrcs::Awdb::DiscoverStations.call(triplets: [ triplet ])
      return discovery if discovery.failure?

      metadata = discovery.value.fetch(:stations).first
      return failed(code: "station_not_found") unless metadata

      verification = Nrcs::Awdb::VerifyStation.call(metadata: metadata, triplet: triplet)
      return verification if verification.failure?

      fingerprint = Digest::SHA256.hexdigest(Helpers::CanonicalJson.generate(metadata))
      return successful(metadata: metadata, offset_minutes: verification.value.fetch(:offset_minutes), fingerprint: fingerprint) unless expected_fingerprint
      return failed(code: "station_metadata_changed") unless ActiveSupport::SecurityUtils.secure_compare(fingerprint, expected_fingerprint)

      station = SnotelStation.create!(station_triplet: triplet, name: metadata["name"], latitude: metadata["latitude"],
        longitude: metadata["longitude"], elevation_feet: metadata["elevation"], data_timezone_offset_minutes: verification.value.fetch(:offset_minutes),
        metadata: metadata, metadata_verified_at: discovery.value.fetch(:fetched_at), location_description: location_description)
      successful(station: station)
    rescue ActiveRecord::RecordInvalid => error
      failed(code: "invalid_station", errors: error.record.errors.to_hash)
    rescue ActiveRecord::RecordNotUnique
      failed(code: "station_already_registered")
    end
  end
end
