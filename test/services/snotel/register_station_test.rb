require "test_helper"

class SnotelRegisterStationTest < ActiveSupport::TestCase
  setup do
    @metadata = JSON.parse(file_fixture("snotel/brighton_station.json").read, decimal_class: BigDecimal).first
    @fetched_at = Time.utc(2026, 12, 11)
    Nrcs::Awdb::DiscoverStations.stubs(:call).returns(ServiceResult.new(success: true, value: { stations: [ @metadata ], fetched_at: @fetched_at }))
  end

  test "verified preview and confirmed registration preserve provider ownership and remain disabled" do
    preview = Snotel::RegisterStation.call(triplet: "366:UT:SNTL")
    assert preview.success?, preview.value.inspect
    assert_equal 0, SnotelStation.count
    result = Snotel::RegisterStation.call(triplet: "366:UT:SNTL", expected_fingerprint: preview.value[:fingerprint], location_description: "Near the lift")
    assert result.success?, result.value.inspect
    station = result.value[:station].reload
    assert_equal "Brighton", station.name
    assert_equal BigDecimal("40.59936"), station.latitude
    assert_equal(-480, station.data_timezone_offset_minutes)
    assert_equal @fetched_at, station.metadata_verified_at
    assert_equal "Near the lift", station.location_description
    assert_nil station.snotel_station_acquisition
    assert station.verified_for_acquisition?
  end

  test "duplicates, missing stations, provider failure and changed metadata are explicit" do
    preview = Snotel::RegisterStation.call(triplet: "366:UT:SNTL")
    changed = @metadata.merge("name" => "Changed")
    Nrcs::Awdb::DiscoverStations.stubs(:call).returns(ServiceResult.new(success: true, value: { stations: [ changed ], fetched_at: @fetched_at }))
    assert_equal "station_metadata_changed", Snotel::RegisterStation.call(triplet: "366:UT:SNTL", expected_fingerprint: preview.value[:fingerprint]).value[:code]
    Nrcs::Awdb::DiscoverStations.stubs(:call).returns(ServiceResult.new(success: true, value: { stations: [], fetched_at: @fetched_at }))
    assert_equal "station_not_found", Snotel::RegisterStation.call(triplet: "366:UT:SNTL").value[:code]
    Nrcs::Awdb::DiscoverStations.stubs(:call).returns(ServiceResult.new(success: false, value: { code: "transport_error" }))
    assert_equal "transport_error", Snotel::RegisterStation.call(triplet: "366:UT:SNTL").value[:code]
    SnotelStation.create!(station_triplet: "366:UT:SNTL")
    assert_equal "station_already_registered", Snotel::RegisterStation.call(triplet: "366:UT:SNTL").value[:code]
  end

  test "invalid provider metadata cannot be registered" do
    @metadata["stationId"] = "not-matching"
    result = Snotel::RegisterStation.call(triplet: "366:UT:SNTL")
    assert_equal "station_identity_mismatch", result.value[:code]
    assert_equal 0, SnotelStation.count
  end
end
