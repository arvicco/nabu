# frozen_string_literal: true

require "tmpdir"

# The shared law every builder of a derived table obeys (Store::BuilderWrite):
#
# 1. a build whose input yields nothing, where the last build held rows,
#    leaves the old rows in place and fails (EmptyBuild — the rake task's
#    non-zero exit);
# 2. a build that meets another writer in the catalogue's write window
#    queues behind it and then writes;
# 3. a build that meets a writer outside the window (a busy catalogue)
#    retries until it lets go, never dying on "database is locked".
#
# The including test defines:
#   builder_law_catalog      — an in-memory catalogue seeded so the builder
#                              writes rows (models bound to it)
#   builder_law_build!(db)   — run the builder against +db+
#   builder_law_starve!(db)  — change +db+'s input (or the builder's other
#                              inputs) so the next build yields nothing
#   builder_law_rows(db)     — the dataset of the rows the builder owns
#
# A builder that owns no table of its own — a join that fills or updates
# columns of rows other builders own (titles, place refs) — has no "empty"
# to guard: nothing to update is its honest no-op. It includes
# BuilderWindowLaw (laws 2 and 3) alone, and builder_law_rows names the rows
# it fills.
module BuilderWindowLaw
  def test_builder_law_a_held_write_window_is_waited_for
    builder_law_file_catalog do |file, dir, path|
      holder = Sequel.connect("sqlite://#{path}", timeout: 100)
      held = Queue.new
      thread = Thread.new do
        Nabu::CatalogWriteLock.hold(db_dir: dir, slug: "law-holder", announce: ->(_) {}) do
          holder.run("BEGIN IMMEDIATE")
          held << true
          sleep 0.6
          holder.run("COMMIT")
        end
      end
      held.pop
      _out, err = capture_io { builder_law_build!(file) }
      thread.join
      holder.disconnect
      assert_match(/catalog write window: .* waiting on law-holder's writer/, err)
      refute_empty builder_law_rows(file).all
    end
  end

  def test_builder_law_a_busy_catalogue_is_retried
    builder_law_file_catalog do |file, _dir, path|
      holder = Sequel.connect("sqlite://#{path}", timeout: 100)
      holder.run("BEGIN IMMEDIATE")
      thread = Thread.new do
        sleep 0.6
        holder.run("COMMIT")
      end
      Nabu::Store::BuilderWrite.retry_seconds = 0.05
      builder_law_build!(file)
      thread.join
      holder.disconnect
      refute_empty builder_law_rows(file).all
    ensure
      Nabu::Store::BuilderWrite.retry_seconds = nil
    end
  end

  private

  def builder_law_snapshot(db)
    builder_law_rows(db).all.map { |row| row.sort.to_s }.sort
  end

  # The seeded catalogue copied into an on-disk WAL file (a short busy
  # timeout, so a writer outside the window is met at once), the models
  # bound to it.
  def builder_law_file_catalog
    source = builder_law_catalog
    Dir.mktmpdir("nabu-builder-law") do |dir|
      path = File.join(dir, "catalog.sqlite3")
      file = Sequel.connect("sqlite://#{path}", timeout: 100)
      StoreTestDB::Templates.copy!(from: source, to: file)
      file.run("PRAGMA journal_mode = WAL")
      Nabu::Store.setup!(file)
      begin
        yield file, dir, path
      ensure
        file.disconnect
      end
    end
  end
end

module BuilderWriteLaw
  include BuilderWindowLaw

  def test_builder_law_an_empty_build_keeps_the_old_rows_and_fails
    db = builder_law_catalog
    builder_law_build!(db)
    before = builder_law_snapshot(db)
    refute_empty before, "the seeded build writes rows"
    builder_law_starve!(db)
    error = assert_raises(Nabu::Store::BuilderWrite::EmptyBuild) { builder_law_build!(db) }
    assert_match(/found nothing to write where the last build held rows; the old rows are kept/, error.message)
    assert_equal before, builder_law_snapshot(db), "the old rows stay whole"
  end
end
