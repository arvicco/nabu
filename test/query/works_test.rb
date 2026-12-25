# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Query
  # The read side of the work registry (Store::WorkRegistry): `nabu align`
  # resolving any registered work by title or identifier plus a citation,
  # search hits grouped one per work and citation, and the show footer
  # naming a document's work and its other holdings. The Iliad rows are
  # real catalogue rows (2026-12-13): Perseus' Greek and English (CTS line
  # and card urns), the CLLG Thesaurus edition, GLAUx (sentence urns, the
  # line on the first token) and Diorisis (sentence urns, the line in
  # "location").
  class WorksTest < Minitest::Test
    include StoreTestDB

    PERSEUS = "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2"
    ENGLISH = "urn:cts:greekLit:tlg0012.tlg001.perseus-eng4"
    CLLG = "urn:cts:greekLit:tlg0012.tlg001.cllg-grc1"
    GLAUX = "urn:nabu:glaux:0012-001"
    DIORISIS = "urn:nabu:diorisis:0012:001"
    LINE1 = "μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος"
    SENTENCE1 = "μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος οὐλομένην, ἣ μυρί’ Ἀχαιοῖς ἄλγε’ ἔθηκε,"
    CARD1 = "Sing, O goddess, the anger [ mênis] of Achilles son of Peleus, " \
            "that brought countless ills upon the Achaeans."

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @sources = {}
      seed_iliad
      Nabu::Store::WorkRegistry.rebuild!(catalog: @catalog,
                                         declared: Nabu::Store::WorkRegistry::Declared.new(holders: []))
    end

    def teardown
      @fulltext.disconnect
    end

    # -- rig -----------------------------------------------------------------

    def source(slug, license_class: "open")
      @sources[slug] ||= Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter",
                                                    license_class: license_class)
    end

    def document(slug, urn, language:, title:, metadata: {})
      Nabu::Store::Document.create(source_id: source(slug).id, urn: urn, title: title, language: language,
                                   content_sha256: "x", revision: 1, metadata_json: JSON.generate(metadata))
    end

    def passage(doc, tail, text, sequence:, annotations: {})
      @catalog[:passages].insert(document_id: doc.id, urn: "#{doc.urn}:#{tail}", sequence: sequence,
                                 language: doc.language, text: text, text_normalized: text,
                                 content_sha_raw: "x", revision: 1, withdrawn: false,
                                 annotations_json: JSON.generate(annotations))
    end

    def seed_iliad
      perseus = document("perseus-greek", PERSEUS, language: "grc", title: "Iliad")
      passage(perseus, "1.1", LINE1, sequence: 0)
      passage(perseus, "1.2", "οὐλομένην, ἣ μυρίʼ Ἀχαιοῖς ἄλγεʼ ἔθηκε,", sequence: 1)
      english = document("perseus-greek", ENGLISH, language: "eng", title: "Iliad")
      passage(english, "1.1", CARD1, sequence: 0)
      passage(english, "1.40", "or burned for you thigh-bones in fat of bulls or goats", sequence: 1)
      cllg = document("cllg-freed", CLLG, language: "grc", title: "Ilias")
      passage(cllg, "1.1", "Μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος", sequence: 0)
      glaux = document("glaux", GLAUX, language: "grc", title: "Homerus — Ilias")
      passage(glaux, "411", SENTENCE1, sequence: 0,
                                       annotations: { "tokens" => [{ "form" => "μῆνιν", "line" => "1.1" }] })
      passage(glaux, "412", "τίς τ’ ἄρ σφωε θεῶν ἔριδι ξυνέηκε μάχεσθαι;",
              sequence: 1, annotations: { "tokens" => [{ "form" => "τίς", "line" => "1.8" }] })
      diorisis = document("diorisis", DIORISIS, language: "grc", title: "Homer — Iliad",
                                                metadata: { "tlg_author" => "0012", "tlg_id" => "001" })
      passage(diorisis, "1", SENTENCE1, sequence: 0, annotations: { "location" => "1.1" })
      passage(diorisis, "2", "τίς τ' ἄρ σφωε θεῶν ἔριδι ξυνέηκε μάχεσθαι;", sequence: 1,
                                                                            annotations: { "location" => "1.8" })
    end

    def empty_registry
      Dir.mktmpdir do |dir|
        path = File.join(dir, "alignments.yml")
        File.write(path, "{}\n")
        return Nabu::AlignmentRegistry.load(path)
      end
    end

    def align(ref, work: nil)
      Nabu::Query::Align.new(catalog: @catalog, fulltext: @fulltext, registry: empty_registry).run(ref, work: work)
    end

    def column(result, urn)
      result.witnesses.find { |witness| witness.document_urn == urn }
    end

    # -- align ---------------------------------------------------------------

    def test_align_resolves_a_work_by_title_and_renders_every_holding_at_the_citation
      result = align("Iliad 1.1")

      assert_equal "cts:tlg0012.tlg001", result.work
      assert_equal "Iliad 1.1", result.ref
      assert_equal [LINE1], column(result, PERSEUS).sentences.map(&:text)
      assert_equal [SENTENCE1], column(result, GLAUX).sentences.map(&:text)
      assert_equal [SENTENCE1], column(result, DIORISIS).sentences.map(&:text)
      assert_equal [CARD1], column(result, ENGLISH).sentences.map(&:text)
      assert_equal %i[ok], result.witnesses.map(&:status).uniq
    end

    def test_align_names_the_role_of_each_holding_and_lists_editions_before_translations
      result = align("Iliad 1.1")

      labels = result.witnesses.map(&:label)
      assert_equal "perseus-greek (translation)", labels.last
      assert_includes labels, "glaux (edition)"
    end

    def test_any_title_or_identifier_of_the_work_resolves_it
      %w[Ilias tlg0012.tlg001 cts:tlg0012.tlg001].each do |name|
        assert_equal "cts:tlg0012.tlg001", align("#{name} 1.1").work, name
      end
      assert_equal "cts:tlg0012.tlg001", align("1.1", work: "tlg0012.tlg001").work
    end

    def test_a_card_grain_translation_answers_from_the_card_that_covers_the_line
      english = column(align("Iliad 1.5"), ENGLISH)

      assert_equal :ok, english.status
      assert_equal ["#{ENGLISH}:1.1"], english.sentences.map(&:urn)
      assert_equal ["Iliad 1.1 ff."], english.sentences.first.refs
    end

    def test_a_sentence_grain_edition_answers_from_the_sentence_that_starts_before_the_line
      glaux = column(align("Iliad 1.3"), GLAUX)

      assert_equal ["#{GLAUX}:411"], glaux.sentences.map(&:urn)
    end

    def test_a_holding_that_lacks_the_line_is_not_attested
      result = align("Iliad 1.8")

      assert_equal :no_match, column(result, CLLG).status
      assert_equal ["#{DIORISIS}:2"], column(result, DIORISIS).sentences.map(&:urn)
    end

    # The Primary Chronicle collation labels a line that straddles two of
    # the base edition's lines "11.13/14": the slash is part of the citation.
    def test_a_citation_with_a_slash_names_the_passage_cited_so
      passage(Nabu::Store::Document.first(urn: PERSEUS), "1.3/4", "πολλὰς δ’ ἰφθίμους ψυχὰς", sequence: 2)
      result = align("Iliad 1.3/4")

      assert_equal "Iliad 1.3/4", result.ref
      assert_equal ["#{PERSEUS}:1.3/4"], column(result, PERSEUS).sentences.map(&:urn)
    end

    def test_a_passage_urn_pivots_into_its_work_at_its_citation
      result = align("#{DIORISIS}:2")

      assert_equal "Iliad 1.8", result.ref
    end

    def test_a_name_no_work_carries_keeps_the_registry_error
      error = assert_raises(Nabu::Query::Align::Error) { align("Odyssey 1.1") }
      assert_match(/no alignment works registered|not attested/, error.message)
    end

    # Scenario 86: a passage urn the catalog does not hold is refused as
    # what it is — no such passage — naming the document it would belong
    # to, never as an unsupported citation range or an unregistered work.
    def test_a_passage_urn_the_catalog_lacks_is_no_such_passage
      error = assert_raises(Nabu::Query::Align::Error) { align("#{PERSEUS}:999.1") }
      assert_match(/no such passage/i, error.message)
      assert_includes error.message, PERSEUS
      assert_includes error.message, "2 passages"
      refute_match(/citation range|registered work/, error.message)
    end

    def test_a_urn_no_document_carries_is_no_such_passage_either
      error = assert_raises(Nabu::Query::Align::Error) { align("urn:nabu:nowhere:x:1.1") }
      assert_match(/no such passage/i, error.message)
    end

    def test_a_document_urn_asks_for_one_of_its_passages
      error = assert_raises(Nabu::Query::Align::Error) { align(PERSEUS) }
      assert_match(/is a document, not a passage/, error.message)
      assert_includes error.message, "#{PERSEUS}:1.1"
    end

    # A hyphenated citation that is no range of two citations is a passage
    # the work does not have; a true range keeps its own refusal.
    def test_a_malformed_hyphenated_citation_is_no_such_passage
      error = assert_raises(Nabu::Query::Align::Error) { align("999-", work: "Iliad") }
      assert_match(/no such passage/i, error.message)
      refute_match(/citation range/, error.message)
      range = assert_raises(Nabu::Query::Align::Error) { align("1.1-1.2", work: "Iliad") }
      assert_match(/citation range over a held work is not supported/, range.message)
    end

    # A citation that itself carries a hyphen and is held aligns as one ref.
    def test_a_held_hyphenated_citation_aligns_as_one_passage
      passage(Nabu::Store::Document.first(urn: PERSEUS), "1.5-6", "οἰωνοῖσί τε πᾶσι", sequence: 2)
      result = align("#{PERSEUS}:1.5-6")
      assert_equal ["#{PERSEUS}:1.5-6"], column(result, PERSEUS).sentences.map(&:urn)
    end

    # -- search grouping -----------------------------------------------------

    def hit(urn)
      Nabu::Query::Search::Result.new(urn: urn, language: "grc", text: "", snippet: "", document_title: nil,
                                      license_class: "open")
    end

    def test_search_hits_group_one_per_work_and_citation
      hits = [hit("#{PERSEUS}:1.1"), hit("#{CLLG}:1.1"), hit("#{DIORISIS}:1"), hit("#{PERSEUS}:1.2"),
              hit("urn:nabu:other:1")]
      groups = Nabu::Query::PassageCopies.new(catalog: @catalog).group(hits)

      assert_equal(["#{PERSEUS}:1.1", "#{PERSEUS}:1.2", "urn:nabu:other:1"], groups.map { |group| group.hit.urn })
      first = groups.first
      assert_equal "Iliad", first.title
      assert_equal "1.1", first.citation
      assert_equal ["#{CLLG}:1.1", "#{DIORISIS}:1"], first.others.map(&:urn)
      assert_empty groups.last.others
    end

    # -- show ----------------------------------------------------------------

    def test_a_document_names_its_work_and_the_other_holdings
      membership = Nabu::Query::Works.new(catalog: @catalog).memberships(PERSEUS).first

      assert_equal "Iliad", membership.title
      assert_equal "edition", membership.role
      assert_equal 4, membership.others.size
      assert_includes membership.others.map { |other| [other.urn, other.source_slug, other.role] },
                      [ENGLISH, "perseus-greek", "translation"]
    end

    def test_a_document_in_no_work_has_no_membership
      assert_empty Nabu::Query::Works.new(catalog: @catalog).memberships("urn:nabu:nowhere:1")
    end
  end
end
