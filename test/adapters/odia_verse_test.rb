# frozen_string_literal: true

require "test_helper"
require "nabu/adapters/odia_verse"

module Adapters
  # OdiaVerse: the verse rule over the Odia Wikisource's keyed lines. The
  # lines are real (test/fixtures/or-wikisource, 2026-12-28).
  class OdiaVerseTest < Minitest::Test
    V = Nabu::Adapters::OdiaVerse

    def texts(stanzas, apparatus: false) = V.page(stanzas.map { [_1, nil] }, apparatus: apparatus).verses.map(&:first)

    def test_a_verse_number_closes_the_couplet
      lines = ["ନମସ୍ତେ କମଳା ମାଗୋ ସାଗର ଦୁଲ୍ଲଣୀ ।", "ନମସ୍ତେ ନମସ୍ତେ ଲକ୍ଷ୍ମୀ ବିଷ୍ଣୁଙ୍କ ଘରଣୀ ।୧।",
               "ନମସ୍ତେ କମଳା ମାଗୋ ଅତି ଦୟାବତୀ ।", "ସ୍ଥାବର ଜଙ୍ଗମ କୀଟ ଆଦି ପାଳୁ ନିତି ।୨।"]
      assert_equal [lines[0..1].join("\n"), lines[2..3].join("\n")], texts([lines])
    end

    def test_a_bracketed_tag_after_the_number_still_closes
      line = "ପ୍ରଳମ୍ବିତେ ଖଟଇଂ ଶ୍ରୀ କପିଳେଶ୍ୱର ମହାରଜା ।୫ । (କପିଳେନ୍ଦ୍ର)"
      assert_match V::VERSE_NUMBER, line
      assert_match V::VERSE_NUMBER, "କରନ୍ତି ମଥୁରା ବିଜୟେ ଦାଣ୍ଡେ ଦେଖ ସଙ୍ଗାତ ...(୧)"
      assert_match V::VERSE_NUMBER, "କଳା ଶ୍ରୀମୁଖ ବାରେ ଦେଖିବା ଚାଲ ରେ ।। ୦୧ ।।"
    end

    def test_double_dandas_close_where_nothing_is_numbered
      lines = ["ଦୀନବନ୍ଧୁ ଦଇତାରୀ ଦୁଃଖ ନଗଲା ମୋହରି ।", "ହେଲ କି ନିଷ୍ଠୁର ଚିତ୍ତ ନୀଳାଚଳେ ବିଜେ କରି ।।"]
      assert_equal [lines.join("\n")], texts([lines])
    end

    def test_a_few_numbered_lines_do_not_make_a_numbered_page
      couplets = Array.new(20) { |i| ["ପଦ #{i}", "ଶେଷ #{i} ।"] }.flatten
      lines = couplets + ["ଶେଷ ।୧।"]
      assert_equal 21, texts([lines]).size
    end

    def test_a_couplet_parted_by_a_blank_line_runs_on_a_numbered_page
      stanzas = [["କହଇ ମନ ଆରେ ମୋ ବୋଲ କର ।"], ["କଳା ଶ୍ରୀମୁଖ ବାରେ ଦେଖିବା ଚାଲ ରେ ।। ୦୧ ।।"],
                 ["କେତେ ଦିନକୁ ମନ ବାନ୍ଧିଛୁ ଆଣ୍ଟ ।"], ["କି ଘେନି ଯିବୁ ତୋର ଛୁଟିଲେ ଘଟରେ ? ।। ୦୨ ।।"]]
      assert_equal 2, texts(stanzas).size
      assert texts(stanzas).first.start_with?("କହଇ ମନ ଆରେ ମୋ ବୋଲ କର ।\nକଳା")
    end

    def test_a_heading_stanza_stays_its_own_passage
      stanzas = [["ପ୍ରଥମ ଛାନ୍ଦ", "ରାଗ – ଚକ୍ରକେଳି"], ["ଜୟ ଗୋବିନ୍ଦ ଗୋକୁଳ ସୁନ୍ଦର । ଜୟ ରାମ-ଅନୁଜ ଦାମୋଦର । ୧ ।"]]
      assert_equal ["ପ୍ରଥମ ଛାନ୍ଦ\nରାଗ – ଚକ୍ରକେଳି", stanzas[1][0]], texts(stanzas)
    end

    def test_the_apparatus_is_counted_and_never_kept
      lines = ["ସତ୍ୟ ଭଗ୍ନ ଦୋଷ ମାଗୋ ହୋଉଛିଟି ମୁକୁ ।୪୫ ।", V::RULE_MARK,
               "୪୧ ।୨ ଅକୁଳିଆ ଯୋଗୀ ସେ କାହିଂ ତାର କୁଳଗୋତ୍ର ।", "୩୩ ।୨ ଓହୋ-ଉଭୟ",
               "ପିତାର ବଚନ ଯେ ଶୁଣିଣ ଧବଳାଙ୍ଗୀ", "ବାହୁଡିଣ ଆସି ଦେବୀ ବସିଲାକ ବେଗି ।୪୬ ।"]
      split = V.page([[lines, nil]], apparatus: true)
      assert_equal 3, split.apparatus_lines
      assert_equal [lines[0], lines[4..5].join("\n")], split.verses.map(&:first)
    end

    def test_an_added_reading_runs_through_its_closing_danda
      lines = ["ସ୍ୱାମୀ ଯେବଣ ଶାହାସ୍ର ଲେଖନ କଲୁ ଯେବଣ ଯୋଗେ ।୨୯ ।", "୨୯ ପଦପରେ କେତେକ ପୋଥିରେ ଅଧିକା ପାଠ -",
               "ଜୟତୁ ସ୍ୱାମୀ ଜଗତ ମୋହନ ବାସୁଦେବ", "ଭଗତ ଜନେ ସଦୟ ନାଥ ସ୍ୱର୍ଗ ସୁର ଦେବ ।",
               "ସେ ନଦୀର ତୀରେ ପ୍ରଶୁରାମ ଘାଟଇଂ", "କନକାବତୀ ନାମେ ପାଟଣା ପ୍ରକାଶଇ ।୮ ।"]
      split = V.page([[lines, nil]], apparatus: true)
      assert_equal 3, split.apparatus_lines
      assert_equal [lines[0], lines[4..5].join("\n")], split.verses.map(&:first)
    end

    def test_without_the_apparatus_flag_nothing_is_dropped
      lines = ["୪୧ ।୨ ଅକୁଳିଆ ଯୋଗୀ ସେ କାହିଂ ତାର କୁଳଗୋତ୍ର ।"]
      assert_equal 0, V.page([[lines, nil]]).apparatus_lines
    end
  end
end
