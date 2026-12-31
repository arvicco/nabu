# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "delegate"

module Query
  # Nabu::Query::Define (P11-4): folded-headword dictionary lookup over the
  # catalog's dictionary shelf, with query-time citation resolution against
  # the in-catalog documents. The shelf is loaded end-to-end from the real
  # lexica fixtures (adapter → DictionaryLoader); resolution targets are
  # store-level document/passage rows (the loader's own tests cover the
  # passage pipeline).
  class DefineTest < Minitest::Test
    include StoreTestDB

    # The lexica load is identical for every test: replayed once per class
    # into a template, each test gets its own fresh copy (StoreTestDB).
    def setup
      @catalog = class_template_db do |db|
        source = Nabu::Store::Source.create(
          slug: "lexica", name: "Perseus Lexica", adapter_class: "Nabu::Adapters::Lexica",
          license: "CC BY-SA 4.0", license_class: "attribution"
        )
        Nabu::Store::DictionaryLoader.new(db: db, source: source)
                                     .load_from(Nabu::Adapters::Lexica.new,
                                                workdir: Nabu::TestSupport.fixtures("lexica"))
        Nabu::Store::Source.create(
          slug: "texts", name: "Texts", adapter_class: "TestAdapter", license_class: "attribution"
        )
      end
      @source = Nabu::Store::Source.first!(slug: "lexica")
      @texts = Nabu::Store::Source.first!(slug: "texts")
    end

    def make_document(urn:, language:, title: "T")
      Nabu::Store::Document.create(
        source_id: @texts.id, urn: urn, title: title, language: language,
        content_sha256: "x", revision: 1, withdrawn: false
      )
    end

    def make_passage(document, urn:, sequence: 0)
      Nabu::Store::Passage.create(
        document_id: document.id, urn: urn, sequence: sequence, language: document.language,
        text: "τ", text_normalized: "τ", content_sha_raw: "x", revision: 1
      )
    end

    # lects: nil — the hermeticity doctrine (P57-4): the suite never rides
    # the :auto default (box-state-dependent); the seam lane passes an
    # explicit fixture registry.
    def define(lemma, **)
      Nabu::Query::Define.new(catalog: @catalog, lects: nil).run(lemma, **)
    end

    # -- by_urn (P22-2: `show` resolves the urns `define` prints) -------------

    def test_by_urn_resolves_one_entry_with_the_define_result_shape
      row = @catalog[:dictionary_entries]
            .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
            .where(Sequel[:dictionaries][:slug] => "lsj")
            .select(Sequel[:dictionary_entries][:urn]).first
      result = Nabu::Query::Define.new(catalog: @catalog).by_urn(row[:urn])
      assert_equal row[:urn], result.urn
      assert_equal "lsj", result.dictionary_slug
      refute result.withdrawn
    end

    def test_by_urn_resolves_withdrawn_entries_honestly
      row = @catalog[:dictionary_entries].first
      @catalog[:dictionary_entries].where(id: row[:id]).update(withdrawn: true)
      result = Nabu::Query::Define.new(catalog: @catalog).by_urn(row[:urn])
      assert result, "show hides nothing — a withdrawn entry still resolves"
      assert result.withdrawn
    end

    def test_by_urn_returns_nil_on_a_miss
      assert_nil Nabu::Query::Define.new(catalog: @catalog).by_urn("urn:nabu:dict:lsj:nope")
    end

    # -- lookup ---------------------------------------------------------------

    # P37-2: och headwords (Baxter-Sagart/TLS shape) store the traditional
    # skeleton — a lookup typed in simplified (or the 説 z-glyph) reaches the
    # entry through the query_forms union, fold-both-sides.
    def test_han_variant_spellings_reach_the_och_headword
      dict = @catalog[:dictionaries].insert(source_id: @source.id, slug: "baxter-sagart",
                                            title: "Baxter-Sagart", language: "och")
      @catalog[:dictionary_entries].insert(
        dictionary_id: dict, urn: "urn:nabu:dict:baxter-sagart:shuo", entry_id: "shuo", key_raw: "說",
        headword: "說", headword_folded: Nabu::Normalize.search_form("說", language: "och"),
        gloss: "speak, explain", body: "說 body", content_sha256: "x", revision: 1, withdrawn: false
      )

      %w[說 説 说].each do |spelling|
        results = define(spelling).select { |r| r.dictionary_slug == "baxter-sagart" }
        assert_equal ["說"], results.map(&:headword),
                     "#{spelling} must reach the traditional och headword"
      end
    end

    def test_defines_a_greek_lemma_with_license_label_and_gloss
      results = define("μῆνις")
      assert_equal 1, results.size
      menis = results.first
      assert_equal "μῆνις", menis.headword
      assert_equal "lsj", menis.dictionary_slug
      assert_equal "grc", menis.language
      assert_equal "attribution", menis.license_class
      assert_equal "wrath", menis.gloss
      assert_equal "urn:nabu:dict:lsj:n67485", menis.urn
      assert_includes menis.body, "wrath"
    end

    def test_lookup_is_accent_insensitive_and_folds_final_sigma_both_sides
      assert_equal ["μῆνις"], define("μηνις").map(&:headword)
      assert_equal ["λόγος"], define("λόγος").map(&:headword)
      assert_equal ["λόγος"], define("λογοσ").map(&:headword)
    end

    def test_defines_a_latin_lemma
      results = define("officium")
      assert_equal ["offĭcĭum"], results.map(&:headword)
      assert_equal "a service", results.first.gloss
      assert_equal "lewis-short", results.first.dictionary_slug
    end

    def test_lang_filters_by_dictionary_language
      assert_empty define("officium", lang: "grc")
      assert_equal 1, define("officium", lang: "lat").size
    end

    def test_withdrawn_entries_are_excluded
      @catalog[:dictionary_entries].where(entry_id: "n67485").update(withdrawn: true)
      assert_empty define("μῆνις")
    end

    def test_missing_shelf_degrades_to_no_results
      bare = Nabu::Store.connect("sqlite::memory:") # no migrations: no shelf tables
      assert_empty Nabu::Query::Define.new(catalog: bare).run("μῆνις")
    ensure
      bare&.disconnect
    end

    # -- citation resolution ----------------------------------------------------

    def test_resolves_a_citation_to_the_in_catalog_edition_of_the_work
      # LSJ cites Il. 1.1 with an urn anchored at perseus-grc1; the catalog
      # holds grc2 — resolution matches the WORK and re-anchors.
      iliad = make_document(urn: "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2", language: "grc")
      make_passage(iliad, urn: "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1")

      citation = define("μῆνις").first.citations.find { |c| c.label == "Il. 1.1" }
      assert_equal "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1", citation.resolved_urn
    end

    def test_resolution_prefers_the_original_language_edition_over_a_translation
      eng = make_document(urn: "urn:cts:greekLit:tlg0012.tlg001.perseus-eng4", language: "eng")
      make_passage(eng, urn: "urn:cts:greekLit:tlg0012.tlg001.perseus-eng4:1.1")
      grc = make_document(urn: "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2", language: "grc")
      make_passage(grc, urn: "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1")

      citation = define("μῆνις").first.citations.find { |c| c.label == "Il. 1.1" }
      assert_equal "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1", citation.resolved_urn
    end

    def test_resolves_the_latin_anchor_cic_off
      off = make_document(urn: "urn:cts:latinLit:phi0474.phi055.perseus-lat1", language: "lat")
      make_passage(off, urn: "urn:cts:latinLit:phi0474.phi055.perseus-lat1:1.2.4")

      citations = define("officium").first.citations
      resolved = citations.find { |c| c.urn_raw == "urn:cts:latinLit:phi0474.phi055.perseus-lat1:1:2:4" }
      assert_equal "urn:cts:latinLit:phi0474.phi055.perseus-lat1:1.2.4", resolved.resolved_urn
    end

    def test_resolution_falls_back_to_the_chapter_section_double_citation
      # The real shape mismatch: L&S cites Cic. Off. "1, 2, 4" (book, chapter,
      # continuous section) but the Perseus edition cites book.section — the
      # last number IS the section, so 1:2:4 must resolve to :1.4 when no
      # 3-level passage exists.
      off = make_document(urn: "urn:cts:latinLit:phi0474.phi055.perseus-lat1", language: "lat")
      make_passage(off, urn: "urn:cts:latinLit:phi0474.phi055.perseus-lat1:1.4")

      citations = define("officium").first.citations
      cite = citations.find { |c| c.urn_raw == "urn:cts:latinLit:phi0474.phi055.perseus-lat1:1:2:4" }
      assert_equal "urn:cts:latinLit:phi0474.phi055.perseus-lat1:1.4", cite.resolved_urn
    end

    # The reference forms that named a held work and still missed (a study
    # of 200 misses of LSJ and Lewis & Short, 2026-12-28):

    # LSJ cites Herodotus 7.134 and then "cf. 137": the bare number
    # continues the previous citation of the same work (7.137).
    def test_a_bare_number_continues_the_previous_citation_of_the_same_work
      hdt = make_document(urn: "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2", language: "grc")
      make_passage(hdt, urn: "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2:7.137")
      cite = define("μῆνις").first.citations.find { |c| c.label == "137" }
      assert_equal "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2:7.137", cite.resolved_urn
    end

    # A chapter cited where the held edition numbers its sections (Th. 4.87
    # → 4.87.1; Livy, Cicero's letters, Plutarch's Lives alike): the
    # citation resolves to the chapter's first section.
    def test_a_chapter_resolves_to_its_first_section_in_an_edition_numbering_sections
      hdt = make_document(urn: "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2", language: "grc")
      make_passage(hdt, urn: "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2:7.134.1")
      make_passage(hdt, urn: "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2:7.134.2", sequence: 1)
      cite = define("μῆνις").first.citations.find { |c| c.label == "Hdt. 7.134" }
      assert_equal "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2:7.134.1", cite.resolved_urn
    end

    # Aristotle by Bekker page, column and line (1104a3) where the held
    # edition is divided by page and column only: the column's passage.
    def test_a_bekker_line_resolves_to_its_page_and_column
      ethics = make_document(urn: "urn:cts:greekLit:tlg0086.tlg010.cllg-grc1", language: "grc")
      make_passage(ethics, urn: "urn:cts:greekLit:tlg0086.tlg010.cllg-grc1:1104a")
      cite = define("λόγος", lang: "grc").first.citations
                                         .find { |c| c.urn_raw.end_with?("tlg0086.tlg010.perseus-grc1:1104a:3") }
      refute_nil cite
      assert_equal "urn:cts:greekLit:tlg0086.tlg010.cllg-grc1:1104a", cite.resolved_urn
    end

    # An English translation numbering the chapter exactly never wins over
    # the original edition numbering its sections (Lewis & Short's "Caes.
    # B. G. 1, 1" reached the English 1.1, not the Latin 1.1.1).
    def test_the_original_edition_wins_over_a_translation_holding_the_exact_form
      eng = make_document(urn: "urn:cts:greekLit:tlg0016.tlg001.perseus-eng1", language: "eng")
      make_passage(eng, urn: "urn:cts:greekLit:tlg0016.tlg001.perseus-eng1:7.134")
      grc = make_document(urn: "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2", language: "grc")
      make_passage(grc, urn: "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2:7.134.1")
      cite = define("μῆνις").first.citations.find { |c| c.label == "Hdt. 7.134" }
      assert_equal "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2:7.134.1", cite.resolved_urn
    end

    # The exact passage still wins over every fallback.
    def test_the_exact_passage_wins_over_the_fallbacks
      hdt = make_document(urn: "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2", language: "grc")
      make_passage(hdt, urn: "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2:7.134")
      make_passage(hdt, urn: "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2:7.134.1", sequence: 1)
      cite = define("μῆνις").first.citations.find { |c| c.label == "Hdt. 7.134" }
      assert_equal "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2:7.134", cite.resolved_urn
    end

    # Appends one citation row (the live shelf's shape) to +headword+'s entry.
    def cite(headword, work:, citation:, label:)
      entry = @catalog[:dictionary_entries].where(headword: headword).get(:id)
      seq = @catalog[:dictionary_citations].where(dictionary_entry_id: entry).max(:seq).to_i + 1
      @catalog[:dictionary_citations].insert(dictionary_entry_id: entry, seq: seq, label: label,
                                             urn_raw: "#{work}:#{citation.tr('.', ':')}",
                                             cts_work: work, citation: citation)
    end

    # Gellius is cited by book, chapter and the section INSIDE the chapter
    # ("Gell. 7, 17, 10"); the continuous-section fallback read 7.10 —
    # another chapter. Where the Latin edition lacks the section, the
    # chapter the English translation holds (7.17) is the place.
    def test_gellius_falls_back_to_its_chapter_never_to_book_and_section
      work = "urn:cts:latinLit:phi1254.phi001"
      lat = make_document(urn: "#{work}.perseus-lat2", language: "lat")
      make_passage(lat, urn: "#{work}.perseus-lat2:7.17.1")
      eng = make_document(urn: "#{work}.perseus-eng1", language: "eng")
      make_passage(eng, urn: "#{work}.perseus-eng1:7.10")
      make_passage(eng, urn: "#{work}.perseus-eng1:7.17", sequence: 1)
      cite("μῆνις", work: work, citation: "7.17.10", label: "Gell. 7, 17, 10")
      resolved = define("μῆνις").first.citations.find { |c| c.label == "Gell. 7, 17, 10" }
      assert_equal "#{work}.perseus-eng1:7.17", resolved.resolved_urn
    end

    # LSJ cites Josephus by Whiston's book, chapter and section ("J. AJ
    # 8.13.2"); the held editions number Niese's sections through the book,
    # so 8.2 (and 8.13) are other places. Unresolved is the honest answer.
    def test_a_josephus_whiston_citation_never_resolves_to_a_niese_section
      work = "urn:cts:greekLit:tlg0526.tlg001"
      grc = make_document(urn: "#{work}.perseus-grc2", language: "grc")
      make_passage(grc, urn: "#{work}.perseus-grc2:8.2")
      make_passage(grc, urn: "#{work}.perseus-grc2:8.13", sequence: 1)
      cite("μῆνις", work: work, citation: "8.13.2", label: "J. AJ 8.13.2")
      resolved = define("μῆνις").first.citations.find { |c| c.label == "J. AJ 8.13.2" }
      assert_nil resolved.resolved_urn
      assert_equal :passage_not_found, resolved.miss
    end

    # A section number smaller than its chapter's cannot be a continuous
    # section (every chapter holds at least one): no book.section fallback.
    def test_a_section_below_its_chapter_is_not_read_as_a_continuous_section
      work = "urn:cts:latinLit:phi0474.phi055"
      off = make_document(urn: "#{work}.perseus-lat1", language: "lat")
      make_passage(off, urn: "#{work}.perseus-lat1:1.2")
      cite("μῆνις", work: work, citation: "1.9.2", label: "Cic. Off. 1, 9, 2")
      resolved = define("μῆνις").first.citations.find { |c| c.label == "Cic. Off. 1, 9, 2" }
      assert_nil resolved.resolved_urn
    end

    # Lewis & Short writes a work-name token into some references
    # ("Orat::3:36:145" for de Oratore 3, 36, 145): the token is dropped.
    def test_a_work_name_token_inside_the_reference_is_dropped
      bad = define("virtus").first.citations.find { |c| c.urn_raw.include?("Orat::") }
      work = bad.urn_raw.split(":")[0..3].join(":").sub(/\.perseus-lat\d+\z/, "")
      form = bad.urn_raw.split("Orat::").last.tr(":", ".")
      parts = form.split(".")
      held = parts.length >= 3 ? "#{parts.first}.#{parts.last}" : form
      doc = make_document(urn: "#{work}.perseus-lat2", language: "lat")
      make_passage(doc, urn: "#{work}.perseus-lat2:#{held}")
      assert_equal "#{work}.perseus-lat2:#{held}", define("virtus").first.citations
                                                                   .find { |c| c.urn_raw == bad.urn_raw }.resolved_urn
    end

    # -- senses: the attestations of ONE sense ---------------------------------

    def test_an_entry_reads_sense_by_sense_with_each_citation_under_its_own_sense
      hdt = make_document(urn: "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2", language: "grc")
      make_passage(hdt, urn: "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2:3.142")
      iliad = make_document(urn: "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2", language: "grc")
      make_passage(iliad, urn: "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:15.393")

      logos = define("λόγος", lang: "grc").first
      first = logos.senses.first
      assert_equal ["I", "I", 2, "computation, reckoning"], [first.label, first.path, first.level, first.gloss]
      reckoning = logos.senses.find { |sense| sense.path == "I.1" }
      assert_equal "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2:3.142",
                   reckoning.citations.find { |c| c.label == "Hdt. 3.142" }.resolved_urn
      talk = logos.senses.find { |sense| sense.path == "VI.a" }
      assert_equal "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:15.393",
                   talk.citations.find { |c| c.label == "Il. 15.393" }.resolved_urn
      assert_equal "VI.a", logos.citations.find { |c| c.label == "Il. 15.393" }.sense
      assert_equal(logos.citations.count(&:sense), logos.senses.sum { |sense| sense.citations.size })
    end

    def test_a_catalog_without_the_sense_table_reads_no_senses
      @catalog.alter_table(:dictionary_citations) { drop_column :sense_seq }
      @catalog.drop_table(:dictionary_senses)
      logos = define("λόγος", lang: "grc").first
      assert_equal [], logos.senses
      refute_empty logos.citations
      assert(logos.citations.all? { |c| c.sense.nil? })
    end

    def test_citations_of_works_not_in_catalog_stay_unresolved_text
      citations = define("μῆνις").first.citations
      plato = citations.find { |c| c.label.start_with?("Pl. R.") }
      refute_nil plato
      assert_nil plato.resolved_urn
      assert_nil citations.find { |c| c.label == "Il. 1.1" }.resolved_urn, "no Iliad in catalog here"
    end

    def test_malformed_upstream_urns_resolve_to_nothing_without_crashing
      bad = define("virtus").first.citations.find { |c| c.urn_raw.include?("Orat::") }
      assert_nil bad.resolved_urn
    end

    # -- the Old English shelf (P12-3) ----------------------------------------

    def seed_oe_shelf
      bt = Nabu::Store::Source.create(
        slug: "bosworth-toller", name: "Bosworth-Toller",
        adapter_class: "Nabu::Adapters::BosworthToller",
        license: "CC BY 4.0", license_class: "attribution"
      )
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: bt)
                                   .load_from(Nabu::Adapters::BosworthToller.new,
                                              workdir: Nabu::TestSupport.fixtures("bosworth-toller"))
    end

    # THE folding payoff: a user with an ASCII keyboard reaches æðele — and
    # the native spelling reaches it too, via the query_forms union.
    def test_defines_an_old_english_headword_typed_in_ascii
      seed_oe_shelf
      results = define("aethele", lang: "ang")
      assert_equal 1, results.size
      aethele = results.first
      assert_equal "æðele", aethele.headword
      assert_equal "noble", aethele.gloss
      assert_equal "urn:nabu:dict:bosworth-toller:940", aethele.urn
      assert_equal "bosworth-toller", aethele.dictionary_slug
      assert_equal "attribution", aethele.license_class
      # P123-1: the references mint verbatim citations; no ASPR is held
      # here, so none resolves — an honest miss, never an invented link.
      assert_includes aethele.citations.map(&:label), "Gen. 1182"
      assert(aethele.citations.none?(&:resolved_urn))

      assert_equal ["æðele"], define("æðele").map(&:headword), "native spelling folds the same"
    end

    def test_old_english_homographs_are_separate_entries
      seed_oe_shelf
      urns = define("ae", lang: "ang").map(&:urn)
      assert_equal %w[308 309 310], urns.map { |urn| urn.split(":").last },
                   "the three ǽ homographs all print, in entry order"
    end

    # The lemma-gloss bridge, verbatim for OE: a treebank lemma in ang carries
    # its Bosworth-Toller gloss through the same batched lookup LSJ/L&S use.
    def test_glosses_covers_old_english_lemmas
      seed_oe_shelf
      out = Nabu::Query::Define.new(catalog: @catalog).glosses([%w[æðele ang], %w[þing ang]])
      assert_equal "noble", out[%w[æðele ang]]
      assert_equal "a thing", out[%w[þing ang]]
    end

    # -- the dictionary-keying folds (P153) ------------------------------------

    def seed_gpc_shelf
      gpc = Nabu::Store::Source.create(
        slug: "gpc", name: "Geiriadur Prifysgol Cymru", adapter_class: "Nabu::Adapters::Gpc",
        license: "CC BY 4.0", license_class: "attribution"
      )
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: gpc)
                                   .load_from(Nabu::Adapters::Gpc.new,
                                              workdir: Nabu::TestSupport.fixtures("gpc"))
    end

    # GPC registers Welsh under the two-letter tag "cy"; the held Welsh
    # text keys "wel" (eebo-tcp) and "cym" (cy-wikisource). Every spelling
    # must reach the shelf — on the --lang filter AND the passage-keyed
    # gloss batch (the lemma-search integration hands the PASSAGE code).
    def test_welsh_lookups_reach_gpc_from_every_spelling
      seed_gpc_shelf
      %w[cy cym wel].each do |code|
        assert_equal ["aberth"], define("aberth", lang: code).map(&:headword), "--lang #{code}"
      end
      out = Nabu::Query::Define.new(catalog: @catalog).glosses([%w[aberth wel], %w[aberth cym]])
      assert_equal "a sacrificing or offering", out[%w[aberth wel]]
      assert_equal "a sacrificing or offering", out[%w[aberth cym]]
    end

    def seed_hebrew_lexicon_shelf
      oshb = Nabu::Store::Source.create(
        slug: "hebrew-lexicon", name: "OSHB Hebrew Lexicon", adapter_class: "Nabu::Adapters::HebrewLexicon",
        license: "CC BY 4.0", license_class: "attribution"
      )
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: oshb)
                                   .load_from(Nabu::Adapters::HebrewLexicon.new,
                                              workdir: Nabu::TestSupport.fixtures("hebrew-lexicon"))
    end

    # The OSHB shelves register hbo (the majority) but carry the Aramaic
    # parts too; each Aramaic entry records its own language, so an arc
    # lookup reaches exactly the Aramaic entries — never the Hebrew ones.
    def test_aramaic_lookups_reach_the_aramaic_entries_of_the_hbo_shelves
      seed_hebrew_lexicon_shelf
      arc = define("אֲבַד", lang: "arc")
      assert_equal %w[urn:nabu:dict:bdb:xa.ab.aa urn:nabu:dict:hebrew-lexicon:7], arc.map(&:urn),
                   "the BDB outline and the Strong shelf both carry Aramaic 'abad"
      assert_includes define("אֲבַד", lang: "hbo").map(&:urn), "urn:nabu:dict:bdb:xa.ab.aa",
                      "the hbo shelf still answers its whole content"
      aramaic_keys = @catalog[:dictionary_entries].exclude(annotations_json: nil).select_map(:headword_folded)
      hebrew = @catalog[:dictionary_entries].where(annotations_json: nil).exclude(headword_folded: aramaic_keys).first
      assert_empty define(hebrew.fetch(:headword), lang: "arc"), "a Hebrew entry never answers an arc lookup"
      jegar = @catalog[:dictionary_entries].where(entry_id: "3026a").first
      out = Nabu::Query::Define.new(catalog: @catalog).glosses([[jegar.fetch(:headword), "arc"]])
      assert_equal "heap", out[[jegar.fetch(:headword), "arc"]]
    end

    # -- the Sanskrit shelf (P17-4): MW → GRETIL resolution ----------------------

    def seed_mw_shelf
      mw = Nabu::Store::Source.create(
        slug: "mw", name: "Monier-Williams", adapter_class: "Nabu::Adapters::Mw",
        license: "CC BY-NC-SA 3.0", license_class: "nc"
      )
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: mw)
                                   .load_from(Nabu::Adapters::Mw.new,
                                              workdir: Nabu::TestSupport.fixtures("mw"))
    end

    def seed_mvp_shelf
      mvp = Nabu::Store::Source.create(
        slug: "mvp", name: "Mahāvyutpatti", adapter_class: "Nabu::Adapters::Mvp",
        license: "PD (believed)", license_class: "open"
      )
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: mvp)
                                   .load_from(Nabu::Adapters::Mvp.new,
                                              workdir: Nabu::TestSupport.fixtures("mvp"))
    end

    # P48-r1 (D48-a, owner-ruled 2026-07-28): the curated Sanskrit
    # query-variant rule — MVP's inflected-nominative headwords
    # (bodhisattvaḥ) and MW's stems (bodhisattva) reach each other from
    # either spelling. Candidates are generated per stem class and
    # VALIDATED BY EXISTENCE (the lookup only returns real shelf entries),
    # so tapaḥ can propose both tapa and tapas without corrupting either.
    # Tier 2 (the general form→lemma table derived from DCS gold) is
    # nabu-data material, deliberately NOT built here.
    def test_sanskrit_stem_query_reaches_the_nominative_headword
      seed_mvp_shelf
      results = define("bodhisattva", lang: "san")
      assert results.any? { |r| r.urn == "urn:nabu:dict:mvp:625" },
             "the stem spelling must reach MVP's nominative entry (bodhisattvaḥ)"
    end

    def test_sanskrit_nominative_query_still_finds_its_own_entry
      seed_mvp_shelf
      results = define("bodhisattvaḥ", lang: "san")
      assert(results.any? { |r| r.urn == "urn:nabu:dict:mvp:625" })
    end

    def test_sanskrit_variant_generator_covers_the_stem_classes
      v = Nabu::Query::Define.sanskrit_stem_variants("tapaḥ")
      assert_includes v, "tapa", "a-stem candidate"
      assert_includes v, "tapas", "s-stem candidate — never blanket-stripped"
      assert_includes Nabu::Query::Define.sanskrit_stem_variants("manas"), "manaḥ"
      assert_includes Nabu::Query::Define.sanskrit_stem_variants("karman"), "karma"
      assert_includes Nabu::Query::Define.sanskrit_stem_variants("rājā"), "rājan"
      assert_includes Nabu::Query::Define.sanskrit_stem_variants("haviḥ"), "havis"
      assert_empty Nabu::Query::Define.sanskrit_stem_variants("λόγος"),
                   "non-Latin scripts generate nothing — the rule is IAST/ASCII-scoped"
    end

    # -- the nabu-data form→lemma expansion (P51-W6, D48-a tier 2) --------------

    # A minimal san shelf whose headwords are STEMS (the MW citation
    # practice): tapas and tap — the entries only the published table can
    # route an oblique form to.
    def seed_san_stem_shelf
      dict = @catalog[:dictionaries].insert(source_id: @source.id, slug: "san-stems",
                                            title: "San Stems", language: "san")
      { "tapas" => "religious austerity", "tap" => "to heat" }.each do |headword, gloss|
        @catalog[:dictionary_entries].insert(
          dictionary_id: dict, urn: "urn:nabu:dict:san-stems:#{headword}", entry_id: headword,
          key_raw: headword, headword: headword,
          headword_folded: Nabu::Normalize.search_form(headword, language: "san"),
          gloss: gloss, body: "#{headword} body", content_sha256: "x", revision: 1, withdrawn: false
        )
      end
    end

    def form_lemma_table
      @form_lemma_table ||= Nabu::FormLemma.load(Nabu::TestSupport.fixtures("nabu-data"))
    end

    def define_with_table(lemma, **)
      Nabu::Query::Define.new(catalog: @catalog, form_lemma: form_lemma_table).run(lemma, **)
    end

    # THE tier-2 payoff: tapasā (s-stem instrumental) is invisible to the
    # P48-r1 rule — with the published table live, the same query reaches
    # the tapas entry; without it, behavior is byte-identical to before.
    def test_an_oblique_form_reaches_its_stem_entry_only_through_the_table
      seed_san_stem_shelf
      rule_only = Nabu::Query::Define.new(catalog: @catalog, form_lemma: nil, lila: nil)
      assert_empty rule_only.run("tapasā", lang: "san"),
                   "the curated stem rule alone cannot map an instrumental — the honest pre-table miss"

      results = define_with_table("tapasā", lang: "san")
      assert_equal ["urn:nabu:dict:san-stems:tapas"], results.map(&:urn),
                   "the table knows tapasā → tapas; the entry is found, not invented"
    end

    def test_table_hits_are_ordinary_results_labeled_nothing_new
      seed_san_stem_shelf
      hit = define_with_table("tapasā", lang: "san").first
      assert_equal "tapas", hit.headword, "the entry's own headword — no via_ rewrite"
      assert_nil hit.via_lila, "the table feeds lookup, not attestation — nothing is labeled"
    end

    def test_a_multi_lemma_form_widens_to_every_held_candidate
      seed_san_stem_shelf
      urns = define_with_table("tapa", lang: "san").map(&:urn)
      assert_includes urns, "urn:nabu:dict:san-stems:tapas", "tapa → tapas (sandhi) candidate"
      assert_includes urns, "urn:nabu:dict:san-stems:tap", "tapa → tap (verb) candidate"
    end

    def test_the_ascii_fold_reaches_the_table_too
      seed_san_stem_shelf
      assert_equal ["urn:nabu:dict:san-stems:tapas"],
                   define_with_table("tapasa", lang: "san").map(&:urn),
                   "an ASCII keyboard reaches the table the same way it reaches the shelf"
    end

    # The language gate is a LOAD gate (the lila lat_eligible? shape): an
    # explicit non-Sanskrit --lang must never consult (or load) the table.
    def test_a_non_sanskrit_lang_never_consults_the_table
      never = Object.new
      def never.lookup(_form) = raise "the table must not be consulted for a non-Sanskrit lang"
      results = Nabu::Query::Define.new(catalog: @catalog, form_lemma: never)
                                   .run("tapasā", lang: "grc")
      assert_empty results
    end

    # -- the nabu-data verb-lemma expansion (P54-3, the Tibetan lane) -----------

    # A minimal bod shelf whose headwords are the LEMMA (present-stem)
    # citation forms — the tibetan-verbs/wiktionary-bo practice: entries
    # only the published table can route a tense stem to.
    def seed_bod_verb_shelf
      dict = @catalog[:dictionaries].insert(source_id: @source.id, slug: "bod-verbs",
                                            title: "Bod Verbs", language: "bod")
      { "འགྲོ" => "to go", "སྐྱེལ" => "to carry", "འཆོར" => "to escape" }.each do |headword, gloss|
        @catalog[:dictionary_entries].insert(
          dictionary_id: dict, urn: "urn:nabu:dict:bod-verbs:#{headword}", entry_id: headword,
          key_raw: headword, headword: headword,
          headword_folded: Nabu::Normalize.search_form(headword, language: "bod"),
          gloss: gloss, body: "#{headword} body", content_sha256: "x", revision: 1, withdrawn: false
        )
      end
    end

    def verb_lemma_table
      @verb_lemma_table ||= Nabu::VerbLemma.load(Nabu::TestSupport.fixtures("nabu-data"))
    end

    def define_with_verb_table(lemma, **)
      Nabu::Query::Define.new(catalog: @catalog, verb_lemma: verb_lemma_table).run(lemma, **)
    end

    # THE lane payoff: ཕྱིན (the suppletive past of འགྲོ) matches no
    # headword — with the published table live, the same query reaches the
    # lemma's dictionary entry; injected as nil (the absent-tree state),
    # behavior is byte-identical to before.
    def test_a_tense_stem_reaches_its_lemma_entry_only_through_the_table
      seed_bod_verb_shelf
      lane_off = Nabu::Query::Define.new(catalog: @catalog, verb_lemma: nil, lila: nil)
      assert_empty lane_off.run("ཕྱིན", lang: "bod"),
                   "no headword is the past stem — the honest pre-table miss"

      results = define_with_verb_table("ཕྱིན", lang: "bod")
      assert_equal ["urn:nabu:dict:bod-verbs:འགྲོ"], results.map(&:urn),
                   "the table knows ཕྱིན → འགྲོ; the entry is found, not invented"
      assert_equal "འགྲོ", results.first.headword, "an ordinary Result — labeled nothing new"
      assert_nil results.first.via_lila
    end

    def test_a_wylie_query_reaches_the_table_the_same_way
      seed_bod_verb_shelf
      assert_equal ["urn:nabu:dict:bod-verbs:འགྲོ"],
                   define_with_verb_table("phyin", lang: "bod").map(&:urn),
                   "Wylie and script fold to the same EWTS key (both sides)"
    end

    # A bracket-variant stem (སྐྱོལད rides GT's སྐྱོལ༼ད༽༼སྐྱོལ༽) and a
    # BRACKETED published lemma (ཤོརད → Lemma འཆོར༼ཤོར༽) both land on
    # real entries: expansion strips the notation before the shelf lookup.
    def test_bracket_variants_and_bracketed_lemmas_reach_real_entries
      seed_bod_verb_shelf
      assert_equal ["urn:nabu:dict:bod-verbs:སྐྱེལ"],
                   define_with_verb_table("སྐྱོལད", lang: "bod").map(&:urn)
      assert_equal ["urn:nabu:dict:bod-verbs:འཆོར"],
                   define_with_verb_table("ཤོརད", lang: "bod").map(&:urn),
                   "the ༼༽ notation never leaks into the folded shelf query"
    end

    # The language gate is a LOAD gate (the form_lemma san_eligible? shape):
    # a Sanskrit query must never consult (or load) the verb table.
    def test_a_sanskrit_query_never_consults_the_verb_table
      never = Object.new
      def never.lookup(_form) = raise "the verb table must not be consulted for a Sanskrit lang"
      results = Nabu::Query::Define.new(catalog: @catalog, verb_lemma: never)
                                   .run("tapasā", lang: "san")
      assert_empty results
    end

    # THE transcode payoff: ASCII "amsa" reaches both aṃśa and aṃsa — the
    # same folded shape GRETIL's IAST produces (survey §2, no fold-rule
    # change).
    def test_defines_a_sanskrit_headword_typed_in_ascii
      seed_mw_shelf
      results = define("amsa", lang: "san")
      assert_equal %w[aṃśa aṃsa], results.map(&:headword), "homographs at the fold, both print"
      assert_equal "urn:nabu:dict:mw:10", results.first.urn
      assert_equal "nc", results.first.license_class
      assert_equal "a share, portion, part, party", results.first.gloss
      assert_equal %w[aṃśa aṃsa], define("aṃśa").map(&:headword),
                   "the native IAST spelling folds the same — diacritic-insensitive BOTH sides (§9)"
    end

    # The survey's end-to-end verified citation: "RV. v, 86, 5" → the GRETIL
    # document urn + normalized citation, pada suffix probed at query time.
    def test_resolves_an_rv_citation_into_the_gretil_shelf_via_pada_probing
      seed_mw_shelf
      rgveda = make_document(urn: "urn:nabu:gretil:sa_Rgveda-edAufrecht", language: "san-Latn")
      make_passage(rgveda, urn: "urn:nabu:gretil:sa_Rgveda-edAufrecht:5.086.05a")

      citation = define("aṃśa").first.citations.find { |c| c.label == "RV. v, 86, 5" }
      assert_equal "urn:nabu:gretil:sa_Rgveda-edAufrecht:5.086.05a", citation.resolved_urn,
                   "5.086.05 has no exact passage; the pada probe finds 05a"
    end

    def test_an_exact_verse_passage_wins_over_the_pada_probe
      seed_mw_shelf
      rgveda = make_document(urn: "urn:nabu:gretil:sa_Rgveda-edAufrecht", language: "san-Latn")
      make_passage(rgveda, urn: "urn:nabu:gretil:sa_Rgveda-edAufrecht:5.086.05")
      make_passage(rgveda, urn: "urn:nabu:gretil:sa_Rgveda-edAufrecht:5.086.05a", sequence: 1)

      citation = define("aṃśa").first.citations.find { |c| c.label == "RV. v, 86, 5" }
      assert_equal "urn:nabu:gretil:sa_Rgveda-edAufrecht:5.086.05", citation.resolved_urn
    end

    # Document-grain honesty: a held work whose cited passage is not in the
    # catalog resolves to the DOCUMENT urn; a work not held keeps nil.
    def test_document_grain_citations_resolve_to_the_document_urn
      seed_mw_shelf
      make_document(urn: "urn:nabu:gretil:sa_pANini-aSTAdhyAyI", language: "san-Latn")

      citations = define("bhāṣ").first.citations
      pan = citations.find { |c| c.label == "Pāṇ. vii, 4, 3" }
      assert_equal "urn:nabu:gretil:sa_pANini-aSTAdhyAyI", pan.resolved_urn
      mn = citations.find { |c| c.label == "Mn." }
      assert_nil mn.resolved_urn, "Manusmṛti is not in this catalog — an honest miss"
    end

    # P34-4 (the TLS attestation crosswalk): a document-urn work that IS held
    # still resolves — to the DOCUMENT — when the cited passage is not a held
    # passage urn. TLS cites kanripo texts by (juan, page) whose pagination
    # only sometimes matches the held edition's anchors; the text-grain claim
    # stays honest when the page probe misses. Unheld works keep nil.
    def test_a_missed_passage_probe_on_a_held_document_falls_back_to_the_document_urn
      seed_mw_shelf
      make_document(urn: "urn:nabu:gretil:sa_Rgveda-edAufrecht", language: "san-Latn")

      citation = define("aṃśa").first.citations.find { |c| c.label == "RV. v, 86, 5" }
      assert_equal "urn:nabu:gretil:sa_Rgveda-edAufrecht", citation.resolved_urn,
                   "no held passage matches 5.086.05 — the held text itself is the honest resolution"
    end

    def test_mw_citations_of_unheld_works_and_authority_labels_stay_unresolved
      seed_mw_shelf
      citations = define("bhāṣ").first.citations
      assert_nil citations.find { |c| c.label == "MBh." }.resolved_urn
      ibid = citations.find { |c| c.label == "ib. (= MBh.)" }
      assert_nil ibid.resolved_urn, "an ib. inheriting a work not held stays unresolved"
    end

    # -- the reconstruction shelf (P14-1): the `*` convention ---------------------

    def seed_recon_shelf
      recon = Nabu::Store::Source.create(
        slug: "wiktionary-recon", name: "Wiktionary reconstructions",
        adapter_class: "Nabu::Adapters::WiktionaryRecon",
        license: "CC-BY-SA + GFDL", license_class: "attribution"
      )
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: recon)
                                   .load_from(Nabu::Adapters::WiktionaryRecon.new,
                                              workdir: Nabu::TestSupport.fixtures("wiktionary-recon"))
    end

    def test_an_asterisk_strips_and_scopes_to_the_reconstruction_shelves
      seed_recon_shelf
      results = define("*bogъ")
      assert_equal 3, results.size, "the three bogъ homographs, all sla-pro"
      assert_equal ["wiktionary-sla-pro"], results.map(&:dictionary_slug).uniq
      assert_equal "*bogъ", results.map(&:headword).uniq.first,
                   "display prefixes the asterisk back onto reconstruction headwords"
    end

    def test_an_asterisk_query_never_reaches_attested_shelves
      seed_recon_shelf
      assert_empty define("*μῆνις"), "LSJ is not a reconstruction shelf"
      assert_equal 1, define("μῆνις").size, "the plain query still is LSJ's"
    end

    # P58-6: with the Lects seam present, the recon scope is the registry's
    # mode field — a derom la-vul shelf IS a reconstruction shelf (the
    # ratified roa:pro override), which the "-pro" string test cannot see.
    # Without the seam, the string test stands byte-identically (above).
    def seed_derom_shelf
      derom = Nabu::Store::Source.create(slug: "derom", name: "DÉRom",
                                         adapter_class: "TestAdapter", license_class: "nc")
      dict = @catalog[:dictionaries].insert(source_id: derom.id, slug: "derom-etyms",
                                            title: "DÉRom", language: "la-vul")
      @catalog[:dictionary_entries].insert(
        dictionary_id: dict, urn: "urn:nabu:dict:derom-etyms:lacte", entry_id: "lacte", key_raw: "lacte",
        headword: "lacte", headword_folded: Nabu::Normalize.search_form("lacte", language: "la"),
        gloss: "milk", body: "lacte body", content_sha256: "x", revision: 1, withdrawn: false
      )
    end

    def test_recon_scope_reads_the_lects_mode_when_the_seam_is_present
      seed_derom_shelf
      registry = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"),
                                  overrides_path: File.join(Nabu::Config::PROJECT_ROOT, "config",
                                                            "lect_overrides.yml"))
      with_seam = Nabu::Query::Define.new(catalog: @catalog, lects: registry)
      assert_equal ["derom-etyms"], with_seam.run("*lacte").map(&:dictionary_slug),
                   "derom's la-vul resolves to roa:pro — mode reconstructed"
      without = Nabu::Query::Define.new(catalog: @catalog, lects: nil)
      assert_empty without.run("*lacte"),
                   "no seam -> the '-pro' string test stands, and la-vul is not '-pro'"
    end

    # P59-3: `lect:` scopes shelves at DICTIONARY grain — the (language,
    # source) resolution under the search filter's prefix semantics,
    # per-source overrides included (derom's la-vul sits under roa, never
    # lat). Module absent: loud error, never a silent no-filter.
    def test_lect_scopes_shelves_at_dictionary_grain
      seed_derom_shelf
      registry = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"),
                                  overrides_path: File.join(Nabu::Config::PROJECT_ROOT, "config",
                                                            "lect_overrides.yml"))
      scoped = Nabu::Query::Define.new(catalog: @catalog, lects: registry)
      assert_equal ["derom-etyms"], scoped.run("lacte", lect: "roa").map(&:dictionary_slug),
                   "derom's la-vul resolves to roa:pro — under the roa anchor"
      assert_empty scoped.run("lacte", lect: "lat"),
                   "the override moves the shelf OUT from under lat — no silent bare-code match"
      assert_equal ["lsj"], scoped.run("μῆνις", lect: "grc").map(&:dictionary_slug).uniq,
                   "an identity-resolving shelf scopes under its own anchor"

      error = assert_raises(Nabu::Error) do
        Nabu::Query::Define.new(catalog: @catalog, lects: nil).run("lacte", lect: "roa")
      end
      assert_match(/nabu-lects module not synced/, error.message)
    end

    def test_recon_entries_carry_reflex_views
      seed_recon_shelf
      bog = define("*bogъ").find { |r| r.urn.end_with?("bogъ:noun:2") }
      refute_empty bog.reflexes
      chu = bog.reflexes.find { |r| r.language == "chu" && r.word == "богъ" }
      refute_nil chu
      assert_nil chu.attested_count, "no fulltext handle given — honest nil"
      assert_empty define("μῆνις").first.reflexes, "attested shelves have none"
    end

    # P18-3: duplicate crosswalk rows on one entry (multi-subtree descent —
    # the prīmus ×3 defect) render ONE reflex view on the define surface
    # too — it rides the same ReflexViews grouped render as etym.
    def test_duplicate_reflex_rows_render_one_view_on_the_define_surface
      seed_recon_shelf
      entry_id = @catalog[:dictionary_entries]
                 .where(urn: "urn:nabu:dict:wiktionary-sla-pro:bogъ:noun:2").get(:id)
      chu_row = @catalog[:dictionary_reflexes]
                .where(dictionary_entry_id: entry_id, language: "chu", word: "богъ").first
      refute_nil chu_row
      dupe = chu_row.dup
      dupe.delete(:id)
      dupe[:seq] = 9_999
      @catalog[:dictionary_reflexes].insert(dupe)

      bog = define("*bogъ").find { |r| r.urn.end_with?("bogъ:noun:2") }
      views = bog.reflexes.select { |r| r.language == "chu" && r.word == "богъ" }
      assert_equal 1, views.size, "duplicate crosswalk rows must render as one reflex view"
    end

    # The comparative dictionaries of the lexibank seam (ACD, the Lexicon of
    # Proto Oceanic) file every set under the family's shelf language (map)
    # and store the set's reconstruction bare, its proto level on the body's
    # "reconstruction:" line. The comparativist's asterisk reaches them:
    # `define '*maCa' --lang map-pro` missed the ACD's entry and answered
    # from the Wiktionary shelf only.
    def seed_acd_shelf
      acd = Nabu::Store::Source.create(slug: "acd", name: "ACD", adapter_class: "Nabu::Adapters::Acd",
                                       license: "CC BY 4.0", license_class: "attribution")
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: acd)
                                   .load_from(Nabu::Adapters::Acd.new,
                                              workdir: Nabu::TestSupport.fixtures("acd"))
    end

    def test_an_asterisk_reaches_a_comparative_set_headed_by_its_reconstruction
      seed_acd_shelf
      found = define("*baNaw")

      assert_equal ["acd"], found.map(&:dictionary_slug), "the set's head is Proto-Austronesian baNaw"
      assert_match(/\Areconstruction: /, found.first.body.lines.find { |line| line.start_with?("reconstruction") })
    end

    def test_the_proto_language_reaches_the_family_shelf_for_a_starred_form
      seed_acd_shelf

      assert_equal ["acd"], define("*baNaw", lang: "map-pro").map(&:dictionary_slug),
                   "map-pro reaches the sets the ACD files under map"
      assert_empty define("*baNaw", lang: "sla-pro"), "another family's proto language does not"
      assert_empty define("baNaw", lang: "map-pro"), "unstarred, map-pro is the map-pro shelves alone"
    end

    def test_reconstruction_lang_filter_works_unstarred
      seed_recon_shelf
      assert_equal 3, define("bogъ", lang: "sla-pro").size
      assert_empty define("bogъ", lang: "grc")
    end

    def test_ascii_reconstruction_query_folds_modifier_letters
      # P14-10: the -pro shelves fold ʰ→h, ʷ→w, so an ASCII typist reaches
      # *gʷʰew- by "*gwhew-" — parity with `nabu etym gwhew` (quote the star
      # in the shell; zsh globs a bare *).
      seed_recon_shelf
      root = define("*gwhew-").first
      refute_nil root, "the ASCII fold must reach the ʷ/ʰ-bearing root"
      assert_equal "*gʷʰew-", root.headword
      assert_equal "ine-pro", root.language
    end

    # -- the LiLa variant-form fallback (P44-8) --------------------------------

    def lila_resolver
      Nabu::Lila.load(File.join(Nabu::TestSupport.fixtures("lila"), "rdf", "lemmaBank.ttl"))
    end

    # A minimal Latin dictionary entry keyed by the house lat fold, owned by
    # the lexica source (so license/class resolve).
    def make_lat_entry(headword, slug: "test-lat", gloss: "the gloss", body: "the body")
      dict = Nabu::Store::Dictionary.find(slug: slug) ||
             Nabu::Store::Dictionary.create(source_id: @source.id, slug: slug,
                                            title: "Test Latin Dictionary", language: "lat")
      Nabu::Store::DictionaryEntry.create(
        dictionary_id: dict.id, urn: "urn:nabu:dict:#{slug}:#{headword}", entry_id: headword,
        key_raw: headword, headword: headword,
        headword_folded: Nabu::Normalize.search_form(headword, language: "lat"),
        gloss: gloss, body: body, content_sha256: "x", revision: 1, withdrawn: false
      )
    end

    # --dictionary: one shelf by its dictionary slug, or every shelf of a
    # source by the source slug; a slug no shelf carries matches nothing.
    def test_dictionary_scopes_the_lookup_to_one_shelf
      first = make_lat_entry("eclipsans", slug: "test-lat")
      second = make_lat_entry("eclipsans", slug: "test-lat-two")
      assert_equal [first.urn, second.urn], define("eclipsans").map(&:urn)
      assert_equal [second.urn], define("eclipsans", dictionary: "test-lat-two").map(&:urn)
      assert_equal [first.urn, second.urn], define("eclipsans", dictionary: "lexica").map(&:urn),
                   "a source slug names every dictionary of that source"
      assert_empty define("eclipsans", dictionary: "no-such-shelf")
    end

    def define_lila(lemma, **)
      Nabu::Query::Define.new(catalog: @catalog, lila: lila_resolver).run(lemma, **)
    end

    def test_a_latin_miss_is_retried_via_the_lila_canonical_mapping
      entry = make_lat_entry("eclipsans")            # the LiLa canonical form
      results = define_lila("eclypsans")             # queried as a LiLa variant
      assert_equal 1, results.size, "the variant reaches its canonical entry via LiLa"
      hit = results.first
      assert_equal entry.urn, hit.urn
      assert_equal "eclypsans → eclipsans", hit.via_lila
      assert_equal "via LiLa: eclypsans → eclipsans", hit.headword,
                   "the provenance rides the displayed headword (the fenced CLI prints it as-is)"
    end

    def test_the_ae_oe_orthographic_variant_also_resolves
      make_lat_entry("proeliaris")
      hit = define_lila("praeliaris").first
      refute_nil hit, "praeliaris is a LiLa writtenRep of canonical proeliaris"
      assert_equal "praeliaris → proeliaris", hit.via_lila
    end

    def test_a_direct_hit_never_triggers_the_fallback
      make_lat_entry("eclipsans")
      hit = define_lila("eclipsans").first           # already the canonical form
      assert_nil hit.via_lila, "a direct dictionary hit is not a LiLa detour"
      assert_equal "eclipsans", hit.headword
    end

    def test_a_form_lila_cannot_map_stays_an_honest_miss
      make_lat_entry("eclipsans")
      assert_empty define_lila("thisisnotalatinlemma"),
                   "LiLa knows no such form — the miss stays honest"
    end

    def test_a_lila_variant_whose_canonical_is_absent_stays_an_honest_miss
      # LiLa maps amiger → hamiger, but no dictionary holds hamiger.
      make_lat_entry("eclipsans")
      assert_empty define_lila("amiger"), "no shelf entry for the canonical → honest miss"
    end

    def test_the_fallback_is_skipped_for_a_non_latin_language
      make_lat_entry("eclipsans")
      assert_empty define_lila("eclypsans", lang: "grc"),
                   "LiLa is Latin-only — a --lang grc query never detours through it"
    end

    # Every form in the LiLa dump is Latin script (checked over the whole
    # dump), so a miss on a word written in another script cannot map —
    # the fallback is never consulted, and the 72 MB dump never loaded
    # (`define μῆνις --dictionary lewis-short` paid 5-10 s for it).
    def test_the_fallback_is_skipped_for_a_word_in_another_script
      make_lat_entry("eclipsans")
      never = Object.new
      def never.lookup(_form) = raise "LiLa must not be consulted for a non-Latin-script word"
      define = Nabu::Query::Define.new(catalog: @catalog, lila: never)
      assert_empty define.run("ζζζζς")
      assert_empty define.run("μῆνις", dictionary: "test-lat")
      assert_raises(RuntimeError) { define.run("eclypsans") }
    end

    def test_absent_lila_tree_is_byte_identical_no_fallback
      make_lat_entry("eclipsans")
      # lila: nil is exactly the no-canonical-tree state (load_default → nil).
      absent = Nabu::Query::Define.new(catalog: @catalog, lila: nil)
      assert_empty absent.run("eclypsans"), "without LiLa a variant miss is just a miss"
      assert_equal "eclipsans", absent.run("eclipsans").first.headword,
                   "and direct lookups are entirely unchanged"
    end

    # -- every spelling an entry lists is a way in ------------------------------

    # Levy's and Krauss's entries list several spellings (upstream's
    # "heads"; Krauss's איפטיא, איפטייא, איפטייאה); only the first is the
    # headword key. A miss on another listed spelling reaches the entry.
    def test_a_miss_on_a_listed_spelling_reaches_its_entry
      dict = Nabu::Store::Dictionary.create(source_id: @source.id, slug: "test-heb", title: "Test", language: "heb")
      entry = Nabu::Store::DictionaryEntry.create(
        dictionary_id: dict.id, urn: "urn:nabu:dict:test-heb:a", entry_id: "a", key_raw: "איפטיא",
        headword: "איפטיא", headword_folded: Nabu::Normalize.search_form("איפטיא", language: "heb"),
        gloss: "das Consulat", body: "the body", content_sha256: "x", revision: 1, withdrawn: false,
        annotations_json: '{"heads":["איפטיא","איפטייא","איפטייאה"]}'
      )
      lookup = Nabu::Query::Define.new(catalog: @catalog, lila: nil, ligre: nil).lookup("אִיפְּטִייָא")
      assert_equal [entry.urn], lookup.entries.map(&:urn)
      assert_match(/one of the spellings the entry lists/, lookup.entries.first.matched)
      assert_empty Nabu::Query::Define.new(catalog: @catalog, lila: nil, ligre: nil).lookup("איפטי").entries,
                   "a part of a spelling is not a spelling"
    end

    # A library parsed before the Sefaria shelves dropped the superscript
    # homograph numeral from their keys holds BDB's father as "אב²": the
    # plain word still reaches it.
    def test_a_hebrew_word_reaches_a_key_stored_with_its_superscript_numeral
      dict = Nabu::Store::Dictionary.create(source_id: @source.id, slug: "test-hbo", title: "Test", language: "hbo")
      father = Nabu::Store::DictionaryEntry.create(
        dictionary_id: dict.id, urn: "urn:nabu:dict:test-hbo:BDB00019", entry_id: "BDB00019", key_raw: "אָב²",
        headword: "אָב²", headword_folded: "אב²", gloss: "n.m. father", body: "n.m. father",
        content_sha256: "x", revision: 1, withdrawn: false
      )
      assert_equal [father.urn], Nabu::Query::Define.new(catalog: @catalog, lila: nil, ligre: nil)
                                                    .lookup("אב").entries.map(&:urn)
    end

    # -- the LiGre fallback: the Greek lemma bank ------------------------------

    LIGRE_FIXTURE = File.join(Nabu::TestSupport.fixtures("ligre"), "ttl", "ligre_lemmabank.ttl")

    def ligre_resolver = Nabu::Ligre.load(LIGRE_FIXTURE)

    def make_grc_entry(headword, slug: "test-grc", gloss: "the gloss")
      dict = Nabu::Store::Dictionary.find(slug: slug) ||
             Nabu::Store::Dictionary.create(source_id: @source.id, slug: slug,
                                            title: "Test Greek Dictionary", language: "grc")
      Nabu::Store::DictionaryEntry.create(
        dictionary_id: dict.id, urn: "urn:nabu:dict:#{slug}:#{headword}", entry_id: headword,
        key_raw: headword, headword: headword,
        headword_folded: Nabu::Normalize.search_form(headword, language: "grc"),
        gloss: gloss, body: "the body", content_sha256: "x", revision: 1, withdrawn: false
      )
    end

    def define_ligre(lemma, **)
      Nabu::Query::Define.new(catalog: @catalog, lila: nil, ligre: ligre_resolver).lookup(lemma, **)
    end

    def test_a_greek_miss_is_retried_via_the_ligre_lemma_of_its_spelling
      entry = make_grc_entry("ἀπενέπω")
      hit = define_ligre("ἀπεννέπω").entries.first
      refute_nil hit, "a written variant of a LiGre lemma reaches the lemma's entry"
      assert_equal entry.urn, hit.urn
      assert_equal "ἀπεννέπω → ἀπενέπω", hit.via_lila
      assert_equal "via LiGre: ἀπεννέπω → ἀπενέπω", hit.headword
    end

    def test_a_greek_word_no_dictionary_holds_answers_with_its_lemma_bank_record
      make_grc_entry("λόγος")
      lookup = define_ligre("αὐτοκράτωρ")
      assert_empty lookup.entries
      record = lookup.lemma_bank.first
      refute_nil record, "the lemma bank knows the word the dictionaries lack"
      assert_equal %w[αὐτοκράτωρ noun masculine], [record.form, record.pos, record.gender]
      assert_equal "https://w3id.org/ligre/data/id/lemma/15308", record.ligre_id
      assert_empty define_ligre("ζζζζ").lemma_bank, "a word the bank lacks stays a plain miss"
    end

    def test_a_direct_greek_hit_carries_no_lemma_bank_detour
      make_grc_entry("λόγος")
      lookup = define_ligre("λόγος")
      assert_nil lookup.entries.first.via_lila
      assert_empty lookup.lemma_bank
    end

    def test_the_greek_bank_is_not_consulted_for_another_language_or_script
      make_grc_entry("λόγος")
      never = Object.new
      def never.lookup(_form) = raise "LiGre must not be consulted"
      define = Nabu::Query::Define.new(catalog: @catalog, lila: nil, ligre: never)
      assert_empty define.lookup("αὐτοκράτωρ", lang: "lat").entries
      assert_empty define.lookup("thisisnotgreek").entries
      assert_raises(RuntimeError) { define.lookup("αὐτοκράτωρ") }
    end

    # -- the precompiled form tables (Query::FormTables) -------------------------

    # A canonical tree carrying the three fixture files, and the table shelf
    # over it (built or not).
    def with_form_table_shelf(built:)
      Dir.mktmpdir do |dir|
        canonical = File.join(dir, "canonical")
        { File.join(Nabu::TestSupport.fixtures("nabu-data"), "san", "form-lemma", "form-lemma.csv") =>
            File.join(canonical, "nabu-data", "san", "form-lemma", "form-lemma.csv"),
          File.join(Nabu::TestSupport.fixtures("lila"), "rdf", "lemmaBank.ttl") =>
            File.join(canonical, "lila", "rdf", "lemmaBank.ttl"),
          File.join(Nabu::TestSupport.fixtures("nabu-data"), "xct", "verb-lemma", "verb-lemma.csv") =>
            File.join(canonical, "nabu-data", "xct", "verb-lemma", "verb-lemma.csv"),
          LIGRE_FIXTURE => File.join(canonical, "ligre", "ttl", "ligre_lemmabank.ttl") }.each do |from, to|
          FileUtils.mkdir_p(File.dirname(to))
          FileUtils.cp(from, to)
        end
        shelf = Nabu::Query::FormTables::Shelf.new(path: File.join(dir, "form-tables.sqlite3"),
                                                   canonical_dir: canonical)
        Nabu::Query::FormTables.ensure!(path: shelf.path, canonical_dir: canonical) if built
        yield shelf
      end
    end

    # The built tables answer all three fallbacks: no whole-file load, no hint.
    def test_the_built_tables_answer_both_fallbacks_without_a_hint
      make_lat_entry("eclipsans")
      seed_san_stem_shelf
      seed_bod_verb_shelf
      with_form_table_shelf(built: true) do |shelf|
        guarded = SimpleDelegator.new(shelf)
        def guarded.fallback(_lane) = raise "a built table never falls back to the whole file"
        define = Nabu::Query::Define.new(catalog: @catalog, form_tables: guarded)

        lat = define.lookup("eclypsans")
        assert_equal ["eclypsans → eclipsans"], lat.entries.map(&:via_lila)
        assert_equal ["urn:nabu:dict:san-stems:tapas"], define.lookup("tapasā", lang: "san").entries.map(&:urn)
        assert_equal ["urn:nabu:dict:bod-verbs:འགྲོ"], define.lookup("ཕྱིན", lang: "bod").entries.map(&:urn),
                     "the Tibetan verb lane answers from its table"
        assert_empty lat.hints
      end
    end

    # A word in Latin letters reaches the Tibetan verb lane (Wylie shape):
    # unbuilt, it reads the verb file whole and says so like the others.
    def test_an_unbuilt_verb_table_falls_back_to_the_whole_file_with_a_hint
      with_form_table_shelf(built: false) do |shelf|
        lookup = Nabu::Query::Define.new(catalog: @catalog, form_tables: shelf).lookup("zorblaxquint")
        assert_includes lookup.hints, Nabu::Query::FormTables.fallback_hint("xct", :unbuilt)
      end
    end

    # An unbuilt table: the lookup still answers through today's whole-file
    # path, and says so in one honest line.
    def test_an_unbuilt_table_falls_back_to_the_whole_file_with_a_hint
      make_lat_entry("eclipsans")
      with_form_table_shelf(built: false) do |shelf|
        lookup = Nabu::Query::Define.new(catalog: @catalog, form_tables: shelf).lookup("eclypsans")
        assert_equal ["eclypsans → eclipsans"], lookup.entries.map(&:via_lila), "the answer is unchanged"
        assert_includes lookup.hints, Nabu::Query::FormTables.fallback_hint("lat", :unbuilt)
      end
    end

    # The Greek lane unbuilt: the 27 MB dump is NOT read whole on a card
    # (about 8 s); the lookup answers as before and says what is not built.
    def test_an_unbuilt_greek_table_is_not_read_whole_and_says_so
      with_form_table_shelf(built: false) do |shelf|
        guarded = SimpleDelegator.new(shelf)
        def guarded.fallback(lane) = lane == "grc" ? raise("the Greek dump is never read whole") : super
        lookup = Nabu::Query::Define.new(catalog: @catalog, form_tables: guarded).lookup("αὐτοκράτωρ")
        assert_empty lookup.entries
        assert_empty lookup.lemma_bank
        assert_includes lookup.hints, Nabu::Query::FormTables.unbuilt_skip_hint("grc", :unbuilt)
      end
    end

    def test_a_built_greek_table_answers_the_lemma_bank_record
      with_form_table_shelf(built: true) do |shelf|
        lookup = Nabu::Query::Define.new(catalog: @catalog, form_tables: shelf).lookup("αὐτοκράτωρ")
        assert_equal ["αὐτοκράτωρ"], lookup.lemma_bank.map(&:form)
        assert_empty lookup.hints
      end
    end

    # A stale table says which file moved since it was built, so the
    # reader knows whether a merge or a sync made it so.
    def test_a_stale_table_names_what_moved
      make_lat_entry("eclipsans")
      with_form_table_shelf(built: true) do |shelf|
        Nabu::Query::FormTables.with_db(shelf.path) do |db|
          db[Nabu::Query::FormTables::META].each do |row|
            db[Nabu::Query::FormTables::META].where(lane: row[:lane])
                                             .update(identity: row[:identity].sub(/(?<=lila\.rb=)\h+/, "0" * 12))
          end
        end
        lookup = Nabu::Query::Define.new(catalog: @catalog, form_tables: shelf).lookup("eclypsans")
        assert_equal ["eclypsans → eclipsans"], lookup.entries.map(&:via_lila)
        assert_includes lookup.hints, Nabu::Query::FormTables.fallback_hint("lat", :stale, moved: ["lila.rb"])
      end
    end

    # A miss names the fallback it paid for, too.
    def test_a_miss_through_an_unbuilt_table_carries_the_hint
      with_form_table_shelf(built: false) do |shelf|
        lookup = Nabu::Query::Define.new(catalog: @catalog, form_tables: shelf).lookup("zorblaxquint")
        assert_empty lookup.entries
        assert_includes lookup.hints, Nabu::Query::FormTables.fallback_hint("lat", :unbuilt)
      end
    end

    # A query the fallbacks never reach carries no hint, built or not.
    def test_a_direct_hit_in_another_script_carries_no_hint
      with_form_table_shelf(built: false) do |shelf|
        lookup = Nabu::Query::Define.new(catalog: @catalog, form_tables: shelf).lookup("μῆνις")
        refute_empty lookup.entries
        assert_empty lookup.hints
      end
    end

    # -- entry facets (the dictionary-entry facet surface) ----------------------

    def tag_entry(headword, facet, value, ref: nil)
      entry_id = @catalog[:dictionary_entries].where(headword: headword).get(:id)
      value_id = @catalog[:entry_facet_values].where(facet: facet, value: value, ref: ref).get(:id) ||
                 @catalog[:entry_facet_values].insert(source_id: @source.id, facet: facet, value: value, ref: ref)
      @catalog[:entry_facets].insert(value_id: value_id, entry_id: entry_id)
    end

    # A facet narrows the lookup to entries carrying a matching value — the
    # value OR its ref, case-insensitive, LIKE patterns passing through
    # (search --facet's semantics at entry grain); several facets AND.
    def test_facets_narrow_the_lookup_to_tagged_entries
      tag_entry("μῆνις", "domain", "emotion", ref: "uuid-wrath")
      tag_entry("λόγος", "domain", "speech")
      tag_entry("λόγος", "usage", "archaic")

      assert_equal ["μῆνις"], define("μῆνις", facets: { "domain" => "Emotion" }).map(&:headword)
      assert_equal ["μῆνις"], define("μῆνις", facets: { "domain" => "uuid-%" }).map(&:headword),
                   "the ref matches too"
      assert_empty define("μῆνις", facets: { "domain" => "speech" })
      assert_empty define("officium", facets: { "domain" => "%" }), "an untagged entry falls out"
      assert_equal ["λόγος"], define("λόγος", facets: { "domain" => "spe%", "usage" => "archaic" }).map(&:headword)
      assert_empty define("λόγος", facets: { "domain" => "speech", "usage" => "colloquial" })
      assert_equal ["λόγος"], define("λόγος", facets: {}).map(&:headword), "no facets is no filter"
    end

    # The card side: each entry carries its OWN facet pairs (value + ref),
    # read through the entry_id index — facet, then value order.
    def test_results_carry_the_entry_s_own_facets
      tag_entry("λόγος", "usage", "archaic")
      tag_entry("λόγος", "domain", "speech", ref: "uuid-speech")
      logos = define("λόγος").first
      assert_equal([%w[domain speech uuid-speech], ["usage", "archaic", nil]],
                   logos.facets.map { |f| [f.facet, f.value, f.ref] })
      assert_empty define("μῆνις").first.facets, "an untagged entry carries none"
    end

    # Derived comparison keys (a keyed rule's <facet>_key / _loose_key) are a
    # fold, not an upstream claim — the card shows the verbatim facet only.
    def test_derived_key_facets_stay_off_the_card
      tag_entry("λόγος", "root", "ربّ")
      tag_entry("λόγος", "root_key", "رب")
      tag_entry("λόγος", "root_loose_key", "رب")
      shown = define("λόγος").first.facets.map { |f| [f.facet, f.value] }
      assert_equal [%w[root ربّ]], shown
    end

    # Desk-commands rule: a catalog that has not applied the entry_id index
    # never scans the pair table — an ANNOTATED entry reads nil (honestly
    # unknown, the card hints), an unannotated one [] (it can carry none).
    def test_facets_read_nil_for_an_annotated_entry_without_the_entry_id_index
      tag_entry("λόγος", "usage", "archaic")
      @catalog.alter_table(:entry_facets) { drop_index :entry_id }
      @catalog[:dictionary_entries].where(headword: "λόγος").update(annotations_json: '{"usage":["archaic"]}')
      assert_nil define("λόγος").first.facets
      assert_empty define("μῆνις").first.facets
    end

    # -- the declared ranking (config/define_ranking.yml) ------------------------
    # Rows below copy the live shelf's headwords, entry ids and glosses for
    # the lookups the rule was written against.

    def shelf_entry(slug, headword, entry_id:, gloss: nil, language: "grc", title: slug, body: nil)
      dict = @catalog[:dictionaries].where(slug: slug).get(:id) ||
             @catalog[:dictionaries].insert(source_id: @source.id, slug: slug, title: title, language: language)
      @catalog[:dictionary_entries].insert(
        dictionary_id: dict, urn: "urn:nabu:dict:#{slug}:#{entry_id}", entry_id: entry_id, key_raw: headword,
        headword: headword, headword_folded: Nabu::Normalize.search_form(headword, language: language),
        gloss: gloss, body: body || "#{headword} #{gloss}", content_sha256: "x", revision: 1, withdrawn: false
      )
    end

    def seed_menis_rivals
      shelf_entry("bailly", "μῆνις", entry_id: "μῆνις ²", gloss: "Mènis")
      shelf_entry("bailly", "μῆνις", entry_id: "μῆνις:1", gloss: "Mènis")
      shelf_entry("bailly", "μῆνις", entry_id: "μῆνις:2", gloss: "colère durable, ressentiment")
    end

    # Scenario 43: `define μῆνις --lang grc --limit 2` answered with
    # Bailly's two kings; LSJ leads now, Bailly's common noun before them.
    def test_lsj_leads_menis_and_baillys_names_follow_its_common_noun
      seed_menis_rivals
      results = define("μῆνις", lang: "grc", limit: 2)
      assert_equal "urn:nabu:dict:lsj:n67485", results.first.urn
      all = define("μῆνις", lang: "grc", limit: nil)
      assert_equal ["urn:nabu:dict:lsj:n67485", "urn:nabu:dict:bailly:μῆνις:2", "urn:nabu:dict:bailly:μῆνις ²",
                    "urn:nabu:dict:bailly:μῆνις:1"], all.map(&:urn)
      assert_equal [false, false, true, true], all.map(&:name)
    end

    # Scenario 42: `define aqua --lang lat --limit 8` printed seven Du Cange
    # senses; the overview names every dictionary and the cap holds Du
    # Cange's homographs to three.
    def test_aqua_overview_and_the_per_dictionary_homograph_cap
      (1..7).each { |n| shelf_entry("ducange", "AQUA", entry_id: "AQUA#{n}", gloss: "sense #{n}", language: "lat") }
      shelf_entry("georges", "aqua", entry_id: "georges_003952", language: "lat")
      shelf_entry("lewis-short", "ăqua", entry_id: "n3259", language: "lat")
      lookup = Nabu::Query::Define.new(catalog: @catalog, lects: nil)
                                  .lookup("aqua", lang: "lat", limit: 8, per_dictionary: 3)
      assert_equal %w[lewis-short georges ducange], lookup.overview.map(&:dictionary_slug)
      assert_equal [1, 1, 7], lookup.overview.map(&:entries)
      assert_equal %w[ăqua aqua AQUA], lookup.overview.map(&:headword)
      assert_equal "sense 1", lookup.overview.last.gloss
      assert_equal %w[lewis-short georges ducange ducange ducange], lookup.entries.map(&:dictionary_slug)
      assert_equal 9, lookup.total
      assert_equal({ "ducange" => 4 }, lookup.capped)
    end

    # Scenario 48: `define '*bogъ' --limit 1` led with the river Bug.
    def test_the_reconstructed_god_leads_on_its_descendants_and_the_river_comes_last
      ids = { "bogъ:noun:1" => 13, "bogъ:noun:2" => 39, "bogъ:adj:3" => 13, "Bogъ:name" => 31 }.to_h do |entry_id, n|
        id = shelf_entry("wiktionary-sla-pro", entry_id.split(":").first, entry_id: entry_id, language: "sla-pro")
        n.times do |i|
          @catalog[:dictionary_reflexes].insert(dictionary_entry_id: id, seq: i, lang_code: "cu", word: "x")
        end
        [entry_id, id]
      end
      results = define("*bogъ", limit: nil)
      assert_equal(%w[bogъ:noun:2 bogъ:noun:1 bogъ:adj:3 Bogъ:name], results.map { |r| r.urn.split(":", 5).last })
      assert_equal 4, ids.size
    end

    # Scenario 80: the catalog's Monier-Williams gloss of 1. dharma was laid
    # cut inside the entry's leading grammatical note ("(rarely n. g. …; the
    # older form of the" — the parser stopped at the RV. citation inside
    # it). A stored gloss that opens a note it never closes is not a
    # meaning: the gloss shown is the entry's first sense after the note,
    # read from the stored body (the real record's, parsed from
    # gloss-slice.xml), so the reader answers before the shelf is re-laid.
    def test_a_gloss_cut_inside_its_leading_note_reads_the_first_sense_from_the_body
      path = File.join(Nabu::TestSupport.fixtures("mw"), "gloss-slice.xml")
      parsed = Nabu::Adapters::MwXmlParser.new.entries(File.foreach(path)).first
      shelf_entry("mw", "dharma", entry_id: "99903", language: "san", body: parsed.body,
                                  gloss: "(rarely n. g. ardharcā̂di; the older form of the")
      out = Nabu::Query::Define.new(catalog: @catalog).glosses([%w[dharma san]])
      assert_equal "that which is established or firm, steadfast decree, statute, ordinance, law",
                   out[%w[dharma san]]
      card = define("dharma", lang: "san", limit: nil).first
      assert_equal out[%w[dharma san]], card.gloss
    end

    # Two more shapes of the cut gloss, from the live shelves (verbatim):
    # BDB's note is stored capped with an ellipsis, so the body is searched
    # for the gloss without it; the TSJ definition IS the parenthesis (the
    # stored gloss lost its close), so a note with nothing after it on its
    # line is itself the gloss, closed.
    def test_a_capped_note_and_a_whole_line_note_are_mended
      mend = Nabu::Query::GlossMend
      bdb = "(perhaps at least formally justified as stem of אָב (cstr. אֲבִי), so Thes (cf. infr.), but " \
            "existence & meaning wholly dub.; as real √ BaZMG 1887, 609 ff. Ol§…"
      body = "(perhaps at least formally justified as stem of אָב (cstr. אֲבִי), so Thes (cf. infr.), but " \
             "existence & meaning wholly dub.; as real √ BaZMG 1887, 609 ff. Ol§ 123 c) be willing, consent\nmore"
      assert_equal "be willing, consent", mend.mend(bdb, body)
      assert_equal "(皆憂也。)", mend.mend("(皆憂也", "SJ_def: (皆憂也。)\nTSJ2ID: s1215b809j")
    end

    # A cut note the body cannot mend glosses nothing: the next entry speaks.
    def test_an_unmendable_cut_note_yields_to_the_next_glossed_entry
      shelf_entry("mw", "dharma", entry_id: "1", language: "san", body: "dharma", gloss: "(rarely n. g. x")
      shelf_entry("mw", "dharma", entry_id: "2", language: "san", gloss: "law, duty")
      assert_equal "law, duty", Nabu::Query::Define.new(catalog: @catalog).glosses([%w[dharma san]])[%w[dharma san]]
    end

    # Scenario 36: the lemma-search gloss of cyning was Toller's supplement
    # opening; the supplement now joins the main entry and never glosses.
    def test_a_supplement_joins_its_main_entry_and_never_glosses
      main = { language: "ang", title: "An Anglo-Saxon Dictionary (Bosworth & Toller)" }
      shelf_entry("bosworth-toller", "cyning", entry_id: "42433", gloss: "Add: , cynig (-eg)", **main)
      shelf_entry("bosworth-toller", "cyning", entry_id: "7147", gloss: "a king, ruler, emperor", **main)
      shelf_entry("wiktionary-ang", "cyning", entry_id: "cyning:noun", gloss: "king", language: "ang")
      out = Nabu::Query::Define.new(catalog: @catalog).glosses([%w[cyning ang]])
      assert_equal "a king, ruler, emperor", out[%w[cyning ang]]
      results = define("cyning", lang: "ang", limit: nil)
      assert_equal ["urn:nabu:dict:bosworth-toller:7147", "urn:nabu:dict:wiktionary-ang:cyning:noun"],
                   results.map(&:urn)
      assert_equal ["urn:nabu:dict:bosworth-toller:42433"], results.first.supplements.map(&:urn)
    end
  end
end
