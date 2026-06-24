# frozen_string_literal: true

module PostgresqlMcp
  module Queries
    # Schema introspection: schemas, tables, views, columns, indexes,
    # constraints, foreign keys, functions, sequences and enum types.
    #
    # Every query reads the system catalogs and takes schema/table identifiers as
    # bound parameters, never string interpolation.
    module Introspection
      def list_schemas
        select_rows(<<~'SQL')
          SELECT n.nspname AS schema_name,
                 pg_catalog.pg_get_userbyid(n.nspowner) AS owner
          FROM pg_catalog.pg_namespace n
          WHERE n.nspname NOT LIKE 'pg\_%'
            AND n.nspname <> 'information_schema'
          ORDER BY n.nspname
        SQL
      end

      def list_tables(schema: "public")
        select_rows(<<~'SQL', [schema])
          SELECT c.relname AS table_name,
                 CASE c.relkind
                   WHEN 'r' THEN 'table'
                   WHEN 'p' THEN 'partitioned table'
                   WHEN 'f' THEN 'foreign table'
                 END AS type,
                 pg_catalog.obj_description(c.oid, 'pg_class') AS comment,
                 pg_size_pretty(pg_total_relation_size(c.oid)) AS total_size,
                 c.reltuples::bigint AS estimated_rows
          FROM pg_catalog.pg_class c
          JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
          WHERE c.relkind IN ('r', 'p', 'f')
            AND n.nspname = $1
          ORDER BY c.relname
        SQL
      end

      def list_views(schema: "public")
        select_rows(<<~'SQL', [schema])
          SELECT c.relname AS view_name,
                 CASE c.relkind WHEN 'v' THEN 'view' WHEN 'm' THEN 'materialized view' END AS type,
                 pg_catalog.obj_description(c.oid, 'pg_class') AS comment
          FROM pg_catalog.pg_class c
          JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
          WHERE c.relkind IN ('v', 'm')
            AND n.nspname = $1
          ORDER BY c.relname
        SQL
      end

      def describe_table(table:, schema: "public")
        select_rows(<<~'SQL', [schema, table])
          SELECT a.attname AS column_name,
                 pg_catalog.format_type(a.atttypid, a.atttypmod) AS data_type,
                 NOT a.attnotnull AS is_nullable,
                 pg_catalog.pg_get_expr(d.adbin, d.adrelid) AS default_value,
                 a.attnum AS position,
                 EXISTS (
                   SELECT 1 FROM pg_catalog.pg_constraint pk
                   WHERE pk.conrelid = a.attrelid AND pk.contype = 'p' AND a.attnum = ANY (pk.conkey)
                 ) AS is_primary_key
          FROM pg_catalog.pg_attribute a
          JOIN pg_catalog.pg_class c ON c.oid = a.attrelid
          JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
          LEFT JOIN pg_catalog.pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
          WHERE n.nspname = $1 AND c.relname = $2
            AND a.attnum > 0 AND NOT a.attisdropped
          ORDER BY a.attnum
        SQL
      end

      def list_indexes(table:, schema: "public")
        select_rows(<<~'SQL', [schema, table])
          SELECT i.relname AS index_name,
                 idx.indisunique AS is_unique,
                 idx.indisprimary AS is_primary,
                 am.amname AS method,
                 pg_catalog.pg_get_indexdef(idx.indexrelid) AS definition
          FROM pg_catalog.pg_index idx
          JOIN pg_catalog.pg_class i ON i.oid = idx.indexrelid
          JOIN pg_catalog.pg_class t ON t.oid = idx.indrelid
          JOIN pg_catalog.pg_namespace n ON n.oid = t.relnamespace
          JOIN pg_catalog.pg_am am ON am.oid = i.relam
          WHERE n.nspname = $1 AND t.relname = $2
          ORDER BY i.relname
        SQL
      end

      def list_constraints(table:, schema: "public")
        select_rows(<<~'SQL', [schema, table])
          SELECT con.conname AS constraint_name,
                 CASE con.contype
                   WHEN 'p' THEN 'primary_key'
                   WHEN 'f' THEN 'foreign_key'
                   WHEN 'u' THEN 'unique'
                   WHEN 'c' THEN 'check'
                   WHEN 'x' THEN 'exclusion'
                 END AS type,
                 pg_catalog.pg_get_constraintdef(con.oid) AS definition
          FROM pg_catalog.pg_constraint con
          JOIN pg_catalog.pg_class c ON c.oid = con.conrelid
          JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
          WHERE n.nspname = $1 AND c.relname = $2
          ORDER BY con.contype, con.conname
        SQL
      end

      def list_foreign_keys(table:, schema: "public")
        select_rows(<<~'SQL', [schema, table])
          SELECT con.conname AS constraint_name,
                 rn.nspname AS referenced_schema,
                 rc.relname AS referenced_table,
                 pg_catalog.pg_get_constraintdef(con.oid) AS definition
          FROM pg_catalog.pg_constraint con
          JOIN pg_catalog.pg_class c ON c.oid = con.conrelid
          JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
          JOIN pg_catalog.pg_class rc ON rc.oid = con.confrelid
          JOIN pg_catalog.pg_namespace rn ON rn.oid = rc.relnamespace
          WHERE con.contype = 'f' AND n.nspname = $1 AND c.relname = $2
          ORDER BY con.conname
        SQL
      end

      def list_functions(schema: "public")
        select_rows(<<~'SQL', [schema])
          SELECT p.proname AS function_name,
                 pg_catalog.pg_get_function_arguments(p.oid) AS arguments,
                 pg_catalog.pg_get_function_result(p.oid) AS return_type,
                 l.lanname AS language,
                 CASE p.prokind
                   WHEN 'f' THEN 'function'
                   WHEN 'p' THEN 'procedure'
                   WHEN 'a' THEN 'aggregate'
                   WHEN 'w' THEN 'window'
                 END AS kind
          FROM pg_catalog.pg_proc p
          JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
          JOIN pg_catalog.pg_language l ON l.oid = p.prolang
          WHERE n.nspname = $1
          ORDER BY p.proname
        SQL
      end

      def list_sequences(schema: "public")
        select_rows(<<~'SQL', [schema])
          SELECT sequencename AS sequence_name,
                 data_type,
                 start_value,
                 min_value,
                 max_value,
                 increment_by,
                 cycle,
                 last_value
          FROM pg_catalog.pg_sequences
          WHERE schemaname = $1
          ORDER BY sequencename
        SQL
      end

      def list_enums(schema: "public")
        select_rows(<<~'SQL', [schema])
          SELECT t.typname AS enum_name,
                 array_agg(e.enumlabel ORDER BY e.enumsortorder) AS values
          FROM pg_catalog.pg_type t
          JOIN pg_catalog.pg_enum e ON e.enumtypid = t.oid
          JOIN pg_catalog.pg_namespace n ON n.oid = t.typnamespace
          WHERE n.nspname = $1
          GROUP BY t.typname
          ORDER BY t.typname
        SQL
      end
    end
  end
end
