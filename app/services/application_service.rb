# frozen_string_literal: true

class ApplicationService
  def self.call(*args, **kwargs, &block)
    new(*args, **kwargs, &block).call
  end

  def failed(message)
    ServiceResult.new(success: false, value: message)
  end

  def failure(error: nil, errors: nil, message: nil, metadata: {})
    ServiceResult.new(success: false, error: error, errors: errors, value: message, metadata: metadata)
  end

  def ok(value: nil, metadata: {})
    ServiceResult.new(success: true, value: value, metadata: metadata)
  end

  def successful(value)
    ServiceResult.new(success: true, value: value)
  end
end
