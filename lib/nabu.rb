# frozen_string_literal: true

# The whole library: the core (query, store, registry, commands) and the
# adapter tree. bin/nabu boots leaner for reader commands (Nabu::CLI.reader_command?).
require_relative "nabu_core"
require_relative "nabu/adapters/all"
