# frozen_string_literal: true

require "pg"
require "json"

require_relative "version"
require_relative "errors"

# Query groups. Each file defines a module under PostgresqlMcp::Queries holding
# the methods for one area; Database mixes them all in.
Dir[File.join(__dir__, "queries", "*.rb")].sort.each { |file| require file }

module PostgresqlMcp
  # A thin wrapper around a single PostgreSQL connection (via the +pg+ gem).
  #
  # The connection target comes from +DATABASE_URL+ (a libpq connection URI or
  # key/value string) when set; otherwise libpq's own environment variables
  # (+PGHOST+, +PGPORT+, +PGUSER+, +PGPASSWORD+, +PGDATABASE+, ...) are used.
  #
  # Behaviour is tunable via +POSTGRESQL_MCP_STATEMENT_TIMEOUT+ (ms),
  # +POSTGRESQL_MCP_MAX_ROWS+, and +POSTGRESQL_MCP_ALLOW_WRITE+.
  #
  # A Database owns one lazily-opened connection and must be {#close}d when done.
  # Read queries run inside a +READ ONLY+ transaction so they can never mutate
  # state, even through volatile functions; writes go through {Queries::Sql#execute}
  # and are refused unless writes are explicitly enabled.
  class Database
    # Values are returned in PostgreSQL's text representation (SQL NULL becomes
    # Ruby +nil+); no client-side type mapping is applied, so output is exact
    # and JSON-encodes predictably for any column type.
    DEFAULT_STATEMENT_TIMEOUT = 30_000
    DEFAULT_MAX_ROWS = 1_000

    # Mix in every query group (Sql, Introspection, Admin).
    Queries.constants.sort.each { |name| include Queries.const_get(name) }

    def initialize(url: nil, statement_timeout: nil, max_rows: nil, allow_write: nil, connection: nil)
      @url = url || ENV["DATABASE_URL"]
      @statement_timeout = statement_timeout || env_int("POSTGRESQL_MCP_STATEMENT_TIMEOUT", DEFAULT_STATEMENT_TIMEOUT)
      @max_rows = max_rows || env_int("POSTGRESQL_MCP_MAX_ROWS", DEFAULT_MAX_ROWS)
      @allow_write = allow_write.nil? ? env_bool("POSTGRESQL_MCP_ALLOW_WRITE", false) : allow_write
      @connection = connection

      raise ConfigurationError, "statement_timeout must be 0 or greater" if @statement_timeout.negative?
      raise ConfigurationError, "max_rows must be greater than 0" if @max_rows < 1
    end

    attr_reader :url, :statement_timeout, :max_rows

    def allow_write?
      @allow_write
    end

    # Close the underlying connection if one was opened. Safe to call repeatedly.
    def close
      @connection&.close
    rescue PG::Error
      nil
    ensure
      @connection = nil
    end

    private

    # The live connection, opened (and configured) on first use.
    def connection
      @connection ||= establish_connection
    end

    def establish_connection
      conn = @url.nil? || @url.empty? ? PG.connect : PG.connect(@url)
      conn.exec("SET statement_timeout = #{Integer(@statement_timeout)}")
      conn
    rescue PG::Error => e
      conn&.close
      raise ConnectionError, "Could not connect to PostgreSQL: #{clean_message(e)}"
    end

    # Run a statement inside a READ ONLY transaction and return the raw PG::Result.
    # Any write attempt — direct or via a volatile function — fails here, which is
    # exactly the guarantee the read-only tools rely on.
    def read_only(sql, params = [])
      conn = connection
      conn.exec("BEGIN TRANSACTION READ ONLY")
      result = exec(conn, sql, params)
      conn.exec("COMMIT")
      result
    rescue PG::Error => e
      rollback(conn)
      raise QueryError, clean_message(e)
    end

    # Run a statement with autocommit (no surrounding transaction) so that
    # statements which cannot run in a transaction block — VACUUM, CREATE
    # DATABASE, CREATE INDEX CONCURRENTLY — work. Used only by #execute.
    def write(sql, params = [])
      exec(connection, sql, params)
    rescue PG::Error => e
      raise QueryError, clean_message(e)
    end

    # Run a read-only statement and return its rows as an array of hashes.
    def select_rows(sql, params = [])
      to_rows(read_only(sql, params))
    end

    # exec_params (extended protocol) is used when params are present; it allows
    # only one statement. With no params, exec (simple protocol) is used, which
    # also permits multiple `;`-separated statements.
    def exec(conn, sql, params)
      params.nil? || params.empty? ? conn.exec(sql) : conn.exec_params(sql, params)
    end

    # Turn a PG::Result into an array of `{ column => value }` hashes, optionally
    # capped at +limit+ rows.
    def to_rows(result, limit = nil)
      fields = result.fields
      values = limit ? result.values.first(limit) : result.values
      values.map { |row| fields.zip(row).to_h }
    end

    def stringify(value)
      value.is_a?(String) ? value : JSON.pretty_generate(value)
    end

    def rollback(conn)
      conn&.exec("ROLLBACK")
    rescue PG::Error
      nil
    end

    def clean_message(error)
      error.message.to_s.strip
    end

    def env_int(name, default)
      raw = ENV[name]
      return default if raw.nil? || raw.empty?

      Integer(raw, 10)
    rescue ArgumentError
      raise ConfigurationError, "#{name} must be an integer, got #{raw.inspect}"
    end

    def env_bool(name, default)
      raw = ENV[name]
      return default if raw.nil? || raw.empty?

      %w[1 true yes on].include?(raw.strip.downcase)
    end
  end
end
