class Admin::WeatherMonitoringController < Admin::BaseController
  before_action :require_canyon_admin!
  before_action :set_monitor, except: [ :index, :alerts, :history, :new, :create ]
  before_action :require_approved_resort!, only: [ :enable, :disable, :evaluate, :probe ]

  HISTORY_LIMIT = 25
  SUMMARY_COLUMNS = %i[id resort_id source_updated_at first_fetched_at source_key forecast_window_start forecast_window_end content_sha256 normalization_version summary quality].freeze
  DETAIL_TABS = %w[overview evidence decisions alerts snow_observations].freeze

  def index
    @tab = :forecasts
    @monitors = ResortWeatherMonitor.includes(:resort).joins(:resort).order("resorts.resort_name", :id).to_a
    @observations = WeatherForecastObservation.select(*SUMMARY_COLUMNS)
      .where(id: @monitors.filter_map(&:current_forecast_observation_id)).index_by(&:id)
  end

  def new
    load_available_resorts
  end

  def create
    resort = Resort.find_by(id: params[:resort_id])
    result = ::WeatherMonitoring::CreateMonitor.call(resort: resort)
    if result.success?
      redirect_to admin_weather_monitoring_resort_path(result.value.fetch(:monitor).resort), notice: "Monitor created. Enable it when ready.", status: :see_other
    else
      @creation_error = result.value.fetch(:code)
      load_available_resorts
      render :new, status: :unprocessable_entity
    end
  end

  def alerts
    @tab = :alerts
    @acquisitions = WeatherAlertAcquisition.order(:provider, :scope_key, :id).to_a
    @signals = WeatherAlertSignal.includes(:weather_alert_observation, :resorts)
      .order(detected_at: :desc, id: :desc).limit(HISTORY_LIMIT).to_a
    render :index
  end

  def history
    @tab = :history
    @monitors = ResortWeatherMonitor.includes(:resort).joins(:resort).order("resorts.resort_name", :id).to_a
    render :index
  end

  def show
    @detail_tab = params[:tab].presence || "overview"
    return head :not_found unless DETAIL_TABS.include?(@detail_tab)

    @zone_ids = Array(@monitor.mapping["forecastZone"]).filter_map { |url| url.to_s.split("/").last.presence }
    if %w[overview evidence].include?(@detail_tab) && @monitor.current_forecast_observation_id
      @observation = WeatherForecastObservation.select(*SUMMARY_COLUMNS, :source_metadata).find_by(id: @monitor.current_forecast_observation_id)
    end
    case @detail_tab
    when "evidence"
      @history = WeatherForecastObservation.select(*SUMMARY_COLUMNS).where(resort_id: @resort.id)
        .order(first_fetched_at: :desc, id: :desc).limit(HISTORY_LIMIT).to_a
    when "snow_observations"
      load_snow_observations
    when "alerts"
      @alerts = @zone_ids.reduce(WeatherAlertObservation.none) do |scope, zone|
        scope.or(WeatherAlertObservation.where("affected_zone_ids @> ?::jsonb", [ zone ].to_json))
      end.order(source_sent_at: :desc, id: :desc).limit(HISTORY_LIMIT).to_a
    end
  end

  def enable
    change_enabled(true)
  end

  def disable
    change_enabled(false)
  end

  def evaluate
    run_evaluation(probe: false)
  end

  def probe
    run_evaluation(probe: true)
  end

  private

  def load_snow_observations
    @snotel_stations = @resort.snotel_stations.includes(:snotel_station_acquisition).order(:station_triplet).to_a
    @snotel_station = select_snotel_station
    return head :not_found if params[:station_id].present? && !@snotel_station
    return unless @snotel_station

    @snow_series = @snotel_station.snotel_observations.where(element_code: "SNWD", duration: "HOURLY")
      .select("MIN(id) AS id, ordinal, height_depth, period_ref")
      .group(:ordinal, :height_depth, :period_ref).order(:ordinal, :height_depth, :period_ref).to_a
    @selected_snow_series = select_snow_series
    return head :not_found if params[:series_id].present? && !@selected_snow_series
    return unless @selected_snow_series

    result = Snotel::SnowDepthSummary.call(station: @snotel_station, ordinal: @selected_snow_series.ordinal,
      height_depth: @selected_snow_series.height_depth, period_ref: @selected_snow_series.period_ref)
    @snow_summary = result.value if result.success?
  end

  def select_snotel_station
    return @snotel_stations.find { |station| station.id.to_s == params[:station_id] } if params[:station_id].present?

    @snotel_stations.first if @snotel_stations.one?
  end

  def select_snow_series
    return @snow_series.find { |series| series.id.to_s == params[:series_id] } if params[:series_id].present?

    @snow_series.first if @snow_series.one?
  end

  def load_available_resorts
    @available_resorts = Resort.where(slug: ::WeatherMonitoring::ResortEligibility::FORECAST_SLUGS)
      .where.not(id: ResortWeatherMonitor.select(:resort_id)).order(:resort_name)
  end

  def set_monitor
    @resort = Resort.find(params[:id])
    @monitor = ResortWeatherMonitor.find_by(resort_id: @resort.id) || ResortWeatherMonitor.new(resort: @resort)
  end

  def require_approved_resort!
    head :forbidden unless ::WeatherMonitoring::ResortEligibility.forecast?(@resort)
  end

  def change_enabled(value)
    unless @monitor.persisted?
      return redirect_to admin_weather_monitoring_new_path, alert: "Create the monitor before changing its status.", status: :see_other
    end

    if @monitor.update(enabled: value)
      redirect_to admin_weather_monitoring_resort_path(@resort), notice: "#{@resort.resort_name} monitoring #{value ? 'enabled' : 'disabled'}.", status: :see_other
    else
      redirect_to admin_weather_monitoring_resort_path(@resort), alert: "Monitor could not be changed. Refresh and try again.", status: :see_other
    end
  rescue ActiveRecord::StaleObjectError
    redirect_to admin_weather_monitoring_resort_path(@resort), alert: "Monitor changed during this request. Refresh and try again.", status: :see_other
  end

  def run_evaluation(probe:)
    unless @monitor.persisted?
      return redirect_to admin_weather_monitoring_new_path, alert: "Create the monitor before running an evaluation.", status: :see_other
    end

    result = ::WeatherMonitoring::RunEvaluation.call(resort: @resort, persist: true, probe: probe)
    if result.success?
      redirect_to admin_weather_monitoring_resort_path(@resort, tab: "decisions"), notice: "#{probe ? 'Discovery probe' : 'Detailed evaluation'} completed. Review the stored decision below.", status: :see_other
    else
      code = result.value.is_a?(Hash) ? result.value[:code] : nil
      redirect_to admin_weather_monitoring_resort_path(@resort, tab: "decisions"), alert: "#{probe ? 'Discovery probe' : 'Evaluation'} failed: #{code.presence || 'see monitor diagnostics'}.", status: :see_other
    end
  end
end
