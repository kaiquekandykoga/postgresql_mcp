# frozen_string_literal: true

require_relative "../test_helper"

class AdminTest < Test::Unit::TestCase
  include TestHelpers

  def database
    @database, @conn = build_database unless defined?(@database)
    @database
  end

  def statement
    @conn.queries.first
  end

  test "server_info reads server/connection details and returns a single object" do
    database.server_info
    assert_match(/version\(\)/, statement[:sql])
    assert_match(/current_database\(\)/, statement[:sql])
    assert_nil(statement[:params])
  end

  test "server_info returns an empty object when no row comes back" do
    assert_equal({}, database.server_info)
  end

  test "list_databases reads pg_database" do
    database.list_databases
    assert_match(/pg_catalog\.pg_database/, statement[:sql])
  end

  test "list_roles reads pg_roles and hides internal roles" do
    database.list_roles
    assert_match(/pg_catalog\.pg_roles/, statement[:sql])
    assert_match(/rolname NOT LIKE 'pg\\_%'/, statement[:sql])
  end

  test "database_size defaults to the current database" do
    database.database_size
    assert_match(/pg_database_size/, statement[:sql])
    assert_equal([nil], statement[:params])
  end

  test "database_size accepts a database name" do
    database.database_size(database: "other")
    assert_equal(["other"], statement[:params])
  end

  test "table_size reads relation sizes for the given table" do
    database.table_size(table: "events", schema: "app")
    assert_match(/pg_total_relation_size/, statement[:sql])
    assert_equal(%w[app events], statement[:params])
  end

  test "list_active_queries reads pg_stat_activity excluding itself" do
    database.list_active_queries
    assert_match(/pg_catalog\.pg_stat_activity/, statement[:sql])
    assert_match(/pg_backend_pid\(\)/, statement[:sql])
  end
end
