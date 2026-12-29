# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::SiblingTranslationSearch — the second arm of
  # `search --translations`: the query matched against the translations a
  # source keeps as SIBLING EDITIONS (the Perseus English beside the
  # Greek, the -en variants of the epigraphic corpora), each hit served as
  # the ORIGINAL passage the matching translation line is aligned to — the
  # pairing `show --parallel` makes, read from the main fulltext index and
  # primary-key catalog probes only.
  class SiblingTranslationSearchTest < Minitest::Test
    include StoreTestDB

    GREEK = Nabu::TestSupport.fixtures("perseus")
    ILIAD_GRC = "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2"
    ILIAD_ENG = "urn:cts:greekLit:tlg0012.tlg001.perseus-eng4"
    JOHN2_GRC = "urn:cts:greekLit:tlg0031.tlg024.perseus-grc2"
    FAMILIES = Nabu::Query::SiblingFamilies.new(cts: true, variants: { "epi" => ["-en"] })

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @perseus = Nabu::Store::Source.create(slug: "perseus-greek", name: "Perseus Greek",
                                            adapter_class: "Nabu::Adapters::Perseus", license_class: "attribution")
      Nabu::Store::Loader.new(db: @catalog, source: @perseus)
                         .load_from(Nabu::Adapters::Perseus.new(translations: true),
                                    workdir: File.join(GREEK, "greekLit"), full: true)
    end

    def teardown
      @fulltext.disconnect
    end

    def index! = Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)

    def search(translation_sources: %w[perseus-greek])
      Nabu::Query::SiblingTranslationSearch.new(catalog: @catalog, fulltext: @fulltext,
                                                translation_sources: translation_sources, families: FAMILIES)
    end

    # A variant-family pair (urn:nabu:<slug>:<id> + its -en translation),
    # the epigraphic corpora's shape, loaded through the real Loader.
    def load_variant_pair(license_class: "open")
      source = Nabu::Store::Source.create(slug: "epi", name: "Epi", adapter_class: "TestAdapter",
                                          license_class: license_class)
      loader = Nabu::Store::Loader.new(db: @catalog, source: source)
      original = Nabu::Document.new(urn: "urn:nabu:epi:ins7", language: "lat", title: "Inscription 7",
                                    metadata: {}, canonical_path: "/canonical/epi/ins7.xml")
      original << Nabu::Passage.new(urn: "urn:nabu:epi:ins7:1", language: "lat", text: "dis manibus sacrum",
                                    sequence: 0, annotations: {})
      original << Nabu::Passage.new(urn: "urn:nabu:epi:ins7:2", language: "lat", text: "vixit annis XX",
                                    sequence: 1, annotations: {})
      english = Nabu::Document.new(urn: "urn:nabu:epi:ins7-en", language: "eng", title: "Inscription 7 (tr.)",
                                   metadata: {}, canonical_path: "/canonical/epi/ins7.xml")
      english << Nabu::Passage.new(urn: "urn:nabu:epi:ins7-en:1", language: "eng",
                                   text: "Sacred to the spirits of the departed", sequence: 0, annotations: {})
      english << Nabu::Passage.new(urn: "urn:nabu:epi:ins7-en:note", language: "eng",
                                   text: "The departed is unnamed", sequence: 1, annotations: {})
      loader.load([original, english], full: false)
    end

    def test_a_card_cited_translation_finds_the_original_line_it_anchors
      index!
      results = search.run("anger", lang: "grc")

      assert_equal ["#{ILIAD_GRC}:1.1"], results.map(&:urn)
      hit = results.first
      assert_equal "grc", hit.language
      assert_match(/\Aμῆνιν ἄειδε/, hit.text, "the original's own text rides along")
      assert_equal "#{ILIAD_ENG}:1.1", hit.translation_urn
      assert_equal "eng", hit.translation_language
      assert_match(/the ⟪anger⟫ \[mênis\] of Achilles/, hit.snippet,
                   "the match is marked, the translator's own [mênis] stays a bracket")
      assert_equal "attribution", hit.license_class
    end

    # The coverage is the span `show --parallel` would draw for the same
    # line — the two surfaces never disagree about what the English covers.
    def test_coverage_is_the_span_show_parallel_draws
      index!
      hit = search.run("anger", lang: "grc").first
      group = Nabu::Query::Parallel.new(catalog: @catalog, families: FAMILIES).run(ILIAD_GRC, lang: "eng").groups
                                   .find { |g| g.anchor == ":1.1" }

      assert_equal group.covers_first.delete_prefix(":"), hit.covers_first
      assert_equal group.covers_last.delete_prefix(":"), hit.covers_last
      assert_equal %w[1.1 2.19], [hit.covers_first, hit.covers_last]
    end

    def test_a_verse_for_verse_translation_covers_its_own_verse
      index!
      hit = search.run('"elect lady"', lang: "grc").first

      assert_equal "#{JOHN2_GRC}:1.1", hit.urn
      assert_equal %w[1.1 1.1], [hit.covers_first, hit.covers_last]
    end

    def test_the_original_language_filter_rides_on_the_original
      index!
      assert_empty search.run("anger", lang: "lat")
      refute_empty search.run("anger", lang: "grc")
      refute_empty search.run("anger"), "without --lang the work's other-language edition is the original"
    end

    # The completed walk: lines that pair with no original are read past,
    # and a short page says it holds every match.
    def test_a_short_page_says_these_are_all
      index!
      lane = search
      assert_operator lane.run("anger", lang: "grc").size, :<, 20
      assert_equal Nabu::Query::CatalogJoin::WALK_COMPLETE_NOTE, lane.incomplete_hint
    end

    def test_a_passage_in_the_original_language_is_not_a_translation_hit
      index!
      assert_empty search.run("μῆνιν", lang: "grc")
      assert_empty search.run("μῆνιν")
    end

    def test_sources_outside_the_translation_set_are_not_searched
      index!
      assert_empty search(translation_sources: []).run("anger", lang: "grc")
      assert_empty search.run("anger", lang: "grc", source: "other")
      refute_empty search.run("anger", lang: "grc", source: "perseus-greek")
      refute_empty search.run("anger", lang: "grc", sources: %w[perseus-greek other])
    end

    def test_variant_families_pair_the_translation_with_the_bare_work
      load_variant_pair
      index!
      results = search(translation_sources: %w[epi]).run("spirits departed", lang: "lat")

      assert_equal ["urn:nabu:epi:ins7:1"], results.map(&:urn)
      assert_equal "urn:nabu:epi:ins7-en:1", results.first.translation_urn
      assert_equal "dis manibus sacrum", results.first.text
    end

    # A translation line whose citation the original lacks (a translator's
    # note) aligns to nothing — it is not served as a hit.
    def test_a_translation_line_with_no_original_is_not_a_hit
      load_variant_pair
      index!
      assert_empty search(translation_sources: %w[epi]).run("unnamed", lang: "lat")
    end

    def test_license_filters_the_original_catalog_side
      load_variant_pair(license_class: "nc")
      index!
      assert_empty search(translation_sources: %w[epi]).run("spirits", license: "open")
      refute_empty search(translation_sources: %w[epi]).run("spirits", license: "nc")
    end

    def test_limit_caps_the_page
      index!
      assert_equal 1, search.run("the", lang: "grc", limit: 1).size
      assert_operator search.run("the", lang: "grc").size, :>, 1
    end

    # The honest coverage line: the translation documents each searched
    # source holds (precompiled source statistics), never a scan.
    def test_scope_names_the_translation_documents_searched
      load_variant_pair
      index!
      assert_equal [["perseus-greek", 3]], search.scope(lang: "grc")
      assert_equal [["epi", 1]], search(translation_sources: %w[epi perseus-greek]).scope(lang: "lat")
      assert_empty search(translation_sources: []).scope(lang: "grc")
    end

    # Each hit names who made the translation that matched: two English
    # editions of one work are two translators.
    def test_a_hit_names_the_translator_of_the_matching_line
      index!
      assert_equal "Samuel Butler", search.run("anger", lang: "grc").first.translator
    end

    # A work with a lone short line (the line bm25 puts first) and a work
    # whose translation uses the term on every line: works come in the
    # order of how often their translation uses the term in the window,
    # each opened at its first use, then round by round — so a long prose
    # card that opens a work (the Iliad's "The wrath sing, goddess") is
    # not buried under short lines from works that use the word once.
    def test_works_come_by_how_often_their_translation_uses_the_term
      load_works("a" => ["the wrath of the son of Peleus and the ruin it brought on many men of the army",
                         "and the wrath of the lord of the bow, far-shooting, upon the host of the Achaeans",
                         "nor did the wrath of the king abate, though the old man prayed and the gods heard"],
                 "b" => ["wrath"])
      index!

      assert_equal %w[urn:nabu:epi:a:1 urn:nabu:epi:b:1 urn:nabu:epi:a:2 urn:nabu:epi:a:3],
                   search(translation_sources: %w[epi]).run("wrath", lang: "lat").map(&:urn)
    end

    # The work order counts every match, not the ranked window's: a work
    # of short lines (each ranks high) filled the first window, and a work
    # using the term on more lines, each a long one, came second.
    def test_works_are_counted_over_every_match_not_the_first_window
      filler = "and the host of the Achaeans stood on the shore beside the ships and the sea " * 3
      load_works("long" => Array.new(60) { |i| "#{filler} wrath #{i}" },
                 "short" => Array.new(40) { "wrath" })
      index!

      first = search(translation_sources: %w[epi]).run("wrath", lang: "lat", limit: 1).first
      assert_equal "urn:nabu:epi:long:1", first.urn, "the work using the term most comes first"
    end

    # Without --lang the original of a CTS work is not guessed from the
    # language its source holds most: perseus-greek holds more English
    # documents than Greek, and the English lines then had no original.
    def test_without_lang_a_source_holding_more_translations_than_originals_still_pairs
      index!
      @catalog[:source_stats_languages].where(source_id: @perseus.id).delete
      @catalog[:source_stats_languages].insert(source_id: @perseus.id, language: "eng", documents: 9)
      @catalog[:source_stats_languages].insert(source_id: @perseus.id, language: "grc", documents: 3)

      assert_equal ["#{ILIAD_GRC}:1.1"], search.run("anger").map(&:urn)
    end

    def test_the_cts_originals_table_is_the_adapters
      assert_equal Nabu::Adapters::Perseus::LANGUAGES, Nabu::Query::SiblingTranslationSearch::CTS_ORIGINALS
    end

    # Variant-family works (urn:nabu:epi:<id> + <id>-en), one Latin and one
    # English passage per text, loaded through the real Loader.
    def load_works(lines)
      source = Nabu::Store::Source.create(slug: "epi", name: "Epi", adapter_class: "TestAdapter",
                                          license_class: "open")
      documents = lines.flat_map do |id, texts|
        original, english = %w[lat eng].map do |language|
          urn = language == "lat" ? "urn:nabu:epi:#{id}" : "urn:nabu:epi:#{id}-en"
          Nabu::Document.new(urn: urn, language: language, title: id, metadata: {},
                             canonical_path: "/canonical/epi/#{id}.xml")
        end
        texts.each_with_index do |text, index|
          original << Nabu::Passage.new(urn: "#{original.urn}:#{index + 1}", language: "lat", text: "ira #{index}",
                                        sequence: index, annotations: {})
          english << Nabu::Passage.new(urn: "#{english.urn}:#{index + 1}", language: "eng", text: text,
                                       sequence: index, annotations: {})
        end
        [original, english]
      end
      Nabu::Store::Loader.new(db: @catalog, source: source).load(documents, full: false)
    end

    def test_a_query_with_no_word_is_empty
      index!
      assert_empty search.run("  ", lang: "grc")
      assert_empty search.run("*", lang: "grc")
    end
  end
end
