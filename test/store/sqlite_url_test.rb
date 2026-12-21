# frozen_string_literal: true

require "test_helper"

# Store.sqlite_url: a bare file path becomes a SQLite address; a real
# connection string passes through. A Windows drive path ("D:/a/x.sqlite3")
# starts like a URL scheme and must still be read as a file: the first
# Windows install run died with "cannot load such file -- sequel/adapters/d".
class SqliteUrlTest < Minitest::Test
  def test_a_posix_path_becomes_a_sqlite_address
    assert_equal "sqlite:///var/db/catalog.sqlite3", Nabu::Store.sqlite_url("/var/db/catalog.sqlite3")
  end

  def test_connection_strings_pass_through
    assert_equal "sqlite::memory:", Nabu::Store.sqlite_url("sqlite::memory:")
    assert_equal "postgres://host/db", Nabu::Store.sqlite_url("postgres://host/db")
  end

  def test_a_windows_drive_path_is_a_file_not_a_scheme
    assert_equal "sqlite:D:/a/nabu/db/catalog.sqlite3", Nabu::Store.sqlite_url("D:/a/nabu/db/catalog.sqlite3")
    assert_equal "sqlite:C:/Users/x/db/catalog.sqlite3", Nabu::Store.sqlite_url('C:\Users\x\db\catalog.sqlite3')
  end

  def test_the_drive_path_address_names_the_whole_path_as_the_database
    uri = URI.parse(Nabu::Store.sqlite_url("D:/a/nabu/db/catalog.sqlite3"))
    assert_nil uri.host
    assert_equal "D:/a/nabu/db/catalog.sqlite3", uri.opaque
  end
end
