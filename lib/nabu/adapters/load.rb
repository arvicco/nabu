# frozen_string_literal: true

module Nabu
  # The adapter tree's one on-demand entry (lib/nabu/adapters/all.rb). A
  # reader command boots from lib/nabu_core.rb without it; whatever needs an
  # adapter class at run time — a registry entry resolving its adapter by
  # name, a command that fetches or parses — calls load_all! first. Loading
  # twice is a no-op; the library root (lib/nabu.rb) loads the tree up front.
  module Adapters
    def self.load_all!
      require_relative "all"
    end
  end
end
