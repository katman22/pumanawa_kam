class CreateSnotelStationDomain < ActiveRecord::Migration[8.0]
  def change
    create_table :snotel_stations do |t|
      t.string :station_triplet, null: false
      t.string :name
      t.decimal :latitude, precision: 10, scale: 7
      t.decimal :longitude, precision: 10, scale: 7
      t.decimal :elevation_feet, precision: 10, scale: 2
      t.integer :data_timezone_offset_minutes
      t.jsonb :metadata, null: false, default: {}
      t.datetime :metadata_verified_at
      t.timestamps
    end
    add_index :snotel_stations, :station_triplet, unique: true
    add_check_constraint :snotel_stations, "station_triplet ~ '^[^:[:space:]]+:[A-Z]{2}:SNTL$'", name: "snotel_station_triplet_format"
    add_check_constraint :snotel_stations, "latitude IS NULL OR latitude BETWEEN -90 AND 90", name: "snotel_station_latitude_range"
    add_check_constraint :snotel_stations, "longitude IS NULL OR longitude BETWEEN -180 AND 180", name: "snotel_station_longitude_range"
    add_check_constraint :snotel_stations, "data_timezone_offset_minutes IS NULL OR data_timezone_offset_minutes BETWEEN -720 AND 840", name: "snotel_station_offset_range"
    add_check_constraint :snotel_stations, "jsonb_typeof(metadata) = 'object'", name: "snotel_station_metadata_object"

    create_table :resort_snotel_stations do |t|
      t.references :resort, null: false, foreign_key: true
      t.references :snotel_station, null: false, foreign_key: true
      t.timestamps
    end
    add_index :resort_snotel_stations, [ :resort_id, :snotel_station_id ], unique: true, name: "index_resort_snotel_station_unique"

    create_table :snotel_station_acquisitions do |t|
      t.references :snotel_station, null: false, foreign_key: true, index: { unique: true }
      t.boolean :enabled, null: false, default: false
      t.datetime :next_check_at
      t.datetime :last_attempt_at
      t.datetime :last_success_at
      t.datetime :last_error_at
      t.string :last_error_code
      t.integer :consecutive_failures, null: false, default: 0
      t.integer :cadence_seconds
      t.integer :overlap_seconds
      t.datetime :covered_from_at
      t.datetime :covered_through_at
      t.integer :lock_version, null: false, default: 0
      t.timestamps
    end
    add_index :snotel_station_acquisitions, [ :enabled, :next_check_at ], name: "index_snotel_acquisitions_due"
    add_check_constraint :snotel_station_acquisitions, "consecutive_failures >= 0", name: "snotel_acquisition_failures_nonnegative"
    add_check_constraint :snotel_station_acquisitions, "cadence_seconds IS NULL OR cadence_seconds > 0", name: "snotel_acquisition_cadence_positive"
    add_check_constraint :snotel_station_acquisitions, "overlap_seconds IS NULL OR overlap_seconds >= 0", name: "snotel_acquisition_overlap_nonnegative"
    add_check_constraint :snotel_station_acquisitions, "(covered_from_at IS NULL AND covered_through_at IS NULL) OR (covered_from_at IS NOT NULL AND covered_through_at IS NOT NULL AND covered_from_at <= covered_through_at)", name: "snotel_acquisition_coverage_order"
  end
end
