require "test_helper"
require_relative "../../helpers/weather_monitoring_data"

class WeatherScheduledAlertRunnerTest < ActiveSupport::TestCase
  include WeatherMonitoringData
  self.use_transactional_tests = false

  setup do
    travel_to ANCHOR
    @resort = pilot_resort
    @states = []
    HTTParty.stubs(:get).raises("Unexpected live NOAA request")
    Noaa::Alerts::Fetch.stubs(:call).returns(ServiceResult.new(success: true, value: { "features" => [] }))
  end

  teardown do
    WeatherAlertAcquisition.where(id: @states.map(&:id)).delete_all
    @resort.destroy!
    travel_back
  end

  def scope(**attributes)
    state = WeatherAlertAcquisition.create!({ scope_key: WeatherAlertAcquisition::PILOT_SCOPE, enabled: true,
      query: { type: "point", latitude: @resort.latitude, longitude: @resort.longitude } }.merge(attributes))
    @states << state
    state
  end

  def heartbeat
    WeatherMonitoring::ScheduledAlertRunner.call
  end

  def outcome(result)
    result.value.fetch(:outcomes).first.fetch(:value)
  end

  test "zero configured scopes is a successful no op" do
    Noaa::Alerts::Fetch.expects(:call).never
    result = heartbeat
    assert result.success?
    [ :configured_count, :inspected_count, :candidate_count, :invoked_count, :successful_count, :skipped_count, :failed_count ].each do |key|
      assert_equal 0, result.value[key]
    end
    assert_empty result.value[:outcomes]
  end

  test "disabled and future scopes are reported without HTTP" do
    scope(enabled: false)
    scope(
      scope_key: "future_region",
      next_check_at: ANCHOR + 1.hour
    )

    Noaa::Alerts::Fetch.expects(:call).never

    result = heartbeat

    assert result.success?
    assert_equal 2, result.value[:configured_count]
    assert_equal 2, result.value[:inspected_count]
    assert_equal 0, result.value[:candidate_count]
    assert_equal 2, result.value[:skipped_count]
    assert_equal 0, result.value[:failed_count]

    assert_equal %w[disabled not_due],
                 result.value[:outcomes].map { |row| row[:value][:code] }
  end

  test "scheduled recovery retains backoff priority and safe persisted metadata" do
    state = scope(
      next_check_at: ANCHOR + 1.hour,
      consecutive_failures: 2,
      last_error_code: "rate_limited",
      pending_evidence: { "private" => "receipt" }
    )

    Noaa::Alerts::Fetch.expects(:call).never

    result = heartbeat

    assert result.success?
    assert_equal "not_due", outcome(result)[:code]
    assert_equal 0, result.value[:candidate_count]
    assert_equal 1, result.value[:skipped_count]
    assert_equal 0, result.value[:failed_count]

    state.reload

    assert_equal ANCHOR + 1.hour, state.next_check_at
    assert_equal 2, state.consecutive_failures
    assert_equal "rate_limited", state.last_error_code
    assert_equal({ "private" => "receipt" }, state.pending_evidence)

    refute_includes result.to_h.to_json, "receipt"

    state.update!(pending_evidence: {})
    repeated = heartbeat

    assert repeated.success?
    assert_equal "not_due", outcome(repeated)[:code]
    assert_equal 1, repeated.value[:skipped_count]
    assert_equal({}, state.reload.pending_evidence)
  end

  test "active owner takes precedence over future scheduling" do
    state = scope(
      next_check_at: ANCHOR + 1.hour,
      lease_token: SecureRandom.uuid,
      lease_expires_at: ANCHOR + 5.minutes
    )

    Noaa::Alerts::Fetch.expects(:call).never

    result = heartbeat

    assert result.success?
    assert_equal "leased", outcome(result)[:code]
    assert_equal 1, result.value[:skipped_count]
    assert_equal 0, result.value[:successful_count]
    assert_equal 0, result.value[:failed_count]

    refute_includes result.to_h.to_json, state.lease_token
  end

  test "ordinary acquisition completes successfully and schedules next check" do
    state = scope
    result = heartbeat

    assert result.success?, result.value.inspect

    value = outcome(result)

    assert_equal "successful", value[:disposition]
    assert_equal ANCHOR + 10.minutes, value[:next_check_at]
    assert_equal ANCHOR, value[:covered_through_at]

    metadata = result.value[:outcomes].first[:metadata]
    assert_equal "noaa", metadata[:provider]
    assert_equal state.id, metadata[:acquisition_id]
    assert_equal state.scope_key, metadata[:scope_key]

    [:configured_count, :inspected_count, :candidate_count,
     :successful_count].each do |key|
      assert_equal 1, result.value[key]
    end

    assert_equal 0, result.value[:failed_count]
    assert_equal 0, result.value[:skipped_count]

    state.reload

    assert_equal ANCHOR, state.last_success_at
    assert_equal ANCHOR + 10.minutes, state.next_check_at
    assert_nil state.lease_token

    refute_includes result.to_h.to_json, '"token"'
  end

  test "expired lease with durable initial window is eligible for recovery" do
    scope(
      lease_token: SecureRandom.uuid,
      lease_expires_at: ANCHOR - 1.minute,
      initial_window_start_at: ANCHOR - 2.days,
      last_attempt_at: ANCHOR - 1.hour,
      consecutive_failures: 1
    )

    result = heartbeat

    assert result.success?, result.value.inspect
    assert_equal "successful", outcome(result)[:disposition]
    assert_equal true, outcome(result)[:reclaimed_lease]
    assert_equal "initial_window", outcome(result)[:coverage_status]
    assert_equal 1, result.value[:successful_count]
    assert_equal 0, result.value[:failed_count]
  end

  test "outage catch up uses the persisted watermark" do
    state = scope(
      covered_through_at: ANCHOR - 3.days,
      last_success_at: ANCHOR - 3.days
    )

    Noaa::Alerts::Fetch.expects(:call).once.with do |**options|
      options[:since] == ANCHOR - 3.days - 30.minutes &&
        options[:through] == ANCHOR
    end.returns(ServiceResult.new(
      success: true,
      value: { "features" => [] }
    ))

    result = heartbeat

    assert result.success?, result.value.inspect
    assert_equal "successful", outcome(result)[:disposition]
    assert_equal "bounded_window", outcome(result)[:coverage_status]
    assert_nil outcome(result)[:coverage_gap]
    assert_equal 1, result.value[:successful_count]
    assert_equal 0, result.value[:failed_count]
    assert_equal ANCHOR, state.reload.covered_through_at
  end

  test "provider failure is reported and does not advance coverage" do
    state = scope

    Noaa::Alerts::Fetch.expects(:call).once.returns(
      ServiceResult.new(
        success: false,
        value: { code: "rate_limited" }
      )
    )

    result = heartbeat
    assert result.failure?
    assert_equal "rate_limited", outcome(result)[:code]
    assert_equal 1, result.value[:candidate_count]
    assert_equal 1, result.value[:failed_count]
    assert_equal 0, result.value[:successful_count]
    assert_equal 0, result.value[:skipped_count]

    state.reload

    assert_equal "rate_limited", state.last_error_code
    assert_equal 1, state.consecutive_failures
    assert_nil state.covered_through_at
    assert_nil state.lease_token
  end

  test "overlapping heartbeat sees existing owner without another provider request" do
    scope
    Noaa::Alerts::Fetch.expects(:call).once.with do |**_options|
      nested = heartbeat
      assert nested.success?
      assert_equal "leased", outcome(nested)[:code]
      assert_equal 1, nested.value[:skipped_count]
      assert_equal 0, nested.value[:invoked_count]
      true
    end.returns(ServiceResult.new(success: true, value: { "features" => [] }))
    assert heartbeat.success?
  end

  test "lease ownership lost during acquisition results in failure" do
    state = scope

    Noaa::Alerts::Fetch.expects(:call).with do |**_options|
      state.reload.update!(lease_token: SecureRandom.uuid)
      true
    end.returns(ServiceResult.new(
      success: true,
      value: { "features" => [] }
    ))

    result = heartbeat

    assert result.failure?
    assert_equal "alert_acquisition_superseded", outcome(result)[:code]
    assert_equal 1, result.value[:failed_count]
    assert_equal 0, result.value[:skipped_count]
    assert_equal 0, result.value[:successful_count]
    assert_nil state.reload.covered_through_at
  end

  test "per scope programming failure retains previous outcomes and continues" do
    first = scope
    second = scope(scope_key: "second")
    third = scope(scope_key: "third", enabled: false)
    WeatherMonitoring::AcquireAlerts.expects(:call).with(acquisition: first).returns(ServiceResult.new(success: true,
      value: { disposition: "successful", decision: { disposition: "claimed" } }))
    WeatherMonitoring::AcquireAlerts.expects(:call).with(acquisition: second).raises(ArgumentError, "PRIVATE")
    WeatherMonitoring::AcquireAlerts.expects(:call)
                                    .with(acquisition: third)
                                    .returns(ServiceResult.new(
                                      success: false,
                                      value: { code: "disabled" }
                                    ))
    result = heartbeat
    assert result.failure?
    assert_equal 3, result.value[:inspected_count]
    assert_equal 1, result.value[:successful_count]
    assert_equal 1, result.value[:failed_count]
    assert_equal 1, result.value[:skipped_count]
    assert_equal [first.id, second.id, third.id],
                 result.value[:outcomes].map { |row| row[:metadata][:acquisition_id] }
    assert_equal "alert_scope_execution_error",
                 result.value[:outcomes][1][:value]

    assert_equal "ArgumentError",
                 result.value[:outcomes][1][:metadata][:error_class]
    refute_includes result.to_h.to_json, "PRIVATE"
  end

  test "enumeration failure is a runner error not a no op" do
    WeatherAlertAcquisition.expects(:order).raises(ActiveRecord::ConnectionNotEstablished)
    result = heartbeat
    assert result.failure?
    assert_equal "alert_scheduler_error", result.value[:code]
    assert_equal 0, result.value[:inspected_count]
    assert_empty result.value[:outcomes]
  end
end
