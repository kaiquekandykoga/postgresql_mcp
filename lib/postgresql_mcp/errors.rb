# frozen_string_literal: true

module PostgresqlMcp
  # Base class for every error raised by this library.
  class Error < StandardError; end

  # Raised when required configuration (connection target, tuning) is missing or invalid.
  class ConfigurationError < Error; end

  # Raised when a connection to PostgreSQL cannot be established.
  class ConnectionError < Error; end

  # Raised when PostgreSQL rejects a statement or returns an unexpected response.
  class QueryError < Error; end

  # Raised when a write/DDL statement is attempted but writes are not enabled.
  class WriteNotAllowedError < Error; end
end
