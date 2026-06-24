# frozen_string_literal: true

module PostgresqlMcp
  # Helpers for building the JSON Schema property fragments used by tool input
  # schemas, keeping the tool definitions concise and consistent.
  module Schema
    module_function

    # A string property.
    def str(description) = { type: "string", description: description }

    # An integer property.
    def int(description) = { type: "integer", description: description }

    # A boolean property.
    def bool(description) = { type: "boolean", description: description }

    # A free-form array property. Deliberately omits `items` so MCP input
    # validation accepts elements of any type (e.g. mixed query parameters).
    def array(description) = { type: "array", description: description }

    # Shared properties that appear across most tools.
    SCHEMA = str('Schema name. Defaults to "public" when omitted.').freeze
    TABLE = str("Table name (unqualified).").freeze
    SQL = str("A single SQL statement. Use $1, $2, ... placeholders with the params array for values.").freeze
    PARAMS = array("Optional positional values bound to $1, $2, ... in the SQL.").freeze
  end
end
