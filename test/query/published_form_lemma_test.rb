# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

module Query
  # Nabu::Query::PublishedFormLemma: the published Greek, Old Norse and Old
  # Irish form–lemma tables, precompiled into the form-tables file and read
  # one indexed range at a time. The samples are trimmed real rows of the
  # published files (test/fixtures/nabu-data/README.md).
  class PublishedFormLemmaTest < Minitest::Test
    def setup
      @root = Dir.mktmpdir("nabu-published-form-lemma")
      @canonical = File.join(@root, "canonical")
      FileUtils.mkdir_p(@canonical)
      FileUtils.cp_r(Nabu::TestSupport.fixtures("nabu-data"), File.join(@canonical, "nabu-data"))
      @path = File.join(@root, "db", "form-tables.sqlite3")
    end

    def teardown
      FileUtils.rm_rf(@root)
    end

    def build!(**) = Nabu::Query::PublishedFormLemma.ensure!(path: @path, canonical_dir: @canonical, **)

    def resolver(lane) = Nabu::Query::PublishedFormLemma.resolver(lane, path: @path, canonical_dir: @canonical)

    def test_an_unbuilt_lane_answers_nothing_until_built
      assert_nil resolver("grc")
      assert_equal :unbuilt, Nabu::Query::PublishedFormLemma.status("grc", path: @path, canonical_dir: @canonical)

      result = build!
      assert_equal(%i[built built built], result.values.map { |outcome| outcome[:state] })
      refute_nil resolver("grc")
      assert_equal :fresh, build!.fetch("grc")[:state], "a fresh lane is kept"
    end

    # τοῦ is the article's genitive (GLAUx: 92,871 masculine + 89,524
    # neuter attestations among the sampled rows); the word class is the
    # AGDT tag's first letter, named, and the rows of one class sum.
    def test_a_greek_form_names_its_lemmas_with_word_class_and_counts
      build!
      rows = resolver("grc").lookup("τοῦ")
      first = rows.first
      assert_equal %w[ὁ article], [first.lemma, first.pos]
      assert_equal 92_871 + 12 + 6 + 89_524 + 1, first.count, "the article rows of τοῦ, summed"
      assert_equal 1, rows.size
      assert_equal "λέγω", resolver("grc").lookup("ελεγε").first.lemma, "the house fold reaches the row"
    end

    def test_the_greek_lemma_class_is_its_most_attested_word_class
      build!
      grc = resolver("grc")
      assert_equal "conjunction", grc.lemma_class("καί")
      assert_equal "article", grc.lemma_class("ὁ")
      assert_equal "noun", grc.lemma_class("λόγος")
      assert_nil grc.lemma_class("φιλοσοφία"), "a lemma the sample does not hold"
    end

    # Menota carries one word at each transcription level; the count is
    # the largest grain, never the sum, and the word class is the first
    # token of the me:msa analysis.
    def test_old_norse_and_old_irish_rows_read_their_own_tags
      build!
      konungr = resolver("non").lookup("Conongr")
      assert_equal([%w[konungr xNC]], konungr.map { |row| [row.lemma, row.pos] })
      irish = resolver("sga").lookup("as")
      assert_equal([["is", nil, 209]], irish.map { |row| [row.lemma, row.pos, row.count] })
    end

    def test_a_moved_source_stales_the_lane
      build!
      file = File.join(@canonical, "nabu-data", "grc", "form-lemma", "form-lemma.csv")
      File.open(file, "a") { |io| io.write("x-000000000000,grc,φιλοσοφία,φιλοσοφία,n-s---fn-,3,0,glaux\n") }
      assert_equal :stale, Nabu::Query::PublishedFormLemma.status("grc", path: @path, canonical_dir: @canonical)
      assert_nil resolver("grc")
      build!
      assert_equal "noun", resolver("grc").lemma_class("φιλοσοφία")
    end

    PUBLISHED = Nabu::Query::PublishedFormLemma
    LIB = File.expand_path("../../lib/nabu", __dir__)

    # A lane built by other code than +file+'s: its stored identity carries
    # another digest for that file.
    def rewrite_stored_digest!(file)
      Nabu::Query::FormTables.with_db(@path) do |db|
        db[Nabu::Query::FormTables::META].each do |row|
          moved = row[:identity].sub(/(?<=\b#{Regexp.escape(file)}=)\h+/, "0" * 12)
          db[Nabu::Query::FormTables::META].where(lane: row[:lane]).update(identity: moved)
        end
      end
    end

    def status(lane) = PUBLISHED.status(lane, path: @path, canonical_dir: @canonical)

    # The lanes digest only the code that shapes their rows (the row
    # build and the fold rules), never the reader's lookups and hints: an
    # edit to those stales no lane; a fold edit stales every lane, and
    # says so.
    def test_a_lane_is_stale_only_when_the_code_shaping_its_rows_moves
      refute_includes PUBLISHED.code_files, File.join(LIB, "query", "published_form_lemma.rb"),
                      "the reader's own file shapes no row"
      assert_includes PUBLISHED.code_files, File.join(LIB, "query", "published_form_lemma_rows.rb")
      assert_includes PUBLISHED.code_files, File.join(LIB, "normalize.rb")
      build!
      PUBLISHED::LANES.each_key { |lane| assert_equal :fresh, status(lane), lane }
      assert_empty PUBLISHED.moved("grc", path: @path, canonical_dir: @canonical)

      rewrite_stored_digest!("normalize.rb")
      PUBLISHED::LANES.each_key { |lane| assert_equal :stale, status(lane), lane }
      assert_equal ["normalize.rb"], PUBLISHED.moved("grc", path: @path, canonical_dir: @canonical)
    end

    def test_the_lanes_for_a_language
      assert_equal %w[grc], Nabu::Query::PublishedFormLemma.lanes_for("grc")
      assert_empty Nabu::Query::PublishedFormLemma.lanes_for("lat")
      assert_equal %w[grc non sga], Nabu::Query::PublishedFormLemma.lanes_for(nil)
    end
  end
end
