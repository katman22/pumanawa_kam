module Nrcs
  module Awdb
    class VerifyStation < ApplicationService
      def initialize(metadata:, triplet:)
        @metadata, @triplet = metadata, triplet
      end

      def call
        return failed(code: "invalid_station_metadata") unless @metadata.is_a?(Hash) && @triplet.is_a?(String) && @triplet.match?(/\A[^:\s,*]+:[A-Z]{2}:SNTL\z/) && @metadata["stationTriplet"] == @triplet && @metadata["stationElements"].is_a?(Array)
        id, state, network = @triplet.split(":")
        return failed(code: "station_identity_mismatch") unless @metadata["stationId"] == id && @metadata["stateCode"] == state && @metadata["networkCode"] == network
        offset = @metadata["dataTimeZone"]
        return failed(code: "invalid_station_offset") unless offset.is_a?(Numeric) && offset.finite? && (offset * 60).to_i == offset * 60 && (offset * 60).between?(-720, 840)
        return failed(code: "invalid_station_elements") unless @metadata["stationElements"].all? { |element| element.is_a?(Hash) }

        successful(station_triplet: @triplet, offset_minutes: (offset * 60).to_i, metadata: @metadata)
      end
    end
  end
end
