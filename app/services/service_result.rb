# frozen_string_literal: true

class ServiceResult
  attr_reader :success, :value, :error, :errors, :metadata

  def initialize(success:, value: nil, error: nil, errors: [], metadata: {})
    @success = success
    @value = value
    @errors = errors
    @metadata = metadata
    @error = error
  end

  def success?
    success
  end
  def failure?
    !success
  end

  def to_h
    { success: success, value: value }
  end
end
