require "test_helper"

class SnotelPersistObservationsTest < ActiveSupport::TestCase
  setup do
    @station = SnotelStation.create!(station_triplet: "366:UT:SNTL")
    @row = {
      station_triplet: @station.station_triplet, element_code: "TOBS", ordinal: 1, height_depth: nil,
      height_depth_present: false, duration: "HOURLY", period_ref: "END", observed_at: Time.utc(2026, 12, 1),
      source_timestamp: "2026-11-30 16:00", source_offset_minutes: -480, source_value: BigDecimal("33.1"),
      value_status: "present", source_unit: "degF", original_unit: "degF", source_precision: 1,
      canonical_value: Rational(11, 18), canonical_unit: "degC", qc_flag: "V", qa_flag: "R",
      quality: "validated_raw", reportable: true, normalization_version: 1,
      source_metadata: { station_element: { "elementCode" => "TOBS", "dataPrecision" => 1 },
        observation: { "value" => BigDecimal("33.1"), "origValue" => BigDecimal("33.1234567890123456789"), "qcFlag" => "V", "qaFlag" => "R" },
        station_triplet: "366:UT:SNTL", data_timezone: BigDecimal("-8") }
    }
  end

  def persist(*rows)
    Snotel::PersistObservations.call(station: @station, observations: rows, received_at: Time.utc(2026, 12, 2))
  end

  test "current evidence is idempotent and recurring evidence appends transitions" do
    assert_equal({ observations_created: 1, revisions_created: 1, unchanged: 0 }, persist(@row).value)
    assert_equal 1, persist(@row.deep_dup).value[:unchanged]
    changed = @row.deep_dup
    changed[:qc_flag] = "S"
    changed[:quality] = "suspect"
    changed[:reportable] = false
    changed[:source_metadata][:observation]["qcFlag"] = "S"
    assert_equal 1, persist(changed).value[:revisions_created]
    refute SnotelObservation.first.current_revision.reportable
    assert_equal 1, persist(@row).value[:revisions_created]
    revisions = SnotelObservation.first.revisions.to_a
    assert_equal [ 1, 2, 3 ], revisions.map(&:sequence)
    assert_equal revisions.first.evidence_digest, revisions.last.evidence_digest
    assert_equal Rational(11, 18), revisions.last.canonical_value
    assert_equal BigDecimal("33.1"), revisions.last.source_value
    assert_equal BigDecimal("33.1234567890123456789"), revisions.last.source_metadata.dig("observation", "origValue")
    assert_equal Time.utc(2026, 12, 2), revisions.first.received_at
  end

  test "normalization changes alone do not create provider revisions" do
    persist(@row)
    changed = @row.merge(normalization_version: 2, canonical_value: Rational(1, 2))
    assert_equal 1, persist(changed).value[:unchanged]
    assert_equal 1, SnotelObservation.first.current_revision.normalization_version
  end

  test "empty responses leave current evidence and different natural keys distinct" do
    assert persist(@row).success?
    assert persist.success?
    [ { height_depth: 0 }, { ordinal: 2 }, { period_ref: "START" }, { observed_at: @row[:observed_at] + 1.hour }, { element_code: "SNWD" } ].each do |part|
      assert persist(@row.merge(part)).success?
    end
    assert_equal 6, @station.snotel_observations.count
    assert_equal 6, SnotelObservationRevision.count
  end

  test "duplicate identical input is collapsed and conflicting input is rejected without writes" do
    assert_equal 1, persist(@row, @row.deep_dup).value[:revisions_created]
    changed = @row.deep_dup
    changed[:source_metadata][:observation]["origValue"] = 4
    result = persist(@row, changed)
    assert_equal "conflicting_observations", result.value[:code]
    assert_equal 1, SnotelObservationRevision.count
  end

  test "invalid later record rolls back earlier records" do
    result = persist(@row, @row.merge(ordinal: 0))
    assert_equal "invalid_observation", result.value[:code]
    assert_equal 0, SnotelObservation.count
    assert_equal 0, SnotelObservationRevision.count
  end

  test "station mismatch is rejected" do
    assert_equal "station_mismatch", persist(@row.merge(station_triplet: "other")).value[:code]
    assert_equal 0, SnotelObservation.count
  end

  test "persists actual normalized provider fixture" do
    metadata = JSON.parse(file_fixture("snotel/brighton_station.json").read, decimal_class: BigDecimal).first
    verified = Nrcs::Awdb::VerifyStation.call(metadata: metadata, triplet: @station.station_triplet).value
    body = JSON.parse(file_fixture("snotel/three_station_hourly.json").read, decimal_class: BigDecimal)
    block = body.first.fetch("data").find { |item| item.fetch("stationElement").fetch("elementCode") == "TOBS" }
    result = Nrcs::Awdb::NormalizeObservation.call(station: verified, element: block.fetch("stationElement"), value: block.fetch("values").first, period_ref: "END")
    assert result.success?, result.value.inspect
    assert persist(result.value).success?
    revision = SnotelObservation.first.current_revision
    assert_equal result.value[:canonical_value], revision.canonical_value
    assert_equal result.value[:source_metadata][:observation], revision.source_metadata["observation"]
    assert_equal 1, persist(result.value).value[:unchanged]
  end

  test "null current value remains authoritative" do
    persist(@row)
    missing = @row.deep_dup
    missing.merge!(source_value: nil, value_status: "null", canonical_value: nil, canonical_unit: nil, reportable: false)
    missing[:source_metadata][:observation]["value"] = nil
    assert persist(missing).success?
    current = SnotelObservation.first.current_revision
    assert_equal 2, current.sequence
    assert_nil current.canonical_value
    refute current.reportable
  end
end
