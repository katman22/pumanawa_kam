module Nrcs
  module Awdb
    class DiscoverStations < ApplicationService
      def initialize(triplets:)
        @triplets = triplets
      end

      def call
        return failed(code: "invalid_triplets") unless @triplets.is_a?(Array) && @triplets.any? && @triplets.uniq == @triplets && @triplets.all? { |t| t.is_a?(String) && t.match?(/\A[^:\s,*]+:[A-Z]{2}:SNTL\z/) }

        result = Request.call(path: "stations", params: { stationTriplets: @triplets.join(","), returnStationElements: true })
        return result if result.failure?
        body = result.value[:body]
        return failed(code: "invalid_station_response") unless body.all? { |station| station.is_a?(Hash) && @triplets.include?(station["stationTriplet"]) } && body.map { |s| s["stationTriplet"] }.uniq.size == body.size

        successful(stations: body, missing_triplets: @triplets - body.map { |station| station["stationTriplet"] }, fetched_at: result.value[:fetched_at])
      end
    end
  end
end
