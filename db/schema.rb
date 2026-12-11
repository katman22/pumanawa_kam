# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.0].define(version: 2026_12_11_000001) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "admin_users", force: :cascade do |t|
    t.string "username", null: false
    t.string "password_digest", null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "role", default: "mural_admin", null: false
    t.index ["username"], name: "index_admin_users_on_username", unique: true
    t.check_constraint "length(password_digest::text) > 0", name: "admin_users_password_digest_present"
    t.check_constraint "role::text = ANY (ARRAY['super_admin'::character varying, 'canyon_admin'::character varying, 'mural_admin'::character varying, 'mahi_tahi_admin'::character varying, 'organization_admin'::character varying]::text[])", name: "admin_users_role_allowed"
    t.check_constraint "username::text = lower(btrim(username::text)) AND length(username::text) > 0", name: "admin_users_username_normalized"
  end

  create_table "cameras", force: :cascade do |t|
    t.bigint "resort_id", null: false
    t.string "name", null: false
    t.string "kind", limit: 32, null: false
    t.boolean "show", default: false, null: false
    t.boolean "featured", default: false, null: false
    t.integer "position", default: 0, null: false
    t.jsonb "data", default: {}, null: false
    t.decimal "latitude", precision: 9, scale: 6
    t.decimal "longitude", precision: 9, scale: 6
    t.integer "bearing"
    t.string "road"
    t.string "jurisdiction"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["bearing"], name: "index_cameras_on_bearing"
    t.index ["latitude", "longitude"], name: "index_cameras_on_latitude_and_longitude"
    t.index ["resort_id", "kind", "featured"], name: "index_cameras_on_resort_id_and_kind_and_featured", where: "(featured = true)"
    t.index ["resort_id", "kind", "name"], name: "index_cameras_on_resort_id_and_kind_and_name", unique: true
    t.index ["resort_id", "kind", "position"], name: "index_cameras_on_resort_id_and_kind_and_position"
    t.index ["resort_id", "kind", "show"], name: "index_cameras_on_resort_id_and_kind_and_show"
    t.index ["resort_id"], name: "index_cameras_on_resort_id"
    t.index ["show"], name: "index_cameras_on_show", where: "(show = true)"
  end

  create_table "entitlement_overrides", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "entitlement", null: false
    t.datetime "starts_at", null: false
    t.datetime "ends_at"
    t.string "reason"
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_entitlement_overrides_on_created_by_id"
    t.index ["user_id", "starts_at"], name: "index_entitlement_overrides_on_user_id_and_starts_at"
    t.index ["user_id"], name: "index_entitlement_overrides_on_user_id"
  end

  create_table "entitlement_snapshots", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.integer "version", default: 1, null: false
    t.boolean "active", default: false, null: false
    t.string "tier", default: "free", null: false
    t.datetime "valid_until"
    t.jsonb "features", default: [], null: false
    t.jsonb "source", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "fingerprint"
    t.index ["user_id", "created_at"], name: "index_entitlement_snapshots_on_user_id_and_created_at"
    t.index ["user_id", "fingerprint"], name: "index_entitlement_snapshots_on_user_id_and_fingerprint"
    t.index ["user_id"], name: "index_entitlement_snapshots_on_user_id"
  end

  create_table "home_resort_change_windows", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.bigint "user_id", null: false
    t.date "window_start", null: false
    t.integer "changes_used", default: 0, null: false
    t.datetime "last_action_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "window_start"], name: "index_home_resort_change_windows_on_user_id_and_window_start", unique: true
    t.index ["user_id"], name: "index_home_resort_change_windows_on_user_id"
  end

  create_table "home_resorts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "resort_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "kind", default: 0, null: false
    t.index ["resort_id"], name: "index_home_resorts_on_resort_id"
    t.index ["user_id", "resort_id"], name: "index_home_resorts_on_user_id_and_resort_id", unique: true
    t.index ["user_id"], name: "index_home_resorts_on_user_id"
    t.check_constraint "kind = ANY (ARRAY[0, 1])", name: "home_resorts_kind_check"
  end

  create_table "identities", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "provider", null: false
    t.string "uid", null: false
    t.string "email"
    t.jsonb "raw", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_identities_on_email"
    t.index ["provider", "uid"], name: "index_identities_on_provider_and_uid", unique: true
    t.index ["user_id"], name: "index_identities_on_user_id"
  end

  create_table "parking_profiles", force: :cascade do |t|
    t.bigint "resort_id", null: false
    t.string "label", limit: 50
    t.string "season", limit: 120, null: false
    t.datetime "effective_from"
    t.datetime "effective_to"
    t.boolean "overnight", default: false
    t.integer "version", default: 1, null: false
    t.jsonb "rules", default: [], null: false
    t.jsonb "faqs", default: [], null: false
    t.jsonb "operations", default: {}, null: false
    t.jsonb "highway_parking", default: {}, null: false
    t.jsonb "links", default: [], null: false
    t.jsonb "accessibility", default: {}, null: false
    t.jsonb "media", default: {}, null: false
    t.jsonb "sources", default: [], null: false
    t.string "summary"
    t.string "source_digest"
    t.string "updated_by", limit: 120
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "live", default: false, null: false
    t.index ["effective_from"], name: "index_parking_profiles_on_effective_from"
    t.index ["effective_to"], name: "index_parking_profiles_on_effective_to"
    t.index ["resort_id", "season"], name: "index_parking_profiles_on_resort_id_and_season", unique: true
    t.index ["resort_id"], name: "index_parking_profiles_on_resort_id"
  end

  create_table "product_catalogs", force: :cascade do |t|
    t.string "name", null: false
    t.string "tier", default: "premium", null: false
    t.string "external_id_ios"
    t.string "external_id_android"
    t.boolean "is_addon", default: false, null: false
    t.jsonb "feature_flags", default: [], null: false
    t.string "status", default: "active", null: false
    t.datetime "valid_from"
    t.datetime "valid_to"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["external_id_android"], name: "index_product_catalogs_on_external_id_android", unique: true, where: "(external_id_android IS NOT NULL)"
    t.index ["external_id_ios"], name: "index_product_catalogs_on_external_id_ios", unique: true, where: "(external_id_ios IS NOT NULL)"
    t.index ["name"], name: "index_product_catalogs_on_name", unique: true
  end

  create_table "receipts", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "platform", null: false
    t.string "product_id", null: false
    t.string "transaction_id", null: false
    t.text "token", null: false
    t.jsonb "raw_json", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["transaction_id"], name: "index_receipts_on_transaction_id", unique: true
    t.index ["user_id"], name: "index_receipts_on_user_id"
    t.check_constraint "platform::text = ANY (ARRAY['ios'::character varying::text, 'android'::character varying::text])", name: "receipts_platform_check"
  end

  create_table "resort_filters", force: :cascade do |t|
    t.bigint "resort_id", null: false
    t.string "kind", limit: 32, null: false
    t.jsonb "data", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["data"], name: "index_resort_filters_on_data", using: :gin
    t.index ["kind"], name: "index_resort_filters_on_kind"
    t.index ["resort_id", "kind"], name: "index_resort_filters_on_resort_id_and_kind", unique: true
    t.index ["resort_id"], name: "index_resort_filters_on_resort_id"
  end

  create_table "resort_snotel_stations", force: :cascade do |t|
    t.bigint "resort_id", null: false
    t.bigint "snotel_station_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["resort_id", "snotel_station_id"], name: "index_resort_snotel_station_unique", unique: true
    t.index ["resort_id"], name: "index_resort_snotel_stations_on_resort_id"
    t.index ["snotel_station_id"], name: "index_resort_snotel_stations_on_snotel_station_id"
  end

  create_table "resort_weather_monitors", force: :cascade do |t|
    t.bigint "resort_id", null: false
    t.string "provider", default: "noaa", null: false
    t.boolean "enabled", default: false, null: false
    t.datetime "next_check_at"
    t.datetime "next_probe_at"
    t.datetime "last_checked_at"
    t.datetime "last_success_at"
    t.datetime "last_source_updated_at"
    t.datetime "mapping_checked_at"
    t.datetime "acceleration_until"
    t.datetime "last_error_at"
    t.datetime "last_alert_checked_at"
    t.bigint "current_forecast_observation_id"
    t.jsonb "mapping", default: {}, null: false
    t.jsonb "last_decision", default: {}, null: false
    t.jsonb "active_alert_identifiers", default: [], null: false
    t.string "monitoring_level"
    t.string "last_error_code"
    t.integer "failure_count", default: 0, null: false
    t.integer "lock_version", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["current_forecast_observation_id"], name: "weather_monitor_current_forecast"
    t.index ["enabled", "next_check_at"], name: "index_resort_weather_monitors_on_enabled_and_next_check_at"
    t.index ["enabled", "next_probe_at"], name: "index_resort_weather_monitors_on_enabled_and_next_probe_at"
    t.index ["resort_id"], name: "index_resort_weather_monitors_on_resort_id", unique: true
    t.check_constraint "failure_count >= 0", name: "weather_monitor_failures_nonnegative"
  end

  create_table "resorts", force: :cascade do |t|
    t.string "resort_name", limit: 50, null: false
    t.string "slug", limit: 36, null: false
    t.float "latitude", null: false
    t.float "longitude", null: false
    t.string "departure_point", limit: 80
    t.string "location", limit: 120
    t.boolean "live", default: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["resort_name"], name: "index_resorts_on_resort_name", unique: true
    t.index ["slug"], name: "index_resorts_on_slug", unique: true
  end

  create_table "snotel_observation_revisions", force: :cascade do |t|
    t.bigint "snotel_observation_id", null: false
    t.integer "sequence", null: false
    t.text "provider_evidence", null: false
    t.string "evidence_digest", null: false
    t.decimal "source_value"
    t.string "source_unit"
    t.string "original_unit"
    t.integer "source_precision"
    t.string "source_timestamp", null: false
    t.integer "source_offset_minutes", null: false
    t.string "value_status", null: false
    t.string "qc_flag"
    t.string "qa_flag"
    t.string "quality", null: false
    t.boolean "reportable", null: false
    t.decimal "canonical_numerator"
    t.decimal "canonical_denominator"
    t.string "canonical_unit"
    t.integer "normalization_version", null: false
    t.datetime "received_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["evidence_digest"], name: "index_snotel_observation_revisions_on_evidence_digest"
    t.index ["snotel_observation_id", "sequence"], name: "index_snotel_revisions_on_observation_sequence", unique: true
    t.index ["snotel_observation_id"], name: "index_snotel_observation_revisions_on_snotel_observation_id"
    t.check_constraint "canonical_numerator IS NULL AND canonical_denominator IS NULL AND canonical_unit IS NULL OR canonical_numerator IS NOT NULL AND canonical_denominator IS NOT NULL AND canonical_denominator > 0::numeric AND canonical_denominator = trunc(canonical_denominator) AND canonical_numerator = trunc(canonical_numerator) AND canonical_unit IS NOT NULL", name: "snotel_revision_canonical_valid"
    t.check_constraint "sequence > 0 AND normalization_version > 0", name: "snotel_revision_versions_positive"
    t.check_constraint "source_precision IS NULL OR source_precision >= 0", name: "snotel_revision_precision_valid"
    t.check_constraint "value_status::text = ANY (ARRAY['present'::character varying, 'null'::character varying, 'missing_field'::character varying]::text[])", name: "snotel_revision_value_status_valid"
  end

  create_table "snotel_observations", force: :cascade do |t|
    t.bigint "snotel_station_id", null: false
    t.string "element_code", null: false
    t.integer "ordinal", null: false
    t.integer "height_depth"
    t.string "height_depth_key", null: false
    t.datetime "observed_at", null: false
    t.string "duration", null: false
    t.string "period_ref", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["snotel_station_id", "element_code", "observed_at"], name: "index_snotel_observations_on_history"
    t.index ["snotel_station_id", "element_code", "ordinal", "height_depth_key", "observed_at", "duration", "period_ref"], name: "index_snotel_observations_on_identity", unique: true
    t.index ["snotel_station_id"], name: "index_snotel_observations_on_snotel_station_id"
    t.check_constraint "duration::text = 'HOURLY'::text AND (period_ref::text = ANY (ARRAY['START'::character varying, 'END'::character varying]::text[]))", name: "snotel_observation_period_valid"
    t.check_constraint "height_depth_key::text =\nCASE\n    WHEN height_depth IS NULL THEN 'none'::text\n    ELSE 'in:'::text || height_depth::text\nEND", name: "snotel_observation_height_key_valid"
    t.check_constraint "ordinal > 0 AND element_code::text <> ''::text", name: "snotel_observation_identity_valid"
  end

  create_table "snotel_station_acquisitions", force: :cascade do |t|
    t.bigint "snotel_station_id", null: false
    t.boolean "enabled", default: false, null: false
    t.datetime "next_check_at"
    t.datetime "last_attempt_at"
    t.datetime "last_success_at"
    t.datetime "last_error_at"
    t.string "last_error_code"
    t.integer "consecutive_failures", default: 0, null: false
    t.integer "cadence_seconds"
    t.integer "overlap_seconds"
    t.datetime "covered_from_at"
    t.datetime "covered_through_at"
    t.integer "lock_version", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["enabled", "next_check_at"], name: "index_snotel_acquisitions_due"
    t.index ["snotel_station_id"], name: "index_snotel_station_acquisitions_on_snotel_station_id", unique: true
    t.check_constraint "cadence_seconds IS NULL OR cadence_seconds > 0", name: "snotel_acquisition_cadence_positive"
    t.check_constraint "consecutive_failures >= 0", name: "snotel_acquisition_failures_nonnegative"
    t.check_constraint "covered_from_at IS NULL AND covered_through_at IS NULL OR covered_from_at IS NOT NULL AND covered_through_at IS NOT NULL AND covered_from_at <= covered_through_at", name: "snotel_acquisition_coverage_order"
    t.check_constraint "overlap_seconds IS NULL OR overlap_seconds >= 0", name: "snotel_acquisition_overlap_nonnegative"
  end

  create_table "snotel_stations", force: :cascade do |t|
    t.string "station_triplet", null: false
    t.string "name"
    t.decimal "latitude", precision: 10, scale: 7
    t.decimal "longitude", precision: 10, scale: 7
    t.decimal "elevation_feet", precision: 10, scale: 2
    t.integer "data_timezone_offset_minutes"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "metadata_verified_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "location_description"
    t.index ["station_triplet"], name: "index_snotel_stations_on_station_triplet", unique: true
    t.check_constraint "data_timezone_offset_minutes IS NULL OR data_timezone_offset_minutes >= '-720'::integer AND data_timezone_offset_minutes <= 840", name: "snotel_station_offset_range"
    t.check_constraint "jsonb_typeof(metadata) = 'object'::text", name: "snotel_station_metadata_object"
    t.check_constraint "latitude IS NULL OR latitude >= '-90'::integer::numeric AND latitude <= 90::numeric", name: "snotel_station_latitude_range"
    t.check_constraint "longitude IS NULL OR longitude >= '-180'::integer::numeric AND longitude <= 180::numeric", name: "snotel_station_longitude_range"
    t.check_constraint "station_triplet::text ~ '^[^:[:space:]]+:[A-Z]{2}:SNTL$'::text", name: "snotel_station_triplet_format"
  end

  create_table "subscriptions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "platform", null: false
    t.string "product_id", null: false
    t.string "status", default: "active", null: false
    t.datetime "started_at"
    t.datetime "expires_at"
    t.datetime "revoked_at"
    t.string "latest_transaction_id"
    t.string "original_transaction_id"
    t.boolean "auto_renew", default: true
    t.jsonb "raw_status", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "purchased_at"
    t.boolean "will_renew"
    t.string "source", default: "revenue_cat", null: false
    t.index ["latest_transaction_id"], name: "index_subscriptions_on_latest_transaction_id", unique: true, where: "(latest_transaction_id IS NOT NULL)"
    t.index ["original_transaction_id"], name: "index_subscriptions_on_original_transaction_id"
    t.index ["user_id", "platform", "product_id"], name: "index_subscriptions_on_user_id_and_platform_and_product_id"
    t.index ["user_id"], name: "index_subscriptions_on_user_id"
    t.check_constraint "platform::text = ANY (ARRAY['ios'::character varying::text, 'android'::character varying::text])", name: "subscriptions_platform_check"
  end

  create_table "users", force: :cascade do |t|
    t.string "email"
    t.string "display_name"
    t.string "locale", default: "en", null: false
    t.string "time_zone", default: "America/Denver", null: false
    t.string "role", default: "user", null: false
    t.string "status", default: "active", null: false
    t.datetime "last_sign_in_at"
    t.datetime "deleted_at"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "public_id", default: -> { "gen_random_uuid()" }, null: false
    t.datetime "home_resort_window_start"
    t.integer "home_resort_changes_remaining"
    t.index ["email"], name: "index_users_on_email", unique: true, where: "(email IS NOT NULL)"
    t.index ["public_id"], name: "index_users_on_public_id", unique: true
    t.index ["role"], name: "index_users_on_role"
    t.index ["status"], name: "index_users_on_status"
  end

  create_table "weather_alert_acquisitions", force: :cascade do |t|
    t.string "provider", default: "noaa", null: false
    t.string "scope_key", null: false
    t.jsonb "query", default: {}, null: false
    t.boolean "enabled", default: false, null: false
    t.datetime "last_attempt_at"
    t.datetime "last_success_at"
    t.datetime "covered_from_at"
    t.datetime "covered_through_at"
    t.datetime "next_check_at"
    t.datetime "lease_expires_at"
    t.uuid "lease_token"
    t.integer "consecutive_failures", default: 0, null: false
    t.string "last_error_code"
    t.jsonb "coverage_gaps", default: [], null: false
    t.jsonb "last_result", default: {}, null: false
    t.integer "lock_version", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "initial_window_start_at"
    t.jsonb "pending_evidence"
    t.index ["enabled", "next_check_at"], name: "weather_alert_acquisition_due"
    t.index ["provider", "scope_key"], name: "weather_alert_scope_unique", unique: true
    t.check_constraint "(lease_token IS NULL) = (lease_expires_at IS NULL)", name: "weather_alert_lease_pair"
    t.check_constraint "consecutive_failures >= 0", name: "weather_alert_failures_nonnegative"
    t.check_constraint "jsonb_typeof(coverage_gaps) = 'array'::text", name: "weather_alert_gaps_array"
    t.check_constraint "pending_evidence IS NULL OR jsonb_typeof(pending_evidence) = 'object'::text", name: "weather_alert_pending_object"
  end

  create_table "weather_alert_observations", force: :cascade do |t|
    t.string "provider", null: false
    t.string "source_identifier", null: false
    t.string "content_sha256", null: false
    t.string "event", null: false
    t.string "status", null: false
    t.string "message_type", null: false
    t.datetime "first_seen_at", null: false
    t.datetime "source_sent_at", null: false
    t.datetime "effective_at"
    t.datetime "onset_at"
    t.datetime "expires_at"
    t.datetime "ends_at"
    t.string "severity"
    t.string "certainty"
    t.string "urgency"
    t.jsonb "affected_zone_ids", default: [], null: false
    t.jsonb "evidence", default: {}, null: false
    t.index ["provider", "source_identifier", "content_sha256"], name: "weather_alert_revision_unique", unique: true
    t.index ["source_sent_at"], name: "index_weather_alert_observations_on_source_sent_at"
  end

  create_table "weather_alert_signal_resorts", force: :cascade do |t|
    t.bigint "weather_alert_signal_id", null: false
    t.bigint "resort_id", null: false
    t.datetime "associated_at", null: false
    t.jsonb "evidence", default: {}, null: false
    t.index ["resort_id"], name: "index_weather_alert_signal_resorts_on_resort_id"
    t.index ["weather_alert_signal_id", "resort_id"], name: "weather_signal_resort_unique", unique: true
  end

  create_table "weather_alert_signals", force: :cascade do |t|
    t.bigint "weather_alert_observation_id", null: false
    t.bigint "previous_observation_id"
    t.string "signal_type", null: false
    t.datetime "detected_at", null: false
    t.jsonb "change_details", default: {}, null: false
    t.index ["detected_at"], name: "index_weather_alert_signals_on_detected_at"
    t.index ["previous_observation_id"], name: "weather_signal_previous"
    t.index ["weather_alert_observation_id"], name: "weather_signal_observation_unique", unique: true
    t.check_constraint "signal_type::text = ANY (ARRAY['issued'::character varying, 'updated'::character varying, 'corrected'::character varying, 'cancelled'::character varying, 'material_content_changed'::character varying]::text[])", name: "weather_signal_type_valid"
  end

  create_table "weather_forecast_observations", force: :cascade do |t|
    t.bigint "resort_id", null: false
    t.string "provider", null: false
    t.string "source_key", null: false
    t.datetime "source_updated_at", null: false
    t.datetime "first_fetched_at", null: false
    t.datetime "forecast_window_start", null: false
    t.datetime "forecast_window_end", null: false
    t.string "content_sha256", limit: 64, null: false
    t.integer "normalization_version", null: false
    t.jsonb "selected_intervals", default: {}, null: false
    t.jsonb "summary", default: {}, null: false
    t.jsonb "quality", default: {}, null: false
    t.jsonb "source_metadata", default: {}, null: false
    t.index ["resort_id", "first_fetched_at"], name: "weather_forecast_resort_history"
    t.index ["resort_id", "provider", "source_key", "source_updated_at", "content_sha256", "normalization_version"], name: "weather_forecast_revision_unique", unique: true
    t.index ["resort_id"], name: "index_weather_forecast_observations_on_resort_id"
    t.check_constraint "forecast_window_end > forecast_window_start", name: "weather_forecast_valid_window"
    t.check_constraint "normalization_version > 0", name: "weather_forecast_version_positive"
  end

  create_table "webhook_events", force: :cascade do |t|
    t.string "provider", null: false
    t.string "event_type", null: false
    t.string "idempotency_key", null: false
    t.jsonb "raw", default: {}, null: false
    t.datetime "processed_at"
    t.string "status", default: "pending", null: false
    t.text "error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["provider", "idempotency_key"], name: "index_webhook_events_on_provider_and_idempotency_key", unique: true
    t.check_constraint "provider::text = ANY (ARRAY['apple'::character varying::text, 'google'::character varying::text])", name: "webhook_events_provider_check"
  end

  create_table "whare_pumanawa_contributors", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.text "bio"
    t.string "location"
    t.integer "position", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_whare_pumanawa_contributors_on_slug", unique: true
    t.check_constraint "\"position\" >= 0", name: "whare_contributors_position_nonnegative"
  end

  create_table "whare_pumanawa_mural_photos", force: :cascade do |t|
    t.bigint "mural_id", null: false
    t.string "alt_text"
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["mural_id"], name: "index_whare_pumanawa_mural_photos_on_mural_id"
    t.check_constraint "\"position\" >= 0", name: "whare_pumanawa_mural_photos_position_nonnegative"
  end

  create_table "whare_pumanawa_murals", force: :cascade do |t|
    t.string "title", null: false
    t.string "slug", null: false
    t.string "location"
    t.integer "year"
    t.string "client"
    t.text "description"
    t.integer "position", default: 0, null: false
    t.boolean "published", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "contributor_id"
    t.bigint "project_id"
    t.index ["contributor_id"], name: "index_whare_pumanawa_murals_on_contributor_id"
    t.index ["project_id"], name: "index_whare_pumanawa_murals_on_project_id"
    t.index ["slug"], name: "index_whare_pumanawa_murals_on_slug", unique: true
    t.check_constraint "\"position\" >= 0", name: "whare_pumanawa_murals_position_nonnegative"
  end

  create_table "whare_pumanawa_organization_contributors", force: :cascade do |t|
    t.bigint "organization_id", null: false
    t.bigint "contributor_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["contributor_id"], name: "idx_on_contributor_id_99905d2bf8"
    t.index ["organization_id", "contributor_id"], name: "index_whare_org_contributors_on_org_and_contributor", unique: true
    t.index ["organization_id"], name: "idx_on_organization_id_9069deadcc"
  end

  create_table "whare_pumanawa_organization_memberships", force: :cascade do |t|
    t.bigint "organization_id", null: false
    t.bigint "admin_user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["admin_user_id"], name: "index_whare_pumanawa_organization_memberships_on_admin_user_id"
    t.index ["organization_id", "admin_user_id"], name: "index_whare_org_memberships_on_org_and_admin", unique: true
    t.index ["organization_id"], name: "idx_on_organization_id_606f3ed504"
  end

  create_table "whare_pumanawa_organizations", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.text "description"
    t.string "location"
    t.integer "position", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_whare_pumanawa_organizations_on_slug", unique: true
    t.check_constraint "\"position\" >= 0", name: "whare_organizations_position_nonnegative"
  end

  create_table "whare_pumanawa_project_memberships", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.bigint "admin_user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["admin_user_id"], name: "index_whare_pumanawa_project_memberships_on_admin_user_id"
    t.index ["project_id", "admin_user_id"], name: "index_whare_project_memberships_on_project_and_admin", unique: true
    t.index ["project_id"], name: "index_whare_pumanawa_project_memberships_on_project_id"
  end

  create_table "whare_pumanawa_projects", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.text "description"
    t.string "location"
    t.integer "position", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "organization_id"
    t.index ["organization_id"], name: "index_whare_pumanawa_projects_on_organization_id"
    t.index ["slug"], name: "index_whare_pumanawa_projects_on_slug", unique: true
    t.check_constraint "\"position\" >= 0", name: "whare_projects_position_nonnegative"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "cameras", "resorts"
  add_foreign_key "entitlement_overrides", "users"
  add_foreign_key "entitlement_overrides", "users", column: "created_by_id"
  add_foreign_key "entitlement_snapshots", "users"
  add_foreign_key "home_resort_change_windows", "users"
  add_foreign_key "home_resorts", "resorts"
  add_foreign_key "home_resorts", "users"
  add_foreign_key "identities", "users"
  add_foreign_key "parking_profiles", "resorts"
  add_foreign_key "receipts", "users"
  add_foreign_key "resort_filters", "resorts"
  add_foreign_key "resort_snotel_stations", "resorts"
  add_foreign_key "resort_snotel_stations", "snotel_stations"
  add_foreign_key "resort_weather_monitors", "resorts"
  add_foreign_key "resort_weather_monitors", "weather_forecast_observations", column: "current_forecast_observation_id"
  add_foreign_key "snotel_observation_revisions", "snotel_observations"
  add_foreign_key "snotel_observations", "snotel_stations"
  add_foreign_key "snotel_station_acquisitions", "snotel_stations"
  add_foreign_key "subscriptions", "users"
  add_foreign_key "weather_alert_signal_resorts", "resorts"
  add_foreign_key "weather_alert_signal_resorts", "weather_alert_signals"
  add_foreign_key "weather_alert_signals", "weather_alert_observations"
  add_foreign_key "weather_alert_signals", "weather_alert_observations", column: "previous_observation_id"
  add_foreign_key "weather_forecast_observations", "resorts"
  add_foreign_key "whare_pumanawa_mural_photos", "whare_pumanawa_murals", column: "mural_id"
  add_foreign_key "whare_pumanawa_murals", "whare_pumanawa_contributors", column: "contributor_id"
  add_foreign_key "whare_pumanawa_murals", "whare_pumanawa_projects", column: "project_id"
  add_foreign_key "whare_pumanawa_organization_contributors", "whare_pumanawa_contributors", column: "contributor_id"
  add_foreign_key "whare_pumanawa_organization_contributors", "whare_pumanawa_organizations", column: "organization_id"
  add_foreign_key "whare_pumanawa_organization_memberships", "admin_users"
  add_foreign_key "whare_pumanawa_organization_memberships", "whare_pumanawa_organizations", column: "organization_id"
  add_foreign_key "whare_pumanawa_project_memberships", "admin_users"
  add_foreign_key "whare_pumanawa_project_memberships", "whare_pumanawa_projects", column: "project_id"
  add_foreign_key "whare_pumanawa_projects", "whare_pumanawa_organizations", column: "organization_id"
end
