# frozen_string_literal: true

module PostgresqlMcp
  module Tools
    # Tools for running SQL: read-only queries, query plans, and opt-in writes.
    module Sql
      module_function

      def all
        [
          ToolFactory.build(
            name: "query",
            description: "Run a read-only SQL query (e.g. SELECT) and return the rows. " \
                         "Executed in a READ ONLY transaction, so it can never modify data. " \
                         "Results are capped (see truncated in the response).",
            properties: { sql: Schema::SQL, params: Schema::PARAMS },
            required: %w[sql],
            read_only: true,
          ),
          ToolFactory.build(
            name: "explain_query",
            description: "Return the PostgreSQL execution plan for a statement (EXPLAIN). " \
                         "Set analyze=true to actually run it and report real timings; even then it " \
                         "runs READ ONLY so writes cannot execute. format is text (default), json, yaml or xml.",
            properties: {
              sql: Schema::SQL,
              params: Schema::PARAMS,
              analyze: Schema.bool("Run the statement and report actual row counts, timing and buffers."),
              format: Schema.str('Output format: "text" (default), "json", "yaml" or "xml".'),
            },
            required: %w[sql],
            read_only: true,
          ),
          ToolFactory.build(
            name: "execute",
            description: "Run a writing statement (INSERT/UPDATE/DELETE/DDL) with autocommit and return the " \
                         "command tag plus affected-row count (and any RETURNING rows). Disabled unless the " \
                         "server is started with POSTGRESQL_MCP_ALLOW_WRITE=true.",
            properties: { sql: Schema::SQL, params: Schema::PARAMS },
            required: %w[sql],
            destructive: true,
          ),
        ]
      end
    end
  end
end
