# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Adapters
  # Nabu::Adapters::Nysvenska — Early Modern and 18th-century Swedish from
  # Språkbanken Text's open download shelf over the sparv family: the five
  # Fornsvenska-textbanken fsv-nysvensk* parts the fornsvenska adapter
  # leaves out, plus Gustav Vasa's registry, the Vasa New Testament, the
  # Stockholm town book of 1626, Bellman and the 1734 law with its
  # preparatory works. Document = one <text>; passage = one sentence at
  # <paragraph>.<sentence>. Fixtures: six of the eleven parts trimmed to one
  # or two texts each (lines verbatim upstream, stored uncompressed).
  class NysvenskaTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("nysvenska")
    ADAPTER = Nabu::Adapters::Nysvenska
    URN = "urn:nabu:nysvenska:"

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "nysvenska"

    def parse_urn(urn)
      adapter = ADAPTER.new
      ref = adapter.discover(FIXTURES).find { |r| r.id == urn }
      refute_nil ref, "expected #{urn} in the discover set"
      adapter.parse(ref)
    end

    # -- registry / manifest --------------------------------------------------

    def test_registered_wired_manual_germanic
      row = Nabu::RegistryTree.load(File.expand_path("../../config/sources", __dir__)).fetch("nysvenska")
      assert_equal "Nabu::Adapters::Nysvenska", row.fetch("adapter")
      assert_equal true, row.fetch("wired"), "wired after the verified first sync"
      assert_equal "2026-12-08", row.fetch("adopted")
      assert_equal "manual", row.fetch("sync_policy")
      assert_equal ["germanic"], row.fetch("axes")
    end

    def test_manifest_is_cc_by_attribution_on_the_sparv_family
      manifest = ADAPTER.manifest
      assert_equal "nysvenska", manifest.id
      assert_equal "attribution", manifest.license_class
      assert_includes manifest.license, "CC-BY-4.0"
      assert_equal "sparv", manifest.parser_family
    end

    def test_the_eleven_parts_and_none_of_the_old_swedish_ones
      assert_equal %w[fsv-nysvenskbibel fsv-nysvenskdalin fsv-nysvenskkronikor fsv-nysvensklagar
                      fsv-nysvenskovrigt vasabrev vasabibel-nt tankebok bellman lag1734 forarbeten1734],
                   ADAPTER::PARTS
      assert_empty ADAPTER::PARTS & Nabu::Adapters::Fornsvenska::PARTS,
                   "the Old Swedish parts stay with fornsvenska — no text is held twice"
    end

    def test_probe_targets_the_download_shelf
      assert_equal :http_zip, ADAPTER.remote_probe_strategy
      urls = ADAPTER.http_probe_targets.map(&:zip_url)
      assert_equal 11, urls.size
      assert_includes urls, "https://sprakbanken.se/nedladdningar/bellman.xml.bz2"
    end

    # -- discover -------------------------------------------------------------

    def test_discover_yields_one_ref_per_text_parts_in_order
      assert_equal %W[
        #{URN}fsv-nysvenskkronikor:per-brahes-kronika
        #{URN}fsv-nysvenskkronikor:olaus-petris-kronika-stil-a
        #{URN}fsv-nysvensklagar:giftermals-balk-1734
        #{URN}vasabrev:konung-gustaf-den-forstes-registratur-del-1
        #{URN}vasabibel-nt:gustaf-vasas-bibel-nya-testamentet
        #{URN}tankebok:stockholms-stads-tankebok-koncept
        #{URN}bellman:bacchi-tempel
        #{URN}lag1734:1734-ars-lag-domareregler
        #{URN}lag1734:giftermals-balk-1734
      ], ADAPTER.new.discover(FIXTURES).map(&:id),
                   "the part rides the urn: the same law chapter is digitized in two parts"
    end

    def test_discover_yields_nothing_from_a_workdir_without_the_files
      Dir.mktmpdir { |dir| assert_empty ADAPTER.new.discover(dir).to_a }
    end

    def test_nothing_is_skipped_by_rule
      skips = ADAPTER.new.discovery_skips(FIXTURES)
      assert_equal 0, skips.skipped_by_rule
      assert skips.clean?
    end

    # -- documents, passages, dating ------------------------------------------

    def test_a_chronicle_carries_its_year_and_sentences_at_paragraph_dot_sentence
      document = parse_urn("#{URN}fsv-nysvenskkronikor:olaus-petris-kronika-stil-a")
      assert_equal "sv", document.language
      assert_equal "Olaus Petris Krönika, stil A", document.title
      assert_equal({ "not_before" => 1530, "not_after" => 1530, "raw" => "1530" }, document.metadata["date"])
      assert_equal({ "part" => { "value" => "fsv-nysvenskkronikor" } }, document.metadata["facets"])
      assert_equal %W[#{URN}fsv-nysvenskkronikor:olaus-petris-kronika-stil-a:1.1
                      #{URN}fsv-nysvenskkronikor:olaus-petris-kronika-stil-a:1.2], document.map(&:urn)
      assert document.first.text.start_with?("[ 1 ] Allom them som thenna Cröneke")
      assert_equal "3295f873-32b858dc", document.first.annotations["sentence_id"]
    end

    def test_bellman_dates_by_the_authors_life_and_cites_pages
      document = parse_urn("#{URN}bellman:bacchi-tempel")
      assert_equal({ "not_before" => 1740, "not_after" => 1795, "raw" => "Bellman, Carl Michael (1740–1795)",
                     "class" => "composition" }, document.metadata["date"])
      assert_equal "Bellman, Carl Michael (1740–1795)", document.metadata["author"]
      assert_equal %w[1.1 2.1 3.1], document.map { |p| p.urn.split(":").last },
                   "a sentence outside any paragraph opens its own paragraph ordinal"
      assert_equal(%w[1 3 3], document.map { |p| p.annotations["page"] })
      assert_equal "EN PRESTINNA .", document.to_a[1].text
    end

    def test_the_town_book_places_stockholm_and_carries_the_marginal_note
      document = parse_urn("#{URN}tankebok:stockholms-stads-tankebok-koncept")
      assert_equal "Stockholms stads tänkebok - Koncept", document.title, "upstream's trailing space trimmed"
      assert_equal "Stockholm", document.metadata["place"]
      assert_equal 1626, document.metadata.dig("date", "not_before")
      assert_nil document.first.annotations["marginal"]
      assert_equal "Jören Tremeke", document.to_a.last.annotations["marginal"]
    end

    def test_the_law_reads_bare_years_and_falls_back_to_the_corpus_date
      dated = parse_urn("#{URN}lag1734:1734-ars-lag-domareregler")
      assert_equal({ "not_before" => 1734, "not_after" => 1734, "raw" => "1734" }, dated.metadata["date"])
      undated = parse_urn("#{URN}lag1734:giftermals-balk-1734")
      assert_equal 1734, undated.metadata.dig("date", "not_before")
      assert_equal 1734, undated.metadata.dig("date", "not_after")
      assert_equal "composition", undated.metadata.dig("date", "class")
      assert_match(/1734/, undated.metadata.dig("date", "raw"))
    end

    def test_the_vasa_new_testament_dates_from_1526_to_its_1541_print
      document = parse_urn("#{URN}vasabibel-nt:gustaf-vasas-bibel-nya-testamentet")
      assert_equal 1526, document.metadata.dig("date", "not_before")
      assert_equal 1541, document.metadata.dig("date", "not_after")
      assert_equal "composition", document.metadata.dig("date", "class")
      assert_equal({ "published" => "1941", "publisher" => "Natan Lindqvist", "year" => "1526" },
                   document.metadata["edition"])
    end

    # The two OCR editions print their editors' matter inline with no
    # markup; the sentences the edition's own formulae identify carry an
    # "editorial" mark (the text stays as stored): the 1861 registry's
    # running heads, page numbers, dating headings and source and seal
    # notes; Lindqvist's 1941 introduction (every sentence before the
    # Förspråk) and his page markers.
    def test_the_vasa_editors_matter_is_marked
      registry = parse_urn("#{URN}vasabrev:konung-gustaf-den-forstes-registratur-del-1").to_a
      marks = registry.to_h { |passage| [passage.text[0, 24], passage.annotations["editorial"]] }
      assert_equal({ "Qvittobref på uppbörden " => nil, "Efter det i k. Kammar-Ar" => "source-note",
                     "[ Jak Göstaff ] Erichson" => nil, "Sigillet pä baksidan för" => "source-note",
                     "Söderköping den 29 Decem" => "date-heading", "1521 ." => "running-head", "9" => "page" },
                   marks)
      testament = parse_urn("#{URN}vasabibel-nt:gustaf-vasas-bibel-nya-testamentet").to_a
      testament_marks = testament.map { |passage| passage.annotations["editorial"] }
      assert_equal ["introduction", nil, "page"], testament_marks
      assert_equal ") 2 (", testament.last.text
    end

    def test_nysvenska_is_registered_for_the_structured_shape
      assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES["nysvenska"]
    end

    # -- fetch (WebMock only) -------------------------------------------------

    def test_fetch_lands_every_part_in_its_own_dir
      ADAPTER::PARTS.each do |part|
        stub_request(:get, "https://sprakbanken.se/nedladdningar/#{part}.xml.bz2")
          .to_return(status: 200, body: "bz-#{part}")
      end
      Dir.mktmpdir do |workdir|
        report = ADAPTER.new.fetch(workdir)
        ADAPTER::PARTS.each do |part|
          assert_equal "bz-#{part}", File.read(File.join(workdir, part, "#{part}.xml.bz2"))
        end
        assert_equal 11, report.repos.size
      end
    end

    def test_fetch_wraps_http_failure
      stub_request(:get, %r{sprakbanken\.se/nedladdningar/}).to_return(status: 500)
      Dir.mktmpdir { |workdir| assert_raises(Nabu::FetchError) { ADAPTER.new.fetch(workdir) } }
    end

    # -- idempotency ----------------------------------------------------------

    def test_double_load_is_idempotent
      catalog = store_test_db
      source = Nabu::Store::Source.create(slug: "nysvenska", name: "Nysvenska",
                                          adapter_class: "Nabu::Adapters::Nysvenska",
                                          license_class: "attribution")
      first = Nabu::Store::Loader.new(db: catalog, source: source)
                                 .load_from(ADAPTER.new, workdir: FIXTURES, full: true)
      assert_equal 9, first.added
      assert_equal 0, first.errored
      counts = [catalog[:documents].count, catalog[:passages].count]
      Nabu::Store::Loader.new(db: catalog, source: source).load_from(ADAPTER.new, workdir: FIXTURES, full: true)
      assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
    end
  end
end
