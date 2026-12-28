# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::Adapters::CorpusMasoreticum — the Masorah notes of Corpus
# Masoreticum (BIMA; Zenodo record 25022112, CC BY-SA 4.0): one document per
# manuscript, one passage per Masorah note, each note carrying the held
# Leningrad verses it is on and cites. Runs against a trim of the real
# unpacked zip (four manuscripts, six pages — README.md). Includes the
# shared AdapterConformance suite.
class CorpusMasoreticumTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("corpus-masoreticum")
  ADAPTER = Nabu::Adapters::CorpusMasoreticum
  URN = "urn:nabu:corpus-masoreticum:"
  BNF5 = "#{URN}bnf-departement-des-manuscrits-hebreu-5".freeze

  def conformance_adapter = ADAPTER.new

  def conformance_workdir = FIXTURES

  def conformance_expected_source_id = "corpus-masoreticum"

  def documents
    @documents ||= ADAPTER.new.then do |adapter|
      adapter.discover(FIXTURES).to_h { |ref| [ref.id, adapter.parse(ref)] }
    end
  end

  def note(urn) = documents.values.flat_map(&:to_a).find { |passage| passage.urn == urn }

  def test_manifest_is_cc_by_sa_attribution_with_the_record
    manifest = ADAPTER.manifest
    assert_equal "attribution", manifest.license_class
    assert_includes manifest.license, "cc-by-sa-4.0"
    assert_includes File.read(File.join(FIXTURES, "LICENSE.md")),
                    "**Creative Commons Attribution-ShareAlike 4.0 International License (CC BY-SA 4.0)**"
    assert_match(/Corpus Masoreticum/, manifest.credit)
    assert_match(/zenodo\.25022112/, manifest.credit)
  end

  def test_registry_row_is_unwired_core_on_the_hebrew_and_biblical_desks
    entry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))["corpus-masoreticum"]
    refute_nil entry
    refute entry.wired, "wired only after the first real sync is verified"
    assert_equal "core", entry.tier
    assert_includes entry.axes, "hebrew"
    assert_includes entry.axes, "biblical"
    assert_instance_of ADAPTER, entry.build_adapter
  end

  def test_discover_mints_one_document_per_manuscript_file
    ids = ADAPTER.new.discover(FIXTURES).map(&:id)
    assert_equal ["#{URN}berlin-ms-or-fol-1213-bibel-mit-masora", BNF5, "#{URN}vat-ebr-14",
                  "#{URN}wien-codex-hebr-016"], ids
  end

  def test_discover_yields_nothing_before_the_first_fetch
    Dir.mktmpdir { |dir| assert_empty ADAPTER.new.discover(dir).to_a }
  end

  # The Masora magna on בראשית (Gen 1:1) in BnF Hébreu 5, fol. 2v: "five
  # times, three of them at the head of a verse" — the published Masorah's
  # note on the word (Ginsburg, The Massorah, Resh #147, the edition its
  # BIMA label names), and the count the Leningrad text bears out: בראשית
  # stands at Gen 1:1, Jer 26:1, 27:1, 28:1 and 49:34, verse-initial in the
  # first three. Its readings cite exactly those five verses.
  def test_the_masora_magna_on_bereshit_is_a_note_with_its_count_and_its_five_verses
    mm = note("#{BNF5}:2v.32")
    refute_nil mm
    assert_equal "hbo", mm.language
    assert mm.text.start_with?("בראשית הׄ גׄ מנׄ ראשי פסוׄ וסימניהון · בראשית ברא אלהים · "), mm.text
    annotations = mm.annotations
    assert_equal "mm", annotations["type"]
    assert_equal "Masora magna", annotations["note_type"]
    assert_equal "בראשית Gen 1:1; Ginsburg Resh #147", annotations["label"]
    assert_equal "בראשית", annotations["lemma"]
    assert_equal "2v", annotations["page"]
    # The audit could not parse this label ("unparsedLabel"); the verse the
    # transcribers wrote into it is their own claim, taken as such.
    assert_equal [{ "ref" => "Gen 1:1", "urn" => "urn:nabu:oshb:gen:1.1" }], annotations["on"]
    assert_equal "label", annotations["on_basis"]
    assert_equal %w[urn:nabu:oshb:gen:1.1 urn:nabu:oshb:jer:26.1 urn:nabu:oshb:jer:27.1 urn:nabu:oshb:jer:28.1
                    urn:nabu:oshb:jer:49.34], annotations["cites"].map { |cite| cite["urn"] }.sort
  end

  # The Masora parva on מרחפת (Gen 1:2): "לׄ", once — the word is a hapax
  # in the Leningrad text (its one occurrence, Gen 1:2), and BHS's Mp on it
  # reads the same.
  def test_the_masora_parva_on_merachefet_marks_the_hapax_of_genesis_one
    mp = note("#{BNF5}:2v.17")
    refute_nil mp
    assert_equal "לׄ", mp.text, "the note verbatim, the abbreviation dot (U+05C4) kept"
    assert_equal "mp", mp.annotations["type"]
    assert_equal "Masora parva", mp.annotations["note_type"]
    assert_equal "מרחפת", mp.annotations["lemma"]
    assert_equal [{ "ref" => "Genesis 1:2", "urn" => "urn:nabu:oshb:gen:1.2" }], mp.annotations["on"]
    assert_equal "sourceUnique", mp.annotations["on_basis"]
    assert_equal "Einmalig.", mp.annotations["translation_de"]
    assert_equal "draft", mp.annotations["translation_status"]
  end

  def test_hebrew_is_stored_byte_verbatim
    raw = File.read(File.join(FIXTURES, "data/manuscripts/BnF._Departement_des_manuscrits._Hebreu_5.json"))
    mm = note("#{BNF5}:2v.32")
    mm.text.split(" · ").each { |reading| assert_includes raw, reading }
  end

  def test_a_westminster_fallback_note_carries_its_word_index
    fallback = documents.values.flat_map(&:to_a).find { |passage| passage.annotations["on_basis"] == "mtUnique" }
    refute_nil fallback
    assert_equal 1, fallback.annotations["on"].size
    target = fallback.annotations["on"].first
    assert_kind_of Integer, target["word"], "word-links.json gives the MT fallback's word index"
    assert target["urn"].start_with?("urn:nabu:oshb:")
  end

  def test_cited_words_carry_the_matched_word_index
    cited = documents.values.flat_map(&:to_a).flat_map { |passage| Array(passage.annotations["cites"]) }
    refute_empty cited
    assert(cited.any? { |cite| cite["word"].is_a?(Integer) }, "word-links citations give matched word indexes")
    assert(cited.all? { |cite| cite["urn"].nil? || cite["urn"].match?(/\Aurn:nabu:oshb:[a-z0-9]+:\d+\.\d+\z/) })
  end

  def test_notes_without_a_verse_keep_no_target
    open_note = documents.values.flat_map(&:to_a).find do |passage|
      passage.annotations["on_basis"] == "noMtMatch" && !passage.annotations["label"].to_s.match?(/\d:\d/)
    end
    refute_nil open_note
    refute open_note.annotations.key?("on"), "an unmatched lemma links nowhere, never guessed"
  end

  def test_masora_finalis_notes_are_held
    wien = documents.fetch("#{URN}wien-codex-hebr-016")
    assert_equal 6, wien.count
    assert(wien.all? { |passage| passage.annotations["note_type"] == "Masora finalis" })
  end

  def test_only_masorah_notes_with_a_reading_become_passages
    berlin = documents.fetch("#{URN}berlin-ms-or-fol-1213-bibel-mit-masora")
    assert(berlin.all? { |passage| %w[mp mm mf].include?(passage.annotations["type"]) })
    # 135 = the trim's audit rows (one per transcribed note: 101 sourceUnique,
    # 7 sourceAmbiguous, 4 mtUnique, 10 noMtMatch, 13 unparsedLabel).
    assert_equal 135, documents.values.sum(&:count)
  end

  def test_document_metadata_names_the_manuscript_and_its_library
    document = documents.fetch(BNF5)
    assert_equal "Masorah of BnF. Département des manuscrits. Hébreu 5 (Corpus Masoreticum)", document.title
    assert_equal "Bibliothèque nationale de France, Paris", document.metadata["repository"]
    assert_equal ["2v"], document.metadata["pages"]
    assert_equal ["Genesis"], document.metadata["books"]
    assert_match(/keyed by hand/, document.metadata["text_quality"])
  end

  def test_the_rejected_grains_are_counted_by_rule
    skips = ADAPTER.new.discovery_skips(FIXTURES)
    notes = skips.notes.join("\n")
    assert_match(/^\d+ BibleText context\(s\)/, notes)
    assert_match(/^\d+ gl context\(s\)/, notes)
    assert_match(/^\d+ sn context\(s\)/, notes)
    assert_match(/^\d+ cm context\(s\)/, notes)
    assert_match(/^\d+ uncategorized context\(s\)/, notes)
    assert_match(/^1 Masorah context\(s\) without a transcribed reading/, notes)
    assert_match(%r{^data/notes\.tsv: }, notes)
    assert_match(/^scripts: /, notes)
    assert_equal 0, skips.unrecognized
  end

  def test_verse_urn_reads_both_spellings_and_refuses_non_verses
    assert_equal "urn:nabu:oshb:2sam:7.18", ADAPTER.verse_urn("II Samuel 7:18")
    assert_equal "urn:nabu:oshb:2sam:7.18", ADAPTER.verse_urn("2 Sam 7:18")
    assert_equal "urn:nabu:oshb:amos:3.1", ADAPTER.verse_urn("Am 3:1")
    assert_equal "urn:nabu:oshb:song:1.5", ADAPTER.verse_urn("Song of Songs 1:5")
    assert_nil ADAPTER.verse_urn("Rashi on Deut 26:14:3")
  end

  def test_the_producer_rides_the_reference_seam
    assert ADAPTER.reference_edges?
    producer = ADAPTER.reference_producer(catalog: nil, journal: nil)
    assert_instance_of Nabu::Adapters::CorpusMasoreticumNotes, producer
  end
end
