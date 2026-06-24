# frozen_string_literal: true

module PostgresqlMcp
  module Tools
    # Tools for inspecting the schema: schemas, tables, views, columns, indexes,
    # constraints, foreign keys, functions, sequences and enum types.
    module Introspection
      module_function

      SCHEMA = Schema::SCHEMA
      TABLE = Schema::TABLE

      def all
        [
          ToolFactory.build(
            name: "list_schemas",
            description: "List user schemas (excludes pg_catalog, information_schema and pg_* internals).",
            read_only: true,
          ),
          ToolFactory.build(
            name: "list_tables",
            description: "List tables in a schema, with type, comment, on-disk size and estimated row count.",
            properties: { schema: SCHEMA },
            read_only: true,
          ),
          ToolFactory.build(
            name: "list_views",
            description: "List views and materialized views in a schema.",
            properties: { schema: SCHEMA },
            read_only: true,
          ),
          ToolFactory.build(
            name: "describe_table",
            description: "Describe a table's columns: name, data type, nullability, default, ordinal " \
                         "position and whether each is part of the primary key.",
            properties: { table: TABLE, schema: SCHEMA },
            required: %w[table],
            read_only: true,
          ),
          ToolFactory.build(
            name: "list_indexes",
            description: "List indexes on a table, including uniqueness, access method and full definition.",
            properties: { table: TABLE, schema: SCHEMA },
            required: %w[table],
            read_only: true,
          ),
          ToolFactory.build(
            name: "list_constraints",
            description: "List all constraints on a table (primary key, foreign key, unique, check, exclusion).",
            properties: { table: TABLE, schema: SCHEMA },
            required: %w[table],
            read_only: true,
          ),
          ToolFactory.build(
            name: "list_foreign_keys",
            description: "List foreign keys on a table and the tables they reference.",
            properties: { table: TABLE, schema: SCHEMA },
            required: %w[table],
            read_only: true,
          ),
          ToolFactory.build(
            name: "list_functions",
            description: "List functions and procedures in a schema, with arguments, return type and language.",
            properties: { schema: SCHEMA },
            read_only: true,
          ),
          ToolFactory.build(
            name: "list_sequences",
            description: "List sequences in a schema, with their range, increment and last value.",
            properties: { schema: SCHEMA },
            read_only: true,
          ),
          ToolFactory.build(
            name: "list_enums",
            description: "List user-defined enum types in a schema and their ordered values.",
            properties: { schema: SCHEMA },
            read_only: true,
          ),
        ]
      end
    end
  end
end
