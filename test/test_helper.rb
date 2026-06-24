# frozen_string_literal: true

require "json"
require "stringio"

require "postgresql_mcp"
require "test/unit"

# A stand-in for a PG::Result, exposing just the surface the Database layer
# reads: fields, values, ntuples, cmd_tuples and cmd_status.
class FakeResult
  attr_reader :fields, :values, :cmd_tuples, :cmd_status

  def initialize(fields: [], values: [], cmd_tuples: 0, cmd_status: "SELECT")
    @fields = fields
    @values = values
    @cmd_tuples = cmd_tuples
    @cmd_status = cmd_status
  end

  def ntuples
    @values.length
  end
end

# A stand-in for a PG::Connection. It records every statement (with bound
# params) and returns a canned result, so tests can assert the exact SQL a
# Database method produced — the database analog of asserting an HTTP request.
class FakeConnection
  # Transaction-control / session statements the Database issues around real
  # work. Error injection skips these so it surfaces on the actual statement.
  CONTROL = /\A\s*(BEGIN|COMMIT|ROLLBACK|SET|SHOW)\b/i

  attr_reader :calls, :connect_args

  def initialize(result: FakeResult.new, error: nil)
    @result = result
    @error = error
    @calls = []
    @connect_args = []
    @closed = false
  end

  def exec(sql)
    record(sql, nil)
  end

  def exec_params(sql, params)
    record(sql, params)
  end

  def close
    @closed = true
  end

  def closed?
    @closed
  end

  # Every statement issued, in order, as { sql:, params: }.
  # `queries` drops the transaction-control noise, leaving the real statements.
  def queries
    @calls.reject { |call| call[:sql].match?(CONTROL) }
  end

  private

  def record(sql, params)
    @calls << { sql: sql, params: params }
    raise @error if @error && !sql.match?(CONTROL)

    @result
  end
end

# Shared helpers for exercising the Database, tools and server against a fake
# connection. No PostgreSQL server is ever contacted.
module TestHelpers
  # Build a Database backed by an injected fake connection (so establish_connection
  # is never reached). Returns [database, fake_connection].
  def build_database(result: FakeResult.new, error: nil, **opts)
    fake = FakeConnection.new(result: result, error: error)
    [PostgresqlMcp::Database.new(connection: fake, **opts), fake]
  end

  # Replace PG.connect for the duration of the block, returning `fake` from every
  # call and recording the connection arguments on `fake.connect_args`.
  def stub_pg_connect(fake = FakeConnection.new)
    original = PG.method(:connect)
    PG.define_singleton_method(:connect) do |*args|
      fake.connect_args << args
      fake
    end
    yield fake
  ensure
    PG.define_singleton_method(:connect, original)
  end

  # Replace PG.connect with one that raises, to simulate a failed connection.
  def stub_pg_connect_error(error)
    original = PG.method(:connect)
    PG.define_singleton_method(:connect) { |*_args| raise error }
    yield
  ensure
    PG.define_singleton_method(:connect, original)
  end

  # Run the block with the given environment, restoring the original afterwards.
  def with_env(values)
    original = ENV.to_hash
    values.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
    yield
  ensure
    ENV.replace(original)
  end

  # Capture everything written to $stdout while the block runs.
  def capture_stdout
    original = $stdout
    $stdout = StringIO.new
    yield
    $stdout.string
  ensure
    $stdout = original
  end
end
