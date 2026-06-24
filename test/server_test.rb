# frozen_string_literal: true

require_relative "test_helper"

class ServerTest < Test::Unit::TestCase
  include TestHelpers

  def find_tool(name)
    PostgresqlMcp::Tools.all.find { |tool| tool.name_value == name } or raise "tool #{name} not registered"
  end

  def tools
    PostgresqlMcp::Tools.all
  end

  # ----- .build -----

  test ".build builds an MCP server named postgresql_mcp with every tool" do
    server = PostgresqlMcp::Server.build
    assert_kind_of(MCP::Server, server)
    assert_equal("postgresql_mcp", server.name)
    assert_equal(PostgresqlMcp::VERSION, server.version)
    assert_equal(PostgresqlMcp::Tools.all.size, server.tools.size)
  end

  # ----- tool registry -----

  test "registers the full tool set" do
    assert_operator(tools.size, :>=, 15)
  end

  test "gives every tool a unique name" do
    names = tools.map(&:name_value)
    assert_equal(names.length, names.uniq.length)
  end

  test "maps every tool to a Database method of the same name" do
    database = PostgresqlMcp::Database.new
    tools.each do |tool|
      assert_respond_to(database, tool.name_value)
    end
  end

  test "produces a valid JSON Schema for every tool" do
    tools.each do |tool|
      schema = tool.input_schema.to_h
      assert_equal("object", schema[:type])
      assert(schema.key?(:properties), "expected schema to declare :properties")
    end
  end

  test "marks read-only and write tools with the right annotations" do
    assert_true(find_tool("query").annotations_value.read_only_hint)
    assert_true(find_tool("describe_table").annotations_value.read_only_hint)
    assert_true(find_tool("execute").annotations_value.destructive_hint)
    assert_false(find_tool("execute").annotations_value.read_only_hint)
  end

  test "declares params as a free-form array so mixed values are not rejected" do
    params = find_tool("query").input_schema.to_h.dig(:properties, :params)
    assert_equal("array", params[:type])
    assert_false(params.key?(:items))
  end

  test "accepts mixed-type params during schema validation" do
    tool = find_tool("query")
    assert_nothing_raised do
      tool.input_schema.validate_arguments("sql" => "SELECT $1, $2, $3", "params" => [1, "a", nil])
    end
  end

  # ----- tool dispatch -----

  test "forwards arguments to the database and returns JSON text" do
    stub_pg_connect(FakeConnection.new(result: FakeResult.new(fields: %w[n], values: [%w[1]]))) do
      response = find_tool("query").call(sql: "SELECT 1 AS n")
      assert_kind_of(MCP::Tool::Response, response)
      assert_false(response.error?)
      parsed = JSON.parse(response.content.first[:text])
      assert_equal(%w[n], parsed["columns"])
      assert_equal([{ "n" => "1" }], parsed["rows"])
    end
  end

  test "passes string results through without JSON-encoding" do
    result = FakeResult.new(fields: ["QUERY PLAN"], values: [["Seq Scan on t  (cost=0.00..1.00 rows=1)"]])
    stub_pg_connect(FakeConnection.new(result: result)) do
      response = find_tool("explain_query").call(sql: "SELECT * FROM t")
      assert_equal("Seq Scan on t  (cost=0.00..1.00 rows=1)", response.content.first[:text])
    end
  end

  test "ignores an injected server_context argument" do
    stub_pg_connect(FakeConnection.new) do
      response = find_tool("list_schemas").call(server_context: :ignored)
      assert_false(response.error?)
    end
  end

  test "turns a query failure into a tool error response" do
    stub_pg_connect(FakeConnection.new(error: PG::Error.new("syntax error at or near"))) do
      response = find_tool("query").call(sql: "SELEKT 1")
      assert_true(response.error?)
      assert_match(/syntax error/, response.content.first[:text])
    end
  end

  test "turns a disabled write into a tool error response" do
    with_env("POSTGRESQL_MCP_ALLOW_WRITE" => nil) do
      response = find_tool("execute").call(sql: "DELETE FROM t")
      assert_true(response.error?)
      assert_match(/POSTGRESQL_MCP_ALLOW_WRITE/, response.content.first[:text])
    end
  end

  test "turns a failed connection into a tool error response" do
    stub_pg_connect_error(PG::ConnectionBad.new("connection refused")) do
      response = find_tool("list_schemas").call
      assert_true(response.error?)
      assert_match(/connection refused/, response.content.first[:text])
    end
  end

  # ----- end-to-end through the MCP server -----

  test "answers a tools/call JSON-RPC request" do
    stub_pg_connect(FakeConnection.new(result: FakeResult.new(fields: %w[n], values: [%w[1]]))) do
      server = PostgresqlMcp::Server.build
      request = {
        jsonrpc: "2.0", id: 1, method: "tools/call",
        params: { name: "query", arguments: { sql: "SELECT 1 AS n" } }
      }
      response = JSON.parse(server.handle_json(JSON.generate(request)))
      assert_false(response.dig("result", "isError"))
      text = response.dig("result", "content", 0, "text")
      assert_equal(%w[n], JSON.parse(text)["columns"])
    end
  end

  test "lists tools over JSON-RPC" do
    server = PostgresqlMcp::Server.build
    request = { jsonrpc: "2.0", id: 2, method: "tools/list", params: {} }
    response = JSON.parse(server.handle_json(JSON.generate(request)))
    names = response.dig("result", "tools").map { |t| t["name"] }
    assert_include(names, "query")
    assert_include(names, "describe_table")
    assert_include(names, "server_info")
  end

  # ----- .run CLI -----

  test ".run prints the version" do
    assert_equal("#{PostgresqlMcp::VERSION}\n", capture_stdout { PostgresqlMcp::Server.run(["--version"]) })
  end

  test ".run prints usage help" do
    assert_match(/MCP server for PostgreSQL/, capture_stdout { PostgresqlMcp::Server.run(["--help"]) })
  end
end
