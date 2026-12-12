# frozen_string_literal: true

require "test_helper"

# The full Brown–Driver–Briggs on the SefariaLexicon base. Trimmed-real
# fixture: 5 entry documents of the dump's lexicon_entry collection (א,
# אָב, אָוָה with its Piel/Hithpael stems, אַלּוּף² with a chapter ref,
# מָצַץ whose body pointing is not NFC-stable) + the BDB Augmented Strong
# specimen, verbatim bytes; the lexicon record.
class BdbTest < Minitest::Test
  include StoreTestDB
  include SefariaLexiconChecks

  def lexicon_adapter_class = Nabu::Adapters::Bdb
  def lexicon_source = "bdb"
  def lexicon_shelf = "bdb-full"
  def lexicon_entry_ids = %w[BDB00001 BDB00002 BDB00201 BDB00567 BDB05717]
  def lexicon_language = "hbo"
  def lexicon_license_class = "open"
  def lexicon_foreign = "BDB Augmented Strong"

  # Never the OSHB outline's shelf slug: two shelves, two sets of entries.
  def test_the_full_text_shelf_never_takes_the_outline_slug
    refute_equal "bdb", lexicon_document.slug
    assert_includes Nabu::Adapters::HebrewLexicon::DICTIONARIES.keys, "bdb"
  end

  def test_an_article_renders_head_stems_and_concordance_lines
    desire = lexicon_entry("BDB00201")
    assert_equal "אָוָה", desire.headword
    assert_equal "אוה", desire.headword_folded
    assert_equal "vb. incline, desire (cf. Stem 2).", desire.gloss
    lines = desire.body.lines(chomp: true)
    assert_equal ["I. אָוָה", "vb. incline, desire (cf. Stem 2).", "Pi."], lines.first(3)
    assert lines[3].start_with?("Pf. אִוָּה ψ 132:13; אִוְּתָה Mi 7:1 +, etc.;")
    assert_equal "Strong 183, 184 · GK 203, 204 · TWOT 40, 41", lines.last
  end

  # Tanakh refs → the held Masoretic text (oshb) at verse grain.
  def test_tanakh_refs_become_citations_onto_the_held_oshb_text
    rows = lexicon_entry("BDB00201").citations
    assert_equal({ urn_raw: "Psalms 132:13", cts_work: "urn:nabu:oshb:ps", citation: "132.13", label: "Psalms 132:13" },
                 rows.first.to_h)
    assert_equal "urn:nabu:oshb:1sam", rows.find { |row| row.urn_raw == "I Samuel 2:16" }.cts_work
    assert_equal rows.map(&:urn_raw).uniq, rows.map(&:urn_raw), "one row per ref"
  end

  def test_a_chapter_ref_cites_the_book_at_document_grain
    chapter = lexicon_entry("BDB00567").citations.find { |row| row.urn_raw.match?(/\AGenesis \d+\z/) }
    refute_nil chapter
    assert_equal "urn:nabu:oshb:gen", chapter.cts_work
    assert_nil chapter.citation
  end

  def test_internal_refs_are_crossrefs_and_strong_numbers_point_at_the_oshb_strongs_shelf
    father = lexicon_entry("BDB00002")
    assert_empty father.citations
    see, *strong = father.crossrefs
    assert_equal({ kind: "see", label: "II. אבה", target: "אבה", target_folded: "אבה", target_id: nil,
                   to_dictionary: nil }, see.to_h)
    assert_equal([%w[1 hebrew-lexicon], %w[25 hebrew-lexicon]], strong.map { |row| [row.target_id, row.to_dictionary] })
  end

  # The shrink breaker: a refetch keeping under half the held entries
  # aborts before the tree moves (unless forced); a dump without the
  # lexicon at all is a fetch error.
  def test_a_refetch_that_shrinks_the_shelf_trips_the_breaker
    shrunk = Dir.mktmpdir do |dir|
      collection = File.join(dir, "dump", "sefaria")
      FileUtils.mkdir_p(collection)
      FileUtils.cp(File.join(lexicon_fixtures, "lexicon.bson"), collection)
      first = File.open(File.join(lexicon_fixtures, "lexicon_entry.bson"), "rb") do |io|
        Nabu::BsonReader.each_raw(io).find { |raw| Nabu::BsonReader.decode(raw)["rid"] == "BDB00001" }
      end
      File.binwrite(File.join(collection, "lexicon_entry.bson"), first)
      Nabu::Shell.run("tar", "-czf", File.join(dir, "d.tgz"), "-C", dir, "./dump")
      File.binread(File.join(dir, "d.tgz"))
    end
    Dir.mktmpdir do |workdir|
      stub_request(:get, DUMP).to_return(status: 200, body: fixture_dump_bytes)
      lexicon_adapter_class.new.fetch(workdir)
      before = File.binread(File.join(workdir, "lexicon_entry.bson"))
      stub_request(:get, DUMP).to_return(status: 200, body: shrunk)
      assert_raises(Nabu::SyncAborted) { lexicon_adapter_class.new.fetch(workdir) }
      assert_equal before, File.binread(File.join(workdir, "lexicon_entry.bson")), "the tree never moved"
      assert_equal 1, lexicon_adapter_class.new.fetch(workdir, force: true).notes.to_i
    end
  end

  def test_a_dump_without_the_lexicon_is_a_fetch_error
    foreign = Dir.mktmpdir do |dir|
      collection = File.join(dir, "dump", "sefaria")
      FileUtils.mkdir_p(collection)
      FileUtils.cp(File.join(lexicon_fixtures, "lexicon.bson"), collection)
      specimen = File.open(File.join(lexicon_fixtures, "lexicon_entry.bson"), "rb") do |io|
        Nabu::BsonReader.each_raw(io).find { |raw| Nabu::BsonReader.decode(raw)["parent_lexicon"] != "BDB Dictionary" }
      end
      File.binwrite(File.join(collection, "lexicon_entry.bson"), specimen)
      Nabu::Shell.run("tar", "-czf", File.join(dir, "d.tgz"), "-C", dir, "./dump")
      File.binread(File.join(dir, "d.tgz"))
    end
    stub_request(:get, DUMP).to_return(status: 200, body: foreign)
    Dir.mktmpdir do |workdir|
      error = assert_raises(Nabu::FetchError) { lexicon_adapter_class.new.fetch(workdir) }
      assert_match(/no "BDB Dictionary" entries/, error.message)
    end
  end

  # hbo is NFC-exempt: Masoretic pointing that NFC would reorder stays
  # byte-verbatim in the display text; the search key is NFC.
  def test_pointed_text_that_is_not_nfc_stable_stays_verbatim
    suck = lexicon_entry("BDB05717")
    refute suck.body.unicode_normalized?(:nfc), "the specimen carries non-NFC pointing"
    raw = File.open(File.join(lexicon_fixtures, "lexicon_entry.bson"), "rb") do |io|
      Nabu::BsonReader.each_document(io).find { |document| document["rid"] == "BDB05717" }
    end
    non_nfc = raw.dig("content", "senses").to_s.scan(/\p{Hebrew}[\p{Hebrew}\p{M}]*/).reject do |word|
      word.unicode_normalized?(:nfc)
    end
    refute_empty non_nfc
    non_nfc.each { |word| assert_includes suck.body, word, "kept byte-verbatim" }
    assert suck.headword_folded.unicode_normalized?(:nfc)
  end
end
