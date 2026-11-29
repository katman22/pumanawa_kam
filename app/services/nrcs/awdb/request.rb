module Nrcs
  module Awdb
    class Request < ApplicationService
      ROOT = "https://wcc.sc.egov.usda.gov/awdbRestApi/services/v1".freeze
      PATHS = %w[stations data].freeze
      TIMEOUT = 6
      MAX_BYTES = 8.megabytes

      def initialize(path:, params: {})
        @path, @params = path, params
      end

      def call
        return failed(code: "invalid_request") unless PATHS.include?(@path) && @params.is_a?(Hash)

        2.times do |attempt|
          begin
            response = HTTParty.get("#{ROOT}/#{@path}", query: @params,
              headers: { "Accept" => "application/json", "User-Agent" => "pumanawa_kam (#{ENV['APPLICATION_EMAIL']})" },
              timeout: TIMEOUT, follow_redirects: false)
            status = response.code.to_i
            headers = response.headers.to_h.transform_keys { |key| key.to_s.downcase }
            if status >= 500 && attempt.zero?
              sleep 0.2
              next
            end
            return failed(code: "rate_limited", retry_at: retry_at(headers["retry-after"])) if status == 429
            return failed(code: "http_#{status}") unless status == 200
            raw_body = response.body
            return failed(code: "response_too_large") if raw_body.bytesize > MAX_BYTES

            body = JSON.parse(raw_body, decimal_class: BigDecimal)
            return failed(code: "invalid_payload") unless body.is_a?(Array)

            return successful(status: status, headers: headers, body: body, fetched_at: Time.current.utc)
          rescue Timeout::Error, SocketError, Errno::ECONNRESET, Errno::ECONNREFUSED, Errno::ETIMEDOUT, EOFError, OpenSSL::SSL::SSLError, HTTParty::Error => error
            return failed(code: "transport_error", error_class: error.class.name) unless attempt.zero?
            sleep 0.2
          rescue JSON::ParserError, TypeError
            return failed(code: "malformed_json")
          end
        end
      end

      private

      def retry_at(value)
        value = value.first if value.is_a?(Array)
        return Time.current + value.to_i.seconds if value.to_s.match?(/\A\d+\z/)

        Time.httpdate(value.to_s)
      rescue ArgumentError
        Time.current + 15.minutes
      end
    end
  end
end
