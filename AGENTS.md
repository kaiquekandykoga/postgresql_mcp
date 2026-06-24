# AGENTS.md

`CLAUDE.md` is a symlink to this file — one source of truth; edit `AGENTS.md`, never duplicate it.

`postgresql_mcp` is a pure-Ruby gem: a Model Context Protocol (MCP) server that exposes a PostgreSQL database as tools any MCP client can call over stdio. It runs read-only SQL, explains query plans, browses the schema (tables, columns, indexes, constraints, functions, …), and — only when explicitly enabled — executes writes. Runtime dependencies are minimal (`pg`, `mcp`, `dotenv`); database access is built on the [`pg`](https://github.com/ged/ruby-pg) gem.

## Commands

```sh
bundle install                                            # install dependencies (needs libpq; see below)

bundle exec rake                                          # default task: tests + RuboCop
bundle exec rake test                                     # run the whole test suite
bundle exec ruby -Itest test/queries/introspection_test.rb            # run one test file
bundle exec ruby -Itest test/queries/introspection_test.rb -n "/tables/" # tests whose name matches a pattern

bundle exec rubocop                                       # lint
bundle exec rubocop -a                                    # lint + safe autocorrect

bundle exec bin/postgresql-mcp --version                  # CLI (also --help)
npx @modelcontextprotocol/inspector bundle exec postgresql-mcp   # drive the server by hand
```

The `pg` gem is a C extension and needs libpq to build: `brew install libpq` on macOS (then `bundle config build.pg --with-pg-config=$(brew --prefix libpq)/bin/pg_config`), or `apt-get install libpq-dev` on Debian/Ubuntu.

Tests are hermetic — they inject a fake connection and stub `PG.connect`, so **no PostgreSQL server and no real database are needed**. `Gemfile.lock` is intentionally not committed (CI resolves dependencies fresh per Ruby version). CI lints on Ruby 4.0 and tests on Ruby 4.0 and 3.4.

## Architecture

The codebase is four layers, wired together by a single naming convention.

**1. `Database` + `Queries` (the SQL layer).** `lib/postgresql_mcp/database.rb` owns one lazily-opened `pg` connection. It `include`s every module under `PostgresqlMcp::Queries` (auto-discovered via `Queries.constants`). Each `lib/postgresql_mcp/queries/<area>.rb` defines plain instance methods (e.g. `list_tables(schema:)`, `query(sql:, params:)`) that build SQL + bound params and delegate to private helpers on `Database`. All connection and transaction concerns live in those helpers — query methods never touch raw `pg` calls.

Things the `Database` helpers handle that query methods rely on:
- **Connection target:** `DATABASE_URL` (a libpq URI or key/value string) when set; otherwise libpq's own `PG*` environment variables. Connection failures become `ConnectionError`.
- **Read-only safety:** `read_only`/`select_rows` wrap statements in a `BEGIN TRANSACTION READ ONLY` … `COMMIT`. Any write — direct or via a volatile function — fails there. This is the guarantee every read tool (`query`, `explain_query`, all introspection/admin tools) depends on.
- **Writes:** `write` runs with autocommit (no surrounding transaction) so statements that can't run in a transaction block (VACUUM, CREATE DATABASE, CREATE INDEX CONCURRENTLY) work. Only `execute` uses it, and only when `POSTGRESQL_MCP_ALLOW_WRITE` is true — otherwise `WriteNotAllowedError`.
- **Parameters:** `params:` is passed to `exec_params` ($1, $2, …), the injection-safe way to bind values. With no params, `exec` is used (which also allows multiple `;`-separated statements).
- **Output:** rows become `{ column => value }` hashes. Values are PostgreSQL's **text** representation (SQL NULL → Ruby `nil`); no client-side type mapping, so any column type JSON-encodes predictably. The `query` tool caps rows at `max_rows` and reports `truncated`.
- **Statement timeout:** `SET statement_timeout` is applied once per connection from `POSTGRESQL_MCP_STATEMENT_TIMEOUT`. Statement errors become `QueryError`.

**2. `Tools` + `ToolFactory` + `Schema` (the MCP tool layer).** Each `lib/postgresql_mcp/tools/<area>.rb` mirrors the matching `queries/<area>.rb` file and exposes `.all`, an array of `ToolFactory.build(...)` results. `Schema` (`schema.rb`) provides JSON Schema fragment helpers (`str`, `int`, `bool`, `array`) plus shared `SCHEMA`/`TABLE`/`SQL`/`PARAMS` properties. `Tools.all` aggregates every category module's `.all`, sorted by name.

**3. `Server` (the runtime).** `server.rb` builds an `MCP::Server` from `Tools.all` and serves it over stdio; the CLI (`bin/postgresql-mcp`) handles `--version`/`--help` and otherwise loads `.env` (via `dotenv`, optional) and opens the transport.

**The central invariant: each tool's `name` must equal a `Database` method of the same name.** `ToolFactory.invoke` dispatches every tool call with `Database.new.public_send(name, **args)` and closes the connection afterwards. Consequences:
- Adding a capability = add a method in `queries/<area>.rb` **and** a `ToolFactory.build(name: "<same_name>", ...)` in the paired `tools/<area>.rb`, with property names matching the method's keyword args. Classify it with annotation flags: `read_only: true` for reads; `destructive: true` for `execute` (it may alter/delete data).
- Parameter **defaults live only in the Database method signature** (e.g. `schema: "public"`) — tool schemas declare types and `required:`, not defaults.
- `server_test.rb` enforces this 1:1 mapping (every tool responds to a same-named Database method), schema validity, and annotation correctness — run it after touching tools or queries.

**A `Database` is created fresh per tool call**, so configuration is read from the environment on every invocation and the connection never outlives the call. `ToolFactory.invoke` returns the result as text (String passthrough — used by `explain_query` — else `JSON.pretty_generate`) and converts any `PostgresqlMcp::Error` into a tool error response rather than crashing the transport; it also strips the framework-injected `:server_context` argument.

### Schema gotcha for the params array

`params` uses `Schema.array(...)`, which deliberately **omits** `items`. If you add `items`, MCP's input validation rejects an array of mixed-type query parameters (string, number, boolean, null). `server_test.rb` has a regression test for this.

## Conventions

- **Tests** use `test-unit`. Files live in `test/` as `<name>_test.rb`, classes are `< Test::Unit::TestCase` using `test "description" do`. `test/test_helper.rb` provides `FakeConnection`/`FakeResult` (record SQL + params, return canned results), `build_database` (injects a fake connection), `with_env`, and `capture_stdout`. Query tests assert the SQL and bound params a method produced — the database analog of asserting an HTTP request shape.
- **SQL** lives in `<<~'SQL'` (non-interpolating) heredocs and **never** interpolates identifiers; schema/table names are always passed as bound parameters. Catalog queries read `pg_catalog` and target PostgreSQL 12+.
- **RuboCop** (`.rubocop.yml`): everything disabled by default except `Style/StringLiterals` (double quotes), which keeps the wide SQL heredocs and tool tables readable.
