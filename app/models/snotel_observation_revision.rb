class SnotelObservationRevision < ApplicationRecord
  belongs_to :snotel_observation, inverse_of: :revisions

  validates :sequence, :normalization_version, numericality: { only_integer: true, greater_than: 0 }
  validates :provider_evidence, :evidence_digest, :source_timestamp, :value_status, :quality, :received_at, presence: true
  validates :value_status, inclusion: { in: %w[present null missing_field] }

  def canonical_value
    return if canonical_numerator.nil?

    Rational(canonical_numerator.to_i, canonical_denominator.to_i)
  end

  def source_metadata
    JSON.parse(provider_evidence, decimal_class: BigDecimal).fetch("source_metadata")
  end

  def readonly?
    persisted?
  end
end
