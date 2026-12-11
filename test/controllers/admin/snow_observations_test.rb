require "test_helper"

class AdminSnowObservationsTest < ActionDispatch::IntegrationTest
  NOW = Time.utc(2026, 12, 4, 12)

  setup do
    travel_to NOW
    Admin::SessionsController::LOGIN_ATTEMPTS.clear
    @admin = Admin::User.create!(username: "snow-admin", password: "a-long-test-password", role: :canyon_admin)
    @resort = Resort.create!(resort_name: "Snow resort", slug: "snow-resort", latitude: 40, longitude: -111)
    post admin_login_path, params: { username: @admin.username, password: "a-long-test-password" }
  end

  teardown { travel_back }

  def station(number)
    snotel = SnotelStation.create!(station_triplet: "#{number}:UT:SNTL", name: "Station #{number}", elevation_feet: 9000)
    ResortSnotelStation.create!(resort: @resort, snotel_station: snotel)
    snotel
  end

  def observation(station, at:, inches:, ordinal: 1, reportable: true)
    item = station.snotel_observations.create!(element_code: "SNWD", ordinal: ordinal, height_depth_key: "none", observed_at: at, duration: "HOURLY", period_ref: "END")
    millimeters = inches.to_r * Rational(127, 5)
    item.revisions.create!(sequence: 1, provider_evidence: "{}", evidence_digest: "digest", source_timestamp: "2026-12-04 04:00",
      source_offset_minutes: -480, value_status: "present", quality: reportable ? "validated_raw" : "suspect", reportable: reportable,
      canonical_numerator: millimeters.numerator, canonical_denominator: millimeters.denominator, canonical_unit: "mm", normalization_version: 1, received_at: NOW)
    item
  end

  def snow_path(**params)
    admin_weather_monitoring_resort_path(@resort, tab: "snow_observations", **params)
  end

  test "empty association and empty station render gracefully" do
    get snow_path
    assert_response :success
    assert_select "nav.weather-tabs a[aria-current='page']", "Snow Observations"
    assert_select ".weather-tab-content", text: /No SNOTEL station is associated/
    station(366)
    get snow_path
    assert_response :success
    assert_select ".weather-tab-content", text: /No hourly snow depth observations/
    assert_select ".weather-tab-content", text: /No acquisition record is configured/
  end

  test "summary and acquisition health are separate and recent observations are displayed" do
    snotel = station(366)
    SnotelStationAcquisition.create!(snotel_station: snotel, last_attempt_at: NOW, last_success_at: NOW - 1.hour,
      next_check_at: NOW + 1.hour, consecutive_failures: 2, last_error_code: "transport_error")
    observation(snotel, at: NOW, inches: 40)
    observation(snotel, at: NOW - 12.hours, inches: 39)
    observation(snotel, at: NOW - 24.hours, inches: 42)
    observation(snotel, at: NOW - 48.hours, inches: 40)
    get snow_path
    assert_response :success
    assert_select "#snow-depth-heading"
    assert_select ".weather-tab-content", text: /Current observed snow depth.*40″/m
    assert_select ".weather-tab-content", text: /12-hour snow depth change.*\+1″/m
    assert_select ".weather-tab-content", text: /24-hour snow depth change.*-2″/m
    assert_select ".weather-tab-content", text: /48-hour snow depth change.*0″/m
    assert_select "table tbody tr", count: 4
    assert_select ".weather-tab-content", text: /transport_error/
    assert_select ".weather-tab-content", text: /separate from observation freshness/
  end

  test "newest non-reportable observation is never presented as current" do
    snotel = station(366)
    observation(snotel, at: NOW, inches: 40, reportable: false)
    observation(snotel, at: NOW - 1.hour, inches: 39)
    get snow_path
    assert_response :success
    assert_select ".weather-notice", text: /newest observation is not reportable/
    assert_select ".weather-tab-content", text: /Current observed snow depth.*Unavailable/m
    assert_select ".weather-tab-content", text: /Last reportable observation.*39″/m
  end

  test "multiple stations and sensor series require an explicit choice" do
    first = station(366)
    second = station(367)
    first_series = observation(first, at: NOW, inches: 40)
    other_series = observation(first, at: NOW, inches: 50, ordinal: 2)
    observation(second, at: NOW, inches: 99)
    get snow_path
    assert_select ".weather-tab-content", text: /Choose a station/
    get snow_path(station_id: first.id)
    assert_select ".weather-tab-content", text: /Choose a sensor series/
    get snow_path(station_id: first.id, series_id: first_series.id)
    assert_response :success
    assert_select ".weather-tab-content", text: /Current observed snow depth.*40″/m
    assert_select ".weather-tab-content", text: /Ordinal 2/
    get snow_path(station_id: first.id, series_id: other_series.id)
    assert_select ".weather-tab-content", text: /Current observed snow depth.*50″/m
    get snow_path(station_id: second.id, series_id: first_series.id)
    assert_response :not_found
  end

  test "recent observations do not cause per-row revision queries" do
    snotel = station(366)
    observation(snotel, at: NOW, inches: 40)
    count_queries = lambda do
      queries = []
      listener = ->(_name, _start, _finish, _id, payload) { queries << payload[:sql] if payload[:sql].start_with?("SELECT") && payload[:name] != "SCHEMA" }
      ActiveSupport::Notifications.subscribed(listener, "sql.active_record") { get snow_path }
      assert_response :success
      queries.size
    end
    first_count = count_queries.call
    10.times { |index| observation(snotel, at: NOW - (index + 1).hours, inches: 40) }
    assert_equal first_count, count_queries.call
  end

  test "requires Canyon authorization" do
    other = Admin::User.create!(username: "snow-denied", password: "a-long-test-password", role: :mural_admin)
    post admin_login_path, params: { username: other.username, password: "a-long-test-password" }
    get snow_path
    assert_response :forbidden
  end
  test "location and map link use station coordinates and accumulation preserves signed history" do
    snotel = station(366)
    snotel.update!(latitude: BigDecimal("40.5986"), longitude: BigDecimal("-111.5845"), location_description: "Near the lift")
    observation(snotel, at: NOW, inches: 40)
    observation(snotel, at: NOW - 12.hours, inches: 34)
    observation(snotel, at: NOW - 24.hours, inches: 44)
    observation(snotel, at: NOW - 48.hours, inches: 40)
    get snow_path
    assert_response :success
    assert_select ".weather-tab-content", text: /Near the lift/
    assert_select ".weather-tab-content", text: /9,000 ft/
    assert_select "a[target='_blank'][rel='noopener noreferrer'][href=?]", "https://www.google.com/maps/search/?api=1&query=40.5986,-111.5845"
    assert_select ".weather-tab-content", text: /12-hour net snow accumulation.*6″/m
    assert_select ".weather-tab-content", text: /24-hour net snow accumulation.*0″/m
    assert_select ".weather-tab-content", text: /48-hour net snow accumulation.*0″/m
    assert_select "details", text: /24-hour snow depth change.*-4″/m
    assert_select "a[href=?]", edit_admin_snotel_station_path(snotel, resort_id: @resort.id, locale: :en)
  end

  test "unavailable accumulation stays unavailable and map is omitted without coordinates" do
    snotel = station(366)
    observation(snotel, at: NOW, inches: 40)
    get snow_path
    assert_select ".weather-tab-content", text: /12-hour net snow accumulation.*Unavailable/m
    assert_select "a[target='_blank']", count: 0
  end
end
