class SnotelStation < ApplicationRecord
  has_many :resort_snotel_stations, dependent: :restrict_with_error
  has_many :resorts, through: :resort_snotel_stations
  has_one :snotel_station_acquisition, dependent: :restrict_with_error
  has_many :snotel_observations, dependent: :restrict_with_error

  validates :station_triplet, presence: true, uniqueness: true,
    format: { with: /\A[^:\s]+:[A-Z]{2}:SNTL\z/ }
  validates :location_description, length: { maximum: 255 }, allow_nil: true
  validates :latitude, numericality: { greater_than_or_equal_to: -90, less_than_or_equal_to: 90 }, allow_nil: true
  validates :longitude, numericality: { greater_than_or_equal_to: -180, less_than_or_equal_to: 180 }, allow_nil: true
  validates :data_timezone_offset_minutes, numericality: { only_integer: true, greater_than_or_equal_to: -720, less_than_or_equal_to: 840 }, allow_nil: true
  validate :metadata_is_object
  validate :preserve_enabled_verification

  def verified_for_acquisition?
    return false unless metadata_verified_at.present? && data_timezone_offset_minutes.present? && metadata.is_a?(Hash)

    verified_metadata = Snotel::Helpers::StationMetadata.for_verification(self)
    offset = verified_metadata["dataTimeZone"]
    verified_metadata["stationTriplet"] == station_triplet && offset.is_a?(Numeric) && offset * 60 == data_timezone_offset_minutes
  end

  private

  def metadata_is_object
    errors.add(:metadata, "must be an object") unless metadata.is_a?(Hash)
  end

  def preserve_enabled_verification
    if snotel_station_acquisition&.enabled? && !verified_for_acquisition?
      errors.add(:metadata, "must remain verified while acquisition is enabled")
    end
  end
end
