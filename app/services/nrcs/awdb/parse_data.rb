module Nrcs
  module Awdb
    class ParseData < ApplicationService
      def initialize(body:, stations:, series:, period_ref: "END")
        @body, @stations, @series, @period_ref = body, stations, series, period_ref
      end

      def call
        return failed(code: "invalid_request") unless @stations.is_a?(Array) && @stations.any? && @series.is_a?(Array) && @series.any? && %w[START END].include?(@period_ref)
        return failed(code: "invalid_response") unless @body.is_a?(Array) && @body.all? { |station| station.is_a?(Hash) && station["stationTriplet"].is_a?(String) }
        triplets = @stations.map { |station| station.is_a?(Hash) ? station[:station_triplet] : nil }
        return failed(code: "invalid_station_scope") if triplets.any?(&:blank?) || triplets.uniq != triplets
        return failed(code: "unexpected_station") unless @body.all? { |station| triplets.include?(station["stationTriplet"]) } && @body.map { |station| station["stationTriplet"] }.uniq.size == @body.size
        return failed(code: "invalid_series_scope") unless @series.all? { |s| s.is_a?(Hash) && BuildDataRequest::ELEMENTS.include?(s[:element_code]) && s[:ordinal].is_a?(Integer) && s[:ordinal].positive? && (s[:height_depth].nil? || s[:height_depth].is_a?(Integer)) } && @series.uniq == @series

        outcomes = @stations.map { |station| station_outcome(station) }
        successful(stations: outcomes, coverage_complete: false)
      end

      private

      def station_outcome(station)
        triplet = station[:station_triplet]
        item = @body.find { |entry| entry["stationTriplet"] == triplet }
        return { station_triplet: triplet, status: "missing_station", series: [] } unless item
        return { station_triplet: triplet, status: "invalid_station_data", series: [] } unless item["data"].is_a?(Array)

        blocks = item["data"]
        return { station_triplet: triplet, status: "invalid_station_data", series: [] } unless blocks.all? { |block| block.is_a?(Hash) && block["stationElement"].is_a?(Hash) && @series.any? { |series| matches?(block["stationElement"], series) } }
        outcomes = @series.map { |series| series_outcome(station, series, blocks) }
        { station_triplet: triplet, status: outcomes.all? { |outcome| outcome[:status] == "returned" } ? "returned" : "partial", series: outcomes }
      end

      def series_outcome(station, series, blocks)
        matches = blocks.select { |block| matches?(block["stationElement"], series) }
        return { series: series, status: "missing_series", observations: [] } if matches.empty?
        return { series: series, status: "duplicate_series", observations: [] } if matches.size != 1
        block = matches.first
        return { series: series, status: "provider_error", error: block["error"], observations: [] } if block["error"].present?
        return { series: series, status: "invalid_values", observations: [] } unless block["values"].is_a?(Array)

        results = block["values"].map { |value| NormalizeObservation.call(station: station, element: block["stationElement"], value: value, period_ref: @period_ref) }
        return { series: series, status: "invalid_observation", errors: results.select(&:failure?).map(&:value), observations: [] } if results.any?(&:failure?)
        observations = results.map(&:value)
        return { series: series, status: "duplicate_timestamp", observations: [] } if observations.map { |observation| observation[:observed_at] }.uniq.size != observations.size

        { series: series, status: "returned", observations: observations }
      end

      def matches?(element, series)
        element["elementCode"] == series[:element_code] && element["ordinal"] == series[:ordinal] && element["heightDepth"] == series[:height_depth] && element["durationName"] == "HOURLY"
      end
    end
  end
end
