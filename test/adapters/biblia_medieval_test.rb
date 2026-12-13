# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "yaml"
require "support/adapter_conformance"

module Adapters
  # biblia-medieval — the medieval Castilian Bibles of the Biblia Medieval
  # corpus: caret-delimited verse records per corpus unit download,
  # document = manuscript (siglum) × book, passage = verse. Fixture: real
  # lines cut byte-exact from seven of the fourteen downloads (README).
  class BibliaMedievalTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("biblia-medieval")
    URN = "urn:nabu:biblia-medieval"
    ADAPTER = Nabu::Adapters::BibliaMedieval

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "biblia-medieval"
    def conformance_search_source(passage) = ADAPTER.search_source(passage.text)

    def documents
      @documents ||= conformance_adapter.then { |a| a.discover(FIXTURES).map { |ref| a.parse(ref) } }
    end

    def doc(tail) = documents.find { |d| d.urn == "#{URN}:#{tail}" } || flunk("#{tail} missing")

    def passage(tail)
      documents.flat_map(&:passages).find do |p|
        p.urn == "#{URN}:#{tail}"
      end || flunk("#{tail} missing")
    end

    # --- discover ---------------------------------------------------------------

    def test_one_document_per_manuscript_and_book_in_unit_then_upstream_order
      expected = %w[faz:gen xiii:gen xiii:jos xiii:1sa faz:jon sal:psa
                    yi6:lev e8:lev e8e6:1sa e6:jon e8:psa e6:mat e6:rom e8:1es
                    ge1:gen ge:gen ge1:lev ge2k:jos ge5:1ma
                    e19:1sa
                    10288:lam luc:mat xv:jhn
                    alb:gen alb:jdg alb:1sa alb:psa
                    biena:gen xv:psa 10288-frag:lam est:est].map { "#{URN}:#{_1}" }
      assert_equal expected, conformance_adapter.discover(FIXTURES).map(&:id)
    end

    def test_discover_of_an_unfetched_workdir_yields_nothing
      Dir.mktmpdir { |dir| assert_empty conformance_adapter.discover(dir).to_a }
    end

    # Every line is accounted for: blank lines and empty-text records are
    # skipped by rule and named in the notes; nothing is unrecognized.
    def test_line_grain_skips_ride_the_notes
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal 0, skips.skipped_by_rule
      assert_equal 0, skips.unrecognized
      assert_includes skips.notes, "x3: 1 empty-text line(s) skipped"
      assert_includes skips.notes, "x3: 2 blank line(s) skipped"
      refute(documents.flat_map(&:passages).any? do |p|
        p.urn.end_with?(":49.32")
      end, "the empty 000GE record mints nothing")
    end

    def test_an_unknown_siglum_or_book_is_censused_unrecognized_never_minted
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, "x1"))
        lines = File.binread(File.join(FIXTURES, "x1", "x1.txt")).lines
        lines.insert(1, lines[0].sub("^00FAZ^", "^NEWMS^"), lines[0].sub("^00FAZ^1^", "^00FAZ^99^"))
        File.binwrite(File.join(dir, "x1", "x1.txt"), lines.join)
        skips = conformance_adapter.discovery_skips(dir)
        assert_equal 2, skips.unrecognized
        assert(skips.notes.any? { _1.include?('"NEWMS"') })
        assert(skips.notes.any? { _1.include?("book 99") })
        refute(conformance_adapter.discover(dir).any? { |ref| ref.id.include?("newms") })
      end
    end

    # x13 files BNM 10288's two Lamentations fragments under the siglum x10
    # uses for the full book — a different text, so its own document.
    def test_a_reused_siglum_in_another_unit_mints_its_own_document
      full = doc("10288:lam")
      frag = doc("10288-frag:lam")
      assert_equal "x10", full.metadata["unit"]
      assert_equal "x13", frag.metadata["unit"]
      assert_match(/fragments after Jeremías/, frag.title)
      assert_equal "10288", frag.metadata["siglum"]
    end

    # --- parse ------------------------------------------------------------------

    def test_the_verse_is_the_passage_text_verbatim
      gen = doc("alb:gen")
      assert_equal "osp", gen.language
      assert_equal "Biblia de Arragel (Biblia de Alba) — Génesis", gen.title
      assert_equal "En el prinçipio | crio el señor los | çielos & la t<ier>ra |", passage("alb:gen:1.1").text,
                   "paleographic markup kept; the file's no-break spaces collapse to one space"
    end

    def test_folio_rides_the_passage_and_zzz_means_none
      assert_equal({ "folio" => "36vb" }, passage("faz:gen:5.28").annotations)
      assert_empty passage("xiii:gen:23.2").annotations, "zzz = folio not recorded"
      assert_equal "192va–192vb", doc("e8:1es").metadata["folios"]
    end

    def test_a_repeated_verse_takes_the_b2_suffix
      tails = doc("e8:1es").passages.map { _1.urn.delete_prefix("#{URN}:e8:1es:") }
      assert_equal %w[9.42 9.43 9.43:b2 9.44], tails
    end

    def test_verse_zero_headings_are_kept
      assert_match(/la general & gra<n>d es\|toria/, passage("ge1:gen:1.0").text)
    end

    # A record whose text runs onto a caret-less line is one verse.
    def test_a_caretless_line_continues_the_record_above
      text = passage("e19:1sa:5.6").text
      assert_match(/ala mjzpa;\} \| \[E\]nfortalesçi\|ose la lla\|ga del señor/, text)
      assert_equal(%w[5.4 5.5 5.6 5.7 5.8], doc("e19:1sa").passages.map { _1.urn.split(":").last })
    end

    # The Alba file's 1 Samuel heading has an empty siglum; the unit names
    # one manuscript only, so it is that manuscript's.
    def test_a_siglumless_record_takes_the_units_only_siglum
      heading = passage("alb:1sa:1.0")
      assert_equal "[fol. 194v-a] {#r aquj comjença el libro de samuel} |", heading.text
      assert_empty heading.annotations
    end

    def test_byte_order_marks_inside_the_text_are_dropped
      refute_includes passage("ge1:lev:1.1").text, "﻿"
      assert passage("biena:gen:11.1").text.start_with?("[fol. 11v-b]")
    end

    # --- search form ------------------------------------------------------------

    def test_search_form_resolves_expansions_and_rejoins_cut_words
      assert_equal "noe era de .d. annos", passage("faz:gen:5.32").text_normalized
      assert_includes passage("faz:gen:5.28").text_normalized, "lamech mato a chayn"
    end

    def test_search_form_drops_struck_text_milestones_and_marks
      assert_equal "vii esta es la ley dela offrenda por el yerro santo delos santos es.",
                   passage("e8:lev:7.1").text_normalized, "(la) struck, {#r} rubric braces dropped"
      assert_equal "dios llamo a moysen dela tienda del paramjento y dixole", passage("yi6:lev:1.1").text_normalized
      refute_includes passage("ge5:1ma:1.47").text_normalized, "#", "the inner-verse marker drops"
    end

    def test_search_source_is_pure_over_the_stored_text
      text = "q<ue>lo |...| [fol. 2r-a] dixo(n) {#n ver 6:28} % mue|uen [* * *] [mini.] ca/. #1#2#fin"
      assert_equal "quelo dixo mueuen mini ca. fin", ADAPTER.search_source(text)
    end

    # --- metadata: witness, date, translation source ------------------------------

    def test_each_document_carries_its_manuscripts_facts
      meta = doc("e6:jon").metadata
      assert_equal "x2", meta["unit"]
      assert_equal "Escorial I.i.6 / Escorial I.i.8", meta["codex"]
      assert_equal "000E6", meta["siglum"]
      assert_equal "El Escorial, Real Biblioteca, I.i.6", meta["shelfmark"]
      assert_equal "JON", meta["book"]
      assert_equal 19, meta["book_nr"]
      assert_equal "ot", meta["testament"]
      assert_equal "nt", doc("e6:mat").metadata["testament"]
      assert_equal "Latin", meta["translated_from"]
      assert_match(/paleographic/, meta["transcription"])
    end

    def test_the_copying_date_rides_the_structured_lane_without_a_class
      assert_equal({ "not_before" => 1240, "not_after" => 1260 },
                   doc("e6:jon").metadata["date"].slice("not_before", "not_after"))
      assert_equal({ "not_before" => 1390, "not_after" => 1410 },
                   doc("e8:lev").metadata["date"].slice("not_before", "not_after"))
      refute doc("e8:lev").metadata["date"].key?("class"), "a manuscript's copy date is an artifact date"
      assert_nil doc("yi6:lev").metadata["date"], "the index dates no copy of Escorial I.Y.6"
      assert_nil doc("luc:mat").metadata["date"]
      assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES["biblia-medieval"]
    end

    def test_translation_source_per_book_where_a_codex_mixes
      sigla = ADAPTER::SIGLA
      assert_equal "Latin", sigla["000E4"][:from]["WIS"]
      assert_equal "Hebrew", sigla["000E4"][:from]["GEN"]
      assert_equal "Hebrew", doc("alb:gen").metadata["translated_from"]
      refute doc("alb:psa").metadata.key?("translated_from"), "which Alba psalter the corpus holds is not stated"
    end

    def test_every_book_number_maps_to_a_house_code
      assert_equal (1..77).to_a, ADAPTER::BOOKS.keys.sort
      assert_equal %w[GEN 1SA PSA 1ES MAT REV], ADAPTER::BOOKS.values_at(1, 8, 27, 77, 50, 76).map(&:first)
    end

    # --- registry, postures, kind, alignment ----------------------------------------

    def test_manifest_quotes_the_free_use_statement_and_is_attribution
      manifest = ADAPTER.manifest
      assert_equal "attribution", manifest.license_class
      assert_includes manifest.license, "recurso electrónico de acceso libre y gratuito"
      assert_includes manifest.license, "ENRIQUE-ARIAS"
    end

    def test_registry_row_resolves_the_adapter_on_a_manual_policy
      entry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))["biblia-medieval"]
      refute_nil entry
      assert_equal ADAPTER, entry.adapter_class
      assert_equal "manual", entry.sync_policy
    end

    def test_scripture_is_the_whole_source_kind
      kind_map = YAML.safe_load_file(File.expand_path("../../config/kind_map.yml", __dir__))
      assert_equal "scripture", kind_map.dig("sources", "biblia-medieval", "source_kind")
    end

    # The corpus numbers every version on the Masoretic grid: the ot map is
    # the OSHB conservative map plus the Vulgate-grid deuterocanon; the
    # psalters ride the Masoretic remap; no hub urn dangles.
    def test_alignment_witnesses_follow_the_masoretic_holdouts
      registry = Nabu::AlignmentRegistry.load(File.expand_path("../../config/alignments.yml", __dir__))
      mine = lambda do |work|
        registry.work(work).witnesses.select { |w| w.document_urns.any? { _1.start_with?("#{URN}:") } }
      end
      ot = mine.call("ot")
      assert_equal 23, ot.size
      oshb = registry.work("ot").witnesses.find { _1.label == "OSHB (WLC, Masoretic)" }
      allowed = oshb.documents.values + %w[TOB JDT WIS SIR BAR 1MA 2MA]
      ot.each { |w| assert_empty w.documents.values - allowed, "#{w.label} maps only shared-grid tokens" }
      assert_equal "GEN", ot.find { _1.label.include?("(E3)") }.book_for("#{URN}:e3:gen")
      psalms = mine.call("psalms")
      assert_equal 8, psalms.size
      psalms.each { |w| assert_equal "Hebrew (Masoretic)", w.numbering.system }
      assert_equal 2, mine.call("nt").size
    end

    def test_alignment_urns_follow_the_minting_rule
      registry = Nabu::AlignmentRegistry.load(File.expand_path("../../config/alignments.yml", __dir__))
      urns = registry.works.flat_map { |w| w.witnesses.flat_map(&:document_urns) }.select { _1.start_with?("#{URN}:") }
      slugs = ADAPTER::SIGLA.keys.map { ADAPTER.siglum_slug(_1) }
      codes = ADAPTER::BOOKS.values.map { _1.first.downcase }
      urns.each do |urn|
        slug, code = urn.delete_prefix("#{URN}:").split(":")
        assert_includes slugs, slug
        assert_includes codes, code
      end
    end

    # --- idempotency ------------------------------------------------------------------

    def test_load_twice_is_idempotent
      db = store_test_db
      source = Nabu::Store::Source.create(slug: "biblia-medieval", name: "Biblia Medieval",
                                          adapter_class: ADAPTER.name, license_class: "attribution")
      first = Nabu::Store::Loader.new(db: db, source: source).load_from(conformance_adapter, workdir: FIXTURES)
      assert_equal 31, first.added
      passages = db[:passages].count
      assert_equal 55, passages
      second = Nabu::Store::Loader.new(db: db, source: source).load_from(conformance_adapter, workdir: FIXTURES)
      assert_equal 31, second.skipped
      assert_equal passages, db[:passages].count
    ensure
      db&.disconnect
    end

    # --- fetch (WebMock only, no network) ---------------------------------------------

    def test_fetch_lands_each_unit_in_its_own_directory
      ADAPTER::UNITS.each_key do |unit|
        fixture = File.join(FIXTURES, unit, "#{unit}.txt")
        body = if File.exist?(fixture)
                 File.binread(fixture)
               else
                 File.binread(File.join(FIXTURES, "x1", "x1.txt")).gsub(
                   "x1^", "#{unit}^"
                 )
               end
        stub_request(:get, format(ADAPTER::DOWNLOAD_URL, unit)).to_return(status: 200, body: body)
      end
      Dir.mktmpdir do |workdir|
        report = conformance_adapter.fetch(workdir)
        assert_match(/\A\h{64}\z/, report.sha)
        assert File.exist?(File.join(workdir, "x14", "x14.txt"))
        assert_operator conformance_adapter.discover(workdir).count, :>=, 31
      end
    end

    def test_fetch_wraps_http_failure_in_fetch_error
      stub_request(:get, /corpus\.bibliamedieval\.es/).to_return(status: 503)
      Dir.mktmpdir { |workdir| assert_raises(Nabu::FetchError) { conformance_adapter.fetch(workdir) } }
    end

    def test_the_remote_probe_targets_every_unit
      targets = ADAPTER.http_probe_targets
      assert_equal 14, targets.size
      assert_equal "https://corpus.bibliamedieval.es/download_codice.php?codice=x14",
                   targets.find { _1.state_subdir == "x14" }.zip_url
    end
  end
end
