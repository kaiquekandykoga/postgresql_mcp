# frozen_string_literal: true

require "mcp"

require_relative "version"
require_relative "tools"

module PostgresqlMcp
  # Builds and runs the PostgreSQL MCP server over stdio.
  module Server
    module_function

    SERVER_NAME = "postgresql_mcp"

    USAGE = <<~TEXT
      postgresql-mcp - MCP server for PostgreSQL

      Usage: postgresql-mcp [options]

      The server speaks the Model Context Protocol over stdio. It is normally
      launched by an MCP client (Claude, an editor, an agent), not run directly.

      Options:
        -v, --version   Print the version and exit.
        -h, --help      Print this help and exit.

      Connection (one of):
        DATABASE_URL    libpq connection URI or key/value string, e.g.
                        postgres://user:pass@host:5432/dbname
        PGHOST, PGPORT, PGUSER, PGPASSWORD, PGDATABASE, ...
                        Standard libpq environment variables (used when
                        DATABASE_URL is unset).

      Optional environment variables:
        POSTGRESQL_MCP_STATEMENT_TIMEOUT   Per-statement timeout in ms (default 30000; 0 disables).
        POSTGRESQL_MCP_MAX_ROWS            Max rows returned by the query tool (default 1000).
        POSTGRESQL_MCP_ALLOW_WRITE         Set to true to enable the execute (write) tool.
    TEXT

    # Build the underlying MCP::Server with every PostgreSQL tool registered.
    def build
      MCP::Server.new(
        name: SERVER_NAME,
        version: PostgresqlMcp::VERSION,
        tools: PostgresqlMcp::Tools.all,
      )
    end

    # Entry point for the executable. Handles --version/--help, then serves stdio.
    def run(argv = ARGV)
      case argv[0]
      when "-v", "--version"
        puts PostgresqlMcp::VERSION
        return
      when "-h", "--help"
        puts USAGE
        return
      end

      load_dotenv
      MCP::Server::Transports::StdioTransport.new(build).open
    end

    # Load a local .env file when the optional `dotenv` gem is available. The
    # server also works with configuration injected directly into the environment.
    def load_dotenv
      require "dotenv"
      Dotenv.load
    rescue LoadError
      nil
    end
  end
end
