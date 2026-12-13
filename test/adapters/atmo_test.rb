# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"

module Adapters
  # ATMO — Annotated Turki Manuscripts from the Jarring Collection
  # (P107-4): 18 line-by-line TEI P5 transcripts of 18th–20th c.
  # Eastern Turki manuscripts, CC BY-SA 4.0 verbatim. The Perso-Arabic
  # atmo:lit layer is the served text; atmo:lat transliteration rides
  # annotations; zone provenance (main vs top/endorsement) is per
  # passage. Language chg, the declared honest-coarse Turki posture.
  class AtmoTest < Minitest::Test
    include AdapterConformance

    FIXTURES = Nabu::TestSupport.fixtures("atmo")

    def conformance_adapter = Nabu::Adapters::Atmo.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "atmo"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES)
                                        .map { |ref| conformance_adapter.parse(ref) }
    end

    def prov2 = documents.find { |d| d.urn.end_with?("jarring-prov-2") } || flunk("prov2 missing")

    def test_discovers_transcript_files_never_the_index
      assert_equal %w[urn:nabu:atmo:jarring-prov-2 urn:nabu:atmo:jarring-prov-24],
                   conformance_adapter.discover(FIXTURES).map(&:id).sort
    end

    def test_lit_layer_is_the_text_lat_rides_annotations
      first_main = prov2.passages.find { |p| p.annotations["zone"].nil? } ||
                   flunk("no main-zone passage")
      assert_includes first_main.text, "رسالۀ", "the Perso-Arabic lit layer verbatim"
      assert_equal "rsalhʾ kasyb", first_main.annotations["translit"]
      assert_equal "chg", first_main.language
    end

    def test_surface_line_citations
      assert prov2.passages.first.urn.match?(/:s[0-9]+[ab]?\.l\d+/),
             "surface (folio side) + line citation"
    end

    def test_non_main_zones_carry_their_zone_annotation
      endorsement = prov2.passages.find { |p| p.annotations["zone"] == "endorsement" }
      refute_nil endorsement, "the top-zone endorsement line is served WITH its provenance"
    end

    def test_title_from_the_tei_header
      assert_includes prov2.title, "Jarring Prov. 2"
    end

    # --- fetch: the Archive-It capture (WebMock only, no network) -------------

    CAPTURE = "https://wayback.archive-it.org/219/20260916124811id_/" \
              "https://uyghur.linguistics.indiana.edu/manuscripts"

    def stub_capture
      index = File.read(File.join(FIXTURES, "index.xhtml"))
      stub_request(:get, "#{CAPTURE}/index.xhtml").to_return(status: 200, body: index)
      # Every other transcript the index lists answers with the Prov_2 trim;
      # the two fixture transcripts answer with their own bytes.
      stub_request(:get, %r{\A#{Regexp.escape(CAPTURE)}/Jarring_.*\.transcript\.xml\z})
        .to_return(status: 200, body: File.read(File.join(FIXTURES, "Jarring_Prov_2.transcript.xml")))
      stub_request(:get, "#{CAPTURE}/Jarring_Prov_24.transcript.xml")
        .to_return(status: 200, body: File.read(File.join(FIXTURES, "Jarring_Prov_24.transcript.xml")))
    end

    def test_fetch_reads_the_capture_at_a_polite_pace
      stub_capture
      pauses = []
      Dir.mktmpdir do |workdir|
        report = Nabu::Adapters::Atmo.new(sleeper: ->(s) { pauses << s }).fetch(workdir)
        assert_equal ["15 transcripts + index", "3 commented-out (unpublished) index entries skipped"],
                     report.notes
        assert_requested(:get, "#{CAPTURE}/index.xhtml", times: 1)
        assert_equal 15, Dir.glob(File.join(workdir, "Jarring_*.transcript.xml")).size
        assert_equal [Nabu::Adapters::Atmo::PAUSE_SECONDS] * 15, pauses,
                     "one pause before every transcript request (the capture rate-limits bursts)"
      end
    end

    # The held copy came from the retired host; the capture serves the same
    # bytes (all 16 held files compared 2026-12-13). Fetched through the
    # capture route, the fixture transcripts must mint the held URNs, titles
    # and passages unchanged.
    def test_capture_route_mints_the_same_urns_and_passages_as_the_held_copy
      stub_capture
      Dir.mktmpdir do |workdir|
        adapter = Nabu::Adapters::Atmo.new(sleeper: ->(_) {})
        adapter.fetch(workdir)
        signature = lambda do |dir, slugs|
          adapter.discover(dir).select { |ref| slugs.include?(File.basename(ref.path)) }
                               .sort_by(&:id).map do |ref|
            document = adapter.parse(ref)
            [ref.id, document.title, document.passages.map { |p| [p.urn, p.text, p.annotations] }]
          end
        end
        names = %w[Jarring_Prov_2.transcript.xml Jarring_Prov_24.transcript.xml]
        held = signature.call(FIXTURES, names)
        assert_equal %w[urn:nabu:atmo:jarring-prov-2 urn:nabu:atmo:jarring-prov-24], held.map(&:first)
        assert_equal held, signature.call(workdir, names)
      end
    end

    def test_fetch_never_asks_the_retired_host
      stub_capture
      Dir.mktmpdir { |workdir| Nabu::Adapters::Atmo.new(sleeper: ->(_) {}).fetch(workdir) }
      assert_not_requested(:get, %r{\Ahttps?://uyghur\.linguistics\.indiana\.edu/})
    end

    def test_fetch_wraps_a_rate_limit_answer_in_fetch_error
      stub_request(:get, "#{CAPTURE}/index.xhtml").to_return(status: 429, body: "Rate limit reached")
      Dir.mktmpdir do |workdir|
        assert_raises(Nabu::FetchError) { Nabu::Adapters::Atmo.new(sleeper: ->(_) {}).fetch(workdir) }
      end
    end

    def test_probe_targets_the_capture_index_for_liveness
      target = Nabu::Adapters::Atmo.http_probe_targets.first
      assert_equal "#{CAPTURE}/index.xhtml", target.zip_url
      assert_equal "#{CAPTURE}/index.xhtml", Nabu::Adapters::Atmo.manifest.upstream_url
    end
  end
end
