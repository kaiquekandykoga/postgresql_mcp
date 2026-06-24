# frozen_string_literal: true

module PostgresqlMcp
  module Tools
    # Tools for server, database and activity introspection.
    module Admin
      module_function

      def all
        [
          ToolFactory.build(
            name: "server_info",
            description: "Server version, current database/user, time zone, listen address and database size.",
            read_only: true,
          ),
          ToolFactory.build(
            name: "list_databases",
            description: "List databases on the server, with owner, encoding, collation and connection flags.",
            read_only: true,
          ),
          ToolFactory.build(
            name: "list_roles",
            description: "List database roles (users/groups) and their attributes (login, superuser, etc.).",
            read_only: true,
          ),
          ToolFactory.build(
            name: "database_size",
            description: "Report the on-disk size of a database (the current one when database is omitted).",
            properties: { database: Schema.str("Database name. Defaults to the connected database.") },
            read_only: true,
          ),
          ToolFactory.build(
            name: "table_size",
            description: "Report total, table and index sizes and the estimated row count for a table.",
            properties: { table: Schema::TABLE, schema: Schema::SCHEMA },
            required: %w[table],
            read_only: true,
          ),
          ToolFactory.build(
            name: "list_active_queries",
            description: "List backends currently connected to the server (from pg_stat_activity), " \
                         "with state, wait events, running time and the current query.",
            read_only: true,
          ),
        ]
      end
    end
  end
end
