# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::DeclaredTwins: a document that its own record declares to
  # be the same text as another held document gives way on a page where
  # that document answers too. The metadata is the live catalogue's
  # (classical-tibetan's "same_text"; mcvf-ppchf's sources-page Notes and
  # BFM catalogue ids, 2026-12-31). A second edition the record calls
  # different is a second witness and keeps its hits.
  class DeclaredTwinsTest < Minitest::Test
    include StoreTestDB

    TWINS = Nabu::Query::DeclaredTwins
    Hit = Struct.new(:urn)

    ROLAND_NOTE = "The print edition is also the basis for BFM's online edition, roland."
    YVAIN_NOTE = "The MCVF uses a different edition than BFM's online edition, YvainKu."

    def setup
      @catalog = store_test_db
    end

    def test_a_twin_gives_way_where_the_text_it_copies_answers_on_the_page
      add("soas-tibetan", "urn:nabu:soas-tibetan:mila", "urn:nabu:soas-tibetan:mila:74")
      add("classical-tibetan", "urn:nabu:classical-tibetan:mila", "urn:nabu:classical-tibetan:mila:047b:T26150",
          metadata: { "same_text" => "urn:nabu:soas-tibetan:mila" })
      add("classical-tibetan", "urn:nabu:classical-tibetan:mila", "urn:nabu:classical-tibetan:mila:051a:T28725")

      page = TWINS.fold(@catalog, hits("urn:nabu:classical-tibetan:mila:047b:T26150", "urn:nabu:soas-tibetan:mila:74",
                                       "urn:nabu:classical-tibetan:mila:051a:T28725"))

      assert_equal ["urn:nabu:soas-tibetan:mila:74"], page.results.map(&:urn)
      assert_equal 1, page.folds.size
      fold = page.folds.first
      assert_equal ["urn:nabu:classical-tibetan:mila", "urn:nabu:soas-tibetan:mila", 2],
                   [fold.document, fold.same_as, fold.hits]
      assert_match(/2 hits of urn:nabu:classical-tibetan:mila left out: the same text as urn:nabu:soas-tibetan:mila/,
                   TWINS.note(page.folds))
      assert_match(/--source classical-tibetan/, TWINS.note(page.folds))
    end

    def test_a_twin_alone_on_the_page_keeps_its_hits
      add("soas-tibetan", "urn:nabu:soas-tibetan:mila", "urn:nabu:soas-tibetan:mila:74")
      add("classical-tibetan", "urn:nabu:classical-tibetan:mila", "urn:nabu:classical-tibetan:mila:047b:T26150",
          metadata: { "same_text" => "urn:nabu:soas-tibetan:mila" })

      page = TWINS.fold(@catalog, hits("urn:nabu:classical-tibetan:mila:047b:T26150"))

      assert_equal ["urn:nabu:classical-tibetan:mila:047b:T26150"], page.results.map(&:urn)
      assert_empty page.folds
      assert_nil TWINS.note(page.folds)
    end

    def test_a_text_on_the_same_print_edition_gives_way_and_a_different_edition_stays
      add("bfm", "urn:nabu:bfm:roland", "urn:nabu:bfm:roland:1")
      add("bfm", "urn:nabu:bfm:YvainKu", "urn:nabu:bfm:YvainKu:1")
      add("mcvf-ppchf", "urn:nabu:mcvf-ppchf:1100-roland-mcvf-v", "urn:nabu:mcvf-ppchf:1100-roland-mcvf-v:1",
          metadata: { "notes" => ROLAND_NOTE, "bfm_catalog" => ["roland"] })
      add("mcvf-ppchf", "urn:nabu:mcvf-ppchf:1177-yvain-mcvf-r", "urn:nabu:mcvf-ppchf:1177-yvain-mcvf-r:1",
          metadata: { "notes" => YVAIN_NOTE, "bfm_catalog" => ["YvainKu"] })

      page = TWINS.fold(@catalog, hits("urn:nabu:mcvf-ppchf:1100-roland-mcvf-v:1", "urn:nabu:bfm:roland:1",
                                       "urn:nabu:mcvf-ppchf:1177-yvain-mcvf-r:1", "urn:nabu:bfm:YvainKu:1"))

      assert_equal %w[urn:nabu:bfm:roland:1 urn:nabu:mcvf-ppchf:1177-yvain-mcvf-r:1 urn:nabu:bfm:YvainKu:1],
                   page.results.map(&:urn), "a different edition is a second witness and keeps its hit"
      assert_equal([["urn:nabu:mcvf-ppchf:1100-roland-mcvf-v", "urn:nabu:bfm:roland"]],
                   page.folds.map { |fold| [fold.document, fold.same_as] })
    end

    def test_a_print_edition_note_naming_an_id_the_record_does_not_link_declares_nothing
      add("bfm", "urn:nabu:bfm:roland", "urn:nabu:bfm:roland:1")
      add("mcvf-ppchf", "urn:nabu:mcvf-ppchf:1100-roland-mcvf-v", "urn:nabu:mcvf-ppchf:1100-roland-mcvf-v:1",
          metadata: { "notes" => ROLAND_NOTE, "bfm_catalog" => ["other"] })

      page = TWINS.fold(@catalog, hits("urn:nabu:mcvf-ppchf:1100-roland-mcvf-v:1", "urn:nabu:bfm:roland:1"))

      assert_equal 2, page.results.size
    end

    def test_the_command_line_page_names_what_it_left_out
      fold = TWINS::Fold.new(document: "urn:nabu:classical-tibetan:mila", same_as: "urn:nabu:soas-tibetan:mila",
                             hits: 3)
      hit = Nabu::Query::Search::Result.new(urn: "urn:nabu:soas-tibetan:mila:74", language: "xct", text: "",
                                            snippet: "མི་ལ་རས་པ", document_title: nil, license_class: "attribution")
      out, = capture_io { Nabu::CLI.new.send(:print_search_results, [hit], twin_note: TWINS.note([fold])) }

      assert_match(/^note: 3 hits of urn:nabu:classical-tibetan:mila left out: the same text as /, out)
    end

    def test_an_empty_page_reads_nothing
      page = TWINS.fold(@catalog, [])
      assert_empty page.results
      assert_empty page.folds
    end

    private

    def hits(*urns) = urns.map { |urn| Hit.new(urn) }

    def add(slug, doc_urn, urn, metadata: nil)
      source = Nabu::Store::Source.find_or_create(slug: slug) do |row|
        row.set(name: slug, adapter_class: "TestAdapter", license_class: "open")
      end
      document = Nabu::Store::Document.find(urn: doc_urn)
      document ||= Nabu::Store::Document.create(source_id: source.id, urn: doc_urn, title: slug, language: "xct",
                                                content_sha256: "x", revision: 1, withdrawn: false,
                                                metadata_json: JSON.generate(metadata || {}))
      sequence = Nabu::Store::Passage.where(document_id: document.id).count
      Nabu::Store::Passage.create(document_id: document.id, urn: urn, sequence: sequence, language: "xct",
                                  text: "t", text_normalized: "t", content_sha_raw: "x", revision: 1,
                                  withdrawn: false)
    end
  end
end
