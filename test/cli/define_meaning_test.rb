# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# `nabu define --meaning WORD --lang L` (lookup by meaning) and the
# dictionary block it adds to `nabu search --gloss WORD --lang L`. The shelf
# rows are real held entries (gloss and body head copied from the live
# catalog, 2026-12-21): ORACC RINAP 5 and Wiktionary Akkadian, Middle
# Liddell, the Tyndale STEP Greek lexicon and Bailly.
class DefineMeaningTest < Minitest::Test
  ENTRIES = {
    %w[oracc-rinap-rinap5-akk akk] => [
      ["x000002600", "šarru", "king", "šarru — king (N)\n1. king\nforms: LUGAL"],
      ["x000011370", "malku", "prince", "malku — prince (N)\n1. king\n2. ruler\nforms: mal-ku"],
      ["x000002590", "šarrūtu", "kingship", "šarrūtu — kingship (N)\n1. kingship\nforms: LUGAL-su"]
    ],
    ["oracc-rinap-rinap5-akk-x-neoass", "akk-x-neoass"] => [
      ["x000002600", "šarru", "king", "šarru — king (N)\n1. king\nforms: LUGAL"]
    ],
    %w[wiktionary-akk akk] => [
      ["malkum:noun", "malkum", "king, prince, (foreign) ruler",
       "From Proto-Semitic *malk- (“king, prince”).\nking, prince, (foreign) ruler"]
    ],
    %w[middle-liddell grc] => [
      ["n21156", "μῆνις", "wrath, anger", "μῆνις μῆνις, doric μᾶνις, ιος, ἡ, *μάω\n0. wrath, anger, of the gods, Hom."],
      ["n35874", "χόλος", "gall, bile",
       "χόλος χόλος, ὁ,\nI. like χόλη, gall, bile, Il.\nII. generally metaph. bile, gall, bitter anger, wrath, Hom."]
    ],
    %w[tbesg grc] => [
      ["G9744", "χόλος", "anger", "G9744\nχόλος (cholos) · G:N · anger\n1. like χόλη, gall, bile"],
      ["G8318", "μῆνις", "vehement anger", "G8318\nμῆνις (mēnis) · G:N-F · vehement anger"]
    ],
    %w[bailly grc] => [
      ["mhnis", "μῆνις", "colère durable, ressentiment", "ιος (ἡ) colère durable, ressentiment"]
    ]
  }.freeze

  def run_cli(argv)
    status = nil
    out, err = capture_io do
      Nabu::CLI.start(argv)
    rescue SystemExit => e
      status = e.status
    end
    [out, err, status]
  end

  def with_config(config)
    original = Nabu::Config.method(:load)
    Nabu::Config.define_singleton_method(:load) { |*, **| config }
    yield
  ensure
    Nabu::Config.define_singleton_method(:load, original)
  end

  # An on-disk catalog carrying the shelf above, plus a built fulltext
  # index (the token-gloss lane, empty: no glossed source is held).
  # +meaning_index: false+ drops the meaning lane after the rebuild — a
  # library indexed before the lane arrived.
  def with_shelf(meaning_index: true, &block)
    Dir.mktmpdir("nabu-meaning") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources, config_path: File.join(root, "config", "nabu.yml"))
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      seed(catalog)
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext, alignments: nil)
      fulltext.drop_table(Nabu::Store::MeaningIndex::TABLE) unless meaning_index
      fulltext.disconnect
      catalog.disconnect
      with_config(config, &block)
    end
  end

  def seed(catalog)
    source = catalog[:sources].insert(slug: "shelf", name: "Shelf", adapter_class: "X", license_class: "attribution")
    ENTRIES.each do |(slug, language), entries|
      dict = catalog[:dictionaries].insert(source_id: source, slug: slug, title: slug, language: language)
      entries.each do |entry_id, headword, gloss, body|
        catalog[:dictionary_entries].insert(
          dictionary_id: dict, entry_id: entry_id, urn: "urn:nabu:dict:#{slug}:#{entry_id}", key_raw: headword,
          headword: headword, headword_folded: Nabu::Normalize.search_form(headword, language: language),
          gloss: gloss, body: body, content_sha256: "x", withdrawn: false
        )
      end
    end
  end

  def test_define_meaning_lists_headwords_by_tier_with_their_dictionaries
    with_shelf do
      out, _err, status = run_cli(%w[define --meaning anger --lang grc])
      assert_nil status
      assert_match(/^defined as ‘anger’:\n  χόλος ‘anger’ — tbesg/, out)
      assert_match(/^‘anger’ among the senses:\n  μῆνις ‘wrath, anger’ — middle-liddell/, out)
      assert_operator out.index("χόλος"), :<, out.index("μῆνις"), "defined outranks a listed sense"
      assert_match(/^searched 3 grc dictionaries, 2 matched: middle-liddell 2 · tbesg 2 · no match: bailly$/, out)
      assert_match(/nabu define <headword> --lang grc/, out)
    end
  end

  # A lexical-list rarity reads as one: Sumerian i ‘king’, written i₉ and
  # counted three times by its glossary (Query::MeaningLookup::Listing).
  def test_a_meaning_line_shows_the_written_form_and_the_attestations
    listing = Nabu::Query::MeaningLookup::Listing
    cli = Nabu::CLI.new
    assert_equal " (written i₉ · 3 attestations)",
                 cli.send(:meaning_listing, listing.new(written: ["i₉"], attestations: 3))
    assert_equal " (1,210 attestations)", cli.send(:meaning_listing, listing.new(written: [], attestations: 1210))
    assert_equal " (1 attestation)", cli.send(:meaning_listing, listing.new(written: [], attestations: 1))
    assert_equal "", cli.send(:meaning_listing, listing.new(written: [], attestations: nil))
  end

  def test_define_meaning_akkadian_king_reaches_sarru_and_malku_not_kingship
    with_shelf do
      out, _err, status = run_cli(%w[define --meaning king --lang akk])
      assert_nil status
      sarru = "  šarru ‘king’ (written LUGAL) — oracc-rinap-rinap5-akk, oracc-rinap-rinap5-akk-x-neoass"
      assert_includes out, "defined as ‘king’:\n#{sarru}\n",
                      "the stage-tagged glossary joins its language; one line per word"
      assert_match(/^  malku ‘prince’ \(written mal-ku\) — oracc-rinap-rinap5-akk$/, out)
      refute_match(/šarrūtu/, out, "kingship is not king")
    end
  end

  def test_define_meaning_caps_the_page_and_counts_the_rest
    with_shelf do
      out, _err, status = run_cli(%w[define --meaning king --lang akk --limit 1])
      assert_nil status
      assert_match(/šarru/, out)
      refute_match(/malku ‘/, out)
      assert_match(/^… 2 more headwords \(--long lists all; --limit raises the cap\)$/, out)
    end
  end

  def test_define_meaning_without_lang_reads_the_index_and_tags_each_language
    with_shelf do
      out, _err, status = run_cli(%w[define --meaning king])
      assert_nil status
      assert_match(/^defined as ‘king’:\n  šarru \[akk\] ‘king’ \(written LUGAL\) — oracc-rinap-rinap5-akk/, out)
      assert_match(/^searched 6 dictionaries of every language, 3 matched: /, out)
      assert_match(/nabu define <headword> --lang <language>/, out)
    end
  end

  def test_define_meaning_without_lang_and_without_the_index_refuses_naming_the_build
    with_shelf(meaning_index: false) do
      _out, err, status = run_cli(%w[define --meaning king])
      assert_equal 1, status
      assert_match(/define: --meaning needs --lang until the meaning index is built .*rake index:meaning/, err)

      out, _err, status = run_cli(%w[define --meaning anger --lang grc])
      assert_nil status, "with --lang the shelf scan still answers"
      assert_match(/^defined as ‘anger’:\n  χόλος ‘anger’ — tbesg/, out)
    end
  end

  def test_define_meaning_with_a_lemma_is_a_usage_error
    with_shelf do
      _out, err, status = run_cli(%w[define μῆνις --meaning anger --lang grc])
      assert_equal 1, status
      assert_match(/give a lemma or --meaning, not both/, err)
    end
  end

  def test_define_meaning_miss_names_what_was_searched
    with_shelf do
      out, _err, status = run_cli(%w[define --meaning jubilation --lang grc])
      assert_nil status
      assert_match(/^no grc headword is defined with ‘jubilation’ \(gloss and leading senses, whole word\)$/, out)
      assert_match(/^searched 3 grc dictionaries, 0 matched/, out)
    end
  end

  def test_search_gloss_with_lang_adds_the_dictionary_headwords
    with_shelf do
      out, _err, status = run_cli(%w[search --gloss king --lang akk])
      assert_nil status
      assert_match(/^dictionary headwords defined with ‘king’ \[akk\]: šarru, malku, malkum$/, out)
      assert_match(/every sense: nabu define --meaning king --lang akk/, out)
    end
  end

  def test_search_gloss_without_lang_adds_the_headwords_of_every_language
    with_shelf do
      out, _err, status = run_cli(%w[search --gloss king])
      assert_nil status
      assert_match(/^dictionary headwords defined with ‘king’ \(every language\): šarru \[akk\], malku \[akk\], /, out)
      assert_match(/^every sense: nabu define --meaning king \(3 headwords in 3 of 6 dictionaries; --lang L for /,
                   out)
    end
  end

  def test_search_gloss_without_lang_on_a_common_word_says_the_block_read_a_sample
    with_shelf do
      with_block_budget(1) do
        out, _err, status = run_cli(%w[search --gloss king])
        assert_nil status
        assert_match(/^dictionary headwords defined with ‘king’ \(every language\): /, out)
        assert_match(/^every sense: nabu define --meaning king \(the line above samples the 1 best-ranked of more /,
                     out)
      end
    end
  end

  def test_search_gloss_without_lang_and_without_the_meaning_index_points_at_the_lookup
    with_shelf(meaning_index: false) do
      out, _err, status = run_cli(%w[search --gloss king])
      assert_nil status
      refute_match(/^dictionary headwords defined/, out)
      assert_match(/dictionary definitions: nabu define --meaning king --lang <code>/, out)
    end
  end

  private

  def with_block_budget(budget)
    original = Nabu::CLI::MEANING_SEARCH_BUDGET
    Nabu::CLI.send(:remove_const, :MEANING_SEARCH_BUDGET)
    Nabu::CLI.const_set(:MEANING_SEARCH_BUDGET, budget)
    yield
  ensure
    Nabu::CLI.send(:remove_const, :MEANING_SEARCH_BUDGET)
    Nabu::CLI.const_set(:MEANING_SEARCH_BUDGET, original)
  end
end
