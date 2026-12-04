# frozen_string_literal: true

module Snotel
  module Helpers
    module StationMetadata
      module_function

      def for_verification(station)
        metadata = station.metadata
        offset = metadata["dataTimeZone"]
        return metadata unless offset.is_a?(String) && station.metadata_verified_at && station.data_timezone_offset_minutes

        begin
          number = BigDecimal(offset)
        rescue ArgumentError
          return metadata
        end
        return metadata unless number.finite? && number * 60 == station.data_timezone_offset_minutes

        metadata.merge("dataTimeZone" => number)
      end
    end
  end
end
