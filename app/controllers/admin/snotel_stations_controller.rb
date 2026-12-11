class Admin::SnotelStationsController < Admin::BaseController
  before_action :require_canyon_admin!
  before_action :set_station, only: [ :show, :edit, :update, :acquisition, :acquire, :refresh_metadata, :associate_resort, :remove_resort ]

  def index
    @stations = SnotelStation.includes(:resorts, :snotel_station_acquisition).order(:station_triplet).to_a
    load_index_observations
  end

  def new
  end

  def preview
    @triplet = params[:station_triplet].to_s.strip
    @location_description = params[:location_description].to_s
    result = Snotel::RegisterStation.call(triplet: @triplet)
    return registration_error(result) if result.failure?

    @metadata = result.value.fetch(:metadata)
    @confirmation = registration_verifier.generate({ triplet: @triplet, fingerprint: result.value.fetch(:fingerprint) }, expires_in: 15.minutes)
    render :preview
  end

  def create
    confirmation = registration_verifier.verified(params[:confirmation].to_s)
    return redirect_to(new_admin_snotel_station_path, alert: "Confirmation expired or invalid. Please verify the station again.", status: :see_other) unless confirmation

    result = Snotel::RegisterStation.call(triplet: confirmation.fetch("triplet"),
      expected_fingerprint: confirmation.fetch("fingerprint"), location_description: params[:location_description].to_s)
    return registration_error(result) if result.failure?

    redirect_to admin_snotel_station_path(result.value.fetch(:station)), notice: "Station registered. Scheduled acquisition is disabled.", status: :see_other
  end

  def show
    load_station_detail
  end

  def edit
    load_snow_summary
  end

  def update
    if @station.update(station_params)
      redirect_to edit_admin_snotel_station_path(@station, resort_id: @resort&.id), notice: "Station location updated.", status: :see_other
    else
      load_snow_summary
      render :edit, status: :unprocessable_entity
    end
  end

  def acquisition
    record = @station.snotel_station_acquisition || @station.build_snotel_station_acquisition
    if record.update(acquisition_params)
      redirect_to admin_snotel_station_path(@station), notice: "Acquisition settings updated.", status: :see_other
    else
      redirect_to admin_snotel_station_path(@station), alert: record.errors.full_messages.to_sentence, status: :see_other
    end
  end

  def acquire
    result = Snotel::AcquireStation.call(station: @station)
    if result.success?
      redirect_to admin_snotel_station_path(@station), notice: "Manual acquisition completed.", status: :see_other
    else
      redirect_to admin_snotel_station_path(@station), alert: "Manual acquisition failed: #{result.value[:code]}.", status: :see_other
    end
  end

  def refresh_metadata
    discovery = Nrcs::Awdb::DiscoverStations.call(triplets: [ @station.station_triplet ])
    return metadata_refresh_error(discovery.value[:code]) if discovery.failure?

    metadata = discovery.value.fetch(:stations).first
    return metadata_refresh_error("station_not_found") unless metadata

    verification = Nrcs::Awdb::VerifyStation.call(metadata: metadata, triplet: @station.station_triplet)
    return metadata_refresh_error(verification.value[:code]) if verification.failure?

    attributes = { name: metadata["name"], latitude: metadata["latitude"], longitude: metadata["longitude"],
      elevation_feet: metadata["elevation"], data_timezone_offset_minutes: verification.value.fetch(:offset_minutes),
      metadata: metadata, metadata_verified_at: discovery.value.fetch(:fetched_at) }
    return metadata_refresh_error(@station.errors.full_messages.to_sentence) unless @station.update(attributes)

    redirect_to admin_snotel_station_path(@station), notice: "Station metadata refreshed.", status: :see_other
  end

  def associate_resort
    @station.resort_snotel_stations.create!(resort: Resort.find(params[:resort_id]))
    redirect_to admin_snotel_station_path(@station), notice: "Resort associated.", status: :see_other
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    redirect_to admin_snotel_station_path(@station), alert: "Resort is already associated or could not be added.", status: :see_other
  end

  def remove_resort
    @station.resort_snotel_stations.find_by!(resort_id: params[:resort_id]).destroy!
    redirect_to admin_snotel_station_path(@station), notice: "Resort association removed.", status: :see_other
  end

  private

  def metadata_refresh_error(reason)
    redirect_to admin_snotel_station_path(@station), alert: "Station metadata refresh failed: #{reason}.", status: :see_other
  end

  def registration_verifier
    Rails.application.message_verifier("snotel_station_registration")
  end

  def registration_error(result)
    redirect_to new_admin_snotel_station_path, alert: "Station registration failed: #{result.value[:code]}.", status: :see_other
  end

  def set_station
    @station = SnotelStation.find(params[:id])
    @resort = @station.resorts.find_by(id: params[:resort_id]) if params[:resort_id].present?
  end

  def station_params
    params.require(:snotel_station).permit(:location_description)
  end

  def acquisition_params
    params.require(:snotel_station_acquisition).permit(:enabled, :cadence_seconds)
  end

  def load_station_detail
    @resorts = @station.resorts.order(:resort_name).to_a
    @available_resorts = Resort.where.not(id: @resorts.map(&:id)).order(:resort_name).to_a
    @acquisition = @station.snotel_station_acquisition || @station.build_snotel_station_acquisition
    @series = @station.snotel_observations.where(element_code: "SNWD", duration: "HOURLY")
      .select("MIN(id) AS id, ordinal, height_depth, period_ref").group(:ordinal, :height_depth, :period_ref)
      .order(:ordinal, :height_depth, :period_ref).to_a
    @selected_series = if params[:series_id].present?
      @series.find { |series| series.id.to_s == params[:series_id] }
    elsif @series.one?
      @series.first
    end
    return head :not_found if params[:series_id].present? && !@selected_series

    @snow_summary = snow_summary(@selected_series) if @selected_series
    @available_series = Array(@station.metadata["stationElements"]).select { |element| element.is_a?(Hash) }
  end

  def load_snow_summary
    series = @station.snotel_observations.where(element_code: "SNWD", duration: "HOURLY")
      .select(:ordinal, :height_depth, :period_ref).distinct.limit(2).to_a
    @snow_summary = snow_summary(series.first) if series.one?
  end

  def snow_summary(series)
    result = Snotel::SnowDepthSummary.call(station: @station, ordinal: series.ordinal,
      height_depth: series.height_depth, period_ref: series.period_ref)
    result.value if result.success?
  end

  def load_index_observations
    station_ids = @stations.map(&:id)
    identities = SnotelObservation.where(snotel_station_id: station_ids, element_code: "SNWD", duration: "HOURLY")
      .group(:snotel_station_id, :ordinal, :height_depth_key, :period_ref).count.keys.group_by(&:first)
    @unambiguous_station_ids = identities.select { |_station_id, series| series.one? }.keys
    rows = SnotelObservation.where(snotel_station_id: station_ids, element_code: "SNWD", duration: "HOURLY")
      .joins(Snotel::SnowDepthSummary::REVISION_JOIN)
      .select("DISTINCT ON (snotel_observations.snotel_station_id) snotel_observations.snotel_station_id, #{Snotel::SnowDepthSummary::REVISION_COLUMNS}")
      .order("snotel_observations.snotel_station_id, snotel_observations.observed_at DESC")
    @index_observations = rows.index_by(&:snotel_station_id)
  end
end
