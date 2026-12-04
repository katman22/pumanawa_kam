require "test_helper"

class SnotelScheduledRunnerTest < ActiveSupport::TestCase
  self.use_transactional_tests = false
  NOW = Time.utc(2026, 12, 4, 12)

  setup do
    travel_to NOW
    @stations = []
    @metadata = JSON.parse(file_fixture("snotel/brighton_station.json").read, decimal_class: BigDecimal).first
  end

  teardown do
    travel_back
    station_ids = @stations.map(&:id)
    observation_ids = SnotelObservation.where(snotel_station_id: station_ids).select(:id)
    SnotelObservationRevision.where(snotel_observation_id: observation_ids).delete_all
    SnotelObservation.where(snotel_station_id: station_ids).delete_all
    SnotelStationAcquisition.where(snotel_station_id: station_ids).delete_all
    SnotelStation.where(id: station_ids).delete_all
  end

  def station(number, enabled: true, next_check_at: nil, cadence_seconds: nil)
    triplet = "#{number}:UT:SNTL"
    metadata = @metadata.merge("stationTriplet" => triplet, "stationId" => number.to_s)
    record = SnotelStation.create!(station_triplet: triplet, metadata: metadata, metadata_verified_at: NOW, data_timezone_offset_minutes: -480)
    @stations << record
    SnotelStationAcquisition.create!(snotel_station: record, enabled: enabled, next_check_at: next_check_at, cadence_seconds: cadence_seconds)
  end

  def success_result
    ServiceResult.new(success: true, value: { code: "acquired", coverage_complete: false })
  end

  test "enabled nil or elapsed schedules run, disabled and future schedules do not" do
    first = station(101)
    second = station(102, next_check_at: NOW - 1.minute, cadence_seconds: 7200)
    disabled = station(103, enabled: false)
    future = station(104, next_check_at: NOW + 1.hour)
    Snotel::AcquireStation.expects(:call).twice.returns(success_result)
    result = Snotel::ScheduledRunner.call
    assert result.success?, result.value.inspect
    assert_equal 2, result.value[:candidate_count]
    assert_equal 2, result.value[:invoked_count]
    assert_equal 2, result.value[:successful_count]
    assert_equal NOW + 1.hour, first.reload.next_check_at
    assert_equal NOW + 2.hours, second.reload.next_check_at
    assert_nil disabled.reload.next_check_at
    assert_equal NOW + 1.hour, future.reload.next_check_at
  end

  test "unverified enabled station is skipped" do
    acquisition = station(105)
    acquisition.snotel_station.update_columns(metadata_verified_at: nil)
    Snotel::AcquireStation.expects(:call).never
    result = Snotel::ScheduledRunner.call
    assert result.success?
    assert_equal "unverified_station", result.value[:outcomes].first[:code]
    assert_equal 1, result.value[:skipped_count]
    assert_nil acquisition.reload.next_check_at
  end

  test "failures schedule bounded retry and preserve acquisition health" do
    acquisition = station(106)
    acquisition.update!(consecutive_failures: 5, last_error_code: "prior")
    Snotel::AcquireStation.expects(:call).returns(ServiceResult.new(success: false, value: { code: "transport_error" }))
    result = Snotel::ScheduledRunner.call
    assert result.failure?
    assert_equal 1, result.value[:failed_count]
    assert_equal NOW + 2.hours, acquisition.reload.next_check_at
    assert_equal 5, acquisition.consecutive_failures
    assert_equal "prior", acquisition.last_error_code
  end

  test "provider retry after overrides shorter backoff" do
    acquisition = station(107)
    retry_at = NOW + 4.hours
    Snotel::AcquireStation.expects(:call).returns(ServiceResult.new(success: false, value: { code: "rate_limited", cause: { code: "rate_limited", retry_at: retry_at } }))
    result = Snotel::ScheduledRunner.call
    assert result.failure?
    assert_equal retry_at, acquisition.reload.next_check_at
  end

  test "real rate limited acquisition records health and uses provider retry after" do
    acquisition = station(116)
    retry_at = NOW + 3.hours
    Nrcs::Awdb::Request.expects(:call).returns(ServiceResult.new(success: false,
      value: { code: "rate_limited", retry_at: retry_at }))
    result = Snotel::ScheduledRunner.call
    assert result.failure?
    assert_equal "rate_limited", result.value[:outcomes].first[:code]
    acquisition.reload
    assert_equal 1, acquisition.consecutive_failures
    assert_equal "rate_limited", acquisition.last_error_code
    assert_equal retry_at, acquisition.next_check_at
  end

  test "the next cadence is measured after acquisition completes" do
    acquisition = station(117)
    Snotel::AcquireStation.stub(:call, ->(station:) { travel_to NOW + 3.minutes; success_result }) do
      assert Snotel::ScheduledRunner.call.success?
    end
    assert_equal NOW + 63.minutes, acquisition.reload.next_check_at
  end

  test "failed station and unexpected exception do not stop another station" do
    first = station(108)
    second = station(109)
    third = station(110)
    Snotel::AcquireStation.stub(:call, ->(station:) {
      raise ArgumentError, "unexpected problem" if station.id == first.snotel_station_id
      station.id == second.snotel_station_id ? ServiceResult.new(success: false, value: { code: "transport_error" }) : success_result
    }) do
      Rails.error.expects(:report).with(instance_of(ArgumentError), handled: true)
      result = Snotel::ScheduledRunner.call
      assert result.failure?
      assert_equal 2, result.value[:failed_count]
      assert_equal 1, result.value[:successful_count]
      assert_equal "ArgumentError", result.value[:outcomes].first.dig(:result, :error_class)
    end
    assert_equal NOW + 15.minutes, first.reload.next_check_at
    assert_equal NOW + 15.minutes, second.reload.next_check_at
    assert_equal NOW + 1.hour, third.reload.next_check_at
  end

  test "a concurrently changed schedule is not overwritten after acquisition" do
    acquisition = station(111)
    Snotel::AcquireStation.stub(:call, ->(station:) {
      SnotelStationAcquisition.find_by!(snotel_station: station).update!(next_check_at: NOW + 5.hours)
      success_result
    }) do
      assert Snotel::ScheduledRunner.call.success?
    end
    assert_equal NOW + 5.hours, acquisition.reload.next_check_at
  end

  test "a station rescheduled after candidate selection is rechecked under the lock" do
    acquisition = station(118)
    original_lock = Snotel::Helpers::StationLock.method(:with_lock)
    lock_after_reschedule = ->(station:, &block) {
      acquisition.update!(next_check_at: NOW + 1.hour)
      original_lock.call(station: station, &block)
    }
    Snotel::AcquireStation.expects(:call).never
    Snotel::Helpers::StationLock.stub(:with_lock, lock_after_reschedule) do
      result = Snotel::ScheduledRunner.call
      assert result.success?
      assert_equal "not_due", result.value[:outcomes].first[:code]
    end
    assert_equal NOW + 1.hour, acquisition.reload.next_check_at
  end

  test "overlapping runners and manual lock contention skip without changing health" do
    acquisition = station(112)
    entered, release = Queue.new, Queue.new
    thread = nil
    Snotel::AcquireStation.stub(:call, ->(station:) { entered << station.id; release.pop; success_result }) do
      thread = Thread.new { ActiveRecord::Base.connection_pool.with_connection { Snotel::ScheduledRunner.call } }
      Timeout.timeout(10) { entered.pop }
      other = Snotel::ScheduledRunner.call
      assert other.success?
      assert_equal "acquisition_busy", other.value[:outcomes].first[:code]
      assert_equal 0, other.value[:invoked_count]
      assert_nil acquisition.reload.next_check_at
      release << true
      assert Timeout.timeout(10) { thread.value }.success?
    end
    acquisition.reload
    assert_equal NOW + 1.hour, acquisition.next_check_at
    assert_equal 0, acquisition.consecutive_failures
  ensure
    release << true if release
    thread&.join(10)
  end

  test "manual acquisition cannot overlap a scheduled station request" do
    acquisition = station(114)
    body = JSON.parse(file_fixture("snotel/three_station_hourly.json").read, decimal_class: BigDecimal).first
    body["stationTriplet"] = "114:UT:SNTL"
    body["data"].each { |series| series["values"] = series["values"].first(1) }
    response = ServiceResult.new(success: true, value: { body: [ body ], fetched_at: NOW })
    entered, release = Queue.new, Queue.new
    thread = nil
    Nrcs::Awdb::Request.stub(:call, ->(**) { entered << true; release.pop; response }) do
      thread = Thread.new { ActiveRecord::Base.connection_pool.with_connection { Snotel::ScheduledRunner.call } }
      Timeout.timeout(10) { entered.pop }
      manual = Snotel::AcquireStation.call(station: SnotelStation.find(acquisition.snotel_station_id))
      assert_equal "acquisition_busy", manual.value[:code]
      release << true
      assert Timeout.timeout(10) { thread.value }.success?
    end
    assert_equal 0, acquisition.reload.consecutive_failures
  ensure
    release << true if release
    thread&.join(10)
  end

  test "an enclosing transaction returns failure without acquisition" do
    station(115)
    Snotel::AcquireStation.expects(:call).never
    SnotelStation.transaction do
      result = Snotel::ScheduledRunner.call
      assert result.failure?
      assert_equal "acquisition_transaction_open", result.value[:outcomes].first[:code]
    end
  end

  test "real acquisition is called under reentrant station lock" do
    acquisition = station(113)
    body = JSON.parse(file_fixture("snotel/three_station_hourly.json").read, decimal_class: BigDecimal).first
    body["stationTriplet"] = "113:UT:SNTL"
    body["data"].each { |series| series["values"] = series["values"].first(1) }
    Nrcs::Awdb::Request.expects(:call).returns(ServiceResult.new(success: true, value: { body: [ body ], fetched_at: NOW }))
    result = Snotel::ScheduledRunner.call
    assert result.success?, result.value.inspect
    assert_equal 4, SnotelObservation.where(snotel_station_id: acquisition.snotel_station_id).count
    assert_equal NOW + 1.hour, acquisition.reload.next_check_at
    assert_nil acquisition.covered_through_at
  end
end
