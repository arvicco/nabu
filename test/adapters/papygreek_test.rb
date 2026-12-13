# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Nabu::Adapters::Papygreek: the PapyGreek Treebanks v3.0 — Greek
# documentary papyri with hand-annotated dependency trees in two layers
# (original and regularized spelling), one document per file, one passage
# per sentence, gold. Fixtures: whole real v3.0 files,
# test/fixtures/papygreek/README.md.
class PapygreekTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("papygreek")
  UPZ29 = "urn:nabu:papygreek:upz.1.29"
  UPZ49 = "urn:nabu:papygreek:upz.1.49"
  CLAUD = "urn:nabu:papygreek:o.claud.2.236"
  ZENON = "urn:nabu:papygreek:p.cair.zen.1.59085"
  PARSER = Nabu::Adapters::PapygreekParser

  def conformance_adapter = Nabu::Adapters::Papygreek.new

  def conformance_workdir = FIXTURES

  def conformance_expected_source_id = "papygreek"

  def adapter = conformance_adapter

  def document(urn)
    ref = adapter.discover(FIXTURES).find { _1.id == urn } || flunk("no ref #{urn}")
    adapter.parse(ref)
  end

  # -- identity ------------------------------------------------------------------------------

  def test_discover_yields_every_file_by_its_upstream_name
    assert_equal [CLAUD, ZENON, UPZ29, UPZ49], adapter.discover(FIXTURES).map(&:id)
  end

  def test_documents_are_greek_with_one_passage_per_sentence
    doc = document(CLAUD)
    assert_equal "grc", doc.language
    assert_equal "o.claud.2.236", doc.title
    assert_equal %w[1 2 3 4].map { "#{CLAUD}:#{_1}" }, doc.passages.map(&:urn)
  end

  # -- the two layers ------------------------------------------------------------------------

  def test_the_passage_reads_the_regularized_layer_and_keeps_the_original_as_annotation
    passage = document(CLAUD).passages[1]
    assert_equal "γράψον μοι τὴν φάσιν ὅτι ἔλαβα ἢ οὐκ ἔλαβα.", passage.text
    assert_equal "γράψον μυ τὴν φάσιν ὅτι ἔλαβα εἲ οὐκ αἴλαβα.", passage.annotations["text_orig"]
  end

  def test_tokens_carry_the_reg_layer_in_the_family_keys_and_both_layers_verbatim
    token = document(CLAUD).passages[1].annotations["tokens"].find { _1["form_reg"] == "μοι" }
    assert_equal "μυ", token["orig_form"]
    assert_equal "ἐγώ", token["lemma"]
    assert_equal token["lemma_reg"], token["lemma"]
    assert_equal token["postag_reg"], token["postag"]
    assert_equal token["relation_reg"], token["relation"]
    assert_equal token["head_reg"], token["head"]
    assert token.key?("postag_orig")
  end

  def test_a_sentence_whose_layers_agree_carries_no_text_orig
    refute document(ZENON).passages.first.annotations.key?("text_orig")
  end

  # -- the reading form ----------------------------------------------------------------------

  def test_leiden_plus_sigla_read_as_the_print_edition_text
    {
      "Εὐδα[ι]μ̣ονὶς" => "Εὐδαιμονὶς", "(λαμπρ(οτάτου))" => "λαμπροτάτου", "((ἔτους))" => "ἔτους",
      "Την_.3[_.?]" => "Την[…]", "[_.ca.17?]με" => "[…]με", "_.aramaic.ell.1lin" => "[…]",
      "〚κβ〛" => "⟦κβ⟧", "βούλομαι*filler*" => "βούλομαι", "δέ<δω>κες" => "δέδωκες",
      "τοῦτο{ν}" => "τοῦτον", "\\γ/ραπτὸν" => "γραπτὸν", "Ἰ(¨)ωάννου" => "Ἰωάννου",
      "(δρα|^χ^|(μῶν))" => "δραχμῶν", "¯ιβ¯" => "ιβ", "ἐπι⧙(⧘μ(έλ))ου" => "ἐπιμέλου",
      "||↕:καὶ||" => "καὶ", "(Ἀρσιν(οειτ-?))" => "Ἀρσινοειτ", "((ὧν?))" => "ὧν", "vac.?" => "",
      "[((1/2))]" => "1/2"
    }.each { |form, reading| assert_equal reading, PARSER.reading(form), form }
  end

  def test_the_token_form_is_the_reading_and_the_upstream_form_stays
    token = document(UPZ29).passages.first.annotations["tokens"].first
    assert_equal "((ἔτους))", token["form_reg"]
    assert_equal "ἔτους", token["form"]
  end

  def test_placeholder_nodes_keep_their_form_and_stay_out_of_the_text
    tokens = [{ "form_reg" => "[0]", "form" => "[0]", "orig_form" => "[0]", "lemma" => "Φιλικώς" },
              { "form_reg" => "[0]", "form" => "[0]", "orig_form" => "[0]", "artificial" => "elliptic" },
              { "form_reg" => "χαίρειν", "form" => "χαίρειν", "orig_form" => "χαίρειν" }]
    assert_equal "χαίρειν", PARSER.surface(tokens)
    assert_equal "[0]", PARSER.token("form_reg" => "[0]", "orig_form" => "[0]")["form"]
  end

  def test_punctuation_is_a_lemma_placeholder
    stop = document(ZENON).passages.first.annotations["tokens"].find { _1["form_reg"] == "." }
    assert_equal "u--------", stop["postag"]
    refute stop.key?("lemma")
    assert_equal "punc1", stop["lemma_placeholder"]
  end

  # -- metadata ------------------------------------------------------------------------------

  def test_the_trismegistos_numbers_link_to_the_held_papyri
    meta = document(UPZ29).metadata
    assert_equal ["tm:3420"], meta["related"], "a repeated TM number links once"
    assert_equal "3420 3420", meta["tm_nr"]
    assert_equal "3420a 3420b", meta["hgv"]
    assert Nabu::Adapters::Papygreek.reference_edges?
  end

  def test_the_date_envelope_is_the_documents_own_one_sided_where_upstream_gives_one_bound
    assert_equal({ "not_before" => -162, "not_after" => -162, "raw" => "-162" }, document(UPZ29).metadata["date"])
    assert_equal({ "not_after" => -161, "raw" => "-161" }, document(UPZ49).metadata["date"])
  end

  def test_the_country_is_the_place_and_the_region_label_rides_verbatim
    meta = document(CLAUD).metadata
    assert_equal "Egypt", meta["place"]
    assert_equal "Egypt: Eastern Desert", meta["place_label"]
    refute document(ZENON).metadata.key?("place"), "an empty place_name claims nothing"
  end

  def test_text_types_join_as_the_genre_and_hands_ride_with_their_persons
    meta = document(UPZ29).metadata
    assert_equal "BUSINESS: Receipt", meta["genre"], "the category-less hand names none; repeats collapse"
    assert_equal 3, meta["hands"].size
    person = meta["hands"].first["persons"].first
    assert_equal({ "pg_id" => "105", "tm_id" => "35723", "role" => "writer",
                   "name" => "Apollonios (Ἀπολλώνιος), son of Glaukias", "gender" => "1" }, person)
    assert_equal "ADMINISTRATION: Petition", document(UPZ49).metadata["genre"]
  end

  def test_annotators_ride_without_their_addresses
    annotators = document(UPZ29).metadata["annotators"]
    assert_includes annotators, "Marja Vierros — approved (reg, 2020-01-30)"
    refute(annotators.any? { _1.include?("@") })
  end

  def test_a_file_in_another_language_is_a_parse_error
    Dir.mktmpdir do |dir|
      path = File.join(dir, "documentary", "x", "x.1.xml")
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, File.read(File.join(FIXTURES, "documentary", "upz", "upz.1.49.xml"))
                           .sub('xml:lang="grc"', 'xml:lang="la"'))
      assert_raises(Nabu::ParseError) { adapter.parse(adapter.discover(dir).first) }
    end
  end

  # -- store: gold lemmas end to end -----------------------------------------------------------

  def test_loads_idempotently_and_indexes_gold_lemmas
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "papygreek", name: "x", adapter_class: "Nabu::Adapters::Papygreek",
                                        license_class: "attribution")
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal [4, 0], [first.added, first.errored]
    assert_equal 12, db[:passages].count
    second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 4, second.skipped
    assert_equal [1], db[:passages].distinct.select_map(:revision)

    fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    Nabu::Store::Indexer.rebuild!(catalog: db, fulltext: fulltext, lemma_tiers: {})
    rows = fulltext[Nabu::Store::Indexer::LEMMA_TABLE]
    assert_equal ["gold"], rows.select_map(:tier).uniq
    lemmas = rows.select_map(:lemma_raw)
    assert_includes lemmas, "λαμβάνω"
    refute_includes lemmas, "punc1"
  ensure
    fulltext&.disconnect
    db&.disconnect
  end

  def test_the_postag_decodes_through_the_morph_facade
    token = document(CLAUD).passages[1].annotations["tokens"].find { _1["form_reg"] == "γράψον" }
    features = Nabu::Query::MorphFacets.readings(token, source: "papygreek").first
    assert_equal ["imp"], features["mood"]
  end

  # -- registration ----------------------------------------------------------------------------

  def test_registry_carries_the_wired_source
    entry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))["papygreek"]
    refute_nil entry
    assert entry.wired, "wired after the verified first sync of 2026-12-13"
  end
end
