require "test_helper"

class SnotelAcquireStationTest < ActiveSupport::TestCase
  self.use_transactional_tests = false
  NOW = Time.utc(2026, 11, 22, 12, 34, 45)

  setup do
    travel_to NOW
    metadata = JSON.parse(file_fixture("snotel/brighton_station.json").read, decimal_class: BigDecimal).first
    @station = SnotelStation.create!(station_triplet: "366:UT:SNTL", metadata: metadata, data_timezone_offset_minutes: -480, metadata_verified_at: NOW)
    @body = JSON.parse(file_fixture("snotel/three_station_hourly.json").read, decimal_class: BigDecimal).first
    @body["data"].each { |series| series["values"] = series["values"].first(2) }
    @received_at = NOW + 20.seconds
    @response = ServiceResult.new(success: true, value: { body: [ @body ], fetched_at: @received_at })
    Nrcs::Awdb::Request.stubs(:call).returns(@response)
  end

  teardown do
    travel_back
    ids = SnotelObservation.where(snotel_station_id: @station.id).select(:id)
    SnotelObservationRevision.where(snotel_observation_id: ids).delete_all
    SnotelObservation.where(snotel_station_id: @station.id).delete_all
    SnotelStationAcquisition.where(snotel_station_id: @station.id).delete_all
    SnotelStation.where(id: @station.id).delete_all
  end

  def acquire
    Snotel::AcquireStation.call(station: SnotelStation.find(@station.id))
  end

  def failed_result(code)
    ServiceResult.new(success: false, value: { code: code })
  end

  test "requests the four verified series outside a transaction and persists provider receipt time" do
    Nrcs::Awdb::Request.expects(:call).with do |path:, params:|
      refute SnotelStation.connection_pool.with_connection(&:transaction_open?)
      assert_equal "data", path
      assert_equal "2026-11-21 04:34", params[:beginDate]
      assert_equal "2026-11-22 04:34", params[:endDate]
      assert_equal %w[PREC::1 SNWD::1 TOBS::1 WTEQ::1].sort, params[:elements].split(",").sort
      true
    end.returns(@response)
    result = acquire
    assert result.success?, result.value.inspect
    assert_equal "acquired", result.value[:code]
    assert_equal false, result.value[:coverage_complete]
    assert_equal 8, result.value[:persistence][:revisions_created]
    assert_equal [ @received_at ], SnotelObservationRevision.distinct.pluck(:received_at)
    state = @station.reload.snotel_station_acquisition
    refute state.enabled?
    assert_equal NOW, state.last_attempt_at
    assert_equal NOW, state.last_success_at
    assert_nil state.covered_through_at
    assert_nil state.covered_from_at
  end

  test "repeating the request is idempotent" do
    assert acquire.success?
    result = acquire
    assert result.success?
    assert_equal 8, result.value[:persistence][:unchanged]
    assert_equal 8, SnotelObservationRevision.count
  end

  test "partial response persists returned series and reports failure diagnostics without coverage" do
    @body["data"].first["error"] = "provider error"
    result = acquire
    assert result.failure?
    assert_equal "partial_response", result.value[:code]
    assert_equal "provider_error", result.value[:series].first[:status]
    assert_equal "provider error", result.value[:series].first[:error]
    assert_equal 6, SnotelObservationRevision.count
    state = @station.reload.snotel_station_acquisition
    assert_equal 1, state.consecutive_failures
    assert_equal "partial_response", state.last_error_code
    assert_nil state.last_success_at
    assert_nil state.covered_through_at
  end

  test "collaborator failures are reported and health recovers after success" do
    [ [ Nrcs::Awdb::VerifyStation, "verify_station" ], [ Nrcs::Awdb::BuildDataRequest, "build_request" ],
      [ Nrcs::Awdb::Request, "request" ], [ Nrcs::Awdb::ParseData, "parse" ], [ Snotel::PersistObservations, "persist" ] ].each do |collaborator, stage|
      Nrcs::Awdb::Request.unstub(:call) if collaborator == Nrcs::Awdb::Request
      collaborator.stub(:call, failed_result("example_error")) do
        result = acquire
        assert_equal "example_error", result.value[:code]
        assert_equal stage, result.value[:stage]
      end
      Nrcs::Awdb::Request.stubs(:call).returns(@response) if collaborator == Nrcs::Awdb::Request
    end
    state = @station.reload.snotel_station_acquisition
    assert_equal 5, state.consecutive_failures
    assert_equal "example_error", state.last_error_code
    assert acquire.success?
    state.reload
    assert_equal 0, state.consecutive_failures
    assert_nil state.last_error_code
    assert_nil state.last_error_at
    assert_equal NOW, state.last_success_at
  end

  test "a persistence failure rolls back partial writes and records failure health" do
    partial_write = ->(station:, **_options) {
      station.snotel_observations.create!(element_code: "SNWD", ordinal: 1, height_depth_key: "none",
        observed_at: NOW, duration: "HOURLY", period_ref: "END")
      failed_result("invalid_observation")
    }
    Snotel::PersistObservations.stub(:call, partial_write) do
      assert_equal "invalid_observation", acquire.value[:code]
    end
    assert_equal 0, SnotelObservation.count
    assert_equal "invalid_observation", @station.reload.snotel_station_acquisition.last_error_code
  end

  test "metadata changes during request are rejected before persistence" do
    Nrcs::Awdb::Request.unstub(:call)
    Nrcs::Awdb::Request.stub(:call, ->(**) {
      other = SnotelStation.find(@station.id)
      other.update!(metadata: other.metadata.merge("name" => "changed"))
      @response
    }) do
      result = acquire
      assert_equal "station_metadata_changed", result.value[:code]
      assert_equal 0, SnotelObservation.count
    end
  end

  test "missing and ambiguous station series fail before request" do
    metadata = @station.metadata.deep_dup
    metadata["stationElements"].reject! { |entry| entry["elementCode"] == "TOBS" }
    @station.update!(metadata: metadata)
    Nrcs::Awdb::Request.expects(:call).never
    assert_equal "invalid_station_series", acquire.value[:code]
  end

  test "mismatched stored offset fails verification without modifying metadata" do
    @station.update!(data_timezone_offset_minutes: -420)
    Nrcs::Awdb::Request.expects(:call).never
    result = acquire
    assert_equal "invalid_station_offset", result.value[:code]
    assert_equal "-8.0", @station.reload.metadata["dataTimeZone"]
  end

  test "missing station response preserves previously successful health and coverage" do
    assert acquire.success?
    state = @station.reload.snotel_station_acquisition
    state.update!(covered_from_at: NOW - 3.days, covered_through_at: NOW - 2.days)
    Nrcs::Awdb::Request.stubs(:call).returns(ServiceResult.new(success: true, value: { body: [], fetched_at: @received_at }))
    result = acquire
    assert_equal "partial_response", result.value[:code]
    assert_equal "missing_station", result.value[:station_status]
    state.reload
    assert_equal NOW, state.last_success_at
    assert_equal NOW - 3.days, state.covered_from_at
    assert_equal NOW - 2.days, state.covered_through_at
    assert_equal 8, SnotelObservationRevision.count
  end

  test "unexpected errors propagate and release the advisory lock" do
    Nrcs::Awdb::Request.unstub(:call)
    Nrcs::Awdb::Request.stub(:call, ->(**) { raise ArgumentError, "programming error" }) do
      error = assert_raises(ArgumentError) { acquire }
      assert_equal "programming error", error.message
    end
    Nrcs::Awdb::Request.stubs(:call).returns(@response)
    assert acquire.success?
  end

  test "enclosing transaction is refused before HTTP" do
    Nrcs::Awdb::Request.expects(:call).never
    SnotelStation.transaction do
      assert_equal "acquisition_transaction_open", acquire.value[:code]
    end
  end

  test "concurrent acquisition returns busy without another request" do
    entered, release = Queue.new, Queue.new
    requester = ->(**) { entered << true; release.pop; @response }
    worker = nil
    Nrcs::Awdb::Request.unstub(:call)
    Nrcs::Awdb::Request.stub(:call, requester) do
      worker = Thread.new { ActiveRecord::Base.connection_pool.with_connection { acquire } }
      Timeout.timeout(10) { entered.pop }
      assert_equal "acquisition_busy", acquire.value[:code]
      release << true
      assert Timeout.timeout(10) { worker.value }.success?
    end
    assert_equal 8, SnotelObservationRevision.count
  ensure
    release << true if release
    worker&.join(10)
  end
end
