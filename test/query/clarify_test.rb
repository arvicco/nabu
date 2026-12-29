# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::Clarify — the reference normalizer behind nabu_clarify:
  # partial/misspelled work-or-passage input → is_ref, a resolved urn when
  # the input parses UNIQUELY, the citation structure one level deeper, and
  # typed CANDIDATES — never a silent guess. Rig: fresh in-memory catalog +
  # fulltext, the real Indexer (which derives the clarify lane).
  class ClarifyTest < Minitest::Test
    include StoreTestDB

    ILIAD = "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2"
    ILIAD_ENG = "urn:cts:greekLit:tlg0012.tlg001.perseus-eng4"
    ODYSSEY = "urn:cts:greekLit:tlg0012.tlg002.perseus-grc2"
    ETRUSCAN = "urn:nabu:open-etruscan:li-1.1"
    AENEID = "urn:cts:latinLit:phi0690.phi003.perseus-lat2"
    METAMORPHOSES = "urn:cts:latinLit:phi0959.phi006.perseus-lat2"

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @perseus = Nabu::Store::Source.create(slug: "perseus", name: "Perseus Digital Library",
                                            adapter_class: "TestAdapter", license_class: "open")
      @private = Nabu::Store::Source.create(slug: "adhoc", name: "Ad hoc", adapter_class: "TestAdapter",
                                            license_class: "research_private")
      seed
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def teardown
      @fulltext.disconnect
    end

    def document(urn, title:, citations:, source: @perseus, language: "grc")
      doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: title, language: language,
                                         content_sha256: "x", revision: 1)
      citations.each_with_index do |citation, i|
        Nabu::Store::Passage.create(document_id: doc.id, urn: "#{urn}:#{citation}", sequence: i,
                                    language: language, text: "t", text_normalized: "t",
                                    annotations_json: "{}", content_sha_raw: "x", revision: 1)
      end
      doc
    end

    def seed
      document(ILIAD, title: "Iliad", citations: %w[1.1 1.2 1.3 2.1])
      document(ILIAD_ENG, title: "Iliad", citations: %w[1.1 1.2], language: "eng")
      document(ODYSSEY, title: "Ὀδύσσεια", citations: %w[1.1 1.2])
      document("urn:nabu:adhoc:iliad-notes", title: "Iliad notebook", citations: %w[1], source: @private)
      shelf = @catalog[:dictionaries].insert(source_id: @perseus.id, slug: "lsj", title: "LSJ", language: "grc")
      @catalog[:dictionary_entries].insert(dictionary_id: shelf, urn: "urn:nabu:dict:lsj:menis",
                                           entry_id: "menis", key_raw: "μῆνις", headword: "μῆνις",
                                           headword_folded: "μηνισ", body: "wrath", content_sha256: "x")
      @catalog[:place_index].insert(gazetteer: "pleiades", place_id: "462281", title: "Lilybaeum",
                                    place_types_json: "[]", time_periods_json: "[]", position: 0)
    end

    def clarify(input, **)
      Nabu::Query::Clarify.new(catalog: @catalog, fulltext: @fulltext).run(input, **)
    end

    # -- urn input ---------------------------------------------------------

    def test_an_exact_passage_urn_resolves_with_its_document_structure
      result = clarify("#{ILIAD}:1.2")
      assert result.is_ref
      assert_equal "#{ILIAD}:1.2", result.resolved_urn
      assert_equal %w[passage Iliad], [result.ref.kind, result.ref.title]
      structure = result.structure
      assert_equal [ILIAD, 4, "1.1", "2.1", 2, "1.2"],
                   [structure.document_urn, structure.passages, structure.first_citation,
                    structure.last_citation, structure.depth, structure.citation]
      assert_equal "#{ILIAD}:1.1-1.2", structure.range_example
    end

    def test_a_document_urn_resolves_and_teaches_the_deeper_citation
      result = clarify(ILIAD)
      assert result.is_ref
      assert_equal ILIAD, result.resolved_urn
      assert_equal "document", result.ref.kind
      assert_equal "#{ILIAD}:1.1", result.structure.example
      assert_nil result.structure.citation
    end

    def test_a_citation_prefix_resolves_for_term_less_browsing
      result = clarify("#{ILIAD}:1")
      assert result.is_ref
      assert_equal ["citation_prefix", "#{ILIAD}:1"], [result.ref.kind, result.resolved_urn]
    end

    def test_a_partial_urn_is_not_a_ref_and_completes_to_documents
      result = clarify("urn:cts:greekLit:tlg0012.tlg00")
      refute result.is_ref
      assert_nil result.resolved_urn
      assert_equal [ILIAD_ENG, ILIAD, ODYSSEY].sort, result.completions.map(&:key).sort
      assert(result.completions.all? { |c| c.type == "document" })
    end

    # -- name input ----------------------------------------------------------

    def test_a_title_prefix_completes_to_typed_candidates
      result = clarify("Ilia")
      refute result.is_ref, "a prefix is not a reference"
      keys = result.completions.map(&:key)
      assert_includes keys, ILIAD
      assert_includes keys, ILIAD_ENG
      iliad = result.completions.find { |c| c.key == ILIAD }
      assert_equal ["Iliad", "document", true], [iliad.title, iliad.type, iliad.is_primary]
    end

    def test_an_exact_shared_title_is_a_ref_but_ambiguous_never_a_guess
      result = clarify("iliad")
      assert result.is_ref
      assert_nil result.resolved_urn, "two editions share the title — candidates, never a silent pick"
      assert_equal [ILIAD, ILIAD_ENG].sort,
                   result.completions.select { |c| c.match == "exact" }.map(&:key).sort
    end

    def test_title_plus_citation_resolves_uniquely_or_lists_candidates
      unique = clarify("Iliad 2.1")
      assert unique.is_ref
      assert_equal "#{ILIAD}:2.1", unique.resolved_urn, "only the Greek edition holds 2.1"

      ambiguous = clarify("Iliad 1.1")
      assert ambiguous.is_ref
      assert_nil ambiguous.resolved_urn
      assert_equal ["#{ILIAD}:1.1", "#{ILIAD_ENG}:1.1"].sort,
                   ambiguous.completions.filter_map(&:ref_urn).sort
    end

    # A KTU citation names tablet, column (roman) and line: "KTU 1.4 IV 41"
    # is line 41 of column IV of KTU 1.4 — never KTU 1.41 or 1.141.
    def seed_ktu
      cuc = Nabu::Store::Source.create(slug: "cuc", name: "Copenhagen Ugarit Corpus", adapter_class: "TestAdapter",
                                       license_class: "nc")
      document("urn:nabu:cuc:ktu-1.4", title: "KTU 1.4", citations: %w[I.2 IV.27 IV.41], source: cuc,
                                       language: "uga")
      document("urn:nabu:cuc:ktu-1.41", title: "KTU 1.41", citations: %w[I.4 I.41], source: cuc, language: "uga")
      document("urn:nabu:cuc:ktu-1.141", title: "KTU 1.141", citations: %w[I.1], source: cuc, language: "uga")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def test_a_ktu_citation_with_a_roman_column_resolves_to_its_line
      seed_ktu
      ["KTU 1.4 IV 41", "KTU 1.4 iv 41", "KTU 1.4 IV.41", "KTU 1.4:IV:41", "ktu 1.4 IV:41"].each do |input|
        result = clarify(input)
        assert result.is_ref, input
        assert_equal "urn:nabu:cuc:ktu-1.4:IV.41", result.resolved_urn, input
        assert_equal "urn:nabu:cuc:ktu-1.4:IV.41", result.completions.first.ref_urn, input
      end
    end

    def test_a_ktu_citation_whose_line_is_not_held_resolves_to_nothing
      seed_ktu
      result = clarify("KTU 1.4 IV 99")
      assert_nil result.resolved_urn
      refute_includes result.completions.filter_map(&:ref_urn), "urn:nabu:cuc:ktu-1.41:I.41"
    end

    def test_diacritics_are_optional_both_ways
      result = clarify("odysseia")
      refute_includes result.completions.map(&:key), ODYSSEY, "a transliteration is not a fold"
      greek = clarify("οδυσσεια")
      assert_includes greek.completions.map(&:key), ODYSSEY, "unaccented Greek finds Ὀδύσσεια"
    end

    # The Vulgate titles its gospel "Matthæus"; a typist writes "Matthaeus".
    # The ligature folds on BOTH sides (index + query), so either spelling
    # resolves the same passage, and the ligature input keeps resolving.
    def test_the_ae_ligature_folds_both_ways
      document("urn:nabu:vulgate:mat", title: "Matthæus", citations: %w[1.22 1.23], language: "lat")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)

      %w[Matthaeus Matthæus MATTHÆUS].each do |title|
        result = clarify("#{title} 1.23")
        assert_equal "urn:nabu:vulgate:mat:1.23", result.resolved_urn, "#{title} 1.23"
      end
      assert_equal "exact", clarify("Matthaeus").completions.first.match
    end

    def test_a_misspelling_reaches_the_title_through_the_trigram_lane
      result = clarify("Illiad")
      iliad = result.completions.find { |c| c.key == ILIAD }
      refute_nil iliad, "the trigram lane recovers the doubled-l typo"
      assert_equal "fuzzy", iliad.match
      refute result.is_ref, "a fuzzy match is a candidate, never a resolution"
    end

    # A misspelled title plus a citation: the title part reaches the work
    # through the fuzzy lane and the citation resolves inside it — ranked
    # above the whole string's fuzzy resemblance to an unrelated short
    # label (the Etruscan inscription "Li 1.1"), never a resolution.
    def test_a_misspelled_title_plus_citation_outranks_a_whole_string_fuzzy_label
      etruscan
      result = clarify("Illiad 1.1")
      refute result.is_ref, "a fuzzy title is a guess, never a reference"
      assert_nil result.resolved_urn
      assert_equal ["#{ILIAD}:1.1", "#{ILIAD_ENG}:1.1"].sort, result.completions.first(2).filter_map(&:ref_urn).sort
      assert_equal %w[fuzzy fuzzy], result.completions.first(2).map(&:match)
      assert_includes result.completions.drop(2).map(&:key), ETRUSCAN, "the label stays a (lower) candidate"
      assert_match(/near-title/, result.note)
    end

    def test_a_short_label_ending_in_a_citation_still_resolves_exactly
      etruscan
      result = clarify("Li 1.1")
      assert result.is_ref
      assert_equal ETRUSCAN, result.resolved_urn
      assert_equal ["exact", ETRUSCAN], [result.completions.first.match, result.completions.first.key]
    end

    def test_a_transposed_title_plus_citation_reaches_the_work
      document(AENEID, title: "Aeneid", citations: %w[1.1 1.2], language: "lat")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      result = clarify("Aenied 1.1")
      first = result.completions.first
      assert_equal [AENEID, "#{AENEID}:1.1", "fuzzy"], [first.key, first.ref_urn, first.match]
      assert_nil result.resolved_urn
    end

    # A one-transposition misspelling shares almost no trigrams with its
    # work ("aenied" holds only "aen" of "aeneid"), so a crowd of titles
    # sharing the input's OTHER trigrams fills the trigram pool and ranks
    # the work out before scoring. The transposition-neighbour probe must
    # reach it anyway, and the scorer must price a swap as ONE edit — so
    # the work outranks a same-length two-edit label ("Xenies").
    def transposition_rig
      document(AENEID, title: "Aeneid", citations: %w[1.1 1.2], language: "lat")
      document("urn:a:xenies", title: "Xenies", citations: %w[1], language: "fra")
      document(METAMORPHOSES, title: "Metamorphoses", citations: %w[1.1], language: "lat")
      crowd = Array.new(Nabu::Query::Clarify::FUZZY_POOL + 20) do |i|
        { source_id: @perseus.id, urn: "urn:nabu:crowd:#{i}", title: "Xenied ilai metamorphs #{i}",
          language: "fra", content_sha256: "x", revision: 1 }
      end
      @catalog[:documents].multi_insert(crowd)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def test_a_transposition_reaches_the_work_past_a_crowded_trigram_pool
      transposition_rig
      result = clarify("Aenied")
      first = result.completions.first
      assert_equal [AENEID, "fuzzy"], [first&.key, first&.match], result.completions.map(&:title).inspect
      refute result.is_ref, "a transposition is a misspelling guess, never a reference"

      cited = clarify("Aenied 1.1").completions.first
      assert_equal [AENEID, "#{AENEID}:1.1", "fuzzy"], [cited&.key, cited&.ref_urn, cited&.match]
      assert_nil clarify("Aenied 1.1").resolved_urn
    end

    def test_other_adjacent_transpositions_reach_their_works
      transposition_rig
      { "Aneeid" => AENEID, "AeneDi" => AENEID, "Ilaid" => ILIAD,
        "Metamorphsoes" => METAMORPHOSES }.each do |input, urn|
        assert_includes clarify(input).completions.first(2).map(&:key), urn, input
      end
      assert_equal "#{ILIAD}:2.1", clarify("Ilaid 2.1").completions.first&.ref_urn
    end

    def test_exact_and_doubled_letter_inputs_resolve_as_before_with_the_crowd
      transposition_rig
      assert_equal "#{AENEID}:1.2", clarify("Aeneid 1.2").resolved_urn
      assert_equal "exact", clarify("Aeneid").completions.first.match
      illiad = clarify("Illiad 1.1")
      assert_equal ["#{ILIAD}:1.1", "#{ILIAD_ENG}:1.1"].sort, illiad.completions.first(2).filter_map(&:ref_urn).sort
      assert_nil illiad.resolved_urn
    end

    # Token hits on a common word fill the title probe; the misspelled
    # work must still reach the citation probe through the fuzzy lane.
    def test_token_hits_do_not_crowd_the_misspelled_work_out
      meta = "urn:cts:latinLit:phi0959.phi006.perseus-lat2"
      document(meta, title: "Metamorphoses", citations: %w[1.1], language: "lat")
      12.times { |i| document("urn:nabu:eebo:s#{i}", title: "A metamorphosis sermon #{i}", citations: %w[p1]) }
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      held = clarify("Metamorphosis 1.1", limit: 20).completions.find(&:ref_urn)
      assert_equal ["#{meta}:1.1", "fuzzy"], [held&.ref_urn, held&.match]
    end

    def test_a_citation_the_near_title_lacks_adds_no_candidate
      result = clarify("Illiad 9.9")
      assert_empty result.completions.filter_map(&:ref_urn)
      refute_match(/near-title/, result.note.to_s)
    end

    def etruscan
      document(ETRUSCAN, title: "Li 1.1", citations: %w[1], language: "ett")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def test_sources_lemmas_and_places_are_typed_candidates
      assert_equal ["source", false],
                   clarify("perseus").completions.find { |c| c.key == "perseus" }.then { |c| [c.type, c.is_primary] },
                   "the slug matched as an alias"
      lemma = clarify("μηνις").completions.find { |c| c.type == "lemma" }
      assert_equal ["urn:nabu:dict:lsj:menis", "μῆνις", "LSJ"], [lemma.key, lemma.title, lemma.detail]
      place = clarify("lilyb").completions.find { |c| c.type == "place" }
      assert_equal "pleiades:462281", place.key
    end

    def test_restricted_entries_are_withheld_unless_asked
      refute_includes clarify("iliad note").completions.map(&:key), "urn:nabu:adhoc:iliad-notes"
      assert_includes clarify("iliad note", include_restricted: true).completions.map(&:key),
                      "urn:nabu:adhoc:iliad-notes"
    end

    def test_completions_are_bounded
      assert_equal 1, clarify("Ilia", limit: 1).completions.size
    end

    # -- the absent-index degrade ---------------------------------------------

    def test_without_the_lane_names_degrade_honestly_and_urns_still_resolve
      Nabu::Store::Indexer.drop_clarify!(@fulltext)
      names = clarify("Iliad")
      refute names.index_present
      assert_empty names.completions
      assert_match(/rake index:clarify/, names.note)
      urn = clarify("#{ILIAD}:1.1")
      assert_equal "#{ILIAD}:1.1", urn.resolved_urn, "urn resolution is catalog-only"
    end
  end
end
