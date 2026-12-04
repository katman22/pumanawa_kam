require "test_helper"

class SnotelPersistObservationsConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  test "competing writers serialize creation and revision sequences" do
    station = SnotelStation.create!(station_triplet: "concurrency:UT:SNTL")
    row = { station_triplet: station.station_triplet, element_code: "SNWD", ordinal: 1, height_depth: nil,
      duration: "HOURLY", period_ref: "END", observed_at: Time.utc(2026), source_timestamp: "2025-12-31 16:00",
      source_offset_minutes: -480, source_value: BigDecimal("1"), value_status: "present", source_unit: "in",
      original_unit: "in", source_precision: 1, canonical_value: BigDecimal("25.4"), canonical_unit: "mm",
      qc_flag: "V", qa_flag: "R", quality: "validated_raw", reportable: true, normalization_version: 1,
      source_metadata: { observation: { value: 1 } } }
    gate = Queue.new
    threads = 2.times.map do
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          gate.pop
          Snotel::PersistObservations.call(station: SnotelStation.find(station.id), observations: [ row ])
        end
      end
    end
    2.times { gate << true }
    results = threads.map(&:value)
    assert results.all?(&:success?), results.map(&:value).inspect
    assert_equal [ 0, 1 ], results.map { |result| result.value[:revisions_created] }.sort
    assert_equal 1, station.snotel_observations.count
    assert_equal [ 1 ], station.snotel_observations.first.revisions.pluck(:sequence)

    rows = [ 2, 3 ].map do |number|
      row.merge(source_value: BigDecimal(number.to_s), canonical_value: BigDecimal(number.to_s) * BigDecimal("25.4"),
        source_metadata: { observation: { value: number } })
    end
    threads = rows.map do |value|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          gate.pop
          Snotel::PersistObservations.call(station: SnotelStation.find(station.id), observations: [ value ])
        end
      end
    end
    2.times { gate << true }
    assert threads.map(&:value).all?(&:success?)
    ActiveRecord::Base.connection_pool.with_connection(&:clear_query_cache)
    assert_equal [ 1, 2, 3 ], station.snotel_observations.first.revisions.pluck(:sequence)
  ensure
    threads&.each(&:join)
    if station&.persisted?
      ids = SnotelObservation.where(snotel_station_id: station.id).select(:id)
      SnotelObservationRevision.where(snotel_observation_id: ids).delete_all
      SnotelObservation.where(snotel_station_id: station.id).delete_all
      station.destroy!
    end
  end
end
