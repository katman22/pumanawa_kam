# frozen_string_literal: true

require "test_helper"
require_relative "../../helpers/weather_monitoring_data"

class WeatherClaimAlertAcquisitionTest < ActiveSupport::TestCase
  include WeatherMonitoringData

  self.use_transactional_tests = false

  setup do
    @resort = pilot_resort
    @state = WeatherAlertAcquisition.create!(
      scope_key: WeatherAlertAcquisition::PILOT_SCOPE,
      enabled: true,
      query: {
        type: "point",
        latitude: @resort.latitude,
        longitude: @resort.longitude
      }
    )
  end

  teardown do
    WeatherAlertAcquisition.where(id: @state.id).delete_all
    Resort.where(id: @resort.id).delete_all
  end

  def claim(policy: {})
    WeatherMonitoring::ClaimAlertAcquisition.call(
      acquisition: @state,
      clock: -> { ANCHOR },
      policy: policy
    )
  end

  test "claim persists a lease and initial window and fences a second claimant" do
    result = claim

    assert result.success?, result.value.inspect

    value = result.value

    assert_equal "claimed", value[:disposition]
    assert_equal ANCHOR - 24.hours, value.dig(:window, :from)
    assert_equal ANCHOR, value.dig(:window, :through)
    refute value[:reclaimed]

    @state.reload

    assert_equal value[:token], @state.lease_token
    assert_equal value[:version], @state.lock_version
    assert_equal ANCHOR + 5.minutes, @state.lease_expires_at
    assert_equal ANCHOR - 24.hours, @state.initial_window_start_at

    second_claim = claim

    assert second_claim.failure?
    assert_equal "leased", second_claim.value[:code]
  end

  test "disabled acquisitions cannot be claimed" do
    @state.update!(enabled: false)
    before = @state.attributes

    result = claim

    assert result.failure?
    assert_equal "disabled", result.value[:code]
    assert_equal before, @state.reload.attributes
  end

  test "acquisitions that are not due cannot be claimed" do
    @state.update!(next_check_at: ANCHOR + 1.second)
    before = @state.attributes

    result = claim

    assert result.failure?
    assert_equal "not_due", result.value[:code]
    assert_equal before, @state.reload.attributes
  end

  test "expired lease can be reclaimed at its exact expiry" do
    old_token = SecureRandom.uuid

    @state.update!(
      lease_token: old_token,
      lease_expires_at: ANCHOR,
      initial_window_start_at: ANCHOR - 1.day
    )

    result = claim

    assert result.success?
    assert result.value[:reclaimed]
    refute_equal old_token, result.value[:token]
  end

  test "invalid acquisition policy fails without claiming" do
    result = claim(policy: { lease: 0 })

    assert result.failure?
    assert_equal "invalid_acquisition_policy", result.value[:code]
    assert_nil @state.reload.lease_token
  end

  test "enclosing transactions are rejected" do
    WeatherAlertAcquisition.transaction do
      result = claim

      assert result.failure?
      assert_equal "acquisition_transaction_open", result.value[:code]
    end

    assert_nil @state.reload.lease_token
  end
end