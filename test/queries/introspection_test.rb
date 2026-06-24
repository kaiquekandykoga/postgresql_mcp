# frozen_string_literal: true

require_relative "../test_helper"

class IntrospectionTest < Test::Unit::TestCase
  include TestHelpers

  def database
    @database, @conn = build_database unless defined?(@database)
    @database
  end

  # The single catalog statement a method issued (transaction control removed).
  def statement
    @conn.queries.first
  end

  test "list_schemas reads pg_namespace with no params" do
    database.list_schemas
    assert_match(/pg_catalog\.pg_namespace/, statement[:sql])
    assert_nil(statement[:params])
  end

  test "list_tables filters pg_class by relkind and schema" do
    database.list_tables(schema: "app")
    assert_match(/pg_catalog\.pg_class/, statement[:sql])
    assert_match(/relkind IN \('r', 'p', 'f'\)/, statement[:sql])
    assert_equal(["app"], statement[:params])
  end

  test "list_tables defaults the schema to public" do
    database.list_tables
    assert_equal(["public"], statement[:params])
  end

  test "list_views selects views and materialized views" do
    database.list_views(schema: "app")
    assert_match(/relkind IN \('v', 'm'\)/, statement[:sql])
    assert_equal(["app"], statement[:params])
  end

  test "describe_table reads pg_attribute for the given table" do
    database.describe_table(table: "users", schema: "app")
    assert_match(/pg_catalog\.pg_attribute/, statement[:sql])
    assert_match(/format_type/, statement[:sql])
    assert_equal(%w[app users], statement[:params])
  end

  test "list_indexes reads pg_index for the given table" do
    database.list_indexes(table: "users")
    assert_match(/pg_catalog\.pg_index/, statement[:sql])
    assert_equal(%w[public users], statement[:params])
  end

  test "list_constraints reads pg_constraint for the given table" do
    database.list_constraints(table: "users")
    assert_match(/pg_catalog\.pg_constraint/, statement[:sql])
    assert_equal(%w[public users], statement[:params])
  end

  test "list_foreign_keys filters constraints to foreign keys" do
    database.list_foreign_keys(table: "orders")
    assert_match(/contype = 'f'/, statement[:sql])
    assert_equal(%w[public orders], statement[:params])
  end

  test "list_functions reads pg_proc for the schema" do
    database.list_functions(schema: "app")
    assert_match(/pg_catalog\.pg_proc/, statement[:sql])
    assert_equal(["app"], statement[:params])
  end

  test "list_sequences reads pg_sequences for the schema" do
    database.list_sequences
    assert_match(/pg_catalog\.pg_sequences/, statement[:sql])
    assert_equal(["public"], statement[:params])
  end

  test "list_enums reads pg_enum for the schema" do
    database.list_enums
    assert_match(/pg_catalog\.pg_enum/, statement[:sql])
    assert_equal(["public"], statement[:params])
  end
end
