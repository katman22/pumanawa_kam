class SnotelObservation < ApplicationRecord
  belongs_to :snotel_station
  has_many :revisions, -> { order(:sequence) }, class_name: "SnotelObservationRevision", dependent: :restrict_with_error, inverse_of: :snotel_observation

  validates :element_code, :observed_at, :duration, :period_ref, :height_depth_key, presence: true
  validates :ordinal, numericality: { only_integer: true, greater_than: 0 }
  validates :duration, inclusion: { in: [ "HOURLY" ] }
  validates :period_ref, inclusion: { in: %w[START END] }
  validate :identity_is_immutable, on: :update

  def current_revision
    revisions.reorder(sequence: :desc).first
  end

  private

  def identity_is_immutable
    errors.add(:base, "observation identity cannot change") if (changes.keys & %w[snotel_station_id element_code ordinal height_depth height_depth_key observed_at duration period_ref]).any?
  end
end
