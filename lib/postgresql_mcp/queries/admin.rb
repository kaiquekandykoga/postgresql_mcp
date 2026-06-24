# frozen_string_literal: true

module PostgresqlMcp
  module Queries
    # Server, database and activity introspection: version/connection info,
    # database and role listings, on-disk sizes, and live backend activity.
    module Admin
      def server_info
        select_rows(<<~'SQL').first || {}
          SELECT version() AS version,
                 current_setting('server_version') AS server_version,
                 current_database() AS current_database,
                 current_user AS current_user,
                 current_setting('TimeZone') AS time_zone,
                 inet_server_addr()::text AS server_address,
                 inet_server_port() AS server_port,
                 pg_postmaster_start_time()::text AS postmaster_start_time,
                 pg_size_pretty(pg_database_size(current_database())) AS database_size
        SQL
      end

      def list_databases
        select_rows(<<~'SQL')
          SELECT d.datname AS name,
                 pg_catalog.pg_get_userbyid(d.datdba) AS owner,
                 pg_catalog.pg_encoding_to_char(d.encoding) AS encoding,
                 d.datcollate AS collate,
                 d.datctype AS ctype,
                 d.datallowconn AS allows_connections,
                 d.datistemplate AS is_template
          FROM pg_catalog.pg_database d
          ORDER BY d.datname
        SQL
      end

      def list_roles
        select_rows(<<~'SQL')
          SELECT r.rolname AS name,
                 r.rolsuper AS is_superuser,
                 r.rolcreatedb AS can_create_db,
                 r.rolcreaterole AS can_create_role,
                 r.rolcanlogin AS can_login,
                 r.rolreplication AS replication,
                 r.rolconnlimit AS connection_limit,
                 r.rolvaliduntil::text AS valid_until
          FROM pg_catalog.pg_roles r
          WHERE r.rolname NOT LIKE 'pg\_%'
          ORDER BY r.rolname
        SQL
      end

      def database_size(database: nil)
        select_rows(<<~'SQL', [database]).first || {}
          SELECT datname AS database,
                 pg_size_pretty(pg_database_size(datname)) AS size,
                 pg_database_size(datname) AS size_bytes
          FROM pg_catalog.pg_database
          WHERE datname = COALESCE($1, current_database())
        SQL
      end

      def table_size(table:, schema: "public")
        select_rows(<<~'SQL', [schema, table]).first || {}
          SELECT n.nspname AS schema,
                 c.relname AS table,
                 pg_size_pretty(pg_total_relation_size(c.oid)) AS total_size,
                 pg_total_relation_size(c.oid) AS total_size_bytes,
                 pg_size_pretty(pg_table_size(c.oid)) AS table_size,
                 pg_size_pretty(pg_indexes_size(c.oid)) AS indexes_size,
                 c.reltuples::bigint AS estimated_rows
          FROM pg_catalog.pg_class c
          JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
          WHERE n.nspname = $1 AND c.relname = $2
        SQL
      end

      def list_active_queries
        select_rows(<<~'SQL')
          SELECT pid,
                 usename AS username,
                 datname AS database,
                 state,
                 (now() - query_start)::text AS running_for,
                 wait_event_type,
                 wait_event,
                 client_addr::text AS client_address,
                 query
          FROM pg_catalog.pg_stat_activity
          WHERE pid <> pg_backend_pid()
            AND state IS NOT NULL
          ORDER BY query_start NULLS LAST
        SQL
      end
    end
  end
end
