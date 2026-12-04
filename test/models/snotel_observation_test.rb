require "test_helper"

class SnotelObservationTest < ActiveSupport::TestCase
  test "database enforces identity and revision sequence and revisions are read only" do
    station = SnotelStation.create!(station_triplet: "366:UT:SNTL")
    attrs = { snotel_station: station, element_code: "SNWD", ordinal: 1, height_depth_key: "none", observed_at: Time.utc(2026), duration: "HOURLY", period_ref: "END" }
    observation = SnotelObservation.create!(attrs)
    assert_raises(ActiveRecord::RecordNotUnique) do
      SnotelObservation.transaction(requires_new: true) { SnotelObservation.create!(attrs) }
    end
    refute observation.update(ordinal: 2)
    revision = observation.revisions.create!(sequence: 1, provider_evidence: "{}", evidence_digest: "digest", source_timestamp: "2026-01-01 00:00", source_offset_minutes: 0, value_status: "null", quality: "unknown", reportable: false, normalization_version: 1, received_at: Time.current)
    assert_raises(ActiveRecord::ReadOnlyRecord) { revision.update!(quality: "changed") }
    assert_raises(ActiveRecord::ReadOnlyRecord) { revision.destroy! }
    assert_raises(ActiveRecord::RecordNotUnique) do
      SnotelObservationRevision.transaction(requires_new: true) { observation.revisions.create!(revision.attributes.except("id", "created_at", "updated_at")) }
    end
    assert_raises(ActiveRecord::StatementInvalid) do
      SnotelObservation.transaction(requires_new: true) { observation.update_columns(height_depth: 1) }
    end
  end
end
