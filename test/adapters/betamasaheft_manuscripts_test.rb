# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Nabu::Adapters::BetamasaheftManuscripts: the Beta maṣāḥǝft catalogue of
# Ethiopian manuscripts — catalogue descriptions (TEI msDesc) whose
# quotations (incipits, explicits, colophons, additions) and transcriptions
# are the passages, dated from origDate and placed from origPlace through
# the Places/Institutions authority records. Fixture: seven real records,
# the two rejected grains (a CC BY-NC record, the repo-root packaging
# file) and five real authority records — see
# test/fixtures/betamasaheft-manuscripts/README.md.
class BetamasaheftManuscriptsTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  PREFIX = "urn:nabu:betamasaheft-manuscripts:"
  SENKESSAR = "#{PREFIX}BLorient666".freeze
  HOURS = "#{PREFIX}BLorient557".freeze
  MERAF = "#{PREFIX}MSL008".freeze
  MATARA = "#{PREFIX}RIE68".freeze
  ADULIS = "#{PREFIX}RIE276".freeze
  FRAGMENT = "#{PREFIX}ADSfragm16".freeze
  LINCEI = "#{PREFIX}ANLcr50".freeze

  def conformance_adapter = Nabu::Adapters::BetamasaheftManuscripts.new

  def conformance_workdir = Nabu::TestSupport.fixtures("betamasaheft-manuscripts")

  def conformance_expected_source_id = "betamasaheft-manuscripts"

  # A catalogue-only record is a document without passages (hmml precedent).
  def conformance_metadata_only?(document) = document.metadata["text_layer"] == "none"

  def adapter = conformance_adapter

  def workdir = conformance_workdir

  # -- discover: the selection rule -----------------------------------------------

  def test_discover_yields_every_by_sa_record_sorted_and_never_the_authorities
    ids = adapter.discover(workdir).map(&:id)
    assert_equal [FRAGMENT, HOURS, SENKESSAR, MERAF, ADULIS, MATARA, LINCEI].sort, ids
    refute(ids.any? { |id| id.include?("LOC") || id.include?("INS") }, "authority records are not documents")
  end

  def test_rejected_grains_skip_by_rule_and_are_named
    skips = adapter.discovery_skips(workdir)
    assert_equal 2, skips.skipped_by_rule, "repo.xml (no record) + JRyl15 (CC BY-NC in-file)"
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |n| n.include?("1 records licensed CC BY-NC") })
    assert(skips.notes.any? { |n| n.include?("1 files that are not manuscript records") })
  end

  def test_a_record_under_any_other_licence_is_unrecognized_loudly
    Dir.mktmpdir("nabu-bm-ms") do |dir|
      body = File.read(File.join(workdir, "Abennat", "MSL008.xml"))
                 .sub(%r{creativecommons\.org/licenses/by-sa/4\.0/}, "creativecommons.org/licenses/by-nd/4.0/")
      File.write(File.join(dir, "MSL008.xml"), body)
      skips = adapter.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
      assert_empty adapter.discover(dir).to_a
    end
  end

  def test_manifest_is_attribution_per_the_in_file_grant
    assert_equal "attribution", adapter.manifest.license_class
    assert_match(/CC BY-SA 4\.0/, adapter.manifest.license)
    assert_equal 3, Nabu::Adapters::BetamasaheftManuscripts.upstream_repo_urls.size
    assert_equal ["authority"], Nabu::Adapters::BetamasaheftManuscripts.materialized_paths
  end

  # -- passages: the quotations ------------------------------------------------------

  def test_colophons_cite_their_own_id_and_point_at_the_work
    document = parse(HOURS)
    colophon = document.find { |p| p.urn == "#{HOURS}:coloph1" } || flunk("no colophon")
    assert_equal "gez", colophon.language
    assert_equal "colophon", colophon.annotations["kind"]
    assert_equal "ms_i1", colophon.annotations["item"]
    assert_equal "LIT1961Mashaf", colophon.annotations["work"]
    assert_equal "133r", colophon.annotations["locus"]
    assert_match(/\Aዝንቱ፡ መጽሐፍ፡ ሰዓታተ፡ ሌሊት፡/, colophon.text)
    assert_equal %w[coloph1 a3 a6], document.map { |p| p.urn.split(":").last }, "document order"
  end

  def test_incipits_cite_their_msitem
    incipit = parse(LINCEI).first
    assert_equal "#{LINCEI}:ms_i1.1.incipit", incipit.urn
    assert_equal "incipit", incipit.annotations["kind"]
    assert_equal "7v", incipit.annotations["locus"]
  end

  def test_cataloguer_english_beside_a_quotation_is_kept_and_flagged
    colophon = parse(MERAF).first
    assert_equal "ይህ መጽሐፍ የመንዝ ሞገስ ነው (f.56)", colophon.text
    assert colophon.annotations["mixed_script"]
  end

  def test_additions_quote_their_q_text_with_the_addition_type
    document = parse(SENKESSAR)
    note = document.find { |p| p.urn == "#{SENKESSAR}:a1" } || flunk("no a1")
    assert_equal "addition", note.annotations["kind"]
    assert_equal "OwnershipNote", note.annotations["addition_type"]
    assert_equal "ስንክሳር፡ ዘቅዱስ፡ መድኃኔ፡ ዓለም።", note.text, "the q text, its placeName kept, verbatim"
    assert_equal "3r", note.annotations["locus"]
    scribe = document.find { |p| p.urn == "#{SENKESSAR}:e1" }
    assert_equal "ዘሰርፀ፡ ክርስቶስ፡", scribe.text
    assert_nil(document.find { |p| p.urn == "#{SENKESSAR}:e2" }, "an addition described only in English yields nothing")
  end

  def test_the_tigre_explicit_is_taken_as_tig
    document = parse(LINCEI)
    assert(document.any? { |p| p.language == "amh" }, "the Amharic incipit is taken as amh")
    explicit = document.find { |p| p.urn == "#{LINCEI}:ms_i1.2.explicit" } || flunk("no Tigre explicit")
    assert_equal "tig", explicit.language
    assert_nil document.metadata["skipped_units"], "nothing in the record lacks a registry node"
  end

  def test_tigrinya_tagged_ti_is_stored_under_its_registry_code_tir
    document = parse_relabelled(LINCEI, from: 'xml:lang="tig"', to: 'xml:lang="ti"')
    explicit = document.find { |p| p.urn.end_with?(":ms_i1.2.explicit") } || flunk("no explicit")
    assert_equal "tir", explicit.language
  end

  # The stray tags of the held catalogue, read record by record
  # (2026-12-21): "Gez" and "get" tag Gǝʿǝz text; ar, grc and he tag
  # Arabic, Greek and Hebrew written in Ethiopic script (a Greek Paschal
  # troparion, Psalm 1, an Arabic creed) — the text's own language.
  def test_stray_tags_that_name_the_texts_language_are_taken
    { "Gez" => "gez", "get" => "gez", "ar" => "ara", "grc" => "grc", "he" => "heb" }.each do |tag, code|
      document = parse_relabelled(LINCEI, from: 'xml:lang="tig"', to: "xml:lang=\"#{tag}\"")
      explicit = document.find { |p| p.urn.end_with?(":ms_i1.2.explicit") } || flunk("no explicit for #{tag}")
      assert_equal code, explicit.language, tag
      assert_nil document.metadata["skipped_units"], tag
    end
  end

  # "sv" tags a Swedish sentence quoting one Ethiopic word: a description,
  # not Ethiopic-script text — it stays skipped, named.
  def test_a_swedish_description_tag_still_skips_by_rule
    document = parse_relabelled(LINCEI, from: 'xml:lang="tig"', to: 'xml:lang="sv"')
    assert(document.metadata["skipped_units"].any? { |s| s["language"] == "sv" })
  end

  def test_a_language_without_a_registry_node_skips_by_rule_and_is_named
    document = parse_relabelled(LINCEI, from: 'xml:lang="tig"', to: 'xml:lang="cop"')
    assert(document.all? { |p| %w[gez amh].include?(p.language) })
    skipped = document.metadata["skipped_units"]
    assert(skipped.any? { |s| s["language"] == "cop" }, "the relabelled explicit is named, not dropped silently")
  end

  def test_a_transcription_in_the_body_reads_through_the_works_citation_scheme
    document = parse(FRAGMENT)
    units = document.select { |p| p.annotations["kind"] == "edition" }
    refute_empty units
    assert(units.all? { |p| p.urn.start_with?("#{FRAGMENT}:ed.") })
    assert_match(/\Aእፍቂሩ፡ ኪያን፡/, units.first.text)
  end

  def test_a_record_quoting_nothing_is_a_catalogue_only_document
    document = parse(MATARA)
    assert_empty document.to_a
    assert_equal "none", document.metadata["text_layer"]
    assert_equal ["PreAks"], document.metadata["periods"]
  end

  # -- dates -------------------------------------------------------------------------

  def test_origdate_is_the_typed_envelope_with_evidence
    date = parse(SENKESSAR).metadata["date"]
    assert_equal 1667, date["not_before"]
    assert_equal 1682, date["not_after"]
    assert_equal "reign", date["evidence"]
    assert_includes date["raw"], "notBefore=1667 notAfter=1682 evidence=reign"
  end

  def test_iso_astronomical_years_become_signed_historical_years
    date = parse(ADULIS).metadata["date"]
    assert_equal(-247, date["not_before"], "notBefore -0246 is 247 BCE (no year 0)")
    assert_equal(-222, date["not_after"], "notAfter -0221 is 222 BCE")
  end

  # -- places --------------------------------------------------------------------------

  def test_origplace_resolves_through_the_places_record_with_its_own_point
    place = parse(MATARA).metadata["place"]
    assert_equal "LOC4639Matara", place["bm"]
    assert_equal "14.697611, 39.437946", place["geo"]
    assert_equal "low", place["geo_cert"]
    refute_nil place["ancient"]
  end

  def test_origplace_resolves_an_institution
    place = parse(HOURS).metadata["place"]
    assert_equal "INS0330DDQ", place["bm"]
    assert_equal "Dabra Ḍaḥay Qʷǝsqʷām", place["ancient"]
    assert_equal "12.6000, 37.4666", place["geo"]
  end

  def test_the_repository_is_metadata_never_the_origin
    metadata = parse(SENKESSAR).metadata
    assert_nil metadata["place"], "held in London, written in Ethiopia — no origPlace, no place"
    assert_equal "INS00001BL", metadata.dig("repository", "id")
    refute_nil metadata.dig("repository", "name")
    assert_equal({ "value" => metadata.dig("repository", "name") }, metadata.dig("facets", "repository"))
  end

  def test_provenance_prose_names_its_empty_refs
    provenance = parse(HOURS).metadata["provenance"]
    assert_includes provenance, "belonged to Dabra Ḍaḥay Qʷǝsqʷām,", "an authority-held ref reads as its name"
    assert_includes provenance, "[PRS9430Tewodros]", "an unresolved ref stays visible as its id"
  end

  def test_an_unknown_placeholder_repository_names_nothing
    assert_nil parse(MATARA).metadata["repository"]
    assert_nil parse(MATARA).metadata.dig("facets", "repository")
  end

  # -- the work links --------------------------------------------------------------------

  def test_contents_point_at_the_works_shelf
    metadata = parse(SENKESSAR).metadata
    assert_equal ["LIT4035SenkessarDL"], metadata["works"]
    assert_equal ["urn:nabu:betamasaheft-works:LIT4035SenkessarDL"], metadata["related"]
    assert Nabu::Adapters::BetamasaheftManuscripts.reference_edges?
  end

  def test_codicology_rides_the_metadata
    metadata = parse(SENKESSAR).metadata
    assert_equal "Codex", metadata["form"]
    assert_equal ["parchment"], metadata["materials"]
    assert_equal "202", metadata["leaves"]
    assert_equal({ "columns" => "3", "written_lines" => "35 38" }, metadata["layout"])
    assert_equal "http://creativecommons.org/licenses/by-sa/4.0/", metadata["licence_target"]
    assert_equal "Sǝnkǝsār (Maskaram-Yakkātit) (BL Oriental 666)", parse(SENKESSAR).title
  end

  # -- store: idempotent load -------------------------------------------------------------

  def test_loads_idempotently_into_the_store
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "betamasaheft-manuscripts", name: "BM Manuscripts",
                                        adapter_class: "Nabu::Adapters::BetamasaheftManuscripts",
                                        license_class: "attribution")
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: workdir)
    assert_equal 7, first.added
    assert_equal 0, first.errored
    passages = db[:passages].count
    second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: workdir)
    assert_equal 7, second.skipped
    assert_equal passages, db[:passages].count
    assert_equal [1], db[:passages].distinct.select_map(:revision)
  ensure
    db&.disconnect
  end

  # -- fetch (local git only, no network) ------------------------------------------------

  def test_fetch_clones_the_records_and_both_authorities
    Dir.mktmpdir("nabu-bm-ms-fetch") do |root|
      upstreams = {
        records: ["Abennat/MSL008.xml", "repo.xml"],
        places: ["authority/places/4001-5000/LOC4639Matara.xml"],
        institutions: ["authority/institutions/new/INS0972MahdaraSebhat.xml"]
      }.to_h { |name, files| [name, build_repo(File.join(root, name.to_s), files)] }
      work = File.join(root, "canonical")
      ms = adapter
      ms.define_singleton_method(:repo_url) { upstreams[:records] }
      ms.define_singleton_method(:places_url) { upstreams[:places] }
      ms.define_singleton_method(:institutions_url) { upstreams[:institutions] }
      report = ms.fetch(work)

      assert_match(/\A[0-9a-f]{40}\z/, report.sha)
      assert_match(/places [0-9a-f]{12}/, report.notes)
      assert File.file?(File.join(work, "Abennat", "MSL008.xml"))
      assert File.file?(File.join(work, "authority", "places", "LOC4639Matara.xml"))
      refute File.exist?(File.join(work, "icon.png")), "outside the cone"
      document = ms.parse(ms.discover(work).first)
      assert_equal "Māḫdara Sǝbḥāt lǝdatā la-Māryām", document.metadata.dig("repository", "name"),
                   "the fetched institutions clone resolves the repository"
    end
  end

  private

  def parse(urn)
    ref = adapter.discover(workdir).find { |r| r.id == urn } || flunk("no ref #{urn}")
    adapter.parse(ref)
  end

  # The real record with one attribute value swapped, parsed from a copy.
  def parse_relabelled(urn, from:, to:)
    ref = adapter.discover(workdir).find { |r| r.id == urn } || flunk("no ref #{urn}")
    Dir.mktmpdir("nabu-bm-ms-lang") do |dir|
      body = File.read(ref.path)
      assert_includes body, from
      path = File.join(dir, File.basename(ref.path))
      File.write(path, body.sub(from, to))
      fresh = Nabu::Adapters::BetamasaheftManuscripts.new
      fresh.parse(fresh.discover(dir).first)
    end
  end

  # A local upstream repo holding the named fixture files flat at their
  # basenames' directories (authority files land at the repo root).
  def build_repo(dir, files)
    files.each do |rel|
      target = File.join(dir, rel.sub(%r{\Aauthority/[a-z]+/[^/]+/|\Aauthority/[a-z]+/}, ""))
      FileUtils.mkdir_p(File.dirname(target))
      FileUtils.cp(File.join(workdir, rel), target)
    end
    File.binwrite(File.join(dir, "icon.png"), "\x89PNG outside the cone")
    Nabu::Shell.run("git", "init", "-q", dir)
    Nabu::Shell.run("git", "-C", dir, "add", ".")
    Nabu::Shell.run("git", "-C", dir, "-c", "user.email=test@test", "-c", "user.name=test",
                    "commit", "-q", "-m", "seed")
    dir
  end
end
