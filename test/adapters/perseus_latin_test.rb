# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# PerseusLatin adapter tests (P7-3). PerseusDL's canonical-latinLit is the
# structural twin of canonical-greekLit, so the adapter is the documented
# one-line SUBCLASS of Perseus (its header spells out the exact shape): only
# NAMESPACE shifts to "latinLit", flipping the manifest to perseus-latin, the
# language tag to "lat", and the edition-slug rule to perseus-lat<n>. Everything
# else — discover/parse/fetch, __cts__.xml title resolution, highest-version
# selection — is inherited unchanged and already exercised by PerseusTest, so
# this file focuses on the namespace delta plus the shared conformance suite.
#
# Fixtures: the checked-in latinLit sample (stoa0045 — Ausonius' Genethliacon,
# Cicero-era stoa content) fetched at P2-1, living under the SAME perseus/
# fixture dir as the greekLit sample. No network.
class PerseusLatinTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("perseus") # NABU_FIXTURE_DIR-aware (fixtures:check)
  LATIN_WORKDIR = File.join(FIXTURES, "latinLit")

  AUSONIUS_URN = "urn:cts:latinLit:stoa0045.stoa013.perseus-lat2"
  # P4-fallback fixtures (P9-2): legacy pre-P5 TEI, recovered by the parser's
  # P4 ladder — lb-numbered verse and a milestone-cited Livy book.
  DIRAE_CLASS_URN = "urn:cts:latinLit:phi0692.phi012.perseus-lat1"
  LIVY_URN = "urn:cts:latinLit:phi0914.phi0011.perseus-lat3"
  # A name-union replacementPattern step (the 2026-11-13 quarantine review):
  # .../tei:div[@n='$1']/*[self::tei:p or self::tei:l][@n='$2'].
  BISSULA_URN = "urn:cts:latinLit:stoa0045.stoa001.perseus-lat2"

  # --- AdapterConformance hooks -------------------------------------------

  def conformance_adapter
    Nabu::Adapters::PerseusLatin.new
  end

  def conformance_workdir
    LATIN_WORKDIR
  end

  def conformance_expected_source_id
    "perseus-latin"
  end

  # --- manifest -----------------------------------------------------------

  def test_manifest_is_the_latinlit_manifest
    manifest = Nabu::Adapters::PerseusLatin.manifest
    assert_equal "perseus-latin", manifest.id
    assert_equal "Perseus Digital Library — canonical Latin literature", manifest.name
    assert_equal "CC BY-SA 4.0", manifest.license
    assert_equal "attribution", manifest.license_class
    assert_equal "https://github.com/PerseusDL/canonical-latinLit", manifest.upstream_url
    assert_equal "epidoc", manifest.parser_family
  end

  def test_instance_manifest_agrees_with_class_manifest
    assert_equal Nabu::Adapters::PerseusLatin.manifest, Nabu::Adapters::PerseusLatin.new.manifest
  end

  # The whole point of the subclass: a distinct upstream identity from the
  # greekLit parent, resolved purely from the flipped NAMESPACE.
  def test_manifest_is_distinct_from_the_greeklit_parent
    refute_equal Nabu::Adapters::Perseus.manifest, Nabu::Adapters::PerseusLatin.manifest
  end

  # --- discover -----------------------------------------------------------

  def test_discover_finds_the_lat_editions_with_lat_language_refs
    refs = Nabu::Adapters::PerseusLatin.new.discover(LATIN_WORKDIR).to_a
    # The eng fixtures (phi1351, stoa0058) are translations: skipped with the
    # default flag. The two P4 lat fixtures are ordinary editions.
    assert_equal [DIRAE_CLASS_URN, LIVY_URN, BISSULA_URN, AUSONIUS_URN], refs.map(&:id).sort

    ref = refs.find { |r| r.id == AUSONIUS_URN }
    assert_equal "perseus-latin", ref.source_id
    assert_equal "lat", ref.metadata["language"]
    assert_equal "Genethliacon ad Ausonium Nepotem", ref.metadata["title"]
    assert File.absolute_path?(ref.path), "path must be absolute: #{ref.path.inspect}"
    assert File.file?(ref.path), "path must exist: #{ref.path.inspect}"
  end

  def test_discover_returns_an_enumerator_without_a_block
    assert_kind_of Enumerator, Nabu::Adapters::PerseusLatin.new.discover(LATIN_WORKDIR)
  end

  # The latinLit urn namespace and the perseus-lat<n> slug rule both fall out of
  # NAMESPACE alone — assert them together on a synthetic tree so the delta is
  # pinned independently of the single checked-in edition.
  def test_discover_uses_latinlit_urns_and_skips_translations
    Dir.mktmpdir do |dir|
      work = File.join(dir, "data", "phi9999", "phi001")
      FileUtils.mkdir_p(work)
      FileUtils.touch(File.join(work, "phi9999.phi001.perseus-lat1.xml"))
      FileUtils.touch(File.join(work, "phi9999.phi001.perseus-lat2.xml"))
      FileUtils.touch(File.join(work, "phi9999.phi001.perseus-eng2.xml"))
      FileUtils.touch(File.join(work, "phi9999.phi001.perseus-grc2.xml"))
      refs = Nabu::Adapters::PerseusLatin.new.discover(dir).to_a
      # perseus-lat2 wins (highest version); eng translation and the grc edition
      # (wrong language for this namespace) are both filtered out.
      assert_equal ["urn:cts:latinLit:phi9999.phi001.perseus-lat2"], refs.map(&:id)
    end
  end

  # --- parse --------------------------------------------------------------

  def test_parse_round_trips_the_ausonius_genethliacon
    adapter = Nabu::Adapters::PerseusLatin.new
    ref = adapter.discover(LATIN_WORKDIR).find { |r| r.id == AUSONIUS_URN }
    document = adapter.parse(ref)
    assert_equal AUSONIUS_URN, document.urn
    assert_equal "lat", document.language
    assert_equal "Genethliacon ad Ausonium Nepotem", document.title
    assert_equal 28, document.size
    assert_equal "#{AUSONIUS_URN}:1", document.first.urn
    # Opening hexameter of the Genethliacon.
    assert_equal "carmina prima tibi eum iam puerilibus annis", document.first.text
  end

  # The P4 fallback through the full adapter path (P9-2): Livy's legacy
  # book/chapter/section milestones mint, praefatio chapter included.
  def test_parse_round_trips_the_p4_livy_fixture
    adapter = Nabu::Adapters::PerseusLatin.new
    ref = adapter.discover(LATIN_WORKDIR).find { |r| r.id == LIVY_URN }
    document = adapter.parse(ref)
    assert_equal LIVY_URN, document.urn
    assert_equal "lat", document.language
    assert_equal 30, document.size
    assert_equal "#{LIVY_URN}:1.pr.1", document.first.urn
    assert_includes document.first.text, "facturusne operae pretium sim"
  end

  # De Bissula cites a prose preface paragraph and verse lines through ONE
  # union step ("*[self::tei:p or self::tei:l]"): the subtype pass trips on
  # its depth, and the structural retry now reads the union as the xpath
  # engine would — both element kinds, bound by @n under the poem div.
  def test_parse_round_trips_the_union_step_bissula
    adapter = Nabu::Adapters::PerseusLatin.new
    ref = adapter.discover(LATIN_WORKDIR).find { |r| r.id == BISSULA_URN }
    document = adapter.parse(ref)
    assert_equal 41, document.size
    citations = document.map { |p| p.urn.delete_prefix("#{BISSULA_URN}:") }
    assert_equal %w[pr.1 1.1 1.2 1.3 1.4 1.5 1.6 2.1], citations.first(8)
    assert document.first.text.start_with?("Pervincis tandem et operta musarum mearum"), document.first.text[0, 60]
    assert_equal "UT voluisti, Paule, cunctos Bissulae versus habes,", document.to_a[1].text
  end

  # --- registry round-trip ------------------------------------------------

  # wired: false until the owner-initiated first sync, but the entry must
  # still resolve (the registry loads disabled sources too).
  def test_registry_resolves_perseus_latin_and_manifest_agrees
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["perseus-latin"]
    refute_nil entry, "perseus-latin must be registered in config/sources/"
    assert_equal Nabu::Adapters::PerseusLatin, entry.adapter_class
    assert_equal "perseus-latin", entry.manifest.id
    assert_equal Nabu::Adapters::PerseusLatin.manifest, entry.manifest
  end

  # --- the greek sibling is unaffected ------------------------------------

  def test_greek_parent_manifest_and_namespace_are_unchanged
    assert_equal "perseus-greek", Nabu::Adapters::Perseus.manifest.id
    assert_equal "greekLit", Nabu::Adapters::Perseus::NAMESPACE
    greek = Nabu::Adapters::Perseus.new.discover(File.join(FIXTURES, "greekLit")).to_a
    assert(greek.all? { |ref| ref.id.include?(":greekLit:") }, "greek discover must stay in the greekLit namespace")
    assert(greek.all? { |ref| ref.metadata["language"] == "grc" })
  end

  # --- superseded attic copies ------------------------------------------------
  #
  # Upstream retired Cicero's Cato Maior eng1 (Falconer) for eng2, the same
  # translation re-encoded with div citation. The attic keeps eng1, whose
  # header declares div citation over a body cited by milestones: the
  # parser's milestone retry cites it by its chapters and sections, and it
  # loads as a retained document. An attic copy that still does not parse
  # while a live edition of the same language stands beside it in the work
  # is a superseded copy — skipped by rule, naming the successor — never a
  # quarantine counted on every sync.
  ATTIC_FIXTURE = File.join(FIXTURES, "attic", "latinLit")
  CATO_ENG1 = "urn:cts:latinLit:phi0474.phi051.perseus-eng1"
  CATO_ENG2 = "urn:cts:latinLit:phi0474.phi051.perseus-eng2"
  CATO_ENG1_FILE = File.join(ATTIC_FIXTURE, "retired", "data", "phi0474", "phi051",
                             "phi0474.phi051.perseus-eng1.xml")

  def attic_adapter = Nabu::Adapters::PerseusLatin.new(translations: true)

  # A workdir with the fixture's live tree (when +live+) and its retired
  # half under .attic/; +retired+ rewrites the retired copy's text.
  def with_attic_workdir(live: true, retired: nil)
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(ATTIC_FIXTURE, "live", "data"), dir) if live
      FileUtils.mkdir_p(File.join(dir, ".attic"))
      FileUtils.cp_r(File.join(ATTIC_FIXTURE, "retired", "data"), File.join(dir, ".attic"))
      if retired
        copy = File.join(dir, ".attic", "data", "phi0474", "phi051", File.basename(CATO_ENG1_FILE))
        File.write(copy, retired.call(File.read(copy)))
      end
      yield dir
    end
  end

  def test_an_attic_copy_cited_by_milestones_loads_beside_its_live_successor
    with_attic_workdir do |dir|
      refs = attic_adapter.discover_with_attic(dir).to_a
      assert_equal [CATO_ENG2, CATO_ENG1], refs.map(&:id)
      retained = refs.find { |ref| ref.id == CATO_ENG1 }
      assert retained.metadata[Nabu::Adapter::RETAINED_KEY]
      assert_equal %W[#{CATO_ENG1}:1.1 #{CATO_ENG1}:1.2 #{CATO_ENG1}:1.3],
                   attic_adapter.parse(retained).passages.map(&:urn)
      assert_equal 3, attic_adapter.parse(refs.first).passages.size, "the live successor loads"
    end
  end

  def test_the_same_file_live_or_without_a_successor_loads_too
    Dir.mktmpdir do |dir|
      live = File.join(dir, "data", "phi0474", "phi051")
      FileUtils.mkdir_p(live)
      FileUtils.cp(CATO_ENG1_FILE, live)
      ref = attic_adapter.discover(dir).first
      assert_equal 3, attic_adapter.parse(ref).passages.size
    end
    with_attic_workdir(live: false) do |dir|
      ref = attic_adapter.discover_with_attic(dir).first
      assert ref.metadata[Nabu::Adapter::RETAINED_KEY]
      assert_equal 3, attic_adapter.parse(ref).passages.size
    end
  end

  # String surgery on the retired copy (never a hand-written fixture): with
  # its milestones gone nothing in it is citable.
  NO_MILESTONES = ->(xml) { xml.gsub(%r{<milestone [^>]*/>}, "") }

  def test_an_attic_copy_that_does_not_parse_beside_a_live_successor_is_skipped_by_rule
    with_attic_workdir(retired: NO_MILESTONES) do |dir|
      retained = attic_adapter.discover_with_attic(dir).find { |ref| ref.id == CATO_ENG1 }
      skipped = assert_raises(Nabu::DocumentSkipped) { attic_adapter.parse(retained) }
      assert_match(/phi0474\.phi051\.perseus-eng1\.xml: superseded attic copy that does not parse \(no citable/,
                   skipped.message)
      assert_match(/the live phi0474\.phi051\.perseus-eng2\.xml holds the work in eng\z/, skipped.message)
      assert_equal "superseded attic copy", skipped.reason
    end
  end

  def test_an_unparseable_attic_copy_without_a_successor_still_quarantines
    with_attic_workdir(live: false, retired: NO_MILESTONES) do |dir|
      ref = attic_adapter.discover_with_attic(dir).first
      assert ref.metadata[Nabu::Adapter::RETAINED_KEY]
      assert_raises(Nabu::ParseError) { attic_adapter.parse(ref) }
    end
  end
end
