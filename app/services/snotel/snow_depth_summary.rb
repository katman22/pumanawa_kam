# frozen_string_literal: true

module Snotel
  class SnowDepthSummary < ApplicationService
    PERIODS = [ 12, 24, 48 ].freeze
    RECENT_LIMIT = 25
    MILLIMETERS_PER_INCH = Rational(127, 5)
    REVISION_JOIN = <<~SQL.squish.freeze
      LEFT JOIN snotel_observation_revisions AS current_revision
      ON current_revision.id = (
        SELECT revisions.id FROM snotel_observation_revisions AS revisions
        WHERE revisions.snotel_observation_id = snotel_observations.id
        ORDER BY revisions.sequence DESC LIMIT 1
      )
    SQL
    REVISION_COLUMNS = <<~SQL.squish.freeze
      snotel_observations.observed_at,
      current_revision.reportable AS revision_reportable,
      current_revision.canonical_numerator AS revision_numerator,
      current_revision.canonical_denominator AS revision_denominator,
      current_revision.canonical_unit AS revision_unit,
      current_revision.quality AS revision_quality,
      current_revision.value_status AS revision_value_status,
      current_revision.sequence AS revision_sequence
    SQL

    attr_reader :station, :ordinal, :height_depth, :period_ref

    def initialize(station:, ordinal:, height_depth:, period_ref:)
      @station, @ordinal, @height_depth, @period_ref = station, ordinal, height_depth, period_ref
    end

    def call
      return failed(code: "invalid_series") unless valid_series?

      latest = observations.order(observed_at: :desc).first
      anchor = reportable_observations.order(observed_at: :desc).first
      successful(station_id: station.id, series: { element_code: "SNWD", ordinal: ordinal, height_depth: height_depth, duration: "HOURLY", period_ref: period_ref },
        status: summary_status(latest, anchor), latest_observation: measurement(latest), anchor: measurement(anchor),
        changes: changes_for(anchor), recent: observations.order(observed_at: :desc).limit(RECENT_LIMIT).map { |row| measurement(row) })
    end

    private

    def valid_series?
      station.is_a?(SnotelStation) && station.persisted? && ordinal.is_a?(Integer) && ordinal.positive? &&
        (height_depth.nil? || height_depth.is_a?(Integer)) && %w[START END].include?(period_ref)
    end

    def observations
      station.snotel_observations.where(element_code: "SNWD", duration: "HOURLY", ordinal: ordinal,
        height_depth: height_depth, period_ref: period_ref).joins(REVISION_JOIN).select(REVISION_COLUMNS)
    end

    def reportable_observations
      observations.where("current_revision.reportable = ? AND current_revision.canonical_unit = ? AND current_revision.canonical_numerator IS NOT NULL AND current_revision.canonical_denominator > 0", true, "mm")
    end

    def summary_status(latest, anchor)
      return "no_observations" unless latest
      return "current_unreportable" unless anchor && latest.observed_at == anchor.observed_at

      "available"
    end

    def changes_for(anchor)
      return PERIODS.index_with { nil } unless anchor

      baseline_times = PERIODS.to_h { |hours| [ hours, anchor.observed_at - hours.hours ] }
      baselines = reportable_observations.where(observed_at: baseline_times.values).index_by(&:observed_at)
      baseline_times.transform_values { |time| baselines[time] && inches(anchor) - inches(baselines.fetch(time)) }
    end

    def measurement(row)
      return unless row

      { observed_at: row.observed_at, reportable: reportable?(row), value_inches: reportable?(row) ? inches(row) : nil,
        quality: row.revision_quality, value_status: row.revision_value_status, revision_sequence: row.revision_sequence }
    end

    def reportable?(row)
      row.revision_reportable && row.revision_unit == "mm" && row.revision_numerator && row.revision_denominator && row.revision_denominator.positive?
    end

    def inches(row)
      Rational(row.revision_numerator.to_i, row.revision_denominator.to_i) / MILLIMETERS_PER_INCH
    end
  end
end
