# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::Adapters::ExmaraldaExbParser: the EXMARaLDA basic-transcription
# (.exb) parser family — sentences from the ref tier, sentence layers by
# tier name, words from tx with their aligned annotation tiers.
class ExmaraldaExbParserTest < Minitest::Test
  FIXTURES = Nabu::TestSupport.fixtures("inel-kamas")
  PRAYER = File.join(FIXTURES, "flk/NN_1914_Prayer_flk/NN_1914_Prayer_flk.exb")
  MISC = File.join(FIXTURES, "misc/PKZ_196X_SU0220_rest2_misc/PKZ_196X_SU0220_rest2_misc.exb")
  HAIR = File.join(FIXTURES, "nar/PKZ_196X_BrushingHair_nar/PKZ_196X_BrushingHair_nar.exb")
  TOILET = File.join(Nabu::TestSupport.fixtures("inel-enets"),
                     "conv/KIP_NVP_2008_Toilet_conv/KIP_NVP_2008_Toilet_conv.exb")

  def parse(path) = Nabu::Adapters::ExmaraldaExbParser.parse(path)

  def test_a_conversation_reads_each_speakers_tiers_and_orders_by_the_timeline
    transcription = parse(TOILET)
    assert_equal %w[NVP KIP], transcription.speakers
    sentences = transcription.sentences
    assert_equal %w[NVP.001 KIP.001 KIP.002], sentences.first(3).map(&:citation)
    assert_equal %w[001 002 003], sentences.first(3).map(&:order), "the global sentence order in parentheses"
    assert_equal(["Bagodo", "(kanʼ-)?"], sentences.first.tokens.map { _1["form"] },
                 "NVP's sentence spans KIP's first one in time; each keeps its own words")
    assert_equal(["Biɔmo,", "šiiʔ."], sentences[1].tokens.map { _1["form"] })
  end

  def test_one_sentence_per_ref_event_cited_without_the_text_name
    transcription = parse(PRAYER)
    assert_equal "NN_1914_Prayer_flk", transcription.name
    assert_equal ["NN"], transcription.speakers
    assert_equal %w[001 002], transcription.sentences.map(&:citation)
    assert_equal "NN_1914_Prayer_flk.001 (001.001)", transcription.sentences.first.ref
    assert_equal "001.001", transcription.sentences.first.order
  end

  def test_sentence_tiers_ride_by_their_own_names
    tiers = parse(PRAYER).sentences.first.tiers
    assert_equal "Ijazaŋbə, abazaŋbə, tʼün eiet, tʼü_bün eiet, sanəlaʔ ige bojargut!", tiers["ts"]
    assert tiers["stl"].start_with?("i̯ăzăŋbɒʿ, abazaŋbaʿ")
    assert tiers["fe"].start_with?("My mothers, my fathers")
    assert tiers["fr"].start_with?("Матери мои")
    assert tiers["fg"].start_with?("Meine Mütter")
    assert tiers["ltg"].start_with?("Unsere Mutter")
  end

  def test_words_carry_their_aligned_tiers
    tokens = parse(PRAYER).sentences.first.tokens
    assert_equal 9, tokens.size
    assert_equal({ "form" => "Ijazaŋbə,", "mb" => "ija-zaŋ-bə", "mp" => "ija-zAŋ-m", "ge" => "mother-PL-POSS.1SG",
                   "gr" => "мать-PL-POSS.1SG", "mc" => "n-n:num-n:case.poss", "ps" => "n", "SeR" => "0.1.h:Poss",
                   "IST" => "accs-gen" }, tokens.first)
    assert_equal "TURK:core", tokens[1]["BOR"]
  end

  def test_an_annotation_spanning_several_words_sits_on_the_first_with_its_width
    first = parse(PRAYER).sentences.last.tokens.first
    assert_equal "pp:G", first["SeR"]
    assert_equal 2, first["SeR_span"]
  end

  def test_notes_are_collected_per_sentence
    sentences = parse(HAIR).sentences
    assert_equal ["[GVY:] Most probably, this use is due to the Russian polysemy: чесать 'scratch; comb'"],
                 sentences.first.notes
    assert_empty sentences[1].notes
  end

  def test_a_word_without_glosses_keeps_its_form_only
    tokens = parse(MISC).sentences.first.tokens
    assert_equal({ "form" => "(n-)" }, tokens[1])
  end

  # Upstream typos in the ref label (real, trimmed specimens): the label
  # and the first parenthesized order are read, the residue is ignored,
  # and the ref rides verbatim.
  RAVEN = File.join(FIXTURES, "flk/PKZ_196X_SunMoonAndRaven_flk/PKZ_196X_SunMoonAndRaven_flk.exb")
  BROTHERS = File.join(FIXTURES, "flk/AA_1914_Brothers_flk/AA_1914_Brothers_flk.exb")
  KHANTY = File.join(Nabu::TestSupport.fixtures("inel-nenets"),
                     "flk/YaVD_1976_OldKhantysSon_flk/YaVD_1976_OldKhantysSon_flk.exb")

  def test_an_annotation_typed_after_the_order_is_residue
    second = parse(RAVEN).sentences[1]
    assert_equal "002", second.citation
    assert_equal "002", second.order
    assert_equal "PKZ_196X_SunMoonAndRaven_flk.002 (002)np.h:S", second.ref
  end

  def test_a_doubled_closing_parenthesis_is_residue
    sentences = parse(BROTHERS).sentences
    assert_equal %w[068 069 070], sentences.map(&:citation)
    assert_equal "004.007", sentences[1].order
  end

  def test_two_labels_merged_into_one_ref_cite_the_first
    sentences = parse(KHANTY).sentences
    assert_equal %w[068 069 070], sentences.map(&:citation), "upstream renumbered the next sentence 070"
    assert_equal "001.069", sentences[1].order
    assert_equal "YaVD_1976_OldKhantysSon_flk.069 (001.069)YaVD_1976_OldKhantysSon_flk.070 (001.070)",
                 sentences[1].ref
  end

  def test_a_ref_without_a_label_is_a_parse_error
    Dir.mktmpdir do |dir|
      path = File.join(dir, "bad.exb")
      File.write(path, File.read(PRAYER).sub("NN_1914_Prayer_flk.001 (001.001)", "(001.001)"))
      assert_raises(Nabu::ParseError) { parse(path) }
    end
  end

  def test_malformed_xml_is_a_parse_error
    Dir.mktmpdir do |dir|
      path = File.join(dir, "bad.exb")
      File.write(path, "<basic-transcription><basic-body>")
      assert_raises(Nabu::ParseError) { parse(path) }
    end
  end
end
