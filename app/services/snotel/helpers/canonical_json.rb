# frozen_string_literal: true

module Snotel
  module Helpers
    module CanonicalJson
      module_function

      def generate(value)
        case value
        when Hash
          keys = value.keys.map(&:to_s)
          raise ArgumentError, "duplicate JSON keys" unless keys.uniq.size == keys.size
          "{" + value.sort_by { |key, _| key.to_s }.map { |key, item| "#{JSON.generate(key.to_s)}:#{generate(item)}" }.join(",") + "}"
        when Array
          "[" + value.map { |item| generate(item) }.join(",") + "]"
        when BigDecimal
          raise ArgumentError, "non-finite decimal" unless value.finite?
          value.zero? ? "0" : value.to_s("F").sub(/\.0+\z/, "").sub(/(\.\d*?)0+\z/, '\\1')
        when Float
          raise ArgumentError, "non-finite float" unless value.finite?
          JSON.generate(value)
        when Integer, String, TrueClass, FalseClass, NilClass
          JSON.generate(value)
        else
          raise ArgumentError, "unsupported provider evidence: #{value.class}"
        end
      end
    end
  end
end
