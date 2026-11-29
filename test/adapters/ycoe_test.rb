# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "digest"

# YCOE adapter tests: the York-Toronto-Helsinki Parsed Corpus of Old
# English Prose on the penn-psd family's :ppche profile. The corpus is
# research_private (no redistribution beyond citation), so its bytes NEVER
# enter the public repo: the samples live under the gitignored
# local/fixtures/ycoe/ (tree/ mirrors the unpacked zip; README with the
# re-cut recipe) and every data-bearing case skips when they are absent —
# the pcmep restricted-fixture mold.
class YcoeTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  SLUG = "ycoe"
  ZIP_URL = Nabu::Adapters::Ycoe::ZIP_URL
  AUGUST = "urn:nabu:ycoe:coaugust"
  # The file name with its Helsinki period (codocu2.o12 and codocu2.o2 are
  # two files whose trees share the bare name).
  CATHOM = "urn:nabu:ycoe:cocathom1.o3"
  AELHOM = "urn:nabu:ycoe:coaelhom.o3"
  CHRON = "urn:nabu:ycoe:cochronA.o23"
  SOLSAT = "urn:nabu:ycoe:cosolsat1.o4"

  # --- conformance hooks (data-bearing → skip when the local fixtures absent) --

  def conformance_adapter = Nabu::Adapters::Ycoe.new

  def conformance_workdir
    require_fixtures!
    tree
  end

  def conformance_expected_source_id = SLUG

  def adapter = Nabu::Adapters::Ycoe.new

  # --- manifest and fetch contract (run without bytes) --------------------------

  def test_manifest_is_research_private_with_the_verbatim_terms
    manifest = Nabu::Adapters::Ycoe.manifest
    assert_equal SLUG, manifest.id
    assert_equal "research_private", manifest.license_class
    assert_includes manifest.license, "User will not redistribute the YCOE to others except in limited " \
                                      "passages under the ordinary standards of scholarly citation"
    assert_includes manifest.license, "To use and to make personal copies of any part of the data " \
                                      "collections only for the purposes of non-commercial research or teaching"
    assert_includes manifest.license, "Academic Use"
    assert_equal "penn-psd", manifest.parser_family
    assert_equal "https://llds.ling-phil.ox.ac.uk/llds/xmlui/handle/20.500.14106/2462", manifest.upstream_url
  end

  def test_the_fetch_is_the_pinned_llds_bitstream
    assert_equal "https://llds.ling-phil.ox.ac.uk/llds/xmlui/bitstream/handle/20.500.14106/2462/" \
                 "2462.zip?sequence=4&isAllowed=y", ZIP_URL
    assert_equal "cf2befe23e8f5a97cd541e25b4ce5857e997f2263e7232ec5251e490b72eb460",
                 Nabu::Adapters::Ycoe::ZIP_SHA256
    assert_equal :http_zip, Nabu::Adapters::Ycoe.remote_probe_strategy
    assert_equal [ZIP_URL], Nabu::Adapters::Ycoe.http_probe_targets.map(&:zip_url)
    assert_empty Nabu::Adapters::Ycoe.materialized_paths, "the unpacked zip IS upstream's tree"
  end

  def test_fetch_aborts_on_a_sha_pin_mismatch_with_the_tree_untouched
    stub_request(:get, ZIP_URL).to_return(status: 200, body: zip_of({ "ycoe/README.htm" => "<p>x</p>\n" }))
    Dir.mktmpdir do |workdir|
      error = assert_raises(Nabu::FetchError) { adapter.fetch(workdir) }
      assert_match(/sha256 pin/, error.message)
      assert_empty Dir.children(workdir), "a pin miss aborts BEFORE any tree mutation"
    end
  end

  def test_fetch_wraps_http_failure_in_fetch_error
    stub_request(:get, ZIP_URL).to_return(status: 500)
    Dir.mktmpdir { |workdir| assert_raises(Nabu::FetchError) { adapter.fetch(workdir) } }
  end

  def test_the_pre_fetch_workdir_discovers_nothing
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end

  # --- fetch → discover over the real layout (data-bearing) ----------------------

  def test_fetch_unwraps_the_ycoe_directory_and_discovers_in_place
    require_fixtures!
    body = zip_of(Dir.glob("**/*", base: tree).select { |rel| File.file?(File.join(tree, rel)) }
                     .to_h { |rel| ["ycoe/#{rel}", File.binread(File.join(tree, rel))] })
    stub_request(:get, ZIP_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |workdir|
      fetcher = Nabu::Adapters::Ycoe.new(pin: Digest::SHA256.hexdigest(body))
      assert_equal Digest::SHA256.hexdigest(body), fetcher.fetch(workdir).sha
      assert_equal [AELHOM, AUGUST, CATHOM, CHRON, SOLSAT], fetcher.discover(workdir).map(&:id)
    end
  end

  # --- discover (data-bearing) -----------------------------------------------------

  def test_discover_mints_one_document_per_psd_file_named_as_upstream_names_it
    require_fixtures!
    refs = adapter.discover(tree).to_a
    assert_equal [AELHOM, AUGUST, CATHOM, CHRON, SOLSAT], refs.map(&:id)
    cathom = refs.find { |r| r.id == CATHOM }
    assert_equal "psd/cocathom1.o3.psd", cathom.metadata.fetch("file")
    assert_equal "o3", cathom.metadata.fetch("helsinki_period")
    assert_nil refs.find { |r| r.id == AUGUST }.metadata["helsinki_period"], "a non-Helsinki text has no extension"
  end

  def test_every_other_grain_is_skipped_by_rule_with_its_note
    require_fixtures!
    skips = adapter.discovery_skips(tree)
    assert_equal 5, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |n| n.start_with?("pos/coaugust.pos:") && n.include?("part-of-speech") })
    assert(skips.notes.any? { |n| n.start_with?("info/YcoeTextInfo.htm:") && n.include?("mined") })
    assert(skips.notes.any? { |n| n.start_with?("info/YcoeText.htm:") })
    assert(skips.notes.any? { |n| n.start_with?("doc/annotation/fix-codes.prl:") })
    assert(skips.notes.any? { |n| n.start_with?("README.htm:") })
  end

  # --- parse (data-bearing) ----------------------------------------------------------

  def test_passage_censuses_and_citations
    require_fixtures!
    counts = refs.to_h { |ref| [ref.id, adapter.parse(ref).size] }
    assert_equal({ AELHOM => 5, AUGUST => 3, CATHOM => 7, CHRON => 2, SOLSAT => 2 }, counts)
    assert_equal(%w[Aug:1.2 Aug:3.3 Aug:4.4], tails(document(AUGUST)))
    assert_equal "+ACHom_I,_1:178.1.2", tails(document(CATHOM)).first, "the ID after the file name, verbatim"
    assert_equal(%w[ChronA_[Plummer]:0.1.2 ChronA_[Plummer]:0.1.3], tails(document(CHRON)),
                 "the scribe rides the ID's file part (cochronA-1), never the urn")
    assert_equal "cochronA-1,ChronA_[Plummer]:0.1.2", document(CHRON).first.annotations.fetch("id")
    assert_equal "ang", document(AUGUST).language
  end

  def test_the_surface_decodes_the_letters_and_drops_emendation_marks
    require_fixtures!
    first = document(AUGUST).first.text
    assert first.start_with?("Augustinus sæde on his"), first
    assert_includes first, "þæt nan"
    assert_includes first, "Godes æ,"
    refute_match(/\+[a-zA-Z]/, first)
    solsat = document(SOLSAT).passages[1].text
    assert_includes solsat, "Sage me", "the $ emendation mark leaves the surface"
    refute_includes solsat, "$"
  end

  def test_tokens_carry_decoded_forms_tags_and_the_emendation_flag
    require_fixtures!
    tokens = document(AUGUST).first.annotations.fetch("tokens")
    assert_includes tokens, { "form" => "sæde", "pos" => "VBD" }
    assert_includes tokens, { "form" => "cwidbocan", "pos" => "N", "morph" => "D" }
    assert_includes tokens, { "code" => "T06950000100,1" }, "the DOE identifier rides the code lane"
    assert_includes tokens, { "tag" => "NP-NOM", "empty" => "*T*-1" }
    sage = document(SOLSAT).passages[1].annotations.fetch("tokens").find { |t| t["form"] == "Sage" }
    assert_equal({ "form" => "Sage", "pos" => "VBI", "emended" => true }, sage)
    assert_includes document(AUGUST).first.annotations.fetch("tree"), "(VBD s+ade)", "the tree stays verbatim"
  end

  def test_an_undefined_code_stays_verbatim_and_is_counted_on_the_document
    require_fixtures!
    cathom = document(CATHOM)
    euan = cathom.passages.last
    assert_equal "+ACHom_I,_13:283.67.2413", euan.urn.delete_prefix("#{CATHOM}:")
    assert_includes euan.text, "+Euan", "+E is not in the corpus's table — kept verbatim"
    assert_equal({ "+E" => 1 }, cathom.metadata.fetch("undefined_codes"))
    refute document(AUGUST).metadata.key?("undefined_codes"), "none found, no key"
  end

  def test_a_malformed_tree_is_set_aside_by_rule_and_recorded
    require_fixtures!
    cathom = document(CATHOM)
    refute_includes tails(cathom), "+ACHom_I,_1:183.133.130"
    aside = cathom.metadata.fetch("set_aside_trees")
    assert_equal 1, aside.size
    assert_equal "cocathom1,+ACHom_I,_1:183.133.130", aside.first.fetch("id")
    assert_match(/mixes atoms and subtrees/, aside.first.fetch("reason"))
    assert_equal [1, 2, 3, 4, 5, 6, 8], cathom.map(&:sequence), "the set-aside tree keeps its ordinal"
  end

  def test_a_tree_without_an_id_takes_its_predecessors_ref_with_a_suffix
    require_fixtures!
    aelhom = document(AELHOM)
    assert_equal(%w[+AHom_4:188.623 +AHom_4:188.624 +AHom_4:188.624-2 +AHom_4:188.626 +AHom_4:188.627],
                 tails(aelhom))
    assert_equal [{ "after" => "coaelhom,+AHom_4:188.624", "id" => "coaelhom,+AHom_4:188.624-2" }],
                 aelhom.metadata.fetch("unnumbered_trees")
    assert_equal "and his wepna him ætbræd", aelhom.passages[2].text
  end

  # --- mined axes (data-bearing) -------------------------------------------------------

  def test_the_text_information_record_rides_the_document
    require_fixtures!
    cathom = document(CATHOM)
    metadata = cathom.metadata
    assert_equal "Ælfric's Catholic Homilies I", cathom.title
    assert_equal "ÆCHom I", metadata.fetch("doe_short_title")
    assert_equal "B1.1.2 - B1.1.42", metadata.fetch("cameron_number")
    assert_equal "s. x/xi", metadata.fetch("manuscript_date")
    assert_equal 106_173, metadata.fetch("word_count")
    assert_equal "West Saxon", metadata.fetch("dialect")
    assert_equal "Homilies", metadata.fetch("genre")
    assert_equal "No", metadata.fetch("latin_translation")
    assert_equal "psd/cocathom1.o3.psd", metadata.fetch("file")
  end

  def test_the_ker_manuscript_date_is_the_document_date
    require_fixtures!
    metadata = document(CHRON).metadata
    assert_equal "s. ix/x-x2", metadata.fetch("manuscript_date")
    assert_equal({ "not_before" => 801, "not_after" => 1000, "raw" => "s. ix/x-x2" }, metadata.fetch("date"))
    assert_equal({ "label" => "O2", "not_before" => 850, "not_after" => 950 }, metadata.fetch("composition_period"))
    assert_equal({ "label" => "O3", "not_before" => 950, "not_after" => 1050 }, metadata.fetch("manuscript_period"))
  end

  def test_without_a_ker_date_the_composition_period_dates_the_document
    require_fixtures!
    metadata = document(AELHOM).metadata
    refute metadata.key?("manuscript_date"), "Pope's edition: 'various, see edition', no date row"
    assert_equal({ "not_before" => 950, "not_after" => 1050, "raw" => "O3 (Helsinki period of composition)",
                   "class" => "composition" }, metadata.fetch("date"))
  end

  def test_an_info_record_filed_under_a_variant_name_still_joins
    require_fixtures!
    metadata = document(SOLSAT).metadata
    assert_equal "cosolsat1.ox4", metadata.fetch("info_file_name"), "upstream's own spelling, kept"
    assert_equal "o4", metadata.fetch("helsinki_period"), "the file name governs the period"
    refute_nil metadata["cameron_number"]
  end

  # --- store: idempotent double-load ------------------------------------------------

  def test_loads_idempotently_into_the_store
    require_fixtures!
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: SLUG, name: "YCOE", adapter_class: "Nabu::Adapters::Ycoe",
                                        license_class: "research_private")
    first = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: tree, full: true)
    assert_equal 5, first.added
    assert_equal 0, first.errored
    assert_equal 19, catalog[:passages].count
    second = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: tree, full: true)
    assert_equal 0, second.errored
    assert_equal 5, second.skipped, "a byte-identical reload skips every document"
    assert_equal 19, catalog[:passages].count
    assert_equal [1], catalog[:passages].distinct.select_map(:revision)
  end

  # --- registry round-trip (runs without bytes) ----------------------------------

  def test_registry_resolves_the_source_wired
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry[SLUG]
    refute_nil entry, "#{SLUG} must be registered in config/sources/"
    assert_equal Nabu::Adapters::Ycoe, entry.adapter_class
    assert entry.wired, "live since the verified first sync (2026-11-29)"
  end

  private

  def require_fixtures!
    return if Nabu::TestSupport.local_fixtures?(SLUG)

    skip "#{SLUG} local fixtures absent (YCOE conditions of use: no redistribution — bytes never in git)"
  end

  def tree = File.join(Nabu::TestSupport.local_fixtures(SLUG), "tree")

  def refs = adapter.discover(tree).to_a

  def document(urn)
    ref = refs.find { |r| r.id == urn } || flunk("discover must yield #{urn}")
    adapter.parse(ref)
  end

  def tails(document) = document.map { |p| p.urn.delete_prefix("#{document.urn}:") }

  # A zip of { member name => body } (the ptg zip-shape mold).
  def zip_of(members)
    Dir.mktmpdir do |dir|
      staging = File.join(dir, "staging")
      members.each do |name, body|
        path = File.join(staging, name)
        FileUtils.mkdir_p(File.dirname(path))
        File.binwrite(path, body)
      end
      Nabu::Shell.run("zip", "-q", "-r", File.join(dir, "out.zip"), *members.keys, chdir: staging)
      File.binread(File.join(dir, "out.zip"))
    end
  end
end
