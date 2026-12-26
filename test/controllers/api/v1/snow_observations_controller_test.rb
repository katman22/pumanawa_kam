require "test_helper"

class Api::V1::SnowObservationsControllerTest < ActionDispatch::IntegrationTest
  NOW = Time.utc(2026, 12, 26, 18)

  setup do
    travel_to NOW
    @user = User.create!(role: "user", status: "active")
    @snapshot = @user.entitlement_snapshots.create!(active: true, tier: "standard", version: 2, features: [], source: {})
    @resort = Resort.create!(resort_name: "Example", slug: "example", latitude: 40, longitude: -111)
    @station = station(101)
    HTTParty.stubs(:get).raises("unexpected provider request")
    Nrcs::Awdb::Request.expects(:call).never
    Snotel::AcquireStation.expects(:call).never
    Snotel::ScheduledRunner.expects(:call).never
  end

  teardown { travel_back }

  def station(number)
    record = SnotelStation.create!(station_triplet: "#{number}:UT:SNTL", name: "Station #{number}", elevation_feet: 9000)
    ResortSnotelStation.create!(resort: @resort, snotel_station: record)
    record
  end

  def observation(station: @station, element: "SNWD", at: NOW, value: 0, ordinal: 1, reportable: true, status: "present")
    observation = station.snotel_observations.create!(element_code: element, ordinal: ordinal, height_depth_key: "none",
      observed_at: at, duration: "HOURLY", period_ref: "END")
    revise(observation, value: value, reportable: reportable, status: status)
    observation
  end

  def revise(observation, value:, reportable: true, status: "present")
    mm = value.nil? ? nil : value.to_r * Rational(127, 5)
    observation.revisions.create!(sequence: observation.revisions.count + 1, provider_evidence: "{}", evidence_digest: "digest",
      source_timestamp: "2026-12-26 10:00", source_offset_minutes: -480, value_status: status,
      quality: reportable ? "validated_raw" : "suspect", reportable: reportable,
      canonical_numerator: mm&.numerator, canonical_denominator: mm&.denominator, canonical_unit: mm && "mm",
      normalization_version: 1, received_at: NOW)
  end

  def headers(user = @user)
    { "Authorization" => "Bearer #{JwtToken.issue({ user_id: user.id })}" }
  end

  def fetch(user: @user, slug: @resort.slug)
    get "/api/v1/resorts/#{slug}/snow_observations", headers: headers(user)
    response.parsed_body
  end

  test "only standard pro and premium receive station observations without home selection" do
    observation(value: 0)
    @snapshot.update!(active: false, tier: "free")
    assert_equal "standard_subscription_required", fetch["error"]
    assert_response :forbidden
    %w[standard pro premium].each do |tier|
      @snapshot.update!(active: true, tier: tier)
      body = fetch
      assert_response :success
      assert_equal "private, no-store", response.headers["Cache-Control"]
      assert_equal 1, body["schema_version"]
      assert_equal 0.0, body.dig("stations", 0, "snow_depth_series", 0, "latest", "value")
      assert_equal "NRCS SNOTEL", body.dig("stations", 0, "source")
    end
  end

  test "free access does not query observations" do
    @snapshot.update!(active: false, tier: "free")
    Snotel::MobileSummary.expects(:call).never
    fetch
    assert_response :forbidden
  end

  test "an inactive paid entitlement does not grant station access" do
    @snapshot.update!(active: false, tier: "standard")
    Snotel::MobileSummary.expects(:call).never
    fetch
    assert_response :forbidden
  end

  test "active standard override on a free snapshot grants access and expiry removes it" do
    @snapshot.update!(active: false, tier: "free")
    override = @user.entitlement_overrides.create!(entitlement: "standard", starts_at: NOW - 1.hour, ends_at: NOW + 1.hour)
    fetch
    assert_response :success
    override.update!(ends_at: NOW)
    fetch
    assert_response :forbidden
  end

  test "entitlement resolver failure does not expose observations" do
    Entitlements::Resolver.stubs(:call).returns(ServiceResult.new(success: false, value: { private: "private diagnostic" }))
    Snotel::MobileSummary.expects(:call).never
    assert_equal "entitlements_unavailable", fetch["error"]
    assert_response :service_unavailable
    refute_includes response.body, "private diagnostic"
  end

  test "authentication, inactive accounts and missing resorts" do
    get "/api/v1/resorts/example/snow_observations"
    assert_response :unauthorized
    get "/api/v1/resorts/example/snow_observations", headers: { "Authorization" => "Bearer invalid" }
    assert_response :unauthorized
    @user.update!(status: "disabled")
    fetch
    assert_response :unauthorized
    @user.update!(status: "active", deleted_at: NOW)
    fetch
    assert_response :unauthorized
    @user.update!(deleted_at: nil)
    fetch(slug: "missing")
    assert_response :not_found
  end

  test "empty resort, multiple stations and independently timed water equivalent" do
    empty = Resort.create!(resort_name: "Empty", slug: "empty", latitude: 40, longitude: -111)
    assert_empty fetch(slug: empty.slug)["stations"]
    second = station(102)
    observation(value: 42)
    observation(element: "WTEQ", at: NOW - 2.hours, value: 8)
    observation(station: second, value: 12)
    rows = fetch["stations"]
    assert_equal [ "101:UT:SNTL", "102:UT:SNTL" ], rows.map { |row| row["triplet"] }
    assert_equal 42.0, rows[0].dig("snow_depth_series", 0, "latest", "value")
    water = rows[0].dig("snow_water_equivalent_series", 0, "latest")
    assert_equal 8.0, water["value"]
    assert_equal (NOW - 2.hours).iso8601(3), Time.iso8601(water["observed_at"]).utc.iso8601(3)
  end

  test "station location description is returned when present and null when absent" do
    @station.update!(location_description: "Near the upper lift")
    station(102)

    body = fetch
    assert_response :success
    assert_equal 1, body["schema_version"]
    assert_equal "Near the upper lift", body.dig("stations", 0, "location_description")
    assert body.dig("stations", 1).key?("location_description")
    assert_nil body.dig("stations", 1, "location_description")
  end

  test "exact 24 hour differences preserve positive negative and zero; missing is null" do
    [ [ 1, 42, 40 ], [ 2, 38, 40 ], [ 3, 40, 40 ] ].each do |ordinal, current, old|
      observation(ordinal: ordinal, at: NOW, value: current)
      observation(ordinal: ordinal, at: NOW - 24.hours, value: old)
    end
    observation(ordinal: 4, value: 7)
    series = fetch.dig("stations", 0, "snow_depth_series")
    assert_equal [ 2.0, -2.0, 0.0, nil ], series.map { |row| row["change_24h"]&.fetch("value") }
    assert_equal [ 1, 2, 3, 4 ], series.map { |row| row.dig("series", "ordinal") }
  end

  test "exact 12 hour differences preserve sign, zero, units and measurement times" do
    [ [ 1, 42, 40 ], [ 2, 38, 40 ], [ 3, 40, 40 ] ].each do |ordinal, current, old|
      observation(ordinal: ordinal, at: NOW, value: current)
      observation(ordinal: ordinal, at: NOW - 12.hours, value: old)
    end
    observation(ordinal: 4, value: 7)
    observation(ordinal: 1, at: NOW - 24.hours, value: 39)
    observation(element: "WTEQ", value: 5)

    body = fetch
    assert_response :success
    assert_equal 1, body["schema_version"]
    series = body.dig("stations", 0, "snow_depth_series")
    assert_equal [ 2.0, -2.0, 0.0, nil ], series.map { |row| row["change_12h"]&.fetch("value") }
    assert_equal "in", series[0].dig("change_12h", "unit")
    assert_equal NOW - 12.hours, Time.iso8601(series[0].dig("change_12h", "from_at"))
    assert_equal NOW, Time.iso8601(series[0].dig("change_12h", "to_at"))
    assert_equal 3.0, series[0].dig("change_24h", "value")
    refute body.dig("stations", 0, "snow_water_equivalent_series", 0).key?("change_12h")
  end

  test "12 hour baseline must be exact, reportable and belong to the same sensor series" do
    observation(ordinal: 1, at: NOW, value: 40)
    baseline = observation(ordinal: 1, at: NOW - 12.hours, value: 38)
    revise(baseline, value: 38, reportable: false)
    observation(ordinal: 2, at: NOW, value: 40)
    observation(ordinal: 2, at: NOW - 12.hours + 1.minute, value: 38)
    observation(ordinal: 3, at: NOW, value: 40)
    observation(ordinal: 4, at: NOW - 12.hours, value: 38)

    rows = fetch.dig("stations", 0, "snow_depth_series")
    assert_nil rows[0]["change_12h"]
    assert_nil rows[1]["change_12h"]
    assert_nil rows[2]["change_12h"]
  end

  test "latest unreportable revision is not replaced by history or a depth change" do
    current = observation(value: 40)
    revise(current, value: nil, reportable: false, status: "null")
    observation(at: NOW - 1.hour, value: 39)
    observation(at: NOW - 12.hours, value: 37)
    observation(at: NOW - 24.hours, value: 35)
    reading = fetch.dig("stations", 0, "snow_depth_series", 0)
    assert_equal "current_unreportable", reading["status"]
    assert_nil reading.dig("latest", "value")
    assert_equal "null", reading.dig("latest", "value_status")
    assert_equal 39.0, reading.dig("last_reportable", "value")
    assert_nil reading["change_24h"]
    assert_nil reading["change_12h"]
  end

  test "non-reportable exact baseline is not used and water series has independent current status" do
    observation(value: 40)
    observation(at: NOW - 24.hours, value: 39, reportable: false)
    observation(element: "WTEQ", at: NOW - 2.hours, value: 5)
    observation(element: "WTEQ", at: NOW - 1.hour, value: nil, reportable: false, status: "missing_field")
    station = fetch.dig("stations", 0)
    assert_nil station.dig("snow_depth_series", 0, "change_24h")
    water = station.dig("snow_water_equivalent_series", 0)
    assert_equal "current_unreportable", water["status"]
    assert_nil water.dig("latest", "value")
    assert_equal "missing_field", water.dig("latest", "value_status")
    assert_equal 5.0, water.dig("last_reportable", "value")
  end

  test "database errors return an unavailable response without internal details" do
    Snotel::MobileSummary.stubs(:call).raises(ActiveRecord::StatementInvalid, "private diagnostic")
    assert_equal "observations_unavailable", fetch["error"]
    assert_response :service_unavailable
    refute_includes response.body, "private diagnostic"
  end

  test "query count is bounded as stations and series grow" do
    observation(value: 1)
    count_queries = lambda do
      count = 0
      callback = ->(_name, _start, _finish, _id, payload) { count += 1 if payload[:sql].match?(/\b(?:snotel_|resort_snotel)/i) && !payload[:cached] }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { fetch }
      count
    end
    initial = count_queries.call
    3.times do |i|
      other = station(110 + i)
      3.times { |n| observation(station: other, ordinal: n + 1, value: n) }
    end
    assert_equal initial, count_queries.call
    assert_operator initial, :<=, 2
  end
end
