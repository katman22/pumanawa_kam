class CreateSnotelObservations < ActiveRecord::Migration[8.0]
  def change
    create_table :snotel_observations do |t|
      t.references :snotel_station, null: false, foreign_key: true
      t.string :element_code, null: false
      t.integer :ordinal, null: false
      t.integer :height_depth
      t.string :height_depth_key, null: false
      t.datetime :observed_at, null: false
      t.string :duration, null: false
      t.string :period_ref, null: false
      t.timestamps
    end
    add_index :snotel_observations, [ :snotel_station_id, :element_code, :ordinal, :height_depth_key, :observed_at, :duration, :period_ref ], unique: true, name: "index_snotel_observations_on_identity"
    add_index :snotel_observations, [ :snotel_station_id, :element_code, :observed_at ], name: "index_snotel_observations_on_history"
    add_check_constraint :snotel_observations, "ordinal > 0 AND element_code <> ''", name: "snotel_observation_identity_valid"
    add_check_constraint :snotel_observations, "height_depth_key = CASE WHEN height_depth IS NULL THEN 'none' ELSE 'in:' || height_depth::text END", name: "snotel_observation_height_key_valid"
    add_check_constraint :snotel_observations, "duration = 'HOURLY' AND period_ref IN ('START', 'END')", name: "snotel_observation_period_valid"

    create_table :snotel_observation_revisions do |t|
      t.references :snotel_observation, null: false, foreign_key: true
      t.integer :sequence, null: false
      t.text :provider_evidence, null: false
      t.string :evidence_digest, null: false
      t.decimal :source_value
      t.string :source_unit
      t.string :original_unit
      t.integer :source_precision
      t.string :source_timestamp, null: false
      t.integer :source_offset_minutes, null: false
      t.string :value_status, null: false
      t.string :qc_flag
      t.string :qa_flag
      t.string :quality, null: false
      t.boolean :reportable, null: false
      t.decimal :canonical_numerator
      t.decimal :canonical_denominator
      t.string :canonical_unit
      t.integer :normalization_version, null: false
      t.datetime :received_at, null: false
      t.timestamps
    end
    add_index :snotel_observation_revisions, [ :snotel_observation_id, :sequence ], unique: true, name: "index_snotel_revisions_on_observation_sequence"
    add_index :snotel_observation_revisions, :evidence_digest
    add_check_constraint :snotel_observation_revisions, "sequence > 0 AND normalization_version > 0", name: "snotel_revision_versions_positive"
    add_check_constraint :snotel_observation_revisions, "value_status IN ('present', 'null', 'missing_field')", name: "snotel_revision_value_status_valid"
    add_check_constraint :snotel_observation_revisions, "(canonical_numerator IS NULL AND canonical_denominator IS NULL AND canonical_unit IS NULL) OR (canonical_numerator IS NOT NULL AND canonical_denominator IS NOT NULL AND canonical_denominator > 0 AND canonical_denominator = trunc(canonical_denominator) AND canonical_numerator = trunc(canonical_numerator) AND canonical_unit IS NOT NULL)", name: "snotel_revision_canonical_valid"
    add_check_constraint :snotel_observation_revisions, "source_precision IS NULL OR source_precision >= 0", name: "snotel_revision_precision_valid"
  end
end
