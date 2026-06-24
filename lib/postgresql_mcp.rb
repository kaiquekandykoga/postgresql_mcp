# frozen_string_literal: true

require_relative "postgresql_mcp/version"
require_relative "postgresql_mcp/errors"
require_relative "postgresql_mcp/database"
require_relative "postgresql_mcp/schema"
require_relative "postgresql_mcp/tool_factory"
require_relative "postgresql_mcp/tools"
require_relative "postgresql_mcp/server"

# Top-level namespace for the PostgreSQL MCP server.
#
# - {PostgresqlMcp::Database} runs SQL and reads the system catalogs via the +pg+ gem.
# - {PostgresqlMcp::Tools} exposes each Database method as an MCP tool.
# - {PostgresqlMcp::Server} runs the tools over the Model Context Protocol.
module PostgresqlMcp
end
