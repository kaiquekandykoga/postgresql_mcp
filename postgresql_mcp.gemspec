# frozen_string_literal: true

require_relative "lib/postgresql_mcp/version"

Gem::Specification.new do |spec|
  spec.name = "postgresql_mcp"
  spec.version = PostgresqlMcp::VERSION
  spec.authors = ["Kaíque Kandy Koga"]
  spec.summary = "MCP server exposing a PostgreSQL database to any MCP-compatible client."
  spec.description = <<~DESC
    A Model Context Protocol (MCP) server that lets any MCP-compatible client
    (Claude, editors, agents) query and inspect a PostgreSQL database: run
    read-only SQL, explain plans, browse the schema, and — opt-in — execute
    writes. Pure Ruby on top of the pg gem; minimal runtime dependencies.
  DESC
  spec.homepage = "https://github.com/kaiquekandykoga/postgresql_mcp"
  spec.license = "BSD-3-Clause"
  spec.required_ruby_version = ">= 3.1"

  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/releases"
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.files = Dir["lib/**/*.rb", "bin/*", "README.md", "LICENSE"]
  spec.bindir = "bin"
  spec.executables = ["postgresql-mcp"]
  spec.require_paths = ["lib"]

  spec.add_dependency "dotenv", "~> 3.2"
  spec.add_dependency "mcp", "~> 0.21"
  spec.add_dependency "pg", "~> 1.5"

  spec.add_development_dependency "rake", "~> 13.4"
  spec.add_development_dependency "rubocop", "~> 1.88"
  spec.add_development_dependency "test-unit", "~> 3.7"
end
