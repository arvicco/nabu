# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "digest"

# Nabu::Adapters::BialekAnnals: Joanna Bialek's linguistic annotation of the
# Old Tibetan Annals I (PT 1288 + IOL Tib J 750; Zenodo record 10182428,
# v1.0, 2023-11-21, CC BY 4.0) — one xlsx, one row per morpheme token, with
# her edited and diplomatic transliteration, lemma, English gloss, part of
# speech, morphology and syntax, and sentence translations.
#
# The fixture is the real workbook trimmed to fifteen manuscript lines
# (see test/fixtures/bialek-annals/README.md): lines 1–3, 10, 12, 23,
# 52–54 (the manuscript join), 60 (its label in brackets), 122, 138, 289,
# 306, 307.
class BialekAnnalsTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("bialek-annals")
  FILENAME = "Bialek Annotation PT 1288 ITJ 750_19-11-2023.xlsx"
  URL = "https://zenodo.org/api/records/10182428/files/" \
        "Bialek%20Annotation%20PT%201288%20ITJ%20750_19-11-2023.xlsx/content"
  URN = "urn:nabu:bialek-annals:annals-i"
  LINES = [1, 2, 3, 10, 12, 23, 52, 53, 54, 60, 122, 138, 289, 306, 307].freeze

  def conformance_adapter = Nabu::Adapters::BialekAnnals.new

  def conformance_workdir = FIXTURES

  def conformance_expected_source_id = "bialek-annals"

  def adapter = conformance_adapter

  def document
    @document ||= adapter.parse(adapter.discover(FIXTURES).first)
  end

  def passage(line)
    document.find { |candidate| candidate.urn == "#{URN}:#{line}" } || flunk("no line #{line}")
  end

  # -- discover -----------------------------------------------------------------

  def test_discover_yields_the_one_annotated_text
    refs = adapter.discover(FIXTURES).to_a
    assert_equal [URN], refs.map(&:id), "the main sheet is one text: the Annals I across both manuscripts"
  end

  def test_the_tag_inventory_sheets_are_skipped_by_rule_and_counted
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 2, skips.skipped_by_rule, "the fixture keeps ann_tiers and POS of upstream's twelve"
    assert_equal 0, skips.unrecognized
    assert_match(/ann_tiers, POS/, skips.notes.join)
  end

  def test_an_empty_workdir_discovers_nothing
    Dir.mktmpdir { |dir| assert_empty adapter.discover(dir).to_a }
  end

  # -- parse: the document ------------------------------------------------------

  def test_the_document_is_old_tibetan_with_the_metadata_sheet_mined
    assert_equal "otb", document.language
    assert_equal "Old Tibetan Annals I", document.title
    meta = document.metadata
    assert_equal "Pelliot tibétain 1288 & IOL Tib J 750", meta["shelf_mark"]
    assert_equal "Joanna Bialek, Tom Heumann", meta["annotators"]
    assert_match(/Brill/, meta["edition"])
    assert_equal({ "not_before" => 601, "not_after" => 800, "raw" => "7–8th c.", "class" => "composition" },
                 meta["date"], "upstream's orig. date, the text's own era")
    assert_equal({ "genre" => { "value" => "annals" } }, meta["facets"])
    refute meta.key?("title"), "the sheet's UNK/NA placeholders mint nothing"
  end

  def test_one_passage_per_manuscript_line_numbered_as_upstream_and_otdo_number_them
    assert_equal LINES.map { |line| "#{URN}:#{line}" }, document.map(&:urn)
    assert_equal LINES, document.map(&:sequence)
  end

  # -- parse: the line text in Tibetan script ----------------------------------

  def test_the_first_line_reads_in_script_with_the_romanization_kept
    first = passage(1)
    assert_equal "འཁུས་ནས། སྙྀང་དྲུང་", first.text,
                 "the Old Tibetan Corpus has the same line as \"[---]་འཁུས་ནས། སྙྀང་དྲུང་[---]\""
    assert_equal "[ɣ]khus nas / sñīṅ druṅ", first.annotations["transliteration"]
    assert_equal "[-]khus. nas / sñīṅ. druṅ:", first.annotations["diplomatic"]
  end

  def test_a_line_with_contractions_shads_and_the_reversed_gi_gu
    assert_equal "དུ་གཤེགསོ། བལ་པོ་ཡུ་སྣ་ཀུག་ཏྀ་བཀུམ། ན་རྀ་བ་བ་རྒྱལ་ཕོར་བཆུག། གནག་ནད་ཆེན་པོ་བྱུང།།།",
                 passage(12).text
  end

  def test_the_edited_line_separates_every_syllable_where_the_manuscript_writes_none
    assert passage(52).text.start_with?("༆།༔། ལུགྀ་ལོ་ལ་བབ་སྟེ་བཙན་ཕོ་"),
           "the Corpus writes the same formula \"༆།༔། ཕགྀ་ལོ་ལ་བབ་སྟེ\"; her Ø (no tsheg in the " \
           "manuscript) stays on the token"
    la = passage(52).annotations["tokens"].find { |token| token["token"] == "la" }
    assert_equal "Ø", la["punct"]
  end

  def test_a_bracketed_line_label_is_a_line
    assert_equal "(l.60)", passage(60).annotations["line_label"], "her label kept as written"
    refute passage(1).annotations.key?("line_label")
  end

  def test_an_illegible_line_keeps_its_romanized_lacuna
    assert_equal "[-]་", passage(3).text,
                 "an illegible slot is never converted or guessed; the tsheg closes it like any syllable"
  end

  def test_the_a_chen_the_wa_zur_and_the_tsheg_inside_a_cell
    assert_includes passage(289).text, "ཨན་ད་ལང", "q is the a-chen (the Corpus: ཨན་ད་ལང)"
    assert_includes passage(289).text, "མྱྭ"
    assert_includes passage(138).text, "བཙན་ཏོ", "\"bcan.to.\" is two syllables, the dot a tsheg"
    assert_includes passage(23).text, "གཡུག", "\"g.yug\": the dot is Wylie's prefix mark"
  end

  # -- parse: the alignment to OTDO and the manuscript join --------------------

  def test_every_line_points_at_the_otdo_line_of_the_same_number
    assert_equal "urn:nabu:otdo:Pt_1288:1", passage(1).annotations["otdo"]
    assert_equal "urn:nabu:otdo:Pt_1288:52", passage(52).annotations["otdo"]
    assert_equal "urn:nabu:otdo:ITJ_0750:53", passage(53).annotations["otdo"],
                 "OTDO files line 53 under IOL Tib J 750"
    assert_equal "urn:nabu:otdo:ITJ_0750:307", passage(307).annotations["otdo"]
  end

  def test_the_manuscript_follows_bialeks_own_marker
    assert_equal "PT 1288", passage(1).annotations["manuscript"]
    assert_equal "PT 1288", passage(53).annotations["manuscript"],
                 "Bialek marks IOL Tib J 750 from line 54 — one line later than OTDO"
    assert_equal "ITJ 750", passage(54).annotations["manuscript"]
    assert_equal "ITJ 750", passage(307).annotations["manuscript"]
  end

  # -- parse: tokens, gold lemma and gloss --------------------------------------

  def test_every_row_is_a_token_and_the_count_matches_the_sheet
    assert_equal 313, document.sum { |line| line.annotations["tokens"].size },
                 "the fixture's 313 token rows, punctuation included; the sheet's last two rows " \
                 "are styled but empty (the record's \"7,836 rows\" counts them and the header)"
  end

  def test_a_lexical_token_carries_script_lemma_gloss_and_her_columns_verbatim
    token = passage(1).annotations["tokens"].first
    assert_equal "འཁུས", token["form"]
    assert_equal "ɣkhus", token["token"]
    assert_equal "[ɣ]khus", token["edit"]
    assert_equal "འཁུས", token["lemma"], "the lemma in script — what the lemma index reads"
    assert_equal "ɣkhus", token["lemma_translit"], "her lemma as written"
    assert_equal "Hkhus", token["lemma_ABEC"]
    assert_equal "to revolt", token["gloss"]
    assert_equal "V", token["pos"]
    assert_equal "V.act_A.pfv_M.ind", token["grcat_verb"]
    refute token.key?("sent_trsl"), "sentence translations ride the passage"
    refute token.key?("line")
  end

  def test_a_proper_name_lemma_spans_its_syllables_and_punctuation_has_no_lemma
    tokens = passage(1).annotations["tokens"]
    name = tokens.find { |token| token["token"] == "sñīṅ" }
    assert_equal "སྙིང་དྲུང", name["lemma"]
    assert_equal "Sñiṅ-druṅ", name["lemma_translit"]
    shad = tokens.find { |token| token["token"] == "/" }
    refute shad.key?("lemma"), "a shad is not a word"
    assert_equal "/", shad["lemma_translit"], "her row is kept as given"
    clitic = passage(2).annotations["tokens"].find { |token| token["token"] == "paɣ" }
    refute clitic.key?("lemma"), "the second syllable of Sum-pa carries no lemma of its own"
  end

  def test_a_sentence_translation_rides_the_line_it_begins_on
    assert_match(/\A\[---\] revolted\. Therefore, \[at\] Sñiṅ-druṅ/, passage(1).annotations["translation"].first)
    refute passage(2).annotations.key?("translation")
  end

  # -- store: idempotent load, gold lemma rows ---------------------------------

  def test_loads_idempotently_and_feeds_the_lemma_index
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "bialek-annals", name: "Bialek Annals",
                                        adapter_class: "Nabu::Adapters::BialekAnnals",
                                        license_class: "attribution")
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 1, first.added
    assert_equal 0, first.errored
    assert_equal 15, db[:passages].count
    second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 1, second.skipped, "a byte-identical reload skips"
    assert_equal [1], db[:passages].distinct.select_map(:revision)

    fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    Nabu::Store::Indexer.rebuild!(catalog: db, fulltext: fulltext)
    lemma_rows = fulltext[Nabu::Store::Indexer::LEMMA_TABLE].count
    assert_operator lemma_rows, :>, 100, "the gold lemmas reach the index"
  ensure
    fulltext&.disconnect
    db&.disconnect
  end

  # -- fetch: one file, the sha256 pin (WebMock only) --------------------------

  def test_fetch_downloads_the_workbook_and_verifies_the_pin
    body = File.binread(File.join(FIXTURES, FILENAME))
    stub_request(:get, URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |workdir|
      fetcher = Nabu::Adapters::BialekAnnals.new(sha256: Digest::SHA256.hexdigest(body))
      report = fetcher.fetch(workdir)
      assert_equal Digest::SHA256.hexdigest(body), report.sha
      assert_equal [URN], fetcher.discover(workdir).map(&:id)
    end
  end

  def test_fetch_aborts_on_a_pin_mismatch_before_writing
    stub_request(:get, URL).to_return(status: 200, body: "not the workbook")
    Dir.mktmpdir do |workdir|
      error = assert_raises(Nabu::FetchError) { Nabu::Adapters::BialekAnnals.new.fetch(workdir) }
      assert_match(/drifted/, error.message)
      refute File.exist?(File.join(workdir, FILENAME))
    end
  end

  # -- registry ------------------------------------------------------------------

  def test_registry_entry_and_manifest_agree
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["bialek-annals"]
    refute_nil entry
    assert_equal "Nabu::Adapters::BialekAnnals", entry.adapter_class_name
    assert entry.wired, "wired since its verified first sync (2026-12-24)"
    assert_equal "manual", entry.sync_policy
    assert_includes entry.axes, "tibetan"
    assert_equal "attribution", entry.manifest.license_class
    assert_match(/cc-by-4\.0/, entry.manifest.license)
  end
end
