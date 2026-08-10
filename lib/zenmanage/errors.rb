# frozen_string_literal: true

module Zenmanage
  # Base error class for all Zenmanage SDK exceptions.
  class Error < StandardError; end

  # Raised when configuration is invalid or missing required values.
  class ConfigurationError < Error; end

  # Raised when fetching rules from the API fails after all retries.
  class FetchRulesError < Error; end

  # Raised when rules JSON is malformed or invalid.
  class InvalidRulesError < Error; end

  # Raised when a flag is not found and no default is provided.
  class EvaluationError < Error; end

  # Raised when a cache operation fails.
  class CacheError < Error; end
end
