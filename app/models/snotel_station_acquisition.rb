class SnotelStationAcquisition < ApplicationRecord
  belongs_to :snotel_station

  validates :snotel_station_id, uniqueness: true
  validates :enabled, inclusion: { in: [ true, false ] }
  validates :consecutive_failures, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :cadence_seconds, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validates :overlap_seconds, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
  validate :verified_station_when_enabled
  validate :valid_coverage

  private

  def verified_station_when_enabled
    errors.add(:snotel_station, "must have verified metadata and a fixed offset before acquisition is enabled") if enabled? && !snotel_station&.verified_for_acquisition?
  end

  def valid_coverage
    return if covered_from_at.nil? && covered_through_at.nil?
    return if covered_from_at && covered_through_at && covered_from_at <= covered_through_at

    errors.add(:covered_through_at, "must be present and not precede the coverage start")
  end
end
