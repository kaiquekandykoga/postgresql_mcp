# PostgreSQL MCP

[![CI](https://github.com/kaiquekandykoga/postgresql_mcp/actions/workflows/ci.yml/badge.svg)](https://github.com/kaiquekandykoga/postgresql_mcp/actions/workflows/ci.yml)
![Ruby](https://img.shields.io/badge/ruby-3.1%2B-CC342D)
![License](https://img.shields.io/badge/license-BSD--3--Clause-green)

An [MCP](https://modelcontextprotocol.io/) server that lets any MCP-compatible
client (Claude Code, Claude Desktop, Cursor, Cline, Zed, custom apps built on the
MCP SDK, …) talk to a **PostgreSQL** database. Run read-only SQL, inspect query
plans, browse the schema (tables, columns, indexes, constraints, foreign keys,
functions, sequences, enums), check sizes and live activity — and, when you opt
in, execute writes.

Built in pure Ruby on the [`pg`](https://github.com/ged/ruby-pg) gem, with
**read-only access by default**: read queries run inside a `READ ONLY`
transaction, so they can never modify your data — even through volatile
functions. Writes are refused unless you explicitly enable them.

## Contents

- [Safety model](#safety-model)
- [Requirements](#requirements)
- [Setup](#setup)
- [Connect to an MCP client](#connect-to-an-mcp-client)
- [Available tools](#available-tools)
- [Configuration](#configuration)
- [Development](#development)
- [Debugging](#debugging-the-mcp-server)
- [License](#license)

## Safety model

- **Read-only by default.** `query`, `explain_query`, and every introspection
  tool run inside a `BEGIN TRANSACTION READ ONLY`. PostgreSQL rejects any write
  attempted there, so a SELECT can never mutate state.
- **Writes are opt-in.** The `execute` tool (INSERT/UPDATE/DELETE/DDL) is
  disabled unless you start the server with `POSTGRESQL_MCP_ALLOW_WRITE=true`.
- **Parameterised queries.** `query`, `explain_query`, and `execute` take an
  optional `params` array bound to `$1, $2, …`, the injection-safe way to pass
  values. Schema and table names in introspection tools are bound parameters too.
- **Bounded results.** The `query` tool caps returned rows (`POSTGRESQL_MCP_MAX_ROWS`,
  default 1000) and a per-statement timeout (`POSTGRESQL_MCP_STATEMENT_TIMEOUT`,
  default 30s) stops runaway queries.

For least privilege, point the server at a database role that only has the
access you want it to have (e.g. a read-only role).

## Requirements

- Ruby 3.1+
- PostgreSQL 12+ (the catalog queries assume 12 or newer)
- libpq, to build the `pg` gem:
  - macOS: `brew install libpq`
  - Debian/Ubuntu: `sudo apt-get install libpq-dev`

## Setup

Install the gem (which puts a `postgresql-mcp` executable on your `PATH`):

```sh
gem install postgresql_mcp
```

If `pg` fails to build because it can't find libpq (common on macOS), point it
at Homebrew's copy and retry:

```sh
gem install pg -- --with-pg-config=$(brew --prefix libpq)/bin/pg_config
gem install postgresql_mcp
```

…or work from a clone:

```sh
bundle config build.pg --with-pg-config=$(brew --prefix libpq)/bin/pg_config  # macOS only
bundle install
```

Tell the server how to connect with **either** a single `DATABASE_URL`:

```
DATABASE_URL=postgres://user:password@localhost:5432/mydb
```

…**or** the standard libpq environment variables (`PGHOST`, `PGPORT`, `PGUSER`,
`PGPASSWORD`, `PGDATABASE`, `PGSSLMODE`, …). These can live in a local `.env`
(loaded automatically when present) or in your MCP client's `env` block.

## Connect to an MCP client

This server speaks stdio MCP, so it works with any MCP-compatible client. Point
the client at the `postgresql-mcp` executable:

```json
{
  "mcpServers": {
    "postgresql_mcp": {
      "command": "postgresql-mcp",
      "env": {
        "DATABASE_URL": "postgres://user:password@localhost:5432/mydb"
      }
    }
  }
}
```

To allow writes, add `"POSTGRESQL_MCP_ALLOW_WRITE": "true"` to the `env` block.

From a clone, point at the checked-out executable and run it through Bundler:

```json
{
  "mcpServers": {
    "postgresql_mcp": {
      "command": "bundle",
      "args": ["exec", "postgresql-mcp"],
      "cwd": "/path/to/postgresql_mcp",
      "env": {
        "DATABASE_URL": "postgres://user:password@localhost:5432/mydb"
      }
    }
  }
}
```

Where that block lives depends on the client:

- **Claude Code (CLI):** `claude mcp add postgresql_mcp -e DATABASE_URL=postgres://user:password@localhost:5432/mydb -- postgresql-mcp`, or edit `~/.claude.json` / a project-level `.mcp.json` directly.
- **Claude Desktop:** `~/Library/Application Support/Claude/claude_desktop_config.json` (macOS) or `%APPDATA%\Claude\claude_desktop_config.json` (Windows).
- **Cursor:** `~/.cursor/mcp.json` or a project-level `.cursor/mcp.json`.
- **Other clients (Cline, Zed, Continue, custom apps via the [MCP SDK](https://modelcontextprotocol.io/quickstart/server)):** consult the client's docs — the JSON block above is what most expect.

## Available tools

**Smoke test:** `server_info()` — returns the server version and the connected database/user.

Parameters shown with a default (e.g. `schema="public"`) are optional.

### SQL

- **`query(sql, params=None)`** — Run a read-only query and return its rows. Wrapped in a `READ ONLY` transaction; results are capped (`truncated` reports whether more rows existed). Use `$1, $2, …` with `params` to bind values.
- **`explain_query(sql, params=None, analyze=None, format=None)`** — Return the execution plan via `EXPLAIN`. `analyze=true` runs the statement for real timings (still `READ ONLY`, so it can't write). `format` is `text` (default), `json`, `yaml` or `xml`.
- **`execute(sql, params=None)`** — Run a writing statement (INSERT/UPDATE/DELETE/DDL) with autocommit; returns the command tag, affected-row count, and any `RETURNING` rows. **Disabled unless `POSTGRESQL_MCP_ALLOW_WRITE=true`.**

### Schema introspection

- **`list_schemas()`** — User schemas (excludes `pg_catalog`, `information_schema`, `pg_*`).
- **`list_tables(schema="public")`** — Tables with type, comment, on-disk size and estimated row count.
- **`list_views(schema="public")`** — Views and materialized views.
- **`describe_table(table, schema="public")`** — Columns: name, type, nullability, default, position, primary-key membership.
- **`list_indexes(table, schema="public")`** — Indexes with uniqueness, access method and full definition.
- **`list_constraints(table, schema="public")`** — Primary key, foreign key, unique, check and exclusion constraints.
- **`list_foreign_keys(table, schema="public")`** — Foreign keys and the tables they reference.
- **`list_functions(schema="public")`** — Functions and procedures with arguments, return type and language.
- **`list_sequences(schema="public")`** — Sequences with range, increment and last value.
- **`list_enums(schema="public")`** — User-defined enum types and their ordered values.

### Server, databases & activity

- **`server_info()`** — Version, current database/user, time zone, listen address, database size.
- **`list_databases()`** — Databases with owner, encoding, collation and connection flags.
- **`list_roles()`** — Roles (users/groups) and their attributes.
- **`database_size(database=None)`** — On-disk size of a database (the current one when omitted).
- **`table_size(table, schema="public")`** — Total, table and index sizes plus the estimated row count.
- **`list_active_queries()`** — Backends currently connected (from `pg_stat_activity`), with state, wait events, running time and current query.

## Configuration

All configuration comes from the environment (read fresh on every tool call):

| Variable | Default | Purpose |
|----------|---------|---------|
| `DATABASE_URL` | — | libpq connection URI or key/value string. When unset, the standard `PG*` libpq variables are used. |
| `POSTGRESQL_MCP_ALLOW_WRITE` | `false` | Set to `true`/`1`/`yes`/`on` to enable the `execute` (write) tool. |
| `POSTGRESQL_MCP_STATEMENT_TIMEOUT` | `30000` | Per-statement timeout in milliseconds (`0` disables). |
| `POSTGRESQL_MCP_MAX_ROWS` | `1000` | Maximum rows returned by the `query` tool. |

PostgreSQL's own libpq variables (`PGCONNECT_TIMEOUT`, `PGSSLMODE`, `PGAPPNAME`, …) are honored as usual.

## Development

```sh
bundle exec rake                        # run the full suite: tests + RuboCop
bundle exec rake test                   # run all tests
bundle exec ruby -Itest test/queries/introspection_test.rb              # one file
bundle exec ruby -Itest test/queries/introspection_test.rb -n "/tables/"  # tests matching "tables"
bundle exec rubocop                     # lint
bundle exec rubocop -a                  # lint + safe autocorrect
```

Tests are hermetic: they inject a fake connection and stub `PG.connect`, asserting
the exact SQL and bound parameters each method produces — **no PostgreSQL server
or real database is needed**.

See [AGENTS.md](AGENTS.md) for the architecture and the conventions to follow
when adding tools.

## Debugging the MCP server

Use the official MCP inspector to call tools by hand without going through a
client:

```sh
npx @modelcontextprotocol/inspector bundle exec postgresql-mcp
```

`postgresql-mcp --version` prints the version; `postgresql-mcp --help` prints
usage and the connection variables.

## License

[BSD-3-Clause](LICENSE) © 2026 Kaíque Kandy Koga.
