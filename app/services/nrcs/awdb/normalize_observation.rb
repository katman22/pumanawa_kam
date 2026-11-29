module Nrcs
  module Awdb
    class NormalizeObservation < ApplicationService
      VERSION = 1
      QUALITY = { [ "V", "R" ] => "validated_raw", [ "V", "P" ] => "validated_provisional", [ "E", "P" ] => "edited_provisional" }.freeze

      def initialize(station:, element:, value:, period_ref:)
        @station, @element, @value, @period_ref = station, element, value, period_ref
      end

      def call
        return failed(code: "invalid_station") unless valid_station?
        return failed(code: "invalid_series") unless valid_series?
        return failed(code: "invalid_observation") unless @value.is_a?(Hash) && @value["date"].is_a?(String)
        observed_at = timestamp
        return failed(code: "invalid_timestamp") unless observed_at

        present = @value.key?("value")
        raw = @value["value"]
        return failed(code: "invalid_value") unless raw.nil? || raw.is_a?(Integer) || raw.is_a?(BigDecimal)
        source_value = raw.nil? ? nil : BigDecimal(raw.to_s)
        qc, qa = @value["qcFlag"], @value["qaFlag"]
        quality = QUALITY.fetch([ qc, qa ], qc == "S" ? "suspect" : "unknown")
        canonical, canonical_unit = convert(source_value)
        status = !present ? "missing_field" : raw.nil? ? "null" : "present"
        reportable = status == "present" && QUALITY.key?([ qc, qa ]) && !canonical.nil?
        successful(station_triplet: @station[:station_triplet], element_code: @element["elementCode"], ordinal: @element["ordinal"],
          height_depth: @element["heightDepth"], height_depth_present: @element.key?("heightDepth"), duration: @element["durationName"],
          period_ref: @period_ref, source_timestamp: @value["date"], source_offset_minutes: @station[:offset_minutes], observed_at: observed_at,
          source_value: source_value, value_status: status, source_unit: @element["storedUnitCode"], original_unit: @element["originalUnitCode"],
          source_precision: @element["dataPrecision"], canonical_value: canonical, canonical_unit: canonical_unit,
          qc_flag: qc, qa_flag: qa, quality: quality, reportable: reportable, normalization_version: VERSION,
          source_metadata: { station_element: @element.deep_dup, observation: @value.deep_dup,
            station_triplet: @station[:metadata]["stationTriplet"], data_timezone: @station[:metadata]["dataTimeZone"] })
      end

      private

      def valid_station?
        return false unless @station.is_a?(Hash) && @station[:metadata].is_a?(Hash)
        result = VerifyStation.call(metadata: @station[:metadata], triplet: @station[:station_triplet])
        result.success? && result.value[:offset_minutes] == @station[:offset_minutes]
      end

      def valid_series?
        @element.is_a?(Hash) && BuildDataRequest::ELEMENTS.include?(@element["elementCode"]) &&
          @element["ordinal"].is_a?(Integer) && @element["ordinal"].positive? &&
          (@element["heightDepth"].nil? || @element["heightDepth"].is_a?(Integer)) &&
          @element["durationName"] == "HOURLY" && %w[START END].include?(@period_ref) &&
          (@element["dataPrecision"].nil? || (@element["dataPrecision"].is_a?(Integer) && @element["dataPrecision"] >= 0))
      end

      def timestamp
        text = @value["date"]
        return unless text.match?(/\A\d{4}-\d{2}-\d{2} \d{2}:\d{2}\z/)
        parsed = DateTime.strptime(text, "%Y-%m-%d %H:%M")
        return unless parsed.strftime("%Y-%m-%d %H:%M") == text

        Time.new(parsed.year, parsed.month, parsed.day, parsed.hour, parsed.min, 0, @station[:offset_minutes] * 60).utc
      rescue ArgumentError, Date::Error
        nil
      end

      def convert(value)
        return [ nil, nil ] if value.nil? || @element["storedUnitCode"] != @element["originalUnitCode"]
        code = @element["elementCode"]
        unit = @element["storedUnitCode"]
        return [ value * BigDecimal("25.4"), "mm" ] if %w[SNWD WTEQ PREC].include?(code) && unit == "in"
        return [ (value.to_r - 32) * Rational(5, 9), "degC" ] if code == "TOBS" && unit == "degF"

        [ nil, nil ]
      end
    end
  end
end
