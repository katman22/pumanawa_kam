require "test_helper"

class SnotelStationMetadataTest < ActiveSupport::TestCase
  Station = Struct.new(:metadata, :metadata_verified_at, :data_timezone_offset_minutes, keyword_init: true)

  test "a verified matching string offset is converted without changing stored metadata" do
    metadata = { "dataTimeZone" => "-8.0", "stationTriplet" => "366:UT:SNTL" }
    station = Station.new(metadata: metadata, metadata_verified_at: Time.current, data_timezone_offset_minutes: -480)

    result = Snotel::Helpers::StationMetadata.for_verification(station)
    assert_equal BigDecimal("-8.0"), result["dataTimeZone"]
    assert_equal "-8.0", metadata["dataTimeZone"]
    assert_equal metadata["stationTriplet"], result["stationTriplet"]
  end

  test "unverified or mismatched string offsets remain unchanged" do
    [ [ nil, -480 ], [ Time.current, nil ], [ Time.current, -420 ] ].each do |verified_at, offset|
      metadata = { "dataTimeZone" => "-8.0" }
      station = Station.new(metadata: metadata, metadata_verified_at: verified_at, data_timezone_offset_minutes: offset)
      assert_same metadata, Snotel::Helpers::StationMetadata.for_verification(station)
    end
  end

  test "malformed, nonfinite and numeric offsets remain unchanged" do
    [ "invalid", "NaN", -8 ].each do |offset|
      metadata = { "dataTimeZone" => offset }
      station = Station.new(metadata: metadata, metadata_verified_at: Time.current, data_timezone_offset_minutes: -480)
      assert_same metadata, Snotel::Helpers::StationMetadata.for_verification(station)
    end
  end
end
