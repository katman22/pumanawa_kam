# frozen_string_literal: true

module Nrcs
  module Awdb
    class BuildDataRequest < ApplicationService
      ELEMENTS = %w[SNWD WTEQ PREC TOBS].freeze

      def initialize(triplets:, series:, begin_date:, end_date:, period_ref: "END")
        @triplets, @series, @begin_date, @end_date, @period_ref = triplets, series, begin_date, end_date, period_ref
      end

      def call
        return failed(code: "invalid_triplets") unless @triplets.is_a?(Array) && @triplets.any? && @triplets.uniq == @triplets && @triplets.all? { |t| t.is_a?(String) && t.match?(/\A[^:\s,*]+:[A-Z]{2}:SNTL\z/) }
        return failed(code: "invalid_series") unless @series.is_a?(Array) && @series.any? && @series.all? { |s| valid_series?(s) } && @series.uniq == @series
        return failed(code: "invalid_window") unless valid_date?(@begin_date) && valid_date?(@end_date) && @begin_date <= @end_date && %w[START END].include?(@period_ref)

        elements = @series.map { |s| "#{s[:element_code]}:#{s[:height_depth]}:#{s[:ordinal]}" }
        successful(stationTriplets: @triplets.join(","), elements: elements.join(","), duration: "HOURLY",
          beginDate: @begin_date, endDate: @end_date, periodRef: @period_ref,
          returnFlags: true, returnOriginalValues: true, returnSuspectData: true)
      end

      private

      def valid_series?(series)
        series.is_a?(Hash) && ELEMENTS.include?(series[:element_code]) && series[:ordinal].is_a?(Integer) && series[:ordinal].positive? && (series[:height_depth].nil? || series[:height_depth].is_a?(Integer))
      end

      def valid_date?(value)
        value.is_a?(String) && value.match?(/\A\d{4}-\d{2}-\d{2} \d{2}:\d{2}\z/) && DateTime.strptime(value, "%Y-%m-%d %H:%M").strftime("%Y-%m-%d %H:%M") == value
      rescue Date::Error
        false
      end
    end
  end
end
