require "test_helper"

class AdminWeatherMonitorCreationTest < ActionDispatch::IntegrationTest
  setup do
    Admin::SessionsController::LOGIN_ATTEMPTS.clear
    @admin = Admin::User.create!(username: "monitor-creator", password: "a-long-test-password", role: :canyon_admin)
    @resorts = %w[brighton solitude alta snowbird].map.with_index do |slug, index|
      Resort.create!(slug: slug, resort_name: "#{slug.capitalize} fixture", latitude: 40.5 + index * 0.01, longitude: -111.5)
    end
    @other = Resort.create!(slug: "unapproved", resort_name: "Unapproved", latitude: 40, longitude: -111)
    post admin_login_path, params: { username: @admin.username, password: "a-long-test-password" }
  end

  test "creation form offers only eligible resorts without monitors and creates disabled monitor" do
    ResortWeatherMonitor.create!(resort: @resorts.first)
    HTTParty.expects(:get).never
    get admin_weather_monitoring_new_path
    assert_response :success
    assert_select "select[name='resort_id'] option[value=?]", @resorts.first.id.to_s, count: 0
    @resorts.drop(1).each { |resort| assert_select "select option[value=?]", resort.id.to_s, count: 1 }
    assert_select "select option[value=?]", @other.id.to_s, count: 0
    assert_select ".weather-facts", text: /NOAA.*Disabled.*Automatic/m
    assert_no_difference [ "WeatherAlertAcquisition.count", "SnotelStationAcquisition.count" ] do
      post admin_weather_monitoring_path, params: { resort_id: @resorts[1].id }
    end
    assert_response :see_other
    monitor = ResortWeatherMonitor.find_by!(resort: @resorts[1])
    refute monitor.enabled?
    assert_redirected_to admin_weather_monitoring_resort_path(@resorts[1], locale: :en)
  end

  test "duplicates and unapproved submissions fail without changing monitors" do
    existing = ResortWeatherMonitor.create!(resort: @resorts[2])
    [ @resorts[2], @other ].each do |resort|
      assert_no_difference "ResortWeatherMonitor.count" do
        post admin_weather_monitoring_path, params: { resort_id: resort.id }
      end
      assert_response :unprocessable_entity
    end
    refute existing.reload.enabled?
  end

  test "approved controls enable disable and delegate manual work" do
    resort = @resorts[3]
    monitor = ResortWeatherMonitor.create!(resort: resort)
    patch enable_admin_weather_monitoring_resort_path(resort)
    assert_response :see_other
    assert monitor.reload.enabled?
    [ [ :probe, true ], [ :evaluate, false ] ].each do |action, probe|
      WeatherMonitoring::RunEvaluation.expects(:call).with(resort: resort, persist: true, probe: probe).returns(ServiceResult.new(success: true, value: {}))
      post public_send("#{action}_admin_weather_monitoring_resort_path", resort)
      assert_response :see_other
    end
    %w[overview evidence decisions alerts snow_observations].each do |tab|
      get admin_weather_monitoring_resort_path(resort, tab: tab)
      assert_response :success
    end
    get admin_weather_monitoring_resort_path(resort, tab: "alerts")
    assert_select ".weather-notice", text: /Historical point-alert coverage.*not been verified/
    patch disable_admin_weather_monitoring_resort_path(resort)
    refute monitor.reload.enabled?
  end

  test "associated SNOTEL stations remain visible from a newly created monitor" do
    resort = @resorts[1]
    station = SnotelStation.create!(station_triplet: "366:UT:SNTL", name: "Shared SNOTEL")
    ResortSnotelStation.create!(resort: resort, snotel_station: station)
    post admin_weather_monitoring_path, params: { resort_id: resort.id }
    assert_response :see_other
    get admin_weather_monitoring_resort_path(resort, tab: "snow_observations")
    assert_response :success
    assert_select ".weather-tab-content", text: /Shared SNOTEL/
    assert_equal 1, resort.snotel_stations.count
  end

  test "direct control requests cannot implicitly create a monitor" do
    resort = @resorts[0]
    WeatherMonitoring::RunEvaluation.expects(:call).never
    assert_no_difference "ResortWeatherMonitor.count" do
      patch enable_admin_weather_monitoring_resort_path(resort)
      assert_response :see_other
      post evaluate_admin_weather_monitoring_resort_path(resort)
      assert_response :see_other
      post probe_admin_weather_monitoring_resort_path(resort)
      assert_response :see_other
    end
  end

  test "Canyon authorization and CSRF protect creation" do
    other = Admin::User.create!(username: "monitor-denied", password: "a-long-test-password", role: :mural_admin)
    post admin_login_path, params: { username: other.username, password: "a-long-test-password" }
    get admin_weather_monitoring_new_path
    assert_response :forbidden
    post admin_weather_monitoring_path, params: { resort_id: @resorts.first.id }
    assert_response :forbidden
    post admin_login_path, params: { username: @admin.username, password: "a-long-test-password" }
    original = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    post admin_weather_monitoring_path, params: { resort_id: @resorts.first.id }
    assert_response :unprocessable_entity
  ensure
    ActionController::Base.allow_forgery_protection = original unless original.nil?
  end
end
