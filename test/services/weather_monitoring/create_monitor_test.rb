require "test_helper"

class WeatherCreateMonitorTest < ActiveSupport::TestCase
  setup do
    @resort = Resort.create!(resort_name: "Solitude test", slug: "solitude", latitude: 40.62, longitude: -111.59)
    HTTParty.stubs(:get).raises("Unexpected provider request")
  end

  test "creates a disabled NOAA monitor with model defaults and no acquisition records" do
    assert_no_difference [ "WeatherAlertAcquisition.count", "SnotelStationAcquisition.count", "WeatherForecastObservation.count" ] do
      result = WeatherMonitoring::CreateMonitor.call(resort: @resort)
      assert result.success?, result.value.inspect
      monitor = result.value.fetch(:monitor)
      assert monitor.persisted?
      assert_equal "noaa", monitor.provider
      refute monitor.enabled?
      assert_equal({}, monitor.mapping)
      assert_nil monitor.next_check_at
      assert_nil monitor.next_probe_at
      assert_equal 0, monitor.failure_count
    end
  end

  test "rejects invalid unsupported and duplicate resorts without changing existing records" do
    [ nil, "solitude", Resort.new(slug: "solitude") ].each do |resort|
      assert_equal "invalid_resort", WeatherMonitoring::CreateMonitor.call(resort: resort).value[:code]
    end
    unsupported = Resort.create!(resort_name: "Other", slug: "other", latitude: 40, longitude: -111)
    assert_equal "unsupported_resort", WeatherMonitoring::CreateMonitor.call(resort: unsupported).value[:code]
    original = ResortWeatherMonitor.create!(resort: @resort, enabled: true)
    assert_equal "monitor_already_exists", WeatherMonitoring::CreateMonitor.call(resort: @resort).value[:code]
    assert original.reload.enabled?
  end

  test "returns database uniqueness and persistence failures using hash contracts" do
    ResortWeatherMonitor.stub(:create!, ->(**) { raise ActiveRecord::RecordNotUnique, "duplicate" }) do
      assert_equal "monitor_already_exists", WeatherMonitoring::CreateMonitor.call(resort: @resort).value[:code]
    end
    ResortWeatherMonitor.stub(:create!, ->(**) { raise ActiveRecord::StatementInvalid, "database unavailable" }) do
      result = WeatherMonitoring::CreateMonitor.call(resort: @resort)
      assert_equal "monitor_persistence_error", result.value[:code]
      assert_equal "ActiveRecord::StatementInvalid", result.value[:error_class]
    end
  end

  test "returns model validation failures" do
    invalid = ResortWeatherMonitor.new(resort: @resort)
    invalid.errors.add(:provider, "is invalid")
    ResortWeatherMonitor.stub(:create!, ->(**) { raise ActiveRecord::RecordInvalid, invalid }) do
      result = WeatherMonitoring::CreateMonitor.call(resort: @resort)
      assert_equal "invalid_monitor", result.value[:code]
      assert result.value[:errors].key?(:provider)
    end
  end
end
