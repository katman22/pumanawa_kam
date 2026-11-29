require "test_helper"

class NrcsAwdbProviderServicesTest < ActiveSupport::TestCase
  setup do
    @metadata = JSON.parse(file_fixture("snotel/brighton_station.json").read, decimal_class: BigDecimal).first
    @station = Nrcs::Awdb::VerifyStation.call(metadata: @metadata, triplet: "366:UT:SNTL").value
    @series = %w[PREC SNWD TOBS WTEQ].map { |code| { element_code: code, ordinal: 1, height_depth: nil } }
    @body = JSON.parse(file_fixture("snotel/three_station_hourly.json").read, decimal_class: BigDecimal)
    HTTParty.stubs(:get).raises("Unexpected live AWDB request")
  end

  test "station verification uses exact provider identity and fixed offset" do
    assert_equal(-480, @station[:offset_minutes])
    assert_equal 145, @station[:metadata]["stationElements"].size
    assert Nrcs::Awdb::VerifyStation.call(metadata: @metadata, triplet: "766:UT:SNTL").failure?
    assert Nrcs::Awdb::VerifyStation.call(metadata: @metadata.merge("dataTimeZone" => nil), triplet: "366:UT:SNTL").failure?
  end

  test "transport is restricted to AWDB paths and handles array JSON and errors" do
    assert Nrcs::Awdb::Request.call(path: "https://evil.example", params: {}).failure?
    response = mock(code: 200, body: '[{"value":1.25}]', headers: {})
    HTTParty.expects(:get).with do |url, options|
      assert_equal "https://wcc.sc.egov.usda.gov/awdbRestApi/services/v1/data", url
      assert_equal false, options[:follow_redirects]
      true
    end.returns(response)
    result = Nrcs::Awdb::Request.call(path: "data")
    assert_equal BigDecimal("1.25"), result.value[:body][0]["value"]
    HTTParty.expects(:get).returns(mock(code: 429, headers: { "Retry-After" => "120" }))
    assert_equal "rate_limited", Nrcs::Awdb::Request.call(path: "data").value[:code]
    HTTParty.expects(:get).returns(mock(code: 200, body: "{}", headers: {}))
    assert_equal "invalid_payload", Nrcs::Awdb::Request.call(path: "data").value[:code]
  end

  test "transport retries transient errors and rejects malformed JSON" do
    Nrcs::Awdb::Request.any_instance.stubs(:sleep)
    HTTParty.expects(:get).twice.returns(mock(code: 503, headers: {}), mock(code: 200, headers: {}, body: "[]"))
    assert Nrcs::Awdb::Request.call(path: "data").success?
    HTTParty.expects(:get).returns(mock(code: 200, headers: {}, body: "{"))
    assert_equal "malformed_json", Nrcs::Awdb::Request.call(path: "data").value[:code]
  end

  test "discovery reports absent stations rather than verifying them" do
    Nrcs::Awdb::Request.expects(:call).returns(ServiceResult.new(success: true, value: { body: [ @metadata ], fetched_at: Time.current }))
    result = Nrcs::Awdb::DiscoverStations.call(triplets: [ "366:UT:SNTL", "766:UT:SNTL" ])
    assert result.success?
    assert_equal [ "766:UT:SNTL" ], result.value[:missing_triplets]
    assert Nrcs::Awdb::DiscoverStations.call(triplets: [ "*:UT:SNTL" ]).failure?
  end

  test "request construction explicitly selects series and bounded source window" do
    result = Nrcs::Awdb::BuildDataRequest.call(triplets: [ "366:UT:SNTL", "766:UT:SNTL" ], series: @series,
      begin_date: "2026-11-21 15:00", end_date: "2026-11-28 15:00")
    assert result.success?
    assert_equal "PREC::1,SNWD::1,TOBS::1,WTEQ::1", result.value[:elements]
    assert_equal "HOURLY", result.value[:duration]
    assert_equal true, result.value[:returnFlags]
    assert Nrcs::Awdb::BuildDataRequest.call(triplets: [ "366:UT:SNTL" ], series: @series,
      begin_date: "2026-02-30 12:00", end_date: "2026-03-01 12:00").failure?
  end

  test "captured multi-station observations normalize independently with no coverage claim" do
    # Snowbird and Mill-D offsets are synthetic test metadata, not provider verification.
    stations = [ @station ] + %w[766:UT:SNTL 628:UT:SNTL].map do |triplet|
      Nrcs::Awdb::VerifyStation.call(metadata: @metadata.merge("stationTriplet" => triplet, "stationId" => triplet.split(":").first), triplet: triplet).value
    end
    result = Nrcs::Awdb::ParseData.call(body: @body, stations: stations, series: @series)
    assert result.success?, result.value.inspect
    assert_equal false, result.value[:coverage_complete]
    assert_equal 3, result.value[:stations].size
    assert_equal 2028, result.value[:stations].sum { |station| station[:series].sum { |series| series[:observations].size } }
    brighton = result.value[:stations].first[:series].first[:observations].first
    assert_equal Time.utc(2026, 11, 21, 23), brighton[:observed_at]
    assert_equal BigDecimal("13.6"), brighton[:source_value]
    assert_equal BigDecimal("345.44"), brighton[:canonical_value]
    assert_equal "validated_raw", brighton[:quality]
    assert brighton[:reportable]
    assert_equal 2, result.value[:stations][1][:series].first[:observations].first[:source_precision]
  end

  test "partial results preserve independent series outcomes" do
    body = [ @body.first.deep_dup ]
    body.first["data"].first["error"] = "synthetic provider error"
    body.first["data"].pop
    stations = [ @station, @station.merge(station_triplet: "missing") ]
    result = Nrcs::Awdb::ParseData.call(body: body, stations: stations, series: @series)
    assert_equal "partial", result.value[:stations][0][:status]
    assert_equal %w[provider_error returned returned missing_series], result.value[:stations][0][:series].map { |s| s[:status] }
    assert_equal "missing_station", result.value[:stations][1][:status]
  end

  test "synthetic null missing zero and flags preserve distinct states" do
    element = @body.first["data"].first["stationElement"]
    sample = { "date" => "2026-07-01 12:00", "value" => 0, "qcFlag" => "E", "qaFlag" => "P" }
    normalized = ->(value) { Nrcs::Awdb::NormalizeObservation.call(station: @station, element: element, value: value, period_ref: "END").value }
    zero = normalized.call(sample)
    assert_equal Time.utc(2026, 7, 1, 20), zero[:observed_at]
    assert_equal BigDecimal("0"), zero[:canonical_value]
    assert_equal "edited_provisional", zero[:quality]
    assert zero[:reportable]
    assert_equal "null", normalized.call(sample.merge("value" => nil))[:value_status]
    assert_equal "missing_field", normalized.call(sample.except("value"))[:value_status]
    refute normalized.call(sample.merge("qcFlag" => "S"))[:reportable]
    refute normalized.call(sample.merge("qaFlag" => "unknown"))[:reportable]
    refute Nrcs::Awdb::NormalizeObservation.call(station: @station, element: element, value: sample.merge("date" => "2026-02-30 12:00"), period_ref: "END").success?
  end

  test "temperature and unsupported units retain evidence without false reportability" do
    element = @body.first["data"].find { |block| block["stationElement"]["elementCode"] == "TOBS" }["stationElement"]
    value = { "date" => "2026-11-21 15:00", "value" => BigDecimal("32.0"), "qcFlag" => "V", "qaFlag" => "P" }
    result = Nrcs::Awdb::NormalizeObservation.call(station: @station, element: element, value: value, period_ref: "END").value
    assert_equal BigDecimal("0"), result[:canonical_value]
    assert_equal "validated_provisional", result[:quality]
    assert result[:reportable]
    exact = Nrcs::Awdb::NormalizeObservation.call(station: @station, element: element, value: value.merge("value" => 33), period_ref: "END").value
    assert_equal Rational(5, 9), exact[:canonical_value]
    result = Nrcs::Awdb::NormalizeObservation.call(station: @station, element: element.merge("originalUnitCode" => "other"), value: value, period_ref: "END").value
    assert_nil result[:canonical_value]
    refute result[:reportable]
    assert_equal BigDecimal("32"), result[:source_value]
  end
end
