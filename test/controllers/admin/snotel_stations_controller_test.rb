require "test_helper"

class AdminSnotelStationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Admin::SessionsController::LOGIN_ATTEMPTS.clear
    @admin = Admin::User.create!(username: "station-admin", password: "a-long-test-password", role: :canyon_admin)
    @station = SnotelStation.create!(station_triplet: "366:UT:SNTL", name: "Brighton", latitude: 40.5986, longitude: -111.5845, elevation_feet: 8790)
    post admin_login_path, params: { username: @admin.username, password: "a-long-test-password" }
  end

  test "create and edit a location description for an existing station" do
    assert_nil @station.location_description
    get edit_admin_snotel_station_path(@station)
    assert_response :success
    assert_select "input[name='snotel_station[location_description]']"
    assert_select ".weather-facts", text: /Brighton/
    assert_select ".weather-facts", text: /8,790 ft/
    assert_select "a[target='_blank'][href=?]", "https://www.google.com/maps/search/?api=1&query=40.5986,-111.5845"
    patch admin_snotel_station_path(@station), params: { snotel_station: { location_description: "Near Great Western Express", name: "Changed" } }
    assert_response :see_other
    assert_equal "Near Great Western Express", @station.reload.location_description
    assert_equal "Brighton", @station.name
    patch admin_snotel_station_path(@station), params: { snotel_station: { location_description: "Near the base" } }
    assert_response :see_other
    assert_equal "Near the base", @station.reload.location_description
    get edit_admin_snotel_station_path(@station)
    assert_select ".weather-facts", text: /Near the base/
  end


  test "station page shows current reportable snow depth and observation time" do
    at = Time.utc(2026, 12, 4, 12)
    observation = @station.snotel_observations.create!(element_code: "SNWD", ordinal: 1, height_depth_key: "none", observed_at: at, duration: "HOURLY", period_ref: "END")
    observation.revisions.create!(sequence: 1, provider_evidence: "{}", evidence_digest: "digest", source_timestamp: "2026-12-04 04:00", source_offset_minutes: -480, value_status: "present", quality: "validated_raw", reportable: true, canonical_numerator: 1016, canonical_denominator: 1, canonical_unit: "mm", normalization_version: 1, received_at: at)
    get edit_admin_snotel_station_path(@station)
    assert_response :success
    assert_select ".weather-facts", text: /Current observed snow depth.*40″/m
    assert_select "time[datetime=?]", at.iso8601
  end

  test "too long a description is rejected without changing persisted data" do
    patch admin_snotel_station_path(@station), params: { snotel_station: { location_description: "a" * 256 } }
    assert_response :unprocessable_entity
    assert_select ".weather-notice", text: /too long/
    assert_nil @station.reload.location_description
  end


  test "station administration lists and displays acquisition and associated resorts" do
    resort = Resort.create!(resort_name: "Test resort", slug: "test-snotel-resort", latitude: 40, longitude: -111)
    ResortSnotelStation.create!(resort: resort, snotel_station: @station)
    SnotelStationAcquisition.create!(snotel_station: @station, last_success_at: Time.utc(2026, 12, 1))
    get admin_snotel_stations_path
    assert_response :success
    assert_select "a[href=?]", admin_snotel_station_path(@station, locale: :en), text: "Brighton"
    assert_select "table", text: /Test resort/
    get admin_snotel_station_path(@station)
    assert_response :success
    assert_select "h2", "Associated resorts"
    assert_select "h2", "Acquisition"
    assert_select "a[href=?]", admin_weather_monitoring_resort_path(resort, tab: "snow_observations", station_id: @station.id, locale: :en)
  end

  test "registration confirms verified metadata and ignores browser-supplied provider fields" do
    @station.destroy!
    metadata = JSON.parse(file_fixture("snotel/brighton_station.json").read, decimal_class: BigDecimal).first
    Nrcs::Awdb::DiscoverStations.expects(:call).twice.returns(ServiceResult.new(success: true, value: { stations: [ metadata ], fetched_at: Time.current }))
    Nrcs::Awdb::Request.expects(:call).never
    post preview_admin_snotel_stations_path, params: { station_triplet: "366:UT:SNTL", location_description: "Near lift" }
    assert_response :success
    assert_select "h1", "Confirm SNOTEL Station"
    confirmation = css_select("input[name=confirmation]").first["value"]
    assert_no_difference "SnotelObservation.count" do
      post admin_snotel_stations_path, params: { confirmation: confirmation, location_description: "Near lift", latitude: 0, station_triplet: "evil" }
    end
    assert_response :see_other
    registered = SnotelStation.find_by!(station_triplet: "366:UT:SNTL")
    assert_equal BigDecimal("40.59936"), registered.latitude
    assert_equal "Near lift", registered.location_description
    assert_nil registered.snotel_station_acquisition
  end

  test "invalid confirmation and unsuccessful registration do not create stations" do
    Nrcs::Awdb::DiscoverStations.expects(:call).never
    assert_no_difference "SnotelStation.count" do
      post admin_snotel_stations_path, params: { confirmation: "tampered" }
    end
    assert_response :see_other
    Nrcs::Awdb::DiscoverStations.unstub(:call)
    Nrcs::Awdb::DiscoverStations.stubs(:call).returns(ServiceResult.new(success: false, value: { code: "transport_error" }))
    post preview_admin_snotel_stations_path, params: { station_triplet: "999:UT:SNTL" }
    assert_response :see_other
    assert_match /transport_error/, flash[:alert]
  end

  test "resort association and removal preserve station acquisition and observations" do
    resort = Resort.create!(resort_name: "Test resort", slug: "test-snotel-resort", latitude: 40, longitude: -111)
    state = SnotelStationAcquisition.create!(snotel_station: @station)
    observed = @station.snotel_observations.create!(element_code: "SNWD", ordinal: 1, height_depth_key: "none", observed_at: Time.current, duration: "HOURLY", period_ref: "END")
    Nrcs::Awdb::Request.expects(:call).never
    post associate_resort_admin_snotel_station_path(@station), params: { resort_id: resort.id }
    assert_response :see_other
    assert @station.resorts.exists?(resort.id)
    post associate_resort_admin_snotel_station_path(@station), params: { resort_id: resort.id }
    assert_response :see_other
    assert_equal 1, @station.resort_snotel_stations.count
    delete remove_resort_admin_snotel_station_path(@station, resort_id: resort.id)
    assert_response :see_other
    refute @station.resorts.exists?(resort.id)
    assert SnotelStation.exists?(@station.id)
    assert SnotelStationAcquisition.exists?(state.id)
    assert SnotelObservation.exists?(observed.id)
  end

  test "settings use model constraints and manual acquisition delegates" do
    metadata = JSON.parse(file_fixture("snotel/brighton_station.json").read, decimal_class: BigDecimal).first
    @station.update!(metadata: metadata, metadata_verified_at: Time.current, data_timezone_offset_minutes: -480)
    patch acquisition_admin_snotel_station_path(@station), params: { snotel_station_acquisition: { enabled: "1", cadence_seconds: "7200" } }
    assert_response :see_other
    state = @station.reload.snotel_station_acquisition
    assert state.enabled?
    assert_equal 7200, state.cadence_seconds
    patch acquisition_admin_snotel_station_path(@station), params: { snotel_station_acquisition: { enabled: "1", cadence_seconds: "0" } }
    assert_equal 7200, state.reload.cadence_seconds
    Snotel::AcquireStation.expects(:call).with(station: @station).returns(ServiceResult.new(success: true, value: { code: "acquired" }))
    post acquire_admin_snotel_station_path(@station)
    assert_response :see_other
    patch acquisition_admin_snotel_station_path(@station), params: { snotel_station_acquisition: { enabled: "0", cadence_seconds: "" } }
    refute state.reload.enabled?
  end


  test "index and detail do not choose among multiple snow depth sensor series" do
    at = Time.utc(2026, 12, 4, 12)
    first = @station.snotel_observations.create!(element_code: "SNWD", ordinal: 1, height_depth_key: "none", observed_at: at, duration: "HOURLY", period_ref: "END")
    second = @station.snotel_observations.create!(element_code: "SNWD", ordinal: 2, height_depth_key: "none", observed_at: at - 1.hour, duration: "HOURLY", period_ref: "END")
    [ first, second ].each do |observation|
      observation.revisions.create!(sequence: 1, provider_evidence: "{}", evidence_digest: "digest", source_timestamp: "2026-12-04 04:00", source_offset_minutes: -480, value_status: "present", quality: "validated_raw", reportable: true, canonical_numerator: 1016, canonical_denominator: 1, canonical_unit: "mm", normalization_version: 1, received_at: at)
    end
    get admin_snotel_stations_path
    assert_response :success
    assert_select "tbody", text: /Unavailable/
    assert_select "time[datetime=?]", at.iso8601
    get admin_snotel_station_path(@station)
    assert_select "section", text: /Choose a sensor series/
    get admin_snotel_station_path(@station, series_id: first.id)
    assert_response :success
    assert_select "section", text: /Current snow depth.*40″/m
  end

  test "station details show net accumulation and signed historical changes" do
    at = Time.utc(2026, 12, 4, 12)
    [ [ at, 40 ], [ at - 12.hours, 44 ] ].each do |observed_at, inches|
      observation = @station.snotel_observations.create!(element_code: "SNWD", ordinal: 1, height_depth_key: "none", observed_at: observed_at, duration: "HOURLY", period_ref: "END")
      millimeters = inches * Rational(127, 5)
      observation.revisions.create!(sequence: 1, provider_evidence: "{}", evidence_digest: "digest", source_timestamp: "2026-12-04 04:00", source_offset_minutes: -480, value_status: "present", quality: "validated_raw", reportable: true, canonical_numerator: millimeters.numerator, canonical_denominator: millimeters.denominator, canonical_unit: "mm", normalization_version: 1, received_at: at)
    end
    get admin_snotel_station_path(@station)
    assert_response :success
    assert_select "section", text: /12-hour net snow accumulation.*0″/m
    assert_select "details", text: /12-hour change.*-4″/m
    assert_select "table tbody tr", count: 2
  end

  test "station index does not issue per-station observation queries" do
    count_queries = lambda do
      queries = []
      listener = ->(_name, _start, _finish, _id, payload) { queries << payload[:sql] if payload[:sql].start_with?("SELECT") && payload[:name] != "SCHEMA" }
      ActiveSupport::Notifications.subscribed(listener, "sql.active_record") { get admin_snotel_stations_path }
      assert_response :success
      queries.size
    end
    first_count = count_queries.call
    3.times { |index| SnotelStation.create!(station_triplet: "#{400 + index}:UT:SNTL") }
    assert_equal first_count, count_queries.call
  end

  test "failed manual acquisition is visible without changing scheduled settings" do
    state = SnotelStationAcquisition.create!(snotel_station: @station, enabled: false, cadence_seconds: 7200)
    Snotel::AcquireStation.expects(:call).with(station: @station).returns(ServiceResult.new(success: false, value: { code: "rate_limited" }))
    post acquire_admin_snotel_station_path(@station)
    assert_response :see_other
    assert_match /rate_limited/, flash[:alert]
    assert_equal false, state.reload.enabled?
    assert_equal 7200, state.cadence_seconds
  end

  test "provider metadata refresh preserves the administrator location description" do
    @station.update!(location_description: "Near the lift")
    metadata = JSON.parse(file_fixture("snotel/brighton_station.json").read, decimal_class: BigDecimal).first
    Nrcs::Awdb::DiscoverStations.expects(:call).with(triplets: [ @station.station_triplet ]).returns(ServiceResult.new(success: true, value: { stations: [ metadata ], fetched_at: Time.current }))
    post refresh_metadata_admin_snotel_station_path(@station)
    assert_response :see_other
    @station.reload
    assert_equal "Near the lift", @station.location_description
    assert_equal BigDecimal("40.59936"), @station.latitude
    assert @station.verified_for_acquisition?
  end

  test "failed metadata refresh leaves station unchanged" do
    before = @station.attributes
    Nrcs::Awdb::DiscoverStations.expects(:call).returns(ServiceResult.new(success: false, value: { code: "transport_error" }))
    post refresh_metadata_admin_snotel_station_path(@station)
    assert_response :see_other
    assert_match /transport_error/, flash[:alert]
    assert_equal before, @station.reload.attributes
  end

  test "all station management actions require Canyon authorization" do
    other = Admin::User.create!(username: "station-other", password: "a-long-test-password", role: :mural_admin)
    post admin_login_path, params: { username: other.username, password: "a-long-test-password" }
    get admin_snotel_stations_path
    assert_response :forbidden
    get new_admin_snotel_station_path
    assert_response :forbidden
    get admin_snotel_station_path(@station)
    assert_response :forbidden
    post preview_admin_snotel_stations_path, params: { station_triplet: "366:UT:SNTL" }
    assert_response :forbidden
    post admin_snotel_stations_path, params: { confirmation: "invalid" }
    assert_response :forbidden
    patch acquisition_admin_snotel_station_path(@station), params: { snotel_station_acquisition: { enabled: "1" } }
    assert_response :forbidden
    post acquire_admin_snotel_station_path(@station)
    assert_response :forbidden
    post refresh_metadata_admin_snotel_station_path(@station)
    assert_response :forbidden
    post associate_resort_admin_snotel_station_path(@station), params: { resort_id: 123 }
    assert_response :forbidden
    delete remove_resort_admin_snotel_station_path(@station, resort_id: 123)
    assert_response :forbidden
  end

  test "unauthorized admins cannot edit or change the description" do
    other = Admin::User.create!(username: "station-denied", password: "a-long-test-password", role: :mural_admin)
    post admin_login_path, params: { username: other.username, password: "a-long-test-password" }
    get edit_admin_snotel_station_path(@station)
    assert_response :forbidden
    patch admin_snotel_station_path(@station), params: { snotel_station: { location_description: "Changed" } }
    assert_response :forbidden
    assert_nil @station.reload.location_description
  end
end
