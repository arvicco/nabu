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
  end
end
