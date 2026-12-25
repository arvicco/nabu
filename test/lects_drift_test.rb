# frozen_string_literal: true

require "test_helper"

# THE DRIFT GUARD (P57-3): every code a real consumer could pass to
# Nabu::Lects#resolve must land on either (a) an identity bare-anchor lect
# (always valid — codemap.yml's own rule: "Bare-anchor targets need no
# registry entry") or (b) a lect whose non-identity components
# (stage/variety/ortho) are ACTUALLY DEFINED in lects.yml. This guards
# against nabu-lects and config/lect_overrides.yml drifting apart — a
# codemap or override entry pointing at a renamed/removed stage would
# otherwise fail silently (#resolve never raises; it just returns a string,
# by design — see lib/nabu/lects.rb).
#
# The code universe checked here is built from a SMALL SEEDED test store
# (StoreTestDB — NOT the live catalog; CLAUDE.md forbids network/live-db
# reads in tests) plus every codemap.yml key plus every
# config/lect_overrides.yml override target. #assert_codes_resolve_cleanly
# takes a plain Enumerable of codes, so pointing the same guard at a full
# catalog later (e.g. `Nabu::Store::Document.distinct.select_map(:language)`)
# is a one-line swap of the argument, never a rewrite of the validation.
class LectsDriftTest < Minitest::Test
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("nabu-lects")
  LECT_OVERRIDES_PATH = File.join(Nabu::Config::PROJECT_ROOT, "config", "lect_overrides.yml")

  # A small representative seeded set — codes real sources actually carry
  # (config/sources/'s own language: commentary for perseus-latin/grc,
  # rundata, cantigas), the two ratified-override codes under their owning
  # source, and one code with NO registry entry anywhere (srd — honest
  # coarseness, never a drift).
  SEEDED_DOCUMENTS = [
    { source: "perseus-latin", language: "lat" },
    { source: "perseus-greek", language: "grc" },
    { source: "derom", language: "la-vul" },
    { source: "rundata", language: "gmq-pro" },
    { source: "rundata", language: "non" },
    { source: "cantigas", language: "roa-opt" },
    { source: "some-unmapped-source", language: "srd" }
  ].freeze

  def lects
    @lects ||= Nabu::Lects.load(FIXTURES, overrides_path: LECT_OVERRIDES_PATH)
  end

  # The P61-3 incident, pinned: YAML silently keeps the LAST duplicate
  # mapping key, so a second `papyri-ddbdp:` section appended at the file
  # tail SHADOWED the first — grc:koi vanished for 57,911 docs in one
  # materialize run. Overrides are hand-edited; this guard makes the trap
  # a red test instead of a silent census drop.
  def test_the_overrides_file_has_no_duplicate_source_keys
    keys = File.readlines(LECT_OVERRIDES_PATH)
               .filter_map { |line| line[/\A  ([a-z0-9-]+):\s*\z/, 1] }
    dupes = keys.tally.select { |_, count| count > 1 }.keys
    assert_empty dupes,
                 "duplicate source keys in config/lect_overrides.yml (YAML last-wins would " \
                 "silently shadow the earlier section): #{dupes.join(', ')}"
  end

  def test_seeded_document_codes_resolve_cleanly
    store_test_db
    seed_documents
    codes = document_codes
    assert_equal SEEDED_DOCUMENTS.size, codes.size, "every seeded (language, source) pair must census back"
    codes.each { |language, source| assert_resolves_cleanly(language, source: source) }
  end

  def test_every_codemap_key_resolves_cleanly
    assert_codes_resolve_cleanly(codemap_keys)
  end

  def test_every_lect_override_target_resolves_cleanly_through_its_source
    override_sources.each do |source, codes|
      codes.each_key { |code| assert_resolves_cleanly(code, source: source) }
    end
  end

  # The shelf grain (shelves:, keyed by dictionary slug) is held to the same
  # law: every target a node the registry defines.
  def test_every_shelf_override_target_is_a_registry_node
    shelves = YAML.safe_load_file(LECT_OVERRIDES_PATH).fetch("shelves", {})
    refute_empty shelves
    shelves.each do |shelf, rows|
      rows.each_key do |code|
        id = lects.shelf_resolution(code, shelf: shelf).id
        refute_nil lects.lect(id), "shelf #{shelf}: #{code} → #{id} is not a registry node"
      end
    end
  end

  # The surface-script claim rides the same override grain as the ~latn
  # rows: tipitaka.lk holds its Pāli in Sinhala letters (the Buddha
  # Jayanti print), so the source's pli resolves to pli~sinh — a script
  # the registry's global table must actually carry.
  def test_tipitaka_lk_pali_claims_its_sinhala_surface
    assert_equal "pli~sinh", lects.resolve("pli", source: "tipitaka-lk")
    refute_nil lects.lect("pli~sinh")
    assert_equal "si", lects.resolve("si", source: "tipitaka-lk"), "the translation stays bare si"
  end

  # P154 (the 2026-11-02 registry mint): PPCHY's Yiddish is ROMANIZED
  # (YIVO-style), so the whole-source surface claim is yi~latn — the
  # date-band stages and the dialect compose rules refine per text.
  def test_ppchy_yiddish_claims_its_romanized_surface
    assert_equal "yi~latn", lects.resolve("yi", source: "ppchy")
    refute_nil lects.lect("yi~latn")
  end

  # P154: the 1688 Bucharest Bible is the Old Romanian stage's own
  # monument, in the Cyrillic of its print — the mint's prescribed row.
  def test_typikon_bible_romanian_claims_old_romanian_in_cyrillic
    assert_equal "ro:old~cyrl", lects.resolve("ron-Cyrl", source: "typikon-bible")
    refute_nil lects.lect("ro:old~cyrl")
  end

  # The 2026-11-03 widening: the dump's Elizabeth Bible is the chu:ncs
  # node's own founding text (the elizabeth-bible row's mold), and the
  # Georgian witness is Old Georgian by its own title — the oge anchor.
  def test_typikon_bible_second_witnesses_claim_ncs_and_old_georgian
    assert_equal "chu:ncs", lects.resolve("chu", source: "typikon-bible")
    assert_equal "oge", lects.resolve("oge", source: "typikon-bible")
    refute_nil lects.lect("oge")
  end

  # The menota onw → no:old routing retired 2026-11-02: the adapter
  # corrects the raw code at parse (onw → nor, language_raw keeps
  # upstream's), and the live catalog's menota holdings carry no onw after
  # the P153 re-parse. A source-scoped onw now means what ISO says.
  def test_menota_no_longer_reroutes_onw
    assert_equal "onw", lects.resolve("onw", source: "menota")
  end

  # The 2026-12-21 registry entry: the Manichaean Reader's Middle Persian
  # is the pal/man variety (its texts ARE Manichaean MP — Boyce's Reader),
  # while its Parthian and Sogdian lanes stay bare; the eleven Law French
  # books eebo-tcp holds under MARC's Romance family code roa are Anglo-
  # Norman (xno), and that is the only roa eebo-tcp carries.
  def test_manichaean_reader_and_law_french_take_the_new_nodes
    assert_equal "pal/man", lects.resolve("pal", source: "titus-manichaica")
    refute_nil lects.lect("pal/man")
    assert_equal "xpr", lects.resolve("xpr", source: "titus-manichaica")
    assert_equal "pal", lects.resolve("pal", source: "titus-pahlavi"), "Pahlavi elsewhere stays bare"
    assert_equal "xno", lects.resolve("roa", source: "eebo-tcp")
    refute_nil lects.lect("xno")
    assert_equal "en", lects.resolve("en", source: "eebo-tcp")
    assert_equal "sr:old", lects.resolve("srp", source: "old-serbian-diac"), "the stage's own named consumer"
    refute_nil lects.lect("sr:old")
    assert_equal "sr", lects.resolve("srp", source: "eltec-srp"), "19th-c. Serbian novels stay the bare anchor"
  end

  # The 2026-11-28 Turkic package: Robbeets et al.'s "(Late) Middle
  # Korean" row (Glottolog late1258) is the registry's okm:lmk stage by
  # its own name; Wiktionary's trk-oat reaches the new ota:old stage
  # through the universal codemap, and the Cuman rows' qwm is a real
  # anchor now (identity, no override).
  def test_the_turkic_package_resolves_the_altaic_shelves_and_trk_oat
    assert_equal "okm:lmk", lects.resolve("okm", source: "robbeetstriangulation")
    refute_nil lects.lect("okm:lmk")
    assert_equal "okm", lects.resolve("okm", source: "ko-wikisource-mk"), "the override is source-scoped"
    assert_equal "ota:old", lects.resolve("trk-oat", source: "wiktionary-trk-oat")
    refute_nil lects.lect("ota:old")
    assert_equal "qwm", lects.resolve("qwm", source: "savelyevturkic")
    refute_nil lects.lect("qwm")
  end

  private

  def seed_documents
    SEEDED_DOCUMENTS.each do |row|
      source = Nabu::Store::Source.find(slug: row[:source]) ||
               Nabu::Store::Source.create(slug: row[:source], name: row[:source],
                                          adapter_class: "X", license_class: "attribution")
      Nabu::Store::Document.create(
        source_id: source.id,
        urn: "urn:nabu:#{row[:source]}:seed-#{source.id}-#{Nabu::Store::Document.count}",
        title: "seed", language: row[:language], content_sha256: "x", revision: 1, withdrawn: false
      )
    end
  end

  # The DISTINCT (language, source-slug) census read back from the documents
  # table itself — source-scoped so the per-source overrides engage exactly as
  # a live resolution would.
  def document_codes
    Nabu::Store::Document.exclude(language: nil).all.map { |doc| [doc.language, doc.source.slug] }.uniq
  end

  def codemap_keys
    YAML.safe_load_file(File.join(FIXTURES, "codemap.yml")).fetch("map", {}).keys
  end

  def override_sources
    YAML.safe_load_file(LECT_OVERRIDES_PATH).fetch("sources", {})
  end

  # THE reusable guard: any Enumerable of codes, no source binding — the
  # one-line swap point for a future live-catalog run.
  def assert_codes_resolve_cleanly(codes)
    codes.each { |code| assert_resolves_cleanly(code) }
  end

  def assert_resolves_cleanly(code, source: nil)
    resolved = lects.resolve(code, source: source)
    return if bare_identity_anchor?(resolved)

    refute_nil lects.lect(resolved),
               "#{code.inspect} (source=#{source.inspect}) resolves to #{resolved.inspect}, " \
               "which is not a lect defined in the nabu-lects registry"
  end

  # A resolved id with no stage/variety/script/ortho separator is a bare
  # anchor — the identity default rule (codemap.yml, verbatim: "any code
  # not listed maps to itself as a bare anchor... Bare-anchor targets need
  # no registry entry"). A ~script claim is NOT bare: its tag must exist in
  # the global scripts table.
  def bare_identity_anchor?(id)
    !id.match?(%r{[:/~@]})
  end
end
