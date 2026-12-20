# frozen_string_literal: true

require "yaml"

module Nabu
  module Adapters
    # The Bokselskap file table (config/bokselskap_files.yml): every member
    # of the publisher's XML archive → the site's edition slug it carries,
    # or the reason it is no edition of its own. A pure function of the
    # shipped file; the table's header says how it was made.
    module BokselskapFiles
      CONFIG_PATH = File.expand_path("../../../config/bokselskap_files.yml", __dir__)

      Table = Data.define(:editions, :skipped) do
        # The slug of +member+, or nil when the table does not name it.
        def slug_for(member) = editions[member]

        # The skip reason of +member+, or nil.
        def skip_reason(member) = skipped[member]

        # Every slug the archive carries, distinct.
        def slugs = editions.values.uniq
      end

      def self.load(path = CONFIG_PATH)
        data = YAML.safe_load_file(path)
        editions = data.fetch("editions").to_h { |member, slug| [member.to_s, slug.to_s] }
        skipped = data.fetch("skipped").to_h { |member, why| [member.to_s, why.to_s] }
        overlap = editions.keys & skipped.keys
        raise Nabu::ValidationError, "#{path}: listed as edition and skipped: #{overlap.join(', ')}" if overlap.any?

        Table.new(editions: editions.freeze, skipped: skipped.freeze)
      end

      def self.table = @table ||= load
    end
  end
end
