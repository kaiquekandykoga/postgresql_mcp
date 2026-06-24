# frozen_string_literal: true

require_relative "test_helper"

class DatabaseTest < Test::Unit::TestCase
  include TestHelpers

  # ----- configuration -----

  test "rejects a non-positive max_rows" do
    assert_raise(PostgresqlMcp::ConfigurationError) { PostgresqlMcp::Database.new(max_rows: 0) }
  end

  test "rejects a negative statement_timeout" do
    assert_raise(PostgresqlMcp::ConfigurationError) { PostgresqlMcp::Database.new(statement_timeout: -1) }
  end

  test "reads tuning and write permission from the environment" do
    with_env("POSTGRESQL_MCP_MAX_ROWS" => "50", "POSTGRESQL_MCP_ALLOW_WRITE" => "true") do
      database = PostgresqlMcp::Database.new
      assert_equal(50, database.max_rows)
      assert_true(database.allow_write?)
    end
  end

  test "raises on a non-integer tuning value" do
    with_env("POSTGRESQL_MCP_MAX_ROWS" => "lots") do
      assert_raise(PostgresqlMcp::ConfigurationError) { PostgresqlMcp::Database.new }
    end
  end

  # ----- connecting -----

  test "connects with DATABASE_URL when set" do
    fake = FakeConnection.new
    with_env("DATABASE_URL" => "postgres://localhost/app") do
      stub_pg_connect(fake) do
        PostgresqlMcp::Database.new.list_schemas
      end
    end
    assert_equal(["postgres://localhost/app"], fake.connect_args.first)
  end

  test "connects via libpq environment variables when DATABASE_URL is unset" do
    fake = FakeConnection.new
    with_env("DATABASE_URL" => nil) do
      stub_pg_connect(fake) do
        PostgresqlMcp::Database.new.list_schemas
      end
    end
    assert_equal([], fake.connect_args.first)
  end

  test "applies the statement timeout once on connect" do
    fake = FakeConnection.new
    with_env("DATABASE_URL" => "postgres://localhost/app") do
      stub_pg_connect(fake) do
        PostgresqlMcp::Database.new(statement_timeout: 5000).list_schemas
      end
    end
    assert_include(fake.calls.map { |c| c[:sql] }, "SET statement_timeout = 5000")
  end

  test "maps a failed connection to ConnectionError" do
    with_env("DATABASE_URL" => "postgres://localhost/app") do
      stub_pg_connect_error(PG::ConnectionBad.new("could not connect")) do
        error = assert_raise(PostgresqlMcp::ConnectionError) { PostgresqlMcp::Database.new.list_schemas }
        assert_match(/could not connect/, error.message)
      end
    end
  end

  test "closes the underlying connection" do
    database, fake = build_database
    database.close
    assert_true(fake.closed?)
  end

  # ----- read-only transactions -----

  test "wraps reads in a READ ONLY transaction" do
    database, fake = build_database
    database.query(sql: "SELECT 1")
    statements = fake.calls.map { |c| c[:sql] }
    assert_equal("BEGIN TRANSACTION READ ONLY", statements.first)
    assert_equal("COMMIT", statements.last)
    assert_include(statements, "SELECT 1")
  end

  test "rolls back when a read fails, and maps it to QueryError" do
    database, fake = build_database(error: PG::Error.new("boom"))
    assert_raise(PostgresqlMcp::QueryError) { database.query(sql: "SELECT bad") }
    assert_include(fake.calls.map { |c| c[:sql] }, "ROLLBACK")
  end

  # ----- the query tool -----

  test "query returns columns, rows and the total count" do
    result = FakeResult.new(fields: %w[id name], values: [%w[1 a], %w[2 b]])
    database, = build_database(result: result)
    out = database.query(sql: "SELECT id, name FROM t")
    assert_equal(%w[id name], out["columns"])
    assert_equal(2, out["row_count"])
    assert_false(out["truncated"])
    assert_equal([{ "id" => "1", "name" => "a" }, { "id" => "2", "name" => "b" }], out["rows"])
  end

  test "query caps rows at max_rows and flags truncation" do
    result = FakeResult.new(fields: %w[n], values: [%w[1], %w[2], %w[3]])
    database, = build_database(result: result, max_rows: 2)
    out = database.query(sql: "SELECT n FROM t")
    assert_equal(3, out["row_count"])
    assert_true(out["truncated"])
    assert_equal(2, out["rows"].length)
  end

  test "query binds params via exec_params" do
    database, fake = build_database
    database.query(sql: "SELECT * FROM t WHERE id = $1", params: [7])
    data = fake.queries.first
    assert_equal("SELECT * FROM t WHERE id = $1", data[:sql])
    assert_equal([7], data[:params])
  end

  # ----- the execute tool -----

  test "execute is refused unless writes are enabled" do
    database, fake = build_database
    error = assert_raise(PostgresqlMcp::WriteNotAllowedError) { database.execute(sql: "DELETE FROM t") }
    assert_match(/POSTGRESQL_MCP_ALLOW_WRITE/, error.message)
    assert_empty(fake.calls)
  end

  test "execute runs with autocommit and reports the command tag" do
    result = FakeResult.new(cmd_status: "INSERT 0 1", cmd_tuples: 1)
    database, fake = build_database(result: result, allow_write: true)
    out = database.execute(sql: "INSERT INTO t DEFAULT VALUES")
    assert_equal("INSERT 0 1", out["command"])
    assert_equal(1, out["affected_rows"])
    assert_equal(["INSERT INTO t DEFAULT VALUES"], fake.calls.map { |c| c[:sql] })
    assert_not_include(fake.calls.map { |c| c[:sql] }, "BEGIN TRANSACTION READ ONLY")
  end

  test "execute returns RETURNING rows when present" do
    result = FakeResult.new(fields: %w[id], values: [%w[10]], cmd_status: "INSERT 0 1", cmd_tuples: 1)
    database, = build_database(result: result, allow_write: true)
    out = database.execute(sql: "INSERT INTO t DEFAULT VALUES RETURNING id")
    assert_equal([{ "id" => "10" }], out["rows"])
  end

  # ----- the explain_query tool -----

  test "explain_query builds EXPLAIN and stays read-only" do
    result = FakeResult.new(fields: ["QUERY PLAN"], values: [["Seq Scan on t"]])
    database, fake = build_database(result: result)
    plan = database.explain_query(sql: "SELECT * FROM t")
    assert_equal("Seq Scan on t", plan)
    data = fake.queries.first
    assert_equal("EXPLAIN (FORMAT TEXT) SELECT * FROM t", data[:sql])
    assert_equal("BEGIN TRANSACTION READ ONLY", fake.calls.first[:sql])
  end

  test "explain_query honours analyze and format" do
    database, fake = build_database
    database.explain_query(sql: "SELECT 1", analyze: true, format: "json")
    assert_equal("EXPLAIN (FORMAT JSON, ANALYZE true, BUFFERS true) SELECT 1", fake.queries.first[:sql])
  end

  test "explain_query rejects an unknown format" do
    database, = build_database
    assert_raise(PostgresqlMcp::QueryError) { database.explain_query(sql: "SELECT 1", format: "csv") }
  end
end
