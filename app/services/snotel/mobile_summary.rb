# frozen_string_literal: true

module Snotel
  # Reads one latest and one latest reportable revision per sensor, in a fixed
  # number of database queries. No acquisition or provider calls occur here.
  class MobileSummary < ApplicationService
    MM_PER_INCH = BigDecimal("25.4")
    ELEMENTS = %w[SNWD WTEQ].freeze

    def initialize(resort:)
      @resort = resort
    end

    def call
      stations = @resort.snotel_stations.order(:station_triplet, :id).to_a
      readings = readings_for(stations).group_by { |row| row.fetch("station_id") }
      successful(schema_version: 1, generated_at: Time.current, resort: { slug: @resort.slug, name: @resort.resort_name },
        stations: stations.map { |station| station_payload(station, readings.fetch(station.id, [])) })
    end

    private

    def readings_for(stations)
      return [] if stations.empty?

      scope = SnotelObservation.where(snotel_station_id: stations.map(&:id), element_code: ELEMENTS, duration: "HOURLY")
      identity = "snotel_station_id, element_code, ordinal, height_depth_key, period_ref"
      # DISTINCT ON and a lateral revision lookup keep historical observations in
      # PostgreSQL rather than loading a station's complete history into Ruby.
      sql = <<~SQL
        WITH observations AS (
          SELECT o.*, r.reportable, r.quality, r.value_status,
                 r.canonical_numerator, r.canonical_denominator, r.canonical_unit
          FROM (#{scope.to_sql}) o
          LEFT JOIN LATERAL (
            SELECT reportable, quality, value_status, canonical_numerator, canonical_denominator, canonical_unit
            FROM snotel_observation_revisions WHERE snotel_observation_id = o.id
            ORDER BY sequence DESC LIMIT 1
          ) r ON TRUE
        ), latest AS (
          SELECT DISTINCT ON (#{identity}) * FROM observations
          ORDER BY #{identity}, observed_at DESC
        ), reportable AS (
          SELECT DISTINCT ON (#{identity}) * FROM observations
          WHERE reportable = TRUE AND canonical_unit = 'mm'
            AND canonical_numerator IS NOT NULL AND canonical_denominator > 0
          ORDER BY #{identity}, observed_at DESC
        )
        SELECT l.snotel_station_id AS station_id, l.element_code, l.ordinal, l.height_depth, l.period_ref,
               l.observed_at AS latest_at, l.reportable AS latest_reportable, l.quality AS latest_quality,
               l.value_status AS latest_value_status, l.canonical_numerator AS latest_num,
               l.canonical_denominator AS latest_den, l.canonical_unit AS latest_unit,
               a.observed_at AS anchor_at, a.quality AS anchor_quality,
               a.value_status AS anchor_value_status, a.canonical_numerator AS anchor_num,
               a.canonical_denominator AS anchor_den,
               b.observed_at AS baseline_at, b.canonical_numerator AS baseline_num,
               b.canonical_denominator AS baseline_den,
               b12.observed_at AS baseline_12_at, b12.canonical_numerator AS baseline_12_num,
               b12.canonical_denominator AS baseline_12_den
        FROM latest l
        LEFT JOIN reportable a ON (a.snotel_station_id, a.element_code, a.ordinal, a.height_depth_key, a.period_ref)
          = (l.snotel_station_id, l.element_code, l.ordinal, l.height_depth_key, l.period_ref)
        LEFT JOIN observations b ON (b.snotel_station_id, b.element_code, b.ordinal, b.height_depth_key, b.period_ref)
          = (l.snotel_station_id, l.element_code, l.ordinal, l.height_depth_key, l.period_ref)
          AND b.observed_at = l.observed_at - INTERVAL '24 hours'
          AND b.reportable = TRUE AND b.canonical_unit = 'mm'
          AND b.canonical_numerator IS NOT NULL AND b.canonical_denominator > 0
        LEFT JOIN observations b12 ON (b12.snotel_station_id, b12.element_code, b12.ordinal, b12.height_depth_key, b12.period_ref)
          = (l.snotel_station_id, l.element_code, l.ordinal, l.height_depth_key, l.period_ref)
          AND b12.observed_at = l.observed_at - INTERVAL '12 hours'
          AND b12.reportable = TRUE AND b12.canonical_unit = 'mm'
          AND b12.canonical_numerator IS NOT NULL AND b12.canonical_denominator > 0
        ORDER BY l.snotel_station_id, l.element_code, l.ordinal, l.height_depth_key, l.period_ref
      SQL
      SnotelObservation.connection.select_all(sql).to_a
    end

    def station_payload(station, rows)
      { id: station.id, name: station.name, triplet: station.station_triplet, location_description: station.location_description,
        elevation: station.elevation_feet && { value: station.elevation_feet.to_f, unit: "ft" }, source: "NRCS SNOTEL",
        snow_depth_series: rows.select { |row| row["element_code"] == "SNWD" }.map { |row| series_payload(row) },
        snow_water_equivalent_series: rows.select { |row| row["element_code"] == "WTEQ" }.map { |row| series_payload(row) } }
    end

    def series_payload(row)
      current = row["latest_reportable"] && row["latest_unit"] == "mm" && row["latest_num"] && row["latest_den"] && row["latest_den"].to_d.positive?
      value = current ? inches(row["latest_num"], row["latest_den"]) : nil
      result = { series: { ordinal: row["ordinal"], height_depth: row["height_depth"], duration: "HOURLY", period_ref: row["period_ref"] },
        status: current ? "available" : "current_unreportable",
        latest: { value: value, unit: "in", observed_at: row["latest_at"], quality: row["latest_quality"], value_status: row["latest_value_status"] },
        last_reportable: last_reportable(row, current) }
      if row["element_code"] == "SNWD"
        result[:change_12h] = change(row, value, "baseline_12")
        result[:change_24h] = change(row, value, "baseline")
      end
      result
    end

    def last_reportable(row, current)
      return nil if current || row["anchor_at"].nil?

      { value: inches(row["anchor_num"], row["anchor_den"]), unit: "in", observed_at: row["anchor_at"],
        quality: row["anchor_quality"], value_status: row["anchor_value_status"] }
    end

    def change(row, current_value, baseline)
      return nil if current_value.nil? || row["#{baseline}_at"].nil?

      { value: current_value - inches(row["#{baseline}_num"], row["#{baseline}_den"]), unit: "in",
        from_at: row["#{baseline}_at"], to_at: row["latest_at"] }
    end

    def inches(numerator, denominator)
      (numerator.to_d / denominator.to_d / MM_PER_INCH).to_f
    end
  end
end
