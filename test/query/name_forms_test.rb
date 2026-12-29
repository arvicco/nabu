# frozen_string_literal: true

require "test_helper"
require "json"

module Query
  # Nabu::Query::NameForms — every passage that names a person across the
  # name's forms: the lemma layer where a text is lemmatized, the listed
  # folded forms where it is not, the marked names handed in — unioned and
  # counted exactly through the catalog's visibility rule.
  class NameFormsTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @perseus = source("perseus-greek")
      @glaux = source("glaux")
      @private = source("private", license_class: "research_private")
      @sequence = 0
      @herodotus = document(@perseus, "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2")
      @lemmatized = document(@glaux, "urn:nabu:glaux:0016-001")
      # Unlemmatized Greek: found only by listed forms.
      @nominative = passage(@herodotus, "Κροῖσος ἦν Λυδὸς μὲν γένος")
      @genitive = passage(@herodotus, "πρὸ δὲ τῆς Κροίσου ἀρχῆς")
      @dative = passage(@herodotus, "ταῦτα Κροίσῳ ἔδοξε")
      @epic = passage(@herodotus, "Κροίσοιο δόμοισιν") # a form no lemma layer attests
      @other = passage(@herodotus, "Κῦρος δὲ ἐστρατεύετο")
      @gone = passage(@herodotus, "Κροῖσον εἶδε", withdrawn: true)
      # Lemmatized Greek: found by lemma whatever the form.
      @accusative = passage(@lemmatized, "Κροῖσον δὲ ἐπαίνεε", lemmas: [%w[Κροῖσος Κροῖσον]])
      @vocative = passage(@lemmatized, "ὦ Κροῖσε", lemmas: [%w[Κροῖσος Κροῖσε]])
      @dative_glaux = passage(@lemmatized, "Κροίσῳ ἔδωκε", lemmas: [%w[Κροῖσος Κροίσῳ]])
      @genitive_glaux = passage(@lemmatized, "τῆς Κροίσου ἀρχῆς", lemmas: [%w[Κροῖσος Κροίσου]])
      @withheld = passage(document(@private, "urn:x:private"), "Κροῖσος βασιλεύς")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      @query = Nabu::Query::NameForms.new(catalog: @catalog, fulltext: @fulltext)
    end

    def teardown
      @fulltext.disconnect
    end

    def source(slug, license_class: "attribution")
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "T", license_class: license_class)
    end

    def document(source, urn)
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: "Histories", language: "grc",
                                   content_sha256: urn, revision: 1)
    end

    def passage(document, text, lemmas: [], withdrawn: false)
      @sequence += 1
      tokens = lemmas.map { |lemma, form| { "lemma" => lemma, "form" => form } }
      Nabu::Store::Passage.create(
        document_id: document.id, urn: "#{document.urn}:#{@sequence}", sequence: @sequence, language: "grc",
        text: text, text_normalized: Nabu::Normalize.search_form(text, language: "grc"),
        annotations_json: JSON.generate("tokens" => tokens), content_sha_raw: "x", revision: 1,
        withdrawn: withdrawn
      )
    end

    def test_lemma_layer_and_listed_forms_answer_together_with_an_exact_count
      result = @query.run("Κροῖσος")
      urns = result.hits.map(&:urn)

      assert_includes urns, @vocative.urn, "the lemma layer finds a form no text query listed"
      assert_includes urns, @genitive.urn, "the unlemmatized edition is found by an attested form"
      assert_includes urns, @dative.urn, "the dative the lemma layer attests is searched in plain text too"
      refute_includes urns, @epic.urn, "a form no lemma layer attests is not found (the stated limit)"
      refute_includes urns, @other.urn
      refute_includes urns, @gone.urn, "withdrawn passages never count"
      assert_equal 8, result.total, "4 lemmatized + 3 Herodotus + the private one, each once"
      assert_equal 4, result.lemma_passages
      assert_equal 1, result.lemma_sources
    end

    # With the index slices recorded current, a passage the form lane
    # matched is taken as live without its row; the card is the one the
    # rows give — a withdrawn document, a source behind its index (a
    # passage withdrawn since), an edition the visibility rules read by urn
    # and the source filter included.
    def test_indexed_passages_of_current_sources_give_the_rows_the_rows_give
      Nabu::Store::SourceAggregates.set_counts!(@catalog, @catalog[:sources].select_map(:id).to_h { |id| [id, [1, 1]] })
      Nabu::Store::SourceAggregates.index_rebuilt!(@catalog)
      later = source("later")
      gone = document(later, "urn:x:later:gone")
      passage(gone, "Κροῖσος ἀπέθανε")
      behind = document(later, "urn:x:later:behind")
      stale = passage(behind, "Κροῖσος ἔτι")
      retired = document(@glaux, "urn:cts:greekLit:tlg0016.tlg001.old")
      passage(retired, "Κροῖσος ὁ παλαιός")
      @fulltext.disconnect
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      Nabu::Store::SourceAggregates.index_rebuilt!(@catalog)
      @catalog[:documents].where(id: gone.id).update(withdrawn: true)
      @catalog[:documents].where(id: retired.id).update(retired_upstream: true)
      stale.update(withdrawn: true)
      Nabu::Store::SourceAggregates.mark_behind!(@catalog, later.id)

      quick = Nabu::Query::NameForms.new(catalog: @catalog, fulltext: @fulltext)
      read = Nabu::Query::NameForms.new(catalog: @catalog, fulltext: @fulltext, indexed_live: false)
      [nil, "perseus-greek", "later"].each do |slug|
        assert_equal read.run("Κροῖσος", source: slug, limit: 50), quick.run("Κροῖσος", source: slug, limit: 50)
      end
      ids = @catalog[:passages].select_map(:id)
      taken, left = quick.send(:indexed_rows, ids, Set.new(ids), nil)
      assert_operator taken.size, :>=, 5, "the current sources' passages are taken without their rows"
      assert_includes left, stale.id
      urns = quick.run("Κροῖσος", limit: 50).hits.map(&:urn)
      refute_includes urns, stale.urn
      assert_equal 9, urns.size, "8 as before and the retired edition, which has no successor"
    end

    # With workers and the index on disk, the form lane is read in a
    # forked process while the marked lane is read here: the same card.
    def test_the_form_lane_read_beside_the_marked_lane_gives_the_same_card
      dir = Dir.mktmpdir("nabu-name-forms-lanes")
      fulltext = Nabu::Store.connect_fulltext(File.join(dir, "fulltext.sqlite3"))
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: fulltext)
      marked = ->(_terms) { [@genitive.id, @other.id] }
      one = Nabu::Query::NameForms.new(catalog: @catalog, fulltext: fulltext).run("Κροῖσος", marked: marked)
      forked = Nabu::Query::NameForms.new(catalog: @catalog, fulltext: fulltext, snippet_workers: 3)
                                     .run("Κροῖσος", marked: marked)
      assert_equal one, forked
      assert_equal 9, forked.total
    ensure
      fulltext&.disconnect
      FileUtils.rm_rf(dir) if dir
    end

    def test_forms_list_the_asked_form_then_the_attested_ones
      forms = @query.run("Κροῖσος").forms

      assert_includes forms, "κροισοσ"
      assert_includes forms.first(2), "κροισοσ", "the asked form (its fold variants) leads"
      assert_includes forms, "κροισου"
      assert_includes forms, "κροισε"
      assert_includes forms, "κροισω"
    end

    def test_a_passage_in_two_lanes_counts_once_and_names_both
      asked = nil
      result = @query.run("Κροῖσος", marked: lambda { |terms|
        asked = terms
        [@genitive.id]
      })
      assert_includes asked, "κροισου", "the marked lane is asked every listed form, not only the name"
      hit = result.hits.find { |h| h.urn == @genitive.urn }

      assert_equal %i[marked form], hit.lanes
      assert_equal 8, result.total
      assert_equal 1, result.marked_passages
    end

    def test_excluded_licence_classes_are_withheld_and_counted_apart
      result = @query.run("Κροῖσος", exclude_licenses: %w[research_private])

      assert_equal 7, result.total
      assert_equal 1, result.withheld
      refute_includes result.hits.map(&:urn), @withheld.urn
    end

    def test_source_filter_and_document_tally
      result = @query.run("Κροῖσος", source: "perseus-greek")

      assert_equal 3, result.total
      assert_equal([["urn:cts:greekLit:tlg0016.tlg001.perseus-grc2", 3]],
                   result.documents.map { |d| [d.urn, d.passages] })
    end

    def test_also_unions_another_form_of_the_name
      plain = @query.run("Κροῖσος").total
      result = @query.run(%w[Κροῖσος Κροίσοιο])

      assert_equal plain + 1, result.total
      assert_includes result.hits.map(&:urn), @epic.urn
    end

    def test_the_snippet_centres_on_the_name_in_the_stored_glyphs
      hit = @query.run("Κροῖσος").hits.find { |h| h.urn == @genitive.urn }

      assert_includes hit.text, "Κροίσου"
    end

    # A name in thousands of passages: the snippet folds each distinct word
    # once per run, not once per occurrence ("τῆς" opens two hits here).
    def test_the_snippet_folds_each_distinct_word_once
      folded = Hash.new(0)
      original = Nabu::Normalize.method(:search_form)
      Nabu::Normalize.singleton_class.send(:define_method, :search_form) do |text, **options|
        folded[text] += 1
        original.call(text, **options)
      end
      begin
        @query.run("Κροῖσος")
      ensure
        Nabu::Normalize.singleton_class.send(:define_method, :search_form, original)
      end

      assert_operator folded["τῆς"], :<=, 1
    end

    # Without the precompiled form table (an older fulltext file), the
    # attested forms are read off the name's own lemma rows — same answer.
    def test_forms_fall_back_to_the_lemma_rows_without_the_form_table
      expected = @query.run("Κροῖσος")
      @fulltext.drop_table(Nabu::Store::LemmaForms::TABLE)
      fallback = @query.run("Κροῖσος")

      assert_equal expected.forms.sort, fallback.forms.sort
      assert_equal expected.total, fallback.total
    end

    def test_askable_names_are_wordlike
      assert Nabu::Query::NameForms.askable?("Κροῖσος")
      assert Nabu::Query::NameForms.askable?("macarius of egypt")
      refute Nabu::Query::NameForms.askable?("tgn,7002681")
      refute Nabu::Query::NameForms.askable?("pers:12")
      refute Nabu::Query::NameForms.askable?("ab")
    end

    # With the copies built (Store::SourceWords), the tally counts each
    # text once: GLAUx's Herodotus filed as a copy of Perseus' leaves its
    # passages out of the once-count and of the document list; the exact
    # total stays. Not built, or a source named: nothing is folded.
    def test_copies_of_a_text_held_elsewhere_fold_in_the_tally
      refute_predicate @query.run("Κροῖσος"), :folded?
      copies_built!(@glaux, of: @perseus)
      result = @query.run("Κροῖσος")
      assert_predicate result, :folded?
      assert_equal [8, 4, 2], [result.total, result.once, result.documents_once]
      refute_includes result.documents.map(&:source), "glaux"
      refute_predicate @query.run("Κροῖσος", source: "glaux"), :folded?
    end

    # Where the copies chain — Perseus' Herodotus a copy of GLAUx's (the
    # work registry's fullest edition), GLAUx's sentences copies of
    # PROIEL's by the same-sentence link — the documents table still names
    # the text once, under the edition a reader can cite by its CTS urn,
    # with that edition's own passages; the treebanks holding the same text
    # are counted as its other documents, not listed as texts of their own.
    def test_a_chain_of_copies_is_listed_once_under_the_citable_edition
      proiel = source("proiel")
      treebank = document(proiel, "urn:nabu:proiel:hdt")
      linked = passage(treebank, "ὦ Κροῖσε")
      passage(treebank, "Κροῖσος ἦν βασιλεύς")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      work = @catalog[:works].insert(key: "cts:tlg0016.tlg001", title: "Historiae", language: "grc",
                                     identifiers: "[]", names: "", documents: 2)
      [@herodotus, @lemmatized].each do |doc|
        @catalog[:work_documents].insert(work_id: work, document_id: doc.id, role: "edition", basis: "cts")
      end
      [[@vocative, @glaux, false], [linked, proiel, true]].each do |row, holder, counted|
        @catalog[:same_sentence_links].insert(passage_id: row.id, source_id: holder.id, language: "grc",
                                              group_key: "k1", words: 2, gold_lemmas: 0, linked: true,
                                              counted: counted)
      end
      copies_built!(@perseus, of: @glaux)
      @catalog[:word_copy_runs].insert(lo: @vocative.id, hi: @vocative.id, source_id: @glaux.id,
                                       primary_source_id: proiel.id, language: "grc", passages: 1, words: 2)

      result = @query.run("Κροῖσος")
      assert_equal [10, 6], [result.total, result.once], "the exact total stays; the copies leave the once-count"
      assert_equal 2, result.texts_total, "Herodotus and the private text"
      first = result.documents.first
      assert_equal ["urn:cts:greekLit:tlg0016.tlg001.perseus-grc2", 3, 2],
                   [first.urn, first.passages, first.others],
                   "the citable edition with its own passages; GLAUx and PROIEL hold the same text"
      assert_equal ["urn:cts:greekLit:tlg0016.tlg001.perseus-grc2", "urn:x:private"], result.documents.map(&:urn)
    end

    # A Perseus-family edition with no higher edition of its work held is
    # counted off the index like any other document; a lower edition with
    # a higher one beside it is read by urn, and the passage the higher
    # edition holds at the same citation leaves the count. The card is the
    # one the rows give.
    def test_only_an_edition_with_a_higher_one_held_is_read_by_urn
      latin = Nabu::Store::Source.create(slug: "perseus-latin", name: "perseus-latin",
                                         adapter_class: "Nabu::Adapters::PerseusLatin", license_class: "attribution")
      lower = document(latin, "urn:cts:latinLit:phi0448.phi001.perseus-lat1")
      higher = document(latin, "urn:cts:latinLit:phi0448.phi001.perseus-lat2")
      alone = document(latin, "urn:cts:latinLit:phi0448.phi002.perseus-lat2")
      cited = ->(doc, citation, text) { edition_passage(doc, citation, text) }
      copied = cited.call(lower, "1.1", "Κροῖσος in libro primo")
      kept = cited.call(lower, "9.1", "Κροῖσος in libro nono")
      cited.call(higher, "1.1", "Κροῖσος in libro primo")
      solo = cited.call(alone, "1.1", "Κροῖσος solus")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      Nabu::Store::SourceAggregates.set_counts!(@catalog, @catalog[:sources].select_map(:id).to_h { |id| [id, [1, 1]] })
      Nabu::Store::SourceAggregates.index_rebuilt!(@catalog)

      quick = Nabu::Query::NameForms.new(catalog: @catalog, fulltext: @fulltext)
      read = Nabu::Query::NameForms.new(catalog: @catalog, fulltext: @fulltext, indexed_live: false)
      [nil, "perseus-latin"].each do |slug|
        assert_equal read.run("Κροῖσος", source: slug, limit: 50), quick.run("Κροῖσος", source: slug, limit: 50)
      end
      urns = quick.run("Κροῖσος", source: "perseus-latin", limit: 50).hits.map(&:urn)
      refute_includes urns, copied.urn, "the higher edition holds the same citation"
      assert_includes urns, kept.urn
      ids = [copied.id, kept.id, solo.id]
      taken, left = quick.send(:indexed_rows, ids, Set.new(ids), nil)
      assert_equal [solo.id], taken.map { |row| row[:id] }, "the edition with no higher one is not read"
      assert_equal [copied.id, kept.id], left
    end

    private

    def edition_passage(document, citation, text)
      @sequence += 1
      Nabu::Store::Passage.create(
        document_id: document.id, urn: "#{document.urn}:#{citation}", sequence: @sequence, language: "grc",
        text: text, text_normalized: Nabu::Normalize.search_form(text, language: "grc"),
        annotations_json: "{}", content_sha_raw: "x", revision: 1
      )
    end

    # The tables Store::SourceWords writes, filled by hand: every passage
    # of +copy+'s source a copy of +of+, each source stamped current.
    def copies_built!(copy, of:)
      counts = @catalog[:sources].select_map(:id).to_h { |id| [id, [1, 1]] }
      Nabu::Store::SourceAggregates.set_counts!(@catalog, counts)
      Nabu::Store::SourceAggregates.index_rebuilt!(@catalog)
      @catalog[:source_aggregates].select_map(%i[source_id last_index_refresh_at fts_member_count])
                                  .each do |id, at, members|
        @catalog[:source_word_stamps].insert(source_id: id, refreshed_at: at.to_s, members: members, high_water: 99)
      end
      ids = @catalog[:passages].where(document_id: @catalog[:documents].where(source_id: copy.id).select(:id))
                               .order(:id).select_map(:id)
      @catalog[:word_copy_runs].insert(lo: ids.first, hi: ids.last, source_id: copy.id, primary_source_id: of.id,
                                       language: "grc", passages: ids.size, words: 10)
    end
  end
end
