# frozen_string_literal: true

require "test_helper"
require "json"

# The printed edition a Perseus-family text was keyed from: its title,
# edition statement, place, publisher, volume and series, read from the
# TEI header's sourceDesc biblStruct/monogr (the structured record, place
# and publisher apart), and — only where the header carries neither a
# place nor a publisher — the work's __cts__.xml description of the
# edition, carried verbatim (a prose catalogue line, never split by
# guesswork). Metadata only: passage text and urns are untouched, so a
# parse-only sync reconciles the records in place and no index work
# follows. Fixtures: the real trimmed files under test/fixtures/.
class PerseusPrintedEditionTest < Minitest::Test
  include StoreTestDB

  PERSEUS = Nabu::TestSupport.fixtures("perseus")
  ILIAD = "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2"
  HH13 = "urn:cts:greekLit:tlg0013.tlg013.perseus-grc2"
  LIVY = "urn:cts:latinLit:phi0914.phi0011.perseus-lat3"
  TACITUS_ENG = "urn:cts:latinLit:phi1351.phi004.perseus-eng1"
  CYPRIA = "urn:cts:greekLit:tlg4036.tlg023.cypria-grc1"
  NICOMACHUS = "urn:cts:greekLit:tlg0358.tlg001.1st1K-grc1"
  EUGIPPIUS = "urn:cts:latinLit:stoa0119.stoa002.opp-lat1"
  HAFEZ = "urn:cts:farsiLit:hafez.divan.perseus-far1"

  EDITION_KEYS = %w[edition_title edition_statement edition_pub_place edition_publisher edition_volume
                    edition_series edition_series_volume edition_description].freeze

  def parse(adapter, workdir, urn)
    ref = adapter.discover(workdir).find { |candidate| candidate.id == urn }
    refute_nil ref, "#{urn} discovered"
    adapter.parse(ref)
  end

  def edition(metadata) = metadata.slice(*EDITION_KEYS)

  def passage_rows(db, document_id)
    db[:passages].where(document_id: document_id).order(:sequence).select_map(%i[urn content_sha_raw revision])
  end

  def test_the_iliad_names_its_oxford_edition
    meta = parse(Nabu::Adapters::Perseus.new, File.join(PERSEUS, "greekLit"), ILIAD).metadata
    assert_equal({ "edition_title" => "Homeri Opera", "edition_statement" => "Editio Tertia",
                   "edition_pub_place" => "Oxford", "edition_publisher" => "Clarendon Press",
                   "edition_volume" => "1-2", "edition_series" => "Scriptorum classicorum bibliotheca Oxoniensis" },
                 edition(meta))
    assert_equal ["David B. Monro", "Thomas W. Allen"], meta["editors"], "the editors are unchanged"
    assert_equal "1908-1920", meta["source_date"], "the imprint date is unchanged"
  end

  # Two places and two publishers in one imprint are all kept, in order.
  def test_a_joint_imprint_keeps_every_place_and_publisher
    meta = parse(Nabu::Adapters::Perseus.new, File.join(PERSEUS, "greekLit"), HH13).metadata
    assert_equal "London; New York", meta["edition_pub_place"]
    assert_equal "William Heinemann Ltd.; The Macmillan Co.", meta["edition_publisher"]
    assert_equal "Hesiod, the Homeric Hymns and Homerica", meta["edition_title"]
    assert_equal "Loeb Classical Library", meta["edition_series"]
  end

  # A volume scope typed with @type (not @unit) still reads.
  def test_perseus_latin_reads_the_livy_imprint
    meta = parse(Nabu::Adapters::PerseusLatin.new, File.join(PERSEUS, "latinLit"), LIVY).metadata
    assert_equal({ "edition_title" => "Ab urbe condita", "edition_pub_place" => "Oxford",
                   "edition_publisher" => "Oxford University Press", "edition_volume" => "1" }, edition(meta))
  end

  # A reprint's second imprint is not the edition the text follows: the
  # first imprint answers, as the imprint date already does.
  def test_the_first_imprint_answers
    adapter = Nabu::Adapters::PerseusLatin.new(translations: true)
    meta = parse(adapter, File.join(PERSEUS, "latinLit"), TACITUS_ENG).metadata
    assert_equal "London", meta["edition_pub_place"]
    assert_equal "MacMillan and Co.", meta["edition_publisher"]
    assert_equal "1864", meta["source_date"]
  end

  # No imprint in the header (the sourceDesc is a note): the __cts__.xml
  # description of the edition stands in, verbatim.
  def test_without_a_header_imprint_the_cts_description_stands_in
    meta = parse(Nabu::Adapters::Perseus.new, File.join(PERSEUS, "strays"), CYPRIA).metadata
    assert_equal({ "edition_description" => "Unpublished edition of the Omega 1.12 manuscript for the Homer " \
                                            "Multitext project. Brian Clark, ed." }, edition(meta))
  end

  # The header's sourceDesc is a bare <bibl> (no biblStruct): no structured
  # imprint, so the catalogue's description answers, with its year.
  def test_perseus_farsilit_falls_back_to_the_cts_description
    workdir = Nabu::TestSupport.fixtures("perseus-farsilit")
    meta = parse(Nabu::Adapters::PerseusFarsilit.new, workdir, HAFEZ).metadata
    assert_equal ["edition_description"], edition(meta).keys
    assert_match(/Tehran, Caphana-i Maglis\. 1941\.\z/, meta["edition_description"])
  end

  def test_first1k_greek_reads_the_teubner_imprint
    workdir = File.join(Nabu::TestSupport.fixtures("first1k"), "greekLit")
    meta = parse(Nabu::Adapters::First1kGreek.new, workdir, NICOMACHUS).metadata
    assert_equal({ "edition_title" => "Introductio arithmetica", "edition_pub_place" => "Leipzig",
                   "edition_publisher" => "Teubner" }, edition(meta))
  end

  # CSEL's series volume rides the series, beside its own csel_volume key.
  def test_csel_reads_the_imprint_and_the_series_volume
    meta = parse(Nabu::Adapters::Csel.new, Nabu::TestSupport.fixtures("csel"), EUGIPPIUS).metadata
    assert_equal({ "edition_title" => "Eugippi Opera", "edition_pub_place" => "Vienna", "edition_publisher" => "Gerold",
                   "edition_series" => "Corpus Scriptorum Ecclesiasticorum Latinorum",
                   "edition_series_volume" => "9.1" }, edition(meta))
  end

  # PTA's headers list witnesses and prints in a listBibl of their own
  # shape (theses, Patrologia columns); the reader is not applied there.
  def test_pta_records_carry_no_printed_edition_keys
    adapter = Nabu::Adapters::Pta.new
    fixtures = Nabu::TestSupport.fixtures("pta")
    adapter.discover(fixtures).each do |ref|
      assert_empty edition(adapter.parse(ref).metadata), ref.id
    end
  end

  # The parse-only claim: the edition keys change the document's record
  # and nothing else — same content hash, no revision, no passage change,
  # an empty index delta — so the sync's index slice is skipped.
  def test_a_reparse_adding_the_edition_is_metadata_only
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "perseus-greek", name: "Perseus", adapter_class: "Nabu::Adapters::Perseus",
                                        license_class: "attribution")
    loader = Nabu::Store::Loader.new(db: db, source: source, ledger: ledger_test_db)
    document = parse(Nabu::Adapters::Perseus.new, File.join(PERSEUS, "greekLit"), ILIAD)
    before = Nabu::Document.new(urn: document.urn, language: document.language, title: document.title,
                                canonical_path: document.canonical_path,
                                metadata: document.metadata.except(*EDITION_KEYS))
    document.passages.each { |passage| before << passage }
    loader.load([before])
    row = db[:documents].where(urn: ILIAD).first
    passages = passage_rows(db, row[:id])

    report = loader.load([document])

    assert_equal 1, report.updated
    assert_equal 0, report.revised
    refute report.passages_changed?, "no passage changed: the index slice is skipped"
    assert report.index_delta.empty?, "the index delta is empty"
    after = db[:documents].where(urn: ILIAD).first
    assert_equal row[:content_sha256], after[:content_sha256]
    assert_equal row[:revision], after[:revision]
    assert_equal "Clarendon Press", JSON.parse(after[:metadata_json])["edition_publisher"]
    assert_equal passages, passage_rows(db, row[:id])
  end
end
