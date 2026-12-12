# frozen_string_literal: true

module WeatherMonitoring
  module ResortEligibility
    FORECAST_SLUGS = %w[brighton solitude alta snowbird].freeze
    ALERT_SIGNAL_SLUGS = %w[brighton].freeze

    def self.forecast?(resort)
      resort.is_a?(Resort) && FORECAST_SLUGS.include?(resort.slug)
    end
  end
end
