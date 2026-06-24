# frozen_string_literal: true

require "json"
require "mcp"

require_relative "database"

module PostgresqlMcp
  # Turns a compact tool spec into an MCP::Tool.
  #
  # Every tool maps 1:1 to a {PostgresqlMcp::Database} method of the same name, so
  # a single handler forwards the validated arguments straight through. Parameter
  # defaults therefore live in one place: the Database method signature.
  module ToolFactory
    module_function

    # Build an MCP::Tool.
    #
    # @param name [String] tool name; must match a Database method.
    # @param description [String] human/LLM-facing description.
    # @param properties [Hash] JSON Schema properties for each argument.
    # @param required [Array<String>] names of required arguments.
    # @param read_only [Boolean] true for tools that only read data.
    # @param destructive [Boolean] true for tools that may delete or irreversibly change data.
    # @param idempotent [Boolean] true when repeating the call has no extra effect.
    def build(name:, description:, properties: {}, required: [], read_only: false, destructive: false,
              idempotent: false)
      schema = { properties: properties }
      schema[:required] = required unless required.empty?
      annotations = {
        read_only_hint: read_only,
        destructive_hint: destructive,
        idempotent_hint: idempotent,
      }

      MCP::Tool.define(
        name: name,
        description: description,
        input_schema: schema,
        annotations: annotations,
      ) do |**args|
        args.delete(:server_context)
        ToolFactory.invoke(name, args)
      end
    end

    # Dispatch a validated tool call to the matching Database method and wrap the
    # result as an MCP tool response. Known failures (configuration, connection,
    # query and write-permission errors) become a clean tool error rather than a
    # transport-level error. The connection is always closed afterwards.
    def invoke(name, args)
      database = Database.new
      result = database.public_send(name, **args)
      text = result.is_a?(String) ? result : JSON.pretty_generate(result)
      MCP::Tool::Response.new([{ type: "text", text: text }])
    rescue PostgresqlMcp::Error => e
      MCP::Tool::Response.new([{ type: "text", text: e.message }], error: true)
    ensure
      database&.close
    end
  end
end
