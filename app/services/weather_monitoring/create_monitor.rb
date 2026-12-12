# frozen_string_literal: true

module WeatherMonitoring
  class CreateMonitor < ApplicationService
    attr_reader :resort

    def initialize(resort:)
      @resort = resort
    end

    def call
      return failed(code: "invalid_resort") unless resort.is_a?(Resort) && resort.persisted?
      return failed(code: "unsupported_resort") unless ResortEligibility.forecast?(resort)
      return failed(code: "monitor_already_exists") if ResortWeatherMonitor.exists?(resort_id: resort.id)

      monitor = ResortWeatherMonitor.create!(resort: resort, enabled: false)
      successful(monitor: monitor)
    rescue ActiveRecord::RecordNotUnique
      failed(code: "monitor_already_exists")
    rescue ActiveRecord::RecordInvalid => error
      return failed(code: "monitor_already_exists") if error.record.errors.details.fetch(:resort_id, []).any? { |detail| detail[:error] == :taken }

      failed(code: "invalid_monitor", errors: error.record.errors.to_hash)
    rescue ActiveRecord::ActiveRecordError => error
      failed(code: "monitor_persistence_error", error_class: error.class.name)
    end
  end
end
