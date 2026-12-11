require "test_helper"

class SnotelStationDomainTest < ActiveSupport::TestCase
  setup do
    @station = SnotelStation.create!(station_triplet: "366:UT:SNTL")
    @resort = Resort.create!(resort_name: "SNOTEL test resort", slug: "snotel-test", latitude: 40, longitude: -111)
  end

  test "station identity and metadata have database constraints" do
    refute SnotelStation.new(station_triplet: @station.station_triplet).valid?
    refute SnotelStation.new(station_triplet: "366:UT:OTHER").valid?
    refute SnotelStation.new(station_triplet: "367:UT:SNTL", metadata: []).valid?
    assert_raises(ActiveRecord::RecordNotUnique) do
      SnotelStation.transaction(requires_new: true) do
        SnotelStation.insert_all!([ { station_triplet: @station.station_triplet, created_at: Time.current, updated_at: Time.current } ])
      end
    end
    assert_raises(ActiveRecord::StatementInvalid) do
      SnotelStation.transaction(requires_new: true) { @station.update_columns(data_timezone_offset_minutes: -721) }
    end
    assert_raises(ActiveRecord::StatementInvalid) do
      SnotelStation.transaction(requires_new: true) { @station.update_columns(metadata: []) }
    end
  end

  test "stations can be shared without duplicating a resort association" do
    other_resort = Resort.create!(resort_name: "Other SNOTEL resort", slug: "snotel-other", latitude: 40, longitude: -111)
    ResortSnotelStation.create!(resort: @resort, snotel_station: @station)
    ResortSnotelStation.create!(resort: other_resort, snotel_station: @station)
    assert_equal 2, @station.resorts.count
    refute ResortSnotelStation.new(resort: @resort, snotel_station: @station).valid?
    assert_raises(ActiveRecord::RecordNotUnique) do
      ResortSnotelStation.transaction(requires_new: true) do
        ResortSnotelStation.insert_all!([ { resort_id: @resort.id, snotel_station_id: @station.id, created_at: Time.current, updated_at: Time.current } ])
      end
    end
    assert_raises(ActiveRecord::InvalidForeignKey) do
      ResortSnotelStation.transaction(requires_new: true) do
        ResortSnotelStation.insert_all!([ { resort_id: @resort.id, snotel_station_id: -1, created_at: Time.current, updated_at: Time.current } ])
      end
    end
  end

  test "acquisition is independent, disabled by default and requires verification to enable" do
    acquisition = SnotelStationAcquisition.create!(snotel_station: @station)
    refute acquisition.enabled?
    refute acquisition.update(enabled: true)
    @station.update!(metadata_verified_at: Time.current, data_timezone_offset_minutes: -480,
      metadata: { stationTriplet: "366:UT:SNTL", dataTimeZone: -8.0 })
    assert acquisition.update(enabled: true), acquisition.errors.full_messages.inspect
    refute @station.update(data_timezone_offset_minutes: -420)
    assert_equal 0, @station.resorts.count
    refute SnotelStationAcquisition.new(snotel_station: @station).valid?
    assert_raises(ActiveRecord::RecordNotUnique) do
      SnotelStationAcquisition.transaction(requires_new: true) do
        SnotelStationAcquisition.insert_all!([ { snotel_station_id: @station.id, created_at: Time.current, updated_at: Time.current } ])
      end
    end
  end

  test "verified acquisition accepts a stored decimal offset only with matching verification" do
    @station.update!(metadata_verified_at: Time.current, data_timezone_offset_minutes: -480,
      metadata: { stationTriplet: @station.station_triplet, dataTimeZone: "-8.0" })
    assert @station.reload.verified_for_acquisition?
    acquisition = SnotelStationAcquisition.create!(snotel_station: @station, enabled: true)
    assert acquisition.enabled?
    refute @station.update(data_timezone_offset_minutes: -420)
    @station.reload
    acquisition.update!(enabled: false)
    @station.update!(metadata: @station.metadata.merge("dataTimeZone" => "bad"))
    refute @station.verified_for_acquisition?
  end

  test "acquisition state and coverage are constrained in the database" do
    acquisition = SnotelStationAcquisition.create!(snotel_station: @station)
    [ { consecutive_failures: -1 }, { cadence_seconds: 0 }, { overlap_seconds: -1 }, { covered_through_at: Time.current } ].each do |attributes|
      assert_raises(ActiveRecord::StatementInvalid) do
        SnotelStationAcquisition.transaction(requires_new: true) { acquisition.update_columns(attributes) }
      end
      acquisition.reload
    end
    acquisition.update!(covered_from_at: 1.day.ago, covered_through_at: Time.current)
    assert_equal 0, acquisition.consecutive_failures
  end
  test "optional location description survives provider metadata updates" do
    assert @station.valid?
    assert_nil @station.location_description
    @station.update!(location_description: "Near the base of Great Western Express")
    metadata = JSON.parse(file_fixture("snotel/brighton_station.json").read, decimal_class: BigDecimal).first
    verified = Nrcs::Awdb::VerifyStation.call(metadata: metadata, triplet: @station.station_triplet)
    assert verified.success?
    @station.update!(metadata: verified.value[:metadata], data_timezone_offset_minutes: verified.value[:offset_minutes], metadata_verified_at: Time.current)
    assert_equal "Near the base of Great Western Express", @station.reload.location_description
  end
end
