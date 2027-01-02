# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# MadrasLexicon adapter tests: the Tamil Lexicon of the University of
# Madras (1924–1936) from a third person's GitHub copy of the Digital South
# Asia Library's text, as the Tamil-script dictionary shelf
# `madras-lexicon` (CC BY-NC-ND 2.0 → nc). Dictionary-shaped, so it cannot
# include the passage-shaped AdapterConformance suite; like CalfaLexiconTest
# it mirrors those checks for the dictionary shape (manifest validity,
# discover → parse round-trip, id uniqueness and stability, NFC, licence
# class) and adds the DictionaryLoader contract, `define` and the
# source-specific pins. The fixture holds ten entry files and the copier's
# README, byte-verbatim (test/fixtures/madras-lexicon/README.md).
#
# The pinned texts are the copy's. Each is the Lexicon's article as the
# Digital South Asia Library serves it at
# https://dsal.uchicago.edu/cgi-bin/app/tamil-lex_query.py?qs=<headword>
# (கோண், தாங்கு, ரஜஸ், காதலோன், கலால், தீவகம், குடிமகன், மஞ்சிகம், இடி);
# those pages were not fetched for this test — the library's robots file
# disallows /cgi-bin/ to every agent — so the copy's lines are checked
# against the printed Lexicon's own conventions instead: the conjugation
# class before "v." (5 v. tr.), "<" before an unlabelled Sanskrit etymon,
# the Dravidian cognates in brackets, and the English sense followed by
# its Tamil one.
class MadrasLexiconTest < Minitest::Test
  include StoreTestDB

  FIXTURES = File.join(Nabu::TestSupport.fixtures("madras-lexicon"), "TamilLexiconDictionary")

  def adapter = Nabu::Adapters::MadrasLexicon.new

  # --- manifest + content kind ------------------------------------------------

  def test_manifest_records_the_licence_and_the_credit
    manifest = adapter.manifest
    assert_kind_of Nabu::SourceManifest, manifest
    assert_equal "madras-lexicon", manifest.id
    assert_equal "nc", manifest.license_class
    assert_includes Nabu::SourceManifest::LICENSE_CLASSES, manifest.license_class
    assert_includes manifest.license, "This work is licensed under a Creative Commons License."
    assert_includes manifest.license, "creativecommons.org/licenses/by-nc-nd/2.0/"
    assert_includes manifest.license, "Copyleft by Pitchaimuthu M"
    assert_includes manifest.credit, "University of Madras"
    assert_includes manifest.credit, "Digital South Asia Library"
    assert_equal "https://github.com/ThaniThamizhAkarathiKalanjiyam/TamilLexiconDictionary", manifest.upstream_url
  end

  def test_content_kind_is_dictionary
    assert_equal :dictionary, Nabu::Adapters::MadrasLexicon.content_kind
  end

  # --- discover → parse ---------------------------------------------------------

  def test_discover_yields_the_one_entry_directory
    refs = adapter.discover(FIXTURES).to_a
    assert_equal ["madras-lexicon:docs"], refs.map(&:id)
    assert_equal "madras-lexicon", refs.first.metadata.fetch("dictionary")
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end

  def test_the_readme_is_skipped_by_rule_and_a_headless_file_is_named
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert skips.clean?
    assert_match(/README\.md: skipped by rule/, skips.notes.join("\n"))

    Dir.mktmpdir do |work|
      FileUtils.cp_r("#{FIXTURES}/.", work)
      File.write(File.join(work, "docs", "வெற்று"), "\r")
      skips = adapter.discovery_skips(work)
      assert_equal 2, skips.skipped_by_rule
      assert_match(%r{docs/வெற்று: skipped by rule — no title line}, skips.notes.join("\n"))
      refute_includes adapter.parse(adapter.discover(work).first).map(&:entry_id), "வெற்று"
    end
  end

  def test_one_tamil_entry_per_file
    assert_equal "madras-lexicon", parsed.slug
    assert_equal "ta", parsed.language
    assert_equal 10, parsed.size
    assert_includes parsed.map(&:entry_id), "தாங்கு-தல்"
  end

  def test_entry_ids_are_unique_and_content_stable_across_independent_parses
    snapshot = -> { fresh_parse.map { |entry| [entry.entry_id, Nabu::Store::ContentHash.dictionary_entry(entry)] } }
    first = snapshot.call
    assert_equal first.map(&:first).uniq, first.map(&:first)
    assert_equal first, snapshot.call
  end

  # The copy is stored unaltered (the source is on the per-source NFC
  # exemption list): its transliteration's combining marks keep their bytes.
  # The offending bytes, docs/கோண் line 4: "kōṇ" written k, U+014D, n,
  # U+0323 — NFC would compose n + U+0323 to U+1E47.
  def test_entry_body_keeps_the_copy_byte_for_byte_and_the_readings_are_nfc
    assert Nabu::Normalize.nfc_exempt_source?(adapter.manifest.id)
    parsed.each do |entry|
      assert entry.headword.unicode_normalized?(:nfc), entry.entry_id
      assert entry.headword_folded.unicode_normalized?(:nfc), entry.entry_id
      assert(entry.senses.all? { |sense| sense.gloss.nil? || sense.gloss.unicode_normalized?(:nfc) }, entry.entry_id)
    end
    kon = entry("கோண்")
    assert_equal "கோண்\n--\n- kōṇ,\n- n. <</>ghōṇa.\n- Spout or projecting mouth of a vessel, lip;\n" \
                 "- பாத்திரத்தின் மூக்கு (யாழ். அக.)", kon.body,
                 "the file from the headword down, byte for byte, the final CR dropped"
    raw = File.read(File.join(FIXTURES, "docs", "கோண்"), encoding: "UTF-8")
    assert_includes raw, "- kōṇ,", "the fixture keeps the offending bytes"
    refute kon.body.unicode_normalized?(:nfc)
    assert_equal "kōṇ", kon.annotations["romanization"], "the mined romanization, a reading, is NFC"
    assert_equal "ghōṇa", kon.reflexes.first.word, "the reflex, a reading, is NFC"
    assert_equal "ma\u009Dcikam", entry("மஞ்சிகம்").annotations["romanization"],
                 "the copy's U+009D for ñ is kept, never repaired"
  end

  # --- the mined fields -----------------------------------------------------

  def test_a_noun_with_an_unlabelled_sanskrit_etymon
    kon = entry("கோண்")
    assert_equal "கோண்", kon.headword
    assert_equal "Spout or projecting mouth of a vessel, lip", kon.gloss
    assert_equal "kōṇ", kon.annotations["romanization"]
    assert_equal "noun", kon.annotations["pos"]
    assert_equal "n.", kon.annotations["grammar"]
    assert_equal "ghōṇa.", kon.annotations["etymology"]
    assert_equal "Sanskrit", kon.annotations["loan_source"]
    reflex = kon.reflexes.then { only(_1) }
    assert_equal ["san", "Skt.", "ghōṇa", "borrowed", true],
                 [reflex.language, reflex.lang_code, reflex.word, reflex.relation, reflex.borrowed]
    assert_equal Nabu::Normalize.search_form("ghōṇa", language: "san"), reflex.word_folded
    assert_equal 1, kon.senses.size
    assert_nil kon.senses.first.label
  end

  def test_a_verb_carries_its_class_cognates_and_both_halves_of_its_senses
    verb = entry("தாங்கு-தல்")
    assert_equal "தாங்கு-தல்", verb.headword
    assert_equal Nabu::Normalize.search_form("தாங்கு", language: "ta"), verb.headword_folded,
                 "a verb is keyed by its stem"
    assert_equal "tāṅku", verb.annotations["romanization"]
    assert_equal "verb", verb.annotations["pos"]
    assert_equal [5], verb.annotations["verb_class"]
    assert_equal "tr", verb.annotations["transitivity"]
    assert_equal "To uphold. bear up, support", verb.gloss, "the cognate bracket comes off the gloss"
    assert_equal 30, verb.senses.size, "23 transitive senses, then the intransitive 1–7"
    assert_equal %w[1 23 II.1 II.7], [verb.senses[0], verb.senses[22], verb.senses[23], verb.senses[29]].map(&:path)
    assert_equal "To be heavy", verb.senses[23].gloss
    cognates = verb.reflexes.select { |reflex| reflex.relation == "cognate" }
    assert_equal([%w[kan tāṅgu], %w[mal tāṅgu], %w[mal tāṅṅu]], cognates.map { |r| [r.language, r.word] })
  end

  def test_cognates_with_joined_labels_on_the_grammar_line
    verb = entry("இடி-தல்")
    assert_equal [4], verb.annotations["verb_class"]
    assert_equal "intr", verb.annotations["transitivity"]
    assert_equal([%w[tel idi], %w[kan idi], %w[mal idi]], verb.reflexes.map { |r| [r.language, r.word] })
    assert_equal 6, verb.senses.size
  end

  def test_see_and_tamil_etymon_cross_references
    rajas = entry("ரஜஸ்")
    assert_equal([%w[see இரசோகுணம்]], rajas.crossrefs.map { |c| [c.kind, c.target] })
    assert_equal 3, rajas.senses.size
    assert_equal "san", rajas.reflexes.then { only(_1) }.language

    see_next_line = entry("குடிமகன்")
    assert_equal [%w[see படியாள்]], see_next_line.crossrefs.map { |c| [c.kind, c.target] },
                 "a See closing the English line points at the Tamil line under it"
    assert_equal "id +.", see_next_line.annotations["etymology"]
    assert_empty see_next_line.reflexes, "\"id.\" names the etymon of the preceding printed entry"
    assert_equal ["Loc."], see_next_line.annotations["labels"]
    assert_equal 4, see_next_line.senses.size

    homograph = entry("மஞ்சிகம்").crossrefs.then { only(_1) }
    assert_equal %w[see தாளி5], [homograph.kind, homograph.target]
    assert_equal Nabu::Normalize.search_form("தாளி", language: "ta"), homograph.target_folded

    etym = entry("காதலோன்").crossrefs.then { only(_1) }
    assert_equal ["etym", "காதல்1", "< காதல்1"], [etym.kind, etym.target, etym.label]
    assert_equal Nabu::Normalize.search_form("காதல்", language: "ta"), etym.target_folded
    assert_empty entry("காதலோன்").reflexes
  end

  # The copy keeps one entry per spelling: the printed Lexicon's ஆறு
  # 'river' and ஆறு 'six' are not in it; the one file holds a third
  # homograph, 'front, entrance' — pinned so the loss stays visible.
  def test_the_copy_keeps_one_homograph_per_spelling
    aru = parsed.select { |candidate| candidate.headword == "ஆறு" }
    assert_equal ["Front, entrance , as of a house"], aru.map(&:gloss)
    assert_nil aru.then { only(_1) }.annotations["homograph"]
  end

  def test_a_labelled_loan_and_a_homograph_digit
    toddy = entry("கலால்")
    assert_equal "Urdu", toddy.annotations["loan_source"]
    assert_equal({ "from" => "U.", "form" => "kalāl" }, toddy.annotations["loan"])
    assert_equal([%w[urd U. kalāl]], toddy.reflexes.map { |r| [r.language, r.lang_code, r.word] })
    assert_equal ["Colloq."], toddy.annotations["labels"]

    lamp = entry("தீவகம்1")
    assert_equal "தீவகம்", lamp.headword
    assert_equal 1, lamp.annotations["homograph"]
    assert_equal "Lighted lamp, flame", lamp.gloss
    assert_equal 3, lamp.senses.size
  end

  # --- DictionaryLoader contract and define --------------------------------------

  def test_loads_idempotently_into_the_store
    db = store_test_db
    source = create_source
    first = Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 0, first.errored
    assert_equal 10, db[:dictionary_entries].count
    second = Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 0, second.errored
    assert_equal 10, db[:dictionary_entries].count, "a byte-identical reload upserts, never duplicates"
    assert_includes db[:dictionary_entries].select_map(:urn), "urn:nabu:dict:madras-lexicon:தாங்கு-தல்"
  ensure
    db&.disconnect
  end

  def test_define_finds_tamil_headwords_the_verb_stem_and_the_romanization
    db = store_test_db
    Nabu::Store::DictionaryLoader.new(db: db, source: create_source).load_from(adapter, workdir: FIXTURES)
    facet_map = Nabu::FacetMap.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "facet_map.yml"))
    Nabu::Store::EntryFacetBuilder.rebuild!(catalog: db, facet_map: facet_map)
    define = Nabu::Query::Define.new(catalog: db, lila: nil, form_lemma: nil, verb_lemma: nil, lects: nil)

    assert_equal ["urn:nabu:dict:madras-lexicon:கோண்"], define.run("கோண்", limit: nil).map(&:urn)
    assert_equal ["urn:nabu:dict:madras-lexicon:தாங்கு-தல்"], define.run("தாங்கு", limit: nil).map(&:urn)
    assert_equal ["urn:nabu:dict:madras-lexicon:தீவகம்1"], define.run("தீவகம்", limit: nil).map(&:urn)

    by_roman = define.run("kōṇ", limit: nil).first
    refute_nil by_roman, "the Lexicon's transliteration reaches the Tamil headword"
    assert_equal "கோண்", by_roman.headword
    assert_equal "matched by its romanization kōṇ", by_roman.matched
    assert_equal "தாங்கு-தல்", define.run("tanku", limit: nil).first&.headword, "the loose key, marks and all off"

    see = define.by_urn("urn:nabu:dict:madras-lexicon:காதலோன்").crossrefs.then { only(_1) }
    assert_nil see.resolved_urn, "காதல் is not in the fixture: the pointer stays honest"
  ensure
    db&.disconnect
  end

  # --- registry ----------------------------------------------------------------

  def test_registry_row_is_wired_nc_and_manual
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["madras-lexicon"]
    refute_nil entry, "config/sources/ must register madras-lexicon"
    assert_equal Nabu::Adapters::MadrasLexicon, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_equal "manual", entry.sync_policy
  end

  # --- fetch (local git only, no network) ------------------------------------

  def test_fetch_clones_the_copy_and_the_tree_is_discoverable
    Dir.mktmpdir("nabu-madras-fetch") do |root|
      upstream = File.join(root, "upstream")
      FileUtils.mkdir_p(upstream)
      FileUtils.cp_r("#{FIXTURES}/.", upstream)
      Nabu::Shell.run("git", "init", "-q", upstream)
      git = ->(*args) { Nabu::Shell.run("git", "-C", upstream, *args) }
      git.call("add", ".")
      git.call("-c", "user.email=test@test", "-c", "user.name=test", "commit", "-q", "-m", "seed")

      lexicon = adapter
      lexicon.define_singleton_method(:repo_url) { upstream }
      work = File.join(root, "canonical")
      report = lexicon.fetch(work)
      assert_equal git.call("rev-parse", "HEAD").strip, report.sha
      assert_equal 10, lexicon.parse(lexicon.discover(work).first).size
    end
  end

  private

  def parsed
    @parsed ||= fresh_parse
  end

  def fresh_parse
    adapter.parse(adapter.discover(FIXTURES).first)
  end

  def entry(id)
    parsed.entries.find { |candidate| candidate.entry_id == id } || flunk("no entry #{id}")
  end

  def only(list)
    assert_equal 1, list.size, "expected exactly one, got #{list.inspect}"
    list.first
  end

  def create_source
    Nabu::Store::Source.create(slug: "madras-lexicon", name: "Tamil Lexicon (University of Madras)",
                               adapter_class: "Nabu::Adapters::MadrasLexicon", license_class: "nc")
  end
end
