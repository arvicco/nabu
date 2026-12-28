# frozen_string_literal: true

require "test_helper"
require "json"
require "nabu/query/cite"

module Nabu
  module Query
    # `nabu cite`: one passage or document as a citation — the source's own
    # credit and licence, the upstream pin and its retrieval date, the Nabu
    # version and the library state — in text, BibTeX and CSL-JSON. Dates
    # only, never a time of day.
    class CiteTest < Minitest::Test
      include StoreTestDB

      DOC = "urn:nabu:demo:iliad"
      PASSAGE = "urn:nabu:demo:iliad:1"

      def setup
        @catalog = store_test_db
        @ledger = ledger_test_db
        source = @catalog[:sources].insert(
          slug: "demo", name: "Demo Corpus", adapter_class: "TestAdapter", license_class: "attribution",
          license: "CC BY 4.0", upstream_url: "https://example.invalid/demo",
          credit: "Demo Project & Friends", last_ingest_identity: "git:abc"
        )
        doc = @catalog[:documents].insert(source_id: source, urn: DOC, title: "Iliad", language: "grc",
                                          content_sha256: "d0c5ha", revision: 2, withdrawn: false)
        @catalog[:passages].insert(document_id: doc, urn: PASSAGE, sequence: 0, language: "grc",
                                   text: "μῆνιν ἄειδε θεὰ", text_normalized: "μηνιν αειδε θεα",
                                   content_sha_raw: "5a55a6e", revision: 3, withdrawn: false, annotations_json: "{}")
        @ledger[:pins].insert(source_slug: "demo", repo_url: "https://example.invalid/demo",
                              last_sync_sha: "0123456789abcdef0123", fetched_at: "2026-12-01T23:30:00Z")
        Ops::LibraryState.record!(catalog: @catalog, ledger: @ledger, trigger: "rebuild",
                                  at: Time.utc(2026, 12, 2, 8))
      end

      def cite(urn) = Cite.new(catalog: @catalog, ledger: @ledger).run(urn)

      def test_a_passage_citation_carries_every_fact
        citation = cite(PASSAGE)
        assert_equal :passage, citation.grain
        assert_equal "Iliad", citation.title
        assert_equal DOC, citation.document_urn
        assert_equal "5a55a6e", citation.content_sha256
        assert_equal 3, citation.revision
        assert_equal "Demo Corpus", citation.source_name
        assert_equal "CC BY 4.0", citation.license
        assert_equal "attribution", citation.license_class
        assert_equal "Demo Project & Friends", citation.credit
        assert_equal ["0123456789abcdef0123"], citation.pins.map(&:sha)
        assert_equal Date.new(2026, 12, 1), citation.retrieved
        assert_equal :fetched, citation.pins.first.basis
        assert_equal Nabu::VERSION, citation.nabu_version
        assert_equal Ops::LibraryState.compute(catalog: @catalog, ledger: @ledger), citation.state.id
        assert_equal Date.new(2026, 12, 2), citation.state.since
      end

      def test_a_document_citation_uses_the_document_hash
        citation = cite(DOC)
        assert_equal :document, citation.grain
        assert_equal "d0c5ha", citation.content_sha256
        assert_equal 2, citation.revision
      end

      def test_a_document_licence_override_wins
        @catalog[:documents].where(urn: DOC).update(license_override: "nc")
        assert_equal "nc", cite(PASSAGE).license_class
      end

      def test_unknown_urn_is_nil
        assert_nil cite("urn:nabu:demo:nothing")
      end

      def test_a_pin_without_a_retrieval_date_falls_back_to_the_last_sync
        @ledger[:pins].update(fetched_at: nil)
        @ledger[:runs].insert(source_slug: "demo", kind: "sync", started_at: Time.new(2026, 11, 20, 10),
                              finished_at: Time.new(2026, 11, 20, 11), status: "succeeded")
        citation = cite(PASSAGE)
        assert_equal :synced, citation.pins.first.basis
        assert_equal Date.new(2026, 11, 20), citation.retrieved
        assert_match(/last synced 2026-11-20 \(retrieval date not recorded\)/, CiteFormat.text(citation))
      end

      def test_text_format
        text = CiteFormat.text(cite(PASSAGE))
        expected = <<~TEXT
          Iliad. #{PASSAGE} (passage, revision 3).
          Demo Corpus (demo), https://example.invalid/demo — upstream pin 0123456789ab, retrieved 2026-12-01.
          Credit: Demo Project & Friends
          Licence: CC BY 4.0 [attribution]
          Content sha256: 5a55a6e
          Cited from Nabu #{Nabu::VERSION}, library state #{cite(PASSAGE).state.id} (2026-12-02).
        TEXT
        assert_equal expected, text
      end

      # The printed edition a Perseus text was keyed from, as its TEI
      # header names it (the adapter's `editors` and `source_date`), on a
      # line of its own; another adapter's same-named keys are not read.
      def test_a_perseus_document_names_its_printed_edition
        @catalog[:sources].where(slug: "demo").update(adapter_class: "Nabu::Adapters::Perseus")
        @catalog[:documents].where(urn: DOC).update(
          metadata_json: JSON.generate("editors" => ["David B. Monro", "Thomas W. Allen"], "source_date" => "1908-1920")
        )
        lines = CiteFormat.text(cite(PASSAGE)).lines
        assert_equal "Edition: David B. Monro and Thomas W. Allen, 1908-1920 (the printed edition, " \
                     "as the TEI header names it).\n", lines[1]
        assert_equal "Edition: David B. Monro and Thomas W. Allen, 1908-1920 (the printed edition, " \
                     "as the TEI header names it).\n", CiteFormat.text(cite(DOC)).lines[1]

        @catalog[:sources].where(slug: "demo").update(adapter_class: "TestAdapter")
        assert_nil cite(PASSAGE).edition
        refute_match(/Edition:/, CiteFormat.text(cite(PASSAGE)))
      end

      def test_without_editors_no_edition_is_named
        @catalog[:sources].where(slug: "demo").update(adapter_class: "Nabu::Adapters::PerseusLatin")
        @catalog[:documents].where(urn: DOC).update(metadata_json: JSON.generate("source_date" => "1900"))
        assert_nil cite(PASSAGE).edition
        @catalog[:documents].where(urn: DOC).update(metadata_json: JSON.generate("editors" => ["J. Smith"]))
        assert_equal "J. Smith", cite(PASSAGE).edition
      end

      # -- the printed edition's imprint (the header's biblStruct/monogr,
      # mined by the Perseus family as edition_* keys)

      OXFORD_HOMER = {
        "editors" => ["David B. Monro", "Thomas W. Allen"], "source_date" => "1908-1920",
        "edition_title" => "Homeri Opera", "edition_statement" => "Editio Tertia",
        "edition_pub_place" => "Oxford", "edition_publisher" => "Clarendon Press", "edition_volume" => "1-2",
        "edition_series" => "Scriptorum classicorum bibliotheca Oxoniensis"
      }.freeze

      def with_edition(metadata, adapter: "Nabu::Adapters::Perseus")
        @catalog[:sources].where(slug: "demo").update(adapter_class: adapter)
        @catalog[:documents].where(urn: DOC).update(metadata_json: JSON.generate(metadata))
        add_authors("Homer")
        cite(PASSAGE)
      end

      def test_the_edition_line_names_place_and_publisher
        citation = with_edition(OXFORD_HOMER)
        assert_equal "Edition: David B. Monro and Thomas W. Allen, Homeri Opera, Editio Tertia, vol. 1-2 " \
                     "(Scriptorum classicorum bibliotheca Oxoniensis). Oxford: Clarendon Press, 1908-1920 " \
                     "(the printed edition, as the TEI header names it).\n", CiteFormat.text(citation).lines[1]
        printed = citation.printed
        assert_equal "Oxford", printed.place
        assert_equal "Clarendon Press", printed.publisher
        assert_equal ["David B. Monro", "Thomas W. Allen"], printed.editors
      end

      # The whole sibling family reads the same keys; another adapter's
      # same-named keys are never read (perseus-latin-treebank included:
      # its class name only begins like the family's).
      def test_the_family_adapters_name_the_edition_and_no_other
        %w[PerseusLatin PerseusAnglit PerseusFarsilit First1kGreek Csel].each do |name|
          refute_nil with_edition(OXFORD_HOMER, adapter: "Nabu::Adapters::#{name}").printed, name
        end
        %w[Nabu::Adapters::PerseusLatinTreebank Nabu::Adapters::Pta TestAdapter].each do |name|
          citation = with_edition(OXFORD_HOMER, adapter: name)
          assert_nil citation.printed, name
          assert_nil citation.edition, name
        end
      end

      # The Patristic Text Archive records its printed edition as the
      # edition's __cts__ description, verbatim, under "edition" (the live
      # Severian of Gabala, pta0001.pta001.pta-grc1).
      def test_a_patristic_text_archive_edition_is_named_from_its_catalogue_line
        citation = with_edition({ "edition" => "Jean-Paul Migne (ed.), Patrologia graeca. 48. Paris 1862, 1081-1088",
                                  "edition_year" => "1862" }, adapter: "Nabu::Adapters::Pta")
        assert_equal "Edition: Jean-Paul Migne (ed.), Patrologia graeca. 48. Paris 1862, 1081-1088 (the printed " \
                     "edition, as the CTS catalogue describes it).\n", CiteFormat.text(citation).lines[1]
        assert_equal "Jean-Paul Migne (ed.), Patrologia graeca. 48. Paris 1862, 1081-1088", citation.edition
      end

      # A Perseus translation's header lists its translator among the
      # editors (Livy's eng3, Roberts 1912): the citation names him as the
      # translator, in every format.
      def test_a_translator_is_named_as_translator_not_editor
        roberts = { "editors" => ["Rev. Canon Roberts"], "translator" => "Rev. Canon Roberts",
                    "edition_title" => "History of Rome", "edition_volume" => "1-2", "source_date" => "1912",
                    "edition_pub_place" => "London; New York",
                    "edition_publisher" => "J.M. Dent and Sons; E. P. Dutton and Co." }
        citation = with_edition(roberts)
        assert_equal "Edition: History of Rome, translated by Rev. Canon Roberts, vol. 1-2. London; New York: " \
                     "J.M. Dent and Sons; E. P. Dutton and Co., 1912 (the printed edition, as the TEI header " \
                     "names it).\n", CiteFormat.text(citation).lines[1]
        bibtex = CiteFormat.bibtex(citation)
        assert_includes bibtex, "translator = {Rev. Canon Roberts}"
        refute_includes bibtex, "editor = "
        item = JSON.parse(CiteFormat.csl_json(citation)).first
        assert_equal [{ "literal" => "Rev. Canon Roberts" }], item.fetch("translator")
        refute item.key?("editor")
      end

      def test_a_cts_description_stands_in_verbatim
        citation = with_edition({ "editors" => ["ganjoor.net"],
                                  "edition_description" => "Diwan. Tehran, Maglis. 1941." })
        assert_equal "Edition: Diwan. Tehran, Maglis. 1941 (the printed edition, as the CTS catalogue " \
                     "describes it).\n", CiteFormat.text(citation).lines[1]
      end

      def test_bibtex_carries_the_edition
        bib = CiteFormat.bibtex(with_edition(OXFORD_HOMER))
        assert_match(/\A@incollection\{nabu:demo:iliad:1,\n/, bib)
        assert_includes bib, "  author = {Homer},\n  title = {Iliad, #{PASSAGE}},\n  booktitle = {Homeri Opera},"
        assert_includes bib, "  editor = {David B. Monro and Thomas W. Allen},"
        assert_includes bib, "  edition = {Editio Tertia},"
        assert_includes bib, "  volume = {1-2},"
        assert_includes bib, "  series = {Scriptorum classicorum bibliotheca Oxoniensis},"
        assert_includes bib, "  address = {Oxford},"
        assert_includes bib, "  publisher = {Clarendon Press},"
        assert_includes bib, "  year = {1908-1920},"
        assert_includes bib, "  urldate = {2026-12-01},"
        assert_includes bib, "  howpublished = {\\url{https://example.invalid/demo}},"
        assert_match(/note = \{[^\n]*Digital text: Demo Corpus \(demo\)/, bib)
        refute_includes bib, "publisher = {Demo Corpus}"
      end

      # The edition's own title equal to the work's: a book, no booktitle.
      def test_bibtex_a_single_work_edition_is_a_book
        bib = CiteFormat.bibtex(with_edition(OXFORD_HOMER.merge("edition_title" => "Iliad")))
        assert_match(/\A@book\{/, bib)
        refute_includes bib, "booktitle"
      end

      def test_csl_json_carries_the_edition
        item = JSON.parse(CiteFormat.csl_json(with_edition(OXFORD_HOMER))).fetch(0)
        assert_equal "chapter", item["type"]
        assert_equal "Iliad", item["title"]
        assert_equal "Homeri Opera", item["container-title"]
        assert_equal [{ "literal" => "David B. Monro" }, { "literal" => "Thomas W. Allen" }], item["editor"]
        assert_equal "Oxford", item["publisher-place"]
        assert_equal "Clarendon Press", item["publisher"]
        assert_equal "Editio Tertia", item["edition"]
        assert_equal "1-2", item["volume"]
        assert_equal "Scriptorum classicorum bibliotheca Oxoniensis", item["collection-title"]
        assert_equal({ "date-parts" => [[1908], [1920]] }, item["issued"])
        assert_equal "Demo Corpus", item["source"]
        assert_equal({ "date-parts" => [[2026, 12, 1]] }, item["accessed"])
        assert_match(/Oxford: Clarendon Press/, item["custom"]["edition"])
      end

      def test_csl_json_a_description_rides_the_note
        citation = with_edition({ "edition_description" => "Diwan. Tehran. 1941." })
        item = JSON.parse(CiteFormat.csl_json(citation)).fetch(0)
        assert_equal "dataset", item["type"]
        assert_equal "Demo Corpus", item["publisher"]
        assert_match(/Printed edition: Diwan\. Tehran\. 1941/, item["note"])
      end

      def test_bibtex_format_escapes_and_dates
        bib = CiteFormat.bibtex(cite(PASSAGE))
        assert_match(/\A@misc\{nabu:demo:iliad:1,\n/, bib)
        assert_includes bib, "  title = {Iliad, #{PASSAGE}},"
        assert_includes bib, "  publisher = {Demo Corpus},"
        assert_includes bib, "  howpublished = {\\url{https://example.invalid/demo}},"
        assert_includes bib, "  version = {0123456789abcdef0123},"
        assert_includes bib, "  urldate = {2026-12-01},"
        assert_includes bib, "  year = {2026},"
        assert_includes bib, "Credit: Demo Project \\& Friends"
        assert_match(/library state [0-9a-f]{16} \(2026-12-02\)/, bib)
        assert bib.end_with?("}\n")
      end

      def test_csl_json_format
        item = JSON.parse(CiteFormat.csl_json(cite(PASSAGE))).fetch(0)
        assert_equal PASSAGE, item["id"]
        assert_equal "dataset", item["type"]
        assert_equal "Iliad", item["title"]
        assert_equal "Demo Corpus", item["publisher"]
        assert_equal "https://example.invalid/demo", item["URL"]
        assert_equal "0123456789abcdef0123", item["version"]
        assert_equal({ "date-parts" => [[2026, 12, 1]] }, item["accessed"])
        custom = item["custom"]
        assert_equal "CC BY 4.0", custom["license"]
        assert_equal "attribution", custom["license_class"]
        assert_equal "Demo Project & Friends", custom["credit"]
        assert_equal "5a55a6e", custom["content_sha256"]
        assert_equal Nabu::VERSION, custom["nabu_version"]
        assert_equal "2026-12-02", custom["library_state_date"]
        assert_match(/\A[0-9a-f]{16}\z/, custom["library_state"])
      end

      # The public-surface rule: a citation carries dates, never a time of day.
      def test_no_format_carries_a_time_of_day
        citation = cite(PASSAGE)
        [CiteFormat.text(citation), CiteFormat.bibtex(citation), CiteFormat.csl_json(citation)].each do |out|
          refute_match(/\d{1,2}:\d{2}/, out.gsub(/urn:\S+/, ""), "no clock time in #{out}")
          refute_match(/T\d{2}/, out)
        end
      end

      def test_multiple_pins_are_all_named
        @ledger[:pins].insert(source_slug: "demo", repo_url: "https://example.invalid/demo-two",
                              last_sync_sha: "fedcba9876543210", fetched_at: "2026-12-05T01:00:00Z")
        citation = cite(PASSAGE)
        assert_equal 2, citation.pins.size
        assert_equal Date.new(2026, 12, 5), citation.retrieved, "the latest retrieval"
        text = CiteFormat.text(citation)
        assert_includes text, "upstream pins https://example.invalid/demo@0123456789ab, " \
                              "https://example.invalid/demo-two@fedcba987654, retrieved 2026-12-05"
      end

      # -- the author (the document's author facet, as the show card reads it)

      def add_authors(*names)
        doc_id = @catalog[:documents].where(urn: DOC).get(:id)
        names.each { |name| @catalog[:document_facets].insert(document_id: doc_id, facet: "author", value: name) }
      end

      def test_no_author_facet_means_no_author
        citation = cite(PASSAGE)
        assert_empty citation.authors
        assert CiteFormat.text(citation).start_with?("Iliad. #{PASSAGE}")
        refute_includes CiteFormat.bibtex(citation), "author ="
        refute JSON.parse(CiteFormat.csl_json(citation)).fetch(0).key?("author")
      end

      def test_the_author_precedes_the_title_in_every_format
        add_authors("Homer")
        [PASSAGE, DOC].each do |urn|
          citation = cite(urn)
          assert_equal ["Homer"], citation.authors
          assert CiteFormat.text(citation).start_with?("Homer. Iliad. #{urn} ("), urn
        end
        citation = cite(PASSAGE)
        bib = CiteFormat.bibtex(citation)
        assert_includes bib, "  author = {Homer},\n  title = {Iliad, #{PASSAGE}},"
        item = JSON.parse(CiteFormat.csl_json(citation)).fetch(0)
        assert_equal [{ "literal" => "Homer" }], item["author"]
      end

      # Several authors: facet order, duplicates once; the text joins them
      # as the show card does (" · "), BibTeX with its own "and".
      def test_several_authors_join_as_the_show_card_joins_them
        add_authors("Aeschylus", "Pseudo-Aeschylus", "Aeschylus")
        citation = cite(PASSAGE)
        assert_equal %w[Aeschylus Pseudo-Aeschylus], citation.authors
        assert CiteFormat.text(citation).start_with?("Aeschylus · Pseudo-Aeschylus. Iliad. ")
        assert_includes CiteFormat.bibtex(citation), "  author = {Aeschylus and Pseudo-Aeschylus},"
        item = JSON.parse(CiteFormat.csl_json(citation)).fetch(0)
        assert_equal [{ "literal" => "Aeschylus" }, { "literal" => "Pseudo-Aeschylus" }], item["author"]
      end

      def test_without_a_ledger_the_citation_still_renders
        citation = Cite.new(catalog: @catalog, ledger: nil).run(PASSAGE)
        assert_empty citation.pins
        text = CiteFormat.text(citation)
        assert_includes text, "Demo Corpus (demo), https://example.invalid/demo — upstream pin not recorded."
        assert_includes text, "(not yet recorded)"
      end
    end
  end
end
