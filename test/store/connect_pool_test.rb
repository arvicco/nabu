# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Store
  # Every connection of a store's pool carries the read settings
  # (cache and memory-map size), not only the first one Store.connect
  # opened: a second thread's query runs on a fresh connection.
  class ConnectPoolTest < Minitest::Test
    def test_every_pooled_connection_carries_the_read_settings
      Dir.mktmpdir do |dir|
        seen = []
        db = Nabu::Store.connect(File.join(dir, "catalog.sqlite3"), after_connect: ->(_conn) { seen << :own })
        assert_settings_on_a_second_connection(db)
        assert_equal %i[own own], seen, "the caller's own hook still runs on every connection"
      ensure
        db&.disconnect
      end
    end

    def test_every_pooled_fulltext_connection_carries_the_read_settings
      Dir.mktmpdir do |dir|
        db = Nabu::Store.connect_fulltext(File.join(dir, "fulltext.sqlite3"))
        assert_settings_on_a_second_connection(db)
      ensure
        db&.disconnect
      end
    end

    private

    # A connection other than the first reads the first one's settings
    # (the memory map as the SQLite build caps it): the first is held
    # while a second thread takes its own from the pool.
    def assert_settings_on_a_second_connection(db)
      read = ->(conn) { [conn.get_first_value("PRAGMA cache_size"), conn.get_first_value("PRAGMA mmap_size")] }
      first_settings, second_settings = db.synchronize do |first|
        other = Thread.new { db.synchronize { |second| first.equal?(second) ? nil : read.call(second) } }.value
        [read.call(first), other]
      end
      assert_equal Nabu::Store::LIVE_CACHE_KIB, first_settings.first
      assert_operator first_settings.last, :positive?
      assert_equal first_settings, second_settings
    end
  end
end
