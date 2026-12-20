# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "digest"
require "json"

# Helsinki adapter tests: the Helsinki Corpus of English Texts from the
# Oxford Text Archive deposit, on the helsinki-cocoa parser family. The
# deposit is "Academic Use" (no redistribution), so its bytes NEVER enter
# the public repo: the sample lives under the gitignored
# local/fixtures/helsinki/ (tree/ mirrors canonical/helsinki/; README with
# the re-cut recipe) and every data-bearing case skips when it is absent —
# the ycoe restricted-fixture mold.
class HelsinkiTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  SLUG = "helsinki"
  FILE_URL = Nabu::Adapters::Helsinki::FILE_URL
  HARM3 = "urn:nabu:helsinki:CODOCU1.HARM3"
  HARM1 = "urn:nabu:helsinki:CODOCU1.HARM1"
  CAEDMON = "urn:nabu:helsinki:CONORTHU.CAEDMON"
  BEDEDS = "urn:nabu:helsinki:CONORTHU.BEDEDS"
  BLICK2 = "urn:nabu:helsinki:COBLICK.BLICK2"
  AELFR = "urn:nabu:helsinki:COAELHOM.AELFR2-8"
  VESPD33 = "urn:nabu:helsinki:CMVESHOM.VESPD33"
  CTMEL = "urn:nabu:helsinki:CMCTPROS.CTMEL"
  BEE = "urn:nabu:helsinki:CMROLLBE.BEE"
  HENRY = "urn:nabu:helsinki:CEOFFIC1.HENRY"
  ALL = [HARM3, HARM1, CAEDMON, BEDEDS, BLICK2, AELFR, VESPD33, CTMEL, BEE, HENRY].freeze

  # --- conformance hooks (data-bearing → skip when the local fixtures absent) --

  def conformance_adapter = Nabu::Adapters::Helsinki.new

  def conformance_workdir
    require_fixtures!
    tree
  end

  def conformance_expected_source_id = SLUG

  def adapter = Nabu::Adapters::Helsinki.new

  # --- manifest and fetch contract (run without bytes) --------------------------

  def test_manifest_is_research_private_with_the_verbatim_terms
    manifest = Nabu::Adapters::Helsinki.manifest
    assert_equal SLUG, manifest.id
    assert_equal "research_private", manifest.license_class
    assert_includes manifest.license, "Academic Use"
    assert_includes manifest.license, "available for non-commercial use only with prior permission of the depositor"
    assert_includes manifest.license, "To use and to make personal copies of any part of the data " \
                                      "collections only for the purposes of non-commercial research or teaching"
    assert_equal "helsinki-cocoa", manifest.parser_family
    assert_equal "https://llds.ling-phil.ox.ac.uk/llds/xmlui/handle/20.500.14106/1477", manifest.upstream_url
    assert_includes manifest.credit, "Helsinki Corpus of English Texts"
  end

  def test_the_fetch_is_the_pinned_llds_bitstream
    assert_equal "https://llds.ling-phil.ox.ac.uk/llds/xmlui/bitstream/handle/20.500.14106/1477/" \
                 "hki1477.txt?sequence=4&isAllowed=y", FILE_URL
    assert_equal "0bee4f2c7401d00786ebaaf5fa2bcd412925a9d91880de4e9f1b0f3bf2a3c96b",
                 Nabu::Adapters::Helsinki::FILE_SHA256
    assert_equal :http_zip, Nabu::Adapters::Helsinki.remote_probe_strategy
    assert_equal [FILE_URL], Nabu::Adapters::Helsinki.http_probe_targets.map(&:zip_url)
  end

  def test_fetch_aborts_on_a_sha_pin_mismatch_with_the_tree_untouched
    stub_request(:get, FILE_URL).to_return(status: 200, body: "<B CODOCU1>\n")
    Dir.mktmpdir do |workdir|
      error = assert_raises(Nabu::FetchError) { adapter.fetch(workdir) }
      assert_match(/sha256 pin/, error.message)
      assert_empty Dir.children(workdir), "a pin miss aborts BEFORE any tree mutation"
    end
  end

  def test_fetch_wraps_http_failure_in_fetch_error
    stub_request(:get, FILE_URL).to_return(status: 500)
    Dir.mktmpdir { |workdir| assert_raises(Nabu::FetchError) { adapter.fetch(workdir) } }
  end

  def test_the_pre_fetch_workdir_discovers_nothing
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end

  def test_the_period_codes
    assert_equal [{ "label" => "O2", "not_before" => 850, "not_after" => 950 },
                  { "label" => "O3", "not_before" => 950, "not_after" => 1050 }],
                 Nabu::Adapters::Helsinki.periods("O2/3")
    assert_equal [nil, { "label" => "M1", "not_before" => 1150, "not_after" => 1250 }],
                 Nabu::Adapters::Helsinki.periods("MX/1")
    assert_equal [{ "label" => "O1", "not_after" => 850 }] * 2, Nabu::Adapters::Helsinki.periods("O1")
    assert_equal [{ "label" => "E3", "not_before" => 1640, "not_after" => 1710 }] * 2,
                 Nabu::Adapters::Helsinki.periods("E3")
    assert_equal [nil, nil], Nabu::Adapters::Helsinki.periods("ENGLISH")
  end

  # --- fetch → discover (data-bearing) -----------------------------------------------

  def test_fetch_writes_the_file_and_discovers_in_place
    require_fixtures!
    body = File.binread(File.join(tree, "hki1477.txt"))
    stub_request(:get, FILE_URL).to_return(status: 200, body: body,
                                           headers: { "Last-Modified" => "Wed, 31 Aug 2022 15:10:14 GMT" })
    Dir.mktmpdir do |workdir|
      fetcher = Nabu::Adapters::Helsinki.new(pin: Digest::SHA256.hexdigest(body))
      report = fetcher.fetch(workdir)
      assert_equal Digest::SHA256.hexdigest(body), report.sha
      assert_equal ALL, fetcher.discover(workdir).map(&:id)
      stub_request(:get, FILE_URL)
        .with(headers: { "If-Modified-Since" => "Wed, 31 Aug 2022 15:10:14 GMT" }).to_return(status: 304)
      assert_equal report.sha, fetcher.fetch(workdir).sha, "a 304 keeps the pinned sha"
    end
  end

  # --- discover and parse (data-bearing) ---------------------------------------------

  def test_one_document_per_text_identifier
    require_fixtures!
    refs = adapter.discover(tree).to_a
    assert_equal ALL, refs.map(&:id)
    assert_equal({ "file" => "COAELHOM", "text_id" => "AELFR2/8" }, refs.find { |r| r.id == AELFR }.metadata,
                 "the identifier verbatim in metadata; its / written - in the urn")
    assert_equal({ HARM3 => 5, HARM1 => 2, CAEDMON => 2, BEDEDS => 1, BLICK2 => 2, AELFR => 1, VESPD33 => 2,
                   CTMEL => 3, BEE => 1, HENRY => 3 }, refs.to_h { |r| [r.id, adapter.parse(r).size] })
  end

  def test_passages_are_cited_page_dot_line_as_the_manual_cites
    require_fixtures!
    assert_equal %w[5.1 6 6.6 6.8 6.11], tails(document(HARM3))
    assert_equal %w[67.67.1], tails(document(AELFR))
    assert_equal %w[219.C1 231.C2 232.C1], tails(document(CTMEL))
    assert_equal %w[I,236 I,239 I,239~2], tails(document(HENRY)), "a recurring citation takes ~2"
    first = document(HARM3).first
    assert_equal({ "page" => "5", "line" => "1", "sample" => "1" }, first.annotations)
    assert first.text.start_with?("In nomine Domini. Ego Berchtwulf cyning sile Forðrede minum ðegne"), first.text
  end

  def test_the_surface_is_decoded_and_comments_ride_aside
    require_fixtures!
    harm3 = document(HARM3)
    assert_equal ["THE LISTS OF NAMES OMITTED"], harm3.passages[3].annotations.fetch("comments")
    refute_includes harm3.passages[3].text, "OMITTED"
    assert_includes document(VESPD33).passages.last.text, "swa deope, ꝥ uneaðe man gesicð ꝥ ufemeste"
    assert_includes document(HENRY).passages[1].text, "the xijth. day of November"
    assert_includes document(BEE).first.text, "vanyte` and of pryde", "the accent mark stays verbatim"
    refute(ALL.any? { |urn| document(urn).any? { |p| p.text.match?(/\+[A-Za-z]|\[\^|\^\]/) } })
  end

  def test_comment_only_segments_become_the_documents_notes
    require_fixtures!
    notes = document(HARM3).metadata.fetch("notes")
    assert notes.first.start_with?("TEXT: DOCUMENTS 1 (HARMER). SELECT ENGLISH HISTORICAL DOCUMENTS"), notes.first
    assert_equal "B15.1.7", notes.last
    assert_equal ["A32.1", "CAEDMON'S HYMN NORTHUMBRIAN VERSION"], document(CAEDMON).metadata.fetch("notes")[1..]
  end

  def test_the_period_letter_is_the_language
    require_fixtures!
    assert_equal({ HARM3 => "ang", BLICK2 => "ang", VESPD33 => "enm", CTMEL => "enm", BEE => "enm",
                   HENRY => "en" }, [HARM3, BLICK2, VESPD33, CTMEL, BEE, HENRY].to_h { |u| [u, document(u).language] })
  end

  # --- mined axes (data-bearing) ---------------------------------------------------------

  def test_the_header_rides_the_document
    require_fixtures!
    harm3 = document(HARM3)
    assert_equal "DOC HARM 3", harm3.title
    metadata = harm3.metadata
    assert_equal({ "file" => "CODOCU1", "text_id" => "HARM3", "reference_code" => "O1 XX DOC HARM3",
                   "period" => "O1", "name" => "DOC HARM 3", "original_date" => "-850",
                   "manuscript_date" => "-850", "contemporaneity" => "CONTEMP", "dialect" => "AM",
                   "form" => "PROSE", "text_type" => "DOCUM", "samples" => %w[X 1] },
                 metadata.slice("file", "text_id", "reference_code", "period", "name", "original_date",
                                "manuscript_date", "contemporaneity", "dialect", "form", "text_type", "samples"))
    refute metadata.key?("author"), "X (unknown) is omitted"
    ctmel = document(CTMEL).metadata
    assert_equal "CHAUCER GEOFFREY", ctmel.fetch("author")
    assert_equal "TRANSL", ctmel.fetch("relation_to_foreign_original")
    assert_equal "FRENCH", ctmel.fetch("foreign_original")
    assert_equal "PROF HIGH", ctmel.fetch("author_rank")
  end

  def test_a_changed_header_keeps_both_values
    require_fixtures!
    ctmel = document(CTMEL).metadata
    assert_equal "FICTION", ctmel.fetch("text_type")
    assert_equal "PHILOSOPHY", ctmel.fetch("text_type_also")
    assert_equal({ "text_type" => %w[FICTION PHILOSOPHY], "prototypical_category" => ["NARR IMAG", "X"] },
                 ctmel.fetch("header_variants"))
    assert_equal({ "name" => ["LET TO SURREY", "LET TO CITIZENS"] }, document(HENRY).metadata.fetch("header_variants"))
    refute document(HARM3).metadata.key?("header_variants")
  end

  def test_the_composition_period_dates_the_document
    require_fixtures!
    blick = document(BLICK2).metadata
    assert_equal({ "not_before" => 850, "not_after" => 950, "raw" => "O2 (Helsinki period of composition)",
                   "class" => "composition" }, blick.fetch("date"))
    assert_equal({ "label" => "O3", "not_before" => 950, "not_after" => 1050 }, blick.fetch("manuscript_period"))
    assert_equal({ "not_after" => 850, "raw" => "O1 (Helsinki period of composition)", "class" => "composition" },
                 document(HARM3).metadata.fetch("date"))
  end

  def test_an_unknown_composition_dates_by_the_manuscript_without_a_class
    require_fixtures!
    vespd = document(VESPD33).metadata
    assert_equal "MX/1", vespd.fetch("period")
    refute vespd.key?("composition_period")
    assert_equal({ "not_before" => 1150, "not_after" => 1250, "raw" => "M1 (Helsinki period of the manuscript)" },
                 vespd.fetch("date"))
  end

  # --- store: idempotent double-load ------------------------------------------------

  def test_loads_idempotently_into_the_store
    require_fixtures!
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: SLUG, name: "Helsinki", adapter_class: "Nabu::Adapters::Helsinki",
                                        license_class: "research_private")
    first = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: tree, full: true)
    assert_equal 10, first.added
    assert_equal 0, first.errored
    assert_equal 22, catalog[:passages].count
    second = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: tree, full: true)
    assert_equal 0, second.errored
    assert_equal 10, second.skipped, "a byte-identical reload skips every document"
    assert_equal 22, catalog[:passages].count
    assert_equal [1], catalog[:passages].distinct.select_map(:revision)
  end

  # --- registry round-trip (runs without bytes) ----------------------------------

  def test_registry_resolves_the_source_wired
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry[SLUG]
    refute_nil entry, "#{SLUG} must be registered in config/sources/"
    assert_equal Nabu::Adapters::Helsinki, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-20"
  end

  private

  def require_fixtures!
    return if Nabu::TestSupport.local_fixtures?(SLUG)

    skip "#{SLUG} local fixtures absent (OTA Academic Use: no redistribution — bytes never in git)"
  end

  def tree = File.join(Nabu::TestSupport.local_fixtures(SLUG), "tree")

  def document(urn)
    @documents ||= {}
    @documents[urn] ||= begin
      ref = adapter.discover(tree).find { |r| r.id == urn } || flunk("discover must yield #{urn}")
      adapter.parse(ref)
    end
  end

  def tails(document) = document.map { |p| p.urn.delete_prefix("#{document.urn}:") }
end
