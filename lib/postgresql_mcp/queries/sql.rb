# frozen_string_literal: true

module PostgresqlMcp
  module Queries
    # Raw SQL: read-only queries, query plans, and (opt-in) writes.
    #
    # All three accept an optional +params+ array for parameterised statements
    # (+$1+, +$2+, ...), which is the safe way to pass values into SQL.
    module Sql
      # Run a read-only SQL statement (typically a SELECT) and return its rows.
      # Executed in a READ ONLY transaction, so any attempt to write fails.
      # Rows are capped at +max_rows+; +truncated+ reports whether more existed.
      def query(sql:, params: nil)
        result = read_only(sql, Array(params))
        {
          "columns" => result.fields,
          "row_count" => result.ntuples,
          "truncated" => result.ntuples > max_rows,
          "rows" => to_rows(result, max_rows),
        }
      end

      # Run a writing statement (INSERT/UPDATE/DELETE/DDL). Refused unless writes
      # are enabled via POSTGRESQL_MCP_ALLOW_WRITE. Runs with autocommit. Returns
      # the command tag and affected-row count, plus rows for RETURNING clauses.
      def execute(sql:, params: nil)
        unless allow_write?
          raise WriteNotAllowedError,
                "Writes are disabled. Set POSTGRESQL_MCP_ALLOW_WRITE=true to enable the execute tool."
        end

        result = write(sql, Array(params))
        out = { "command" => result.cmd_status, "affected_rows" => result.cmd_tuples }
        out["rows"] = to_rows(result) unless result.ntuples.zero?
        out
      end

      # Return the query plan for a statement via EXPLAIN. With +analyze+ the
      # statement is actually run (timing + buffers reported); it stays inside a
      # READ ONLY transaction, so EXPLAIN ANALYZE can never execute a write.
      # +format+ is one of text (default), json, yaml, xml.
      def explain_query(sql:, params: nil, analyze: nil, format: nil)
        fmt = (format || "text").to_s.downcase
        unless %w[text json yaml xml].include?(fmt)
          raise QueryError, %(format must be one of "text", "json", "yaml", "xml")
        end

        options = +"FORMAT #{fmt.upcase}"
        options << ", ANALYZE true, BUFFERS true" if analyze
        result = read_only("EXPLAIN (#{options}) #{sql}", Array(params))
        result.values.map { |row| stringify(row.first) }.join("\n")
      end
    end
  end
end
