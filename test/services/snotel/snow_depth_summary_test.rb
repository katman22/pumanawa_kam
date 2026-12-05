require "test_helper"

class SnotelSnowDepthSummaryTest < ActiveSupport::TestCase
  ANCHOR = Time.utc(2026, 12, 4, 12)

  setup do
    @station = SnotelStation.create!(station_triplet: "366:UT:SNTL")
  end

  def observation(at:, inches:, station: @station, ordinal: 1, height_depth: nil, period_ref: "END", reportable: true)
    record = SnotelObservation.create!(snotel_station: station, element_code: "SNWD", ordinal: ordinal,
      height_depth: height_depth, height_depth_key: height_depth.nil? ? "none" : "in:#{height_depth}",
      observed_at: at, duration: "HOURLY", period_ref: period_ref)
    revision(record, inches: inches, reportable: reportable)
    record
  end

  def revision(record, inches:, reportable: true)
    millimeters = inches.to_r * Rational(127, 5)
    record.revisions.create!(sequence: record.revisions.count + 1, provider_evidence: "{}", evidence_digest: "digest",
      source_timestamp: "2026-12-04 04:00", source_offset_minutes: -480, value_status: "present",
      quality: reportable ? "validated_raw" : "suspect", reportable: reportable,
      canonical_numerator: millimeters.numerator, canonical_denominator: millimeters.denominator, canonical_unit: "mm",
      normalization_version: 1, received_at: ANCHOR)
  end

  def summary(station: @station, ordinal: 1, height_depth: nil, period_ref: "END")
    Snotel::SnowDepthSummary.call(station: station, ordinal: ordinal, height_depth: height_depth, period_ref: period_ref).value
  end

  test "uses exact 12 24 and 48 hour baselines with positive negative and zero changes" do
    observation(at: ANCHOR, inches: Rational(401, 10))
    observation(at: ANCHOR - 12.hours, inches: Rational(381, 10))
    observation(at: ANCHOR - 24.hours, inches: Rational(421, 10))
    observation(at: ANCHOR - 48.hours, inches: Rational(401, 10))
    result = summary
    assert_equal "available", result[:status]
    assert_equal Rational(401, 10), result[:anchor][:value_inches]
    assert_equal({ 12 => Rational(2), 24 => Rational(-2), 48 => Rational(0) }, result[:changes])
    assert_equal ANCHOR, result[:latest_observation][:observed_at]
  end

  test "missing and non-reportable baselines remain unavailable and corrected evidence is authoritative" do
    observation(at: ANCHOR, inches: 40)
    baseline = observation(at: ANCHOR - 12.hours, inches: 38)
    observation(at: ANCHOR - 24.hours, inches: 37, reportable: false)
    revision(baseline, inches: 39)
    assert_equal({ 12 => Rational(1), 24 => nil, 48 => nil }, summary[:changes])
    revision(baseline, inches: 39, reportable: false)
    assert_nil summary[:changes][12]
  end

  test "newest non-reportable revision is visible and older reportable anchor is explicit" do
    current = observation(at: ANCHOR, inches: 40)
    observation(at: ANCHOR - 1.hour, inches: 39)
    observation(at: ANCHOR - 13.hours, inches: 38)
    revision(current, inches: 40, reportable: false)
    result = summary
    assert_equal "current_unreportable", result[:status]
    refute result[:latest_observation][:reportable]
    assert_nil result[:latest_observation][:value_inches]
    assert_equal ANCHOR - 1.hour, result[:anchor][:observed_at]
    assert_equal Rational(1), result[:changes][12]
  end

  test "station and full sensor identity remain isolated" do
    other = SnotelStation.create!(station_triplet: "367:UT:SNTL")
    observation(at: ANCHOR, inches: 40)
    observation(at: ANCHOR - 12.hours, inches: 2, station: other)
    observation(at: ANCHOR - 12.hours, inches: 3, ordinal: 2)
    observation(at: ANCHOR - 12.hours, inches: 4, height_depth: -8)
    observation(at: ANCHOR - 12.hours, inches: 5, period_ref: "START")
    assert_nil summary[:changes][12]
    assert_equal 1, summary[:recent].size
  end

  test "empty history returns unavailable values and recent rows are bounded" do
    empty = summary
    assert_equal "no_observations", empty[:status]
    assert_nil empty[:anchor]
    assert_equal({ 12 => nil, 24 => nil, 48 => nil }, empty[:changes])
    assert_empty empty[:recent]
    26.times { |index| observation(at: ANCHOR - index.hours, inches: 40) }
    assert_equal 25, summary[:recent].size
  end
end
