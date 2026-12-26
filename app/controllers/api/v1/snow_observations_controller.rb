class Api::V1::SnowObservationsController < Api::V1::MobileApiController
  def show
    response.headers["Cache-Control"] = "private, no-store"
    return render json: { error: "account_inactive" }, status: :unauthorized unless current_user.status == "active" && current_user.deleted_at.nil?

    entitlement = Entitlements::Resolver.call(user: current_user)
    return render json: { error: "entitlements_unavailable" }, status: :service_unavailable if entitlement.failure?
    unless entitlement.value[:active] == true && %w[standard pro premium].include?(entitlement.value[:tier].to_s)
      return render json: { error: "standard_subscription_required" }, status: :forbidden
    end

    resort = Resort.find_by!(slug: params[:resort_slug])
    result = Snotel::MobileSummary.call(resort: resort)
    render json: result.value, status: result.success? ? :ok : :service_unavailable
  rescue ActiveRecord::RecordNotFound
    render json: { error: NOT_FOUND }, status: :not_found
  rescue ActiveRecord::ActiveRecordError
    render json: { error: "observations_unavailable" }, status: :service_unavailable
  end
end
