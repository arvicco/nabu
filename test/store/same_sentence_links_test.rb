# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Store
  # Store::SameSentenceLinks: the derived "same sentence" link between
  # sources. A collector corpus (glaux) holds hand-annotated sentences it
  # took over from treebanks the library also holds (proiel, and ud's
  # conversion of proiel); every source keeps its own copy, and the link
  # lets library-wide gold totals count each such sentence once. The rig
  # is the lemma-rollup one: real catalog rows and the real Indexer
  # building passage_lemmas (the gold marking) into an on-disk fulltext
  # file the builder ATTACHes.
  class SameSentenceLinksTest < Minitest::Test
    include StoreTestDB

    LINKS = Nabu::Store::SameSentenceLinks
    PRECEDENCE = %w[proiel ud glaux].freeze
    VERSE = "Ἐν ἀρχῇ ἦν ὁ λόγος, καὶ ὁ λόγος ἦν πρὸς τὸν θεόν."
    VERSE_BARE = "εν αρχη ην ο λογοσ και ο λογοσ ην προσ τον θεον" # the grc fold: accents, breathings, ς→σ

    def setup
      @dir = Dir.mktmpdir("nabu-same-sentence")
      @fulltext_path = File.join(@dir, "fulltext.sqlite3")
      @catalog = store_test_db
      @proiel = source("proiel")
      @ud = source("ud")
      @glaux = source("glaux")
    end

    def teardown
      @catalog.disconnect
      FileUtils.rm_rf(@dir)
    end

    # -- rig -----------------------------------------------------------------

    def source(slug)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
    end

    def document(source, urn, language: "grc", withdrawn: false)
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: language,
                                   content_sha256: "x", revision: 1, withdrawn: withdrawn)
    end

    # One passage whose text is +text+ and whose tokens each carry a lemma
    # (the word itself); +tier+ declares the per-passage lemma tier the way
    # GLAUx marks its hand-annotated sentences.
    def passage(doc, sequence, text, language: "grc", tier: nil, withdrawn: false)
      words = text.split.map { |word| word.gsub(/\p{P}/, "") }
      annotations = { "tokens" => words.map { |word| { "lemma" => word, "form" => word } } }
      annotations["lemma_tier"] = tier if tier
      Nabu::Store::Passage.create(
        document_id: doc.id, urn: "#{doc.urn}:#{sequence}", sequence: sequence, language: language,
        text: text, text_normalized: Nabu::Normalize.search_form(text, language: language),
        annotations_json: JSON.generate(annotations),
        content_sha_raw: "x", revision: 1, withdrawn: withdrawn
      )
    end

    def index!
      fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: fulltext, lemma_tiers: { "glaux" => "silver" })
    ensure
      fulltext&.disconnect
    end

    def build!(precedence: PRECEDENCE)
      LINKS.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path, precedence: precedence)
    end

    def links
      @catalog[LINKS::TABLE].order(:passage_id).all
    end

    def link(passage)
      @catalog[LINKS::TABLE].where(passage_id: passage.id).first
    end

    # -- the normalized key ----------------------------------------------------

    def test_the_key_text_drops_punctuation_and_collapses_whitespace_over_the_stored_fold
      folded = Nabu::Normalize.search_form(VERSE, language: "grc")
      assert_equal VERSE_BARE, LINKS.key_text(folded)
      elided = Nabu::Normalize.search_form("δ' ἀπ’  αὐτοῦ·", language: "grc")
      assert_equal "δ απ αυτου", LINKS.key_text(elided)
      assert_equal "", LINKS.key_text(" ,;. ")
    end

    # -- linking -----------------------------------------------------------------

    def test_identical_gold_sentences_in_three_sources_form_one_group_with_the_precedence_primary
      p = passage(document(@proiel, "urn:p:jn"), 1, VERSE)
      u = passage(document(@ud, "urn:u:jn"), 1, "ἐν ἀρχῇ ἦν ὁ λόγος καὶ ὁ λόγος ἦν πρὸς τὸν θεόν")
      g = passage(document(@glaux, "urn:g:jn"), 1, VERSE.delete(","), tier: "gold")
      index!
      summary = build!

      ids = links.map { _1[:passage_id] }
      assert_equal [p.id, u.id, g.id].sort, ids
      assert_equal 1, links.map { _1[:group_key] }.uniq.size, "one group across the three copies"
      assert(links.all? { _1[:linked] })
      assert link(p)[:counted], "proiel is the origin treebank: its copy is the primary"
      refute link(u)[:counted], "ud's copy is discounted"
      refute link(g)[:counted], "glaux's copy is discounted"
      assert_equal 12, link(g)[:words]
      assert_equal 9, link(g)[:gold_lemmas], "passage_lemmas grain: one row per distinct lemma"
      assert_equal 1, summary.groups
      assert_equal 3, summary.linked_sentences
      assert_equal 2, summary.discounted_sentences
    end

    def test_precedence_is_the_declared_list_not_the_slug_order
      p = passage(document(@proiel, "urn:p:jn"), 1, VERSE)
      g = passage(document(@glaux, "urn:g:jn"), 1, VERSE, tier: "gold")
      index!
      build!(precedence: %w[glaux proiel])
      assert link(g)[:counted]
      refute link(p)[:counted]
    end

    def test_unlisted_sources_rank_below_the_listed_ones_in_slug_order
      zeta = source("zeta")
      alpha = source("alpha")
      z = passage(document(zeta, "urn:z:jn"), 1, VERSE)
      a = passage(document(alpha, "urn:a:jn"), 1, VERSE)
      g = passage(document(@glaux, "urn:g:jn"), 1, VERSE, tier: "gold")
      index!
      build!
      assert link(g)[:counted], "a listed source outranks every unlisted one"
      refute link(a)[:counted]
      refute link(z)[:counted]

      @catalog[LINKS::TABLE].delete
      build!(precedence: [])
      assert link(a)[:counted], "with nothing listed, slug order decides"
      refute link(z)[:counted]
    end

    def test_one_source_holding_a_sentence_twice_is_not_a_link
      doc = document(@proiel, "urn:p:jn")
      passage(doc, 1, VERSE)
      passage(doc, 2, VERSE)
      index!
      summary = build!
      assert_empty links, "two copies inside one source are two sentences of that source"
      assert_equal 0, summary.groups
    end

    def test_copies_beyond_the_primary_count_stay_counted
      # proiel holds the sentence once, glaux twice: one glaux copy is the
      # proiel sentence, the other has no counterpart and stays counted —
      # the group counts max(copies per source) = 2 sentences.
      p = passage(document(@proiel, "urn:p:jn"), 1, VERSE)
      gdoc = document(@glaux, "urn:g:jn")
      g1 = passage(gdoc, 1, VERSE, tier: "gold")
      g2 = passage(gdoc, 2, VERSE, tier: "gold")
      index!
      build!
      assert link(p)[:counted]
      refute link(g1)[:counted], "the lower passage id is the one matched to the primary"
      assert link(g2)[:counted]
    end

    def test_only_gold_sentences_link
      passage(document(@proiel, "urn:p:jn"), 1, VERSE)
      passage(document(@glaux, "urn:g:jn"), 1, VERSE) # an automatic (silver) GLAUx sentence
      index!
      build!
      assert_empty links
    end

    def test_languages_never_link_across_each_other
      passage(document(@proiel, "urn:p:a"), 1, "et dixit eis hoc est corpus meum", language: "lat")
      passage(document(@ud, "urn:u:a", language: "la"), 1, "et dixit eis hoc est corpus meum", language: "la")
      index!
      build!
      assert_empty links, "the language code is part of the group: lat and la stay apart"
    end

    def test_the_mechanism_is_language_general
      p = passage(document(@proiel, "urn:p:vg", language: "lat"), 1, "Et dixit eis: hoc est corpus meum.",
                  language: "lat")
      u = passage(document(@ud, "urn:u:vg", language: "lat"), 1, "et dixit eis hoc est corpus meum",
                  language: "lat")
      index!
      build!
      assert link(p)[:counted]
      refute link(u)[:counted]
      assert_equal "lat", link(u)[:language]
    end

    def test_withdrawn_passages_and_documents_never_link
      passage(document(@proiel, "urn:p:jn"), 1, VERSE)
      passage(document(@ud, "urn:u:jn"), 1, VERSE, withdrawn: true)
      passage(document(@glaux, "urn:g:jn", withdrawn: true), 1, VERSE, tier: "gold")
      index!
      build!
      assert_empty links
    end

    # -- the length floor ----------------------------------------------------------

    def test_short_sentences_are_recorded_but_never_linked
      p = passage(document(@proiel, "urn:p:jn"), 1, "λέγει αὐτῷ ὁ Ἰησοῦς·")
      g = passage(document(@glaux, "urn:g:jn"), 1, "λέγει αὐτῷ ὁ Ἰησοῦς", tier: "gold")
      index!
      summary = build!
      assert_equal 4, link(g)[:words]
      refute link(g)[:linked], "below the #{LINKS::MIN_WORDS}-word floor: recorded, not linked"
      assert link(g)[:counted], "an unlinked copy always counts"
      assert link(p)[:counted]
      assert_equal 0, summary.groups
      assert_equal 1, summary.short_groups
    end

    # -- lifecycle -------------------------------------------------------------------

    def test_rebuild_is_idempotent
      passage(document(@proiel, "urn:p:jn"), 1, VERSE)
      passage(document(@ud, "urn:u:jn"), 1, VERSE)
      passage(document(@glaux, "urn:g:jn"), 1, "λέγει αὐτῷ ὁ Ἰησοῦς", tier: "gold")
      passage(document(@proiel, "urn:p:jn2"), 1, "λέγει αὐτῷ ὁ Ἰησοῦς")
      index!
      build!
      first = links
      build!
      assert_equal first, links
    end

    def test_no_fulltext_file_leaves_the_table_empty
      passage(document(@proiel, "urn:p:jn"), 1, VERSE)
      @catalog[LINKS::TABLE].insert(passage_id: 999, source_id: @proiel.id, language: "grc", group_key: "k",
                                    words: 9, gold_lemmas: 9, linked: true, counted: false)
      summary = LINKS.rebuild!(catalog: @catalog, fulltext_path: File.join(@dir, "absent.sqlite3"),
                               precedence: PRECEDENCE)
      assert_empty links
      assert_equal 0, summary.linked_sentences
    end

    def test_the_default_precedence_reads_the_project_config
      precedence = LINKS.load_precedence
      assert_equal "proiel", precedence.first
      assert_operator precedence.index("ud"), :<, precedence.index("glaux"),
                      "ud's copy of PROIEL ranks above the glaux collector"
    end

    # -- the measure -------------------------------------------------------------------

    def test_report_gives_groups_linked_sentences_and_discounted_gold_per_language
      passage(document(@proiel, "urn:p:jn"), 1, VERSE)
      passage(document(@ud, "urn:u:jn"), 1, VERSE)
      passage(document(@glaux, "urn:g:jn"), 1, VERSE, tier: "gold")
      passage(document(@proiel, "urn:p:vg", language: "lat"), 1, "et dixit eis hoc est corpus meum",
              language: "lat")
      passage(document(@ud, "urn:u:vg", language: "lat"), 1, "et dixit eis hoc est corpus meum", language: "lat")
      passage(document(@proiel, "urn:p:s"), 1, "λέγει αὐτῷ ὁ Ἰησοῦς")
      passage(document(@glaux, "urn:g:s"), 1, "λέγει αὐτῷ ὁ Ἰησοῦς", tier: "gold")
      index!
      build!
      rows = LINKS.report(@catalog).to_h { [_1.language, _1] }
      grc = rows.fetch("grc")
      assert_equal 1, grc.groups
      assert_equal 3, grc.linked_sentences
      assert_equal 2, grc.discounted_sentences
      assert_equal 24, grc.discounted_words
      assert_equal 18, grc.discounted_gold_lemmas
      assert_equal 1, grc.short_groups
      assert_equal 2, grc.short_sentences
      lat = rows.fetch("lat")
      assert_equal [1, 2, 1, 7, 7], [lat.groups, lat.linked_sentences, lat.discounted_sentences,
                                     lat.discounted_words, lat.discounted_gold_lemmas]
      lines = LINKS.report_lines(@catalog)
      assert_match(/grc: 1 group.*3 linked.*2 .*24 words.*18 gold lemma rows.*1 short group.*2 sentences/,
                   lines.join("\n"))
      assert_equal 18 + 7, LINKS.discounted_gold_lemmas(@catalog)
    end

    def test_report_on_an_unbuilt_table_is_empty
      assert_empty LINKS.report(@catalog)
      assert_equal 0, LINKS.discounted_gold_lemmas(@catalog)
    end
  end
end
