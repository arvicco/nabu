# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Abbott-Smith, A Manual Greek Lexicon of the New Testament (1922), from
# the CrossWire-TEI edition. A dictionary shelf serves entries, not
# passages, so — the lexica stance — this test mirrors the conformance
# checks for the dictionary shape: manifest and license class, discover
# round-trip, rejected grains counted by rule, entry-id uniqueness and
# stability, NFC output, idempotent load; then the source-specific facts
# (Strong's numbers, LXX Hebrew equivalents, NT citations onto SBLGNT).
class AbbottSmithTest < Minitest::Test
  include StoreTestDB

  WORKDIR = Nabu::TestSupport.fixtures("abbott-smith")

  def adapter = Nabu::Adapters::AbbottSmith.new

  def document
    @document ||= adapter.parse(adapter.discover(WORKDIR).first)
  end

  def entry(id) = document.entries.find { |e| e.entry_id == id }

  def test_manifest_identifies_the_public_domain_lexicon
    manifest = Nabu::Adapters::AbbottSmith.manifest
    assert_equal "abbott-smith", manifest.id
    assert_equal "open", manifest.license_class
    assert_match(/is in the public domain/, manifest.license)
    assert_equal "https://github.com/translatable-exegetical-tools/Abbott-Smith", manifest.upstream_url
    assert_equal :dictionary, Nabu::Adapters::AbbottSmith.content_kind
  end

  def test_discover_yields_the_main_tei_file_only_and_nothing_before_a_fetch
    refs = adapter.discover(WORKDIR).to_a
    assert_equal ["abbott-smith:abbott-smith.tei.xml"], refs.map(&:id)
    assert_equal "abbott-smith", refs.first.source_id
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end

  # Every other data file upstream serves is pinned as a real specimen and
  # skipped by rule with its note (the PDF scan is counted when present
  # but not pinned — a 32 MB binary).
  def test_rejected_grains_skip_by_rule_with_their_notes
    skips = adapter.discovery_skips(WORKDIR)
    assert_equal 4, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    notes = skips.notes.join("\n")
    assert_match(/abbott-smith\.tei_lemma\.xml: skipped by rule — .*twin/, notes)
    assert_match(/gnt2asLookups\.js: skipped by rule — .*MorphGNT/, notes)
    assert_match(%r{releases/v0\.1/abbott-smith\.v0\.1\.xml: skipped by rule — .*superseded}, notes)
    assert_match(%r{releases/sword/abbott-smith\.osis\.xml: skipped by rule — .*SWORD}, notes)
    Dir.mktmpdir { |empty| assert_equal 0, adapter.discovery_skips(empty).skipped_by_rule }
  end

  def test_parse_yields_the_body_entries_and_skips_the_appendix_paradigms
    assert_kind_of Nabu::DictionaryDocument, document
    assert_equal "abbott-smith", document.slug
    assert_equal "grc", document.language
    assert_equal %w[α:G1 ἀγαπάω:G25 ἀγάπη:G26 γαμίζω γαμίσκω:G1061 ἐνκαίνια], document.map(&:entry_id)
    refute(document.any? { |e| e.headword == "ἀγγέλλω" }, "Appendix A principal-parts rows are not entries")
  end

  def test_ids_are_unique_and_stable_and_output_is_nfc
    ids = -> { adapter.parse(adapter.discover(WORKDIR).first).map(&:entry_id) }
    first = ids.call
    assert_equal first.uniq, first
    assert_equal first, ids.call
    document.each do |e|
      assert e.headword.unicode_normalized?(:nfc)
      assert e.body.unicode_normalized?(:nfc)
      refute_empty e.body
    end
  end

  def test_agape_reads_with_gloss_strongs_and_lxx_hebrew
    agape = entry("ἀγάπη:G26")
    assert_equal "ἀγάπη", agape.headword
    assert_equal "αγαπη", agape.headword_folded
    assert_equal "ἀγάπη|G26", agape.key_raw
    assert_equal "love", agape.gloss
    assert_equal ["G26"], agape.annotations["strongs"]
    assert_equal 116, agape.annotations["nt_occurrences"]
    assert_equal [{ "lang" => "heb", "word" => "אַהֲבָה", "strongs" => "H160" }], agape.annotations["lxx_equivalents"]
    assert_equal ["not_classical"], agape.annotations["marks"]
    assert_includes agape.body, "\n3. In pl., love feasts"
    refute_match(/\A116/, agape.body, "the occurrence count is metadata, not body text")
  end

  # The book's marginal signs (preface p. xv): * not in the LXX, ** only
  # in the Apocrypha or later versions, a leading † not classical, a
  # closing † every NT occurrence cited.
  def test_marginal_signs_become_marks
    assert_equal %w[not_in_lxx not_classical], entry("γαμίζω").annotations["marks"]
    assert entry("γαμίσκω:G1061").annotations["nt_complete"]
    assert_nil entry("ἀγάπη:G26").annotations["nt_complete"]
  end

  def test_nt_references_cite_sblgnt_and_others_stay_display_only
    citations = entry("ἀγάπη:G26").citations
    john = citations.find { |c| c.urn_raw == "John.13.35" }
    assert_equal "urn:nabu:sblgnt:john", john.cts_work
    assert_equal "13.35", john.citation
    assert_equal "Jo 13:35", john.label
    first_john = citations.find { |c| c.urn_raw == "1John.2.5" }
    assert_equal "urn:nabu:sblgnt:1john", first_john.cts_work
    range = entry("ἐνκαίνια").citations.find { |c| c.urn_raw == "2Esd.6.16-2Esd.6.17" }
    assert_nil range.cts_work, "an LXX reference names no held work"
    assert_equal "II Es 6:16, 17", range.label
  end

  def test_greek_cross_references_become_crossrefs
    kinds = entry("ἀγάπη:G26").crossrefs.to_h { |x| [x.target, x.kind] }
    assert_equal "see", kinds["ἀγάπησις"]
    assert_equal "related", kinds["στοργή"]
    assert_equal "αγαπαω", entry("ἀγάπη:G26").crossrefs.find { |x| x.target == "ἀγαπάω" }.target_folded
  end

  def test_the_headword_comes_from_the_entry_key_not_the_printed_orth
    alpha = entry("α:G1")
    assert_equal "α", alpha.headword
    assert_equal "alpha", alpha.gloss
  end

  def test_loading_the_fixture_twice_is_idempotent_with_stable_urns
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "abbott-smith", name: "abbott-smith",
                                        adapter_class: "Nabu::Adapters::AbbottSmith",
                                        license: "public domain", license_class: "open")
    load = -> { Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(adapter, workdir: WORKDIR) }
    load.call
    urns = db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
    load.call
    assert_equal urns, db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
    assert_equal 6, urns.size
    assert_includes urns.map(&:first), "urn:nabu:dict:abbott-smith:ἀγάπη:G26"
  end

  def test_registry_row_exists_wired_with_manual_sync_policy
    row = Nabu::SourceRegistry.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "sources"))["abbott-smith"]
    refute_nil row
    assert_equal Nabu::Adapters::AbbottSmith, row.adapter_class
    assert_equal "manual", row.sync_policy
    assert row.wired, "wired after the verified first sync of 2026-12-13"
  end
end
