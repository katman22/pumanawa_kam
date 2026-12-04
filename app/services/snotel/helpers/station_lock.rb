# frozen_string_literal: true

module Snotel
  module Helpers
    module StationLock
      module_function

      def with_lock(station:)
        SnotelStation.connection_pool.with_connection do |connection|
          return failure("acquisition_transaction_open") if connection.transaction_open?

          lock_key = Digest::SHA256.hexdigest("snotel:station:#{station.id}").first(15).to_i(16)
          acquired = connection.uncached { connection.select_value("SELECT pg_try_advisory_lock(#{lock_key})") }
          return failure("acquisition_busy") unless acquired

          begin
            yield
          ensure
            release(connection, lock_key)
          end
        end
      end

      def release(connection, lock_key)
        connection.uncached { connection.select_value("SELECT pg_advisory_unlock(#{lock_key})") }
      rescue StandardError
        connection.disconnect!
        raise
      end

      def failure(code)
        ServiceResult.new(success: false, value: { code: code })
      end
    end
  end
end
