class Api::V1::SnowObservationsController < Api::V1::MobileApiController
  def show
    response.headers["Cache-Control"] = "private, no-store"
    return render json: { error: "account_inactive" }, status: :unauthorized unless current_user.status == "active" && current_user.deleted_at.nil?

    resort = Resort.find_by!(slug: params[:resort_slug])
    result = Snotel::MobileSummary.call(resort: resort)
    render json: result.value, status: result.success? ? :ok : :service_unavailable
  rescue ActiveRecord::RecordNotFound
    render json: { error: NOT_FOUND }, status: :not_found
  rescue ActiveRecord::ActiveRecordError
    render json: { error: "observations_unavailable" }, status: :service_unavailable
  end
end
