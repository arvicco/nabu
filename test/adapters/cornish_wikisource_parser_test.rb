# frozen_string_literal: true

require "test_helper"
require "json"

module Adapters
  # The cornish-wikisource parser family over REAL Multilingual Wikisource
  # renderings (the kw-wikisource fixture envelopes): Norris's Ordinalia
  # (printed numbers every fifth line, a misprinted one, folio marks,
  # speaker rubrics, Latin stage directions, footnote blocks, the closing
  # cast list), the Creacon (count-back before the first printed number,
  # braced variant readings, "fo. 1, b."), Pascon's stanzas, the
  # Campanile word list and Tregear's prose.
  class CornishWikisourceParserTest < Minitest::Test
    PAGES = File.join(Nabu::TestSupport.fixtures("kw-wikisource"), "pages")
    Profile = Nabu::Adapters::CornishWikisourceParser::Profile

    def parse(pageid, profile)
      envelope = JSON.parse(File.read(File.join(PAGES, "#{pageid}.json")))
      Nabu::Adapters::CornishWikisourceParser.new.parse(envelope.fetch("html"), profile)
    end

    def origo = @origo ||= parse(52_758, Profile.new(mode: :verse, headings: /INCIPIT|ORDINALE/))
    def verse(result) = result.lines.select { |line| line.kind == :verse }
    def at(result, number) = verse(result).find { |line| line.line == number } || flunk("no line #{number}")

    def test_printed_numbers_anchor_and_the_lines_between_count_on
      first = verse(origo).first
      assert_equal ["En tas a nef y'm gylwyr·", 1, "DEUS PATER", "1a"],
                   [first.text, first.line, first.speaker, first.folio]
      assert_equal "ha hethyv me ct thesyr", at(origo, 5).text, "the tab-printed 5"
      assert_equal "ORDINALE DE ORIGINE MUNDI", first.section
    end

    def test_a_misprinted_number_no_neighbour_agrees_with_is_ignored
      # The transcription prints "310" where Norris has 320 (between 315
      # and 325): the count wins, nothing resyncs.
      assert_equal "a rys thyugh yn parathys", at(origo, 320).text
      assert_equal "a das dev y'th wolowys", at(origo, 325).text
      assert_empty origo.renumbered
    end

    def test_footnote_blocks_and_the_cast_list_never_become_text
      texts = origo.lines.map(&:text)
      refute(texts.any? { |text| text.include?("This stanza is written") })
      refute(texts.any? { |text| text.start_with?("L. 18") })
      refute(texts.any? { |text| text.include?("LXXVII") || text.start_with?("Deus pater") })
    end

    def test_latin_rubrics_are_stage_directions
      stages = origo.lines.select { |line| line.kind == :stage }.map(&:text)
      assert_includes stages, "Hic faciat Adam et dicit Deus"
      assert_includes stages, "Tune ueniet Deus pater ad Adam et dicit ei"
      assert_equal ["DEUS PATER", "ADAM", "EVA", "SERPENS A. DEMON"], verse(origo).map(&:speaker).uniq.first(4)
    end

    def test_lines_before_the_first_printed_number_count_back
      creacon = parse(62_760, Profile.new(mode: :verse, start: /\ATHE FATHER IN HEAVEN/))
      first = verse(creacon).first
      assert_equal ["Ego sum Alpha et Omega", 1, "THE FATHER IN HEAVEN"], [first.text, first.line, first.speaker]
      eight = at(creacon, 8)
      assert_equal ["in mere honor ha vertew", "{N yn; vertewe}"], [eight.text, eight.apparatus]
      assert_equal "1b", at(creacon, 49).folio, "the 'fo. 1, b.' mark sets the folio"
      assert_equal "Genesis capite primo", creacon.lines.find { |line| line.kind == :stage }.text
    end

    def test_pascon_stanzas_number_their_lines
      pascon = parse(8135, Profile.new(mode: :stanza, stop: /\AScan settings:/)).lines
      assert_equal ["1", 1, "Tays ha mab han speris sans"], pascon.first.to_h.values_at(:stanza, :line, :text)
      assert_equal ["259", 8, "ȝe gryst y fyth anbarth cleth"], pascon.last.to_h.values_at(:stanza, :line, :text)
    end

    def test_the_word_list_keeps_form_latin_and_entry
      entries = parse(8133, Profile.new(mode: :entries, start: /\Aa:\s/)).lines
      assert_equal ["a: in guan a scient", "energuminus", "391"], entries.first.to_h.values_at(:text, :gloss, :entry)
      tobia = entries.find { |entry| entry.text.start_with?("cennen") }
      assert_equal ["cennen [Tobia]", "membra[na]", nil], tobia.to_h.values_at(:text, :gloss, :entry)
      refute(entries.any? { |entry| entry.text == "[sic]" })
    end

    def test_prose_folios_and_headings_set_context
      tregear = parse(52_761, Profile.new(mode: :prose, start: /\ACUM\s+TE\s+JHESUS/,
                                          headings: /\A[^a-z]*[[:upper:]]{3}[^a-z]*\z/)).lines
      assert(tregear.all? { |line| line.kind == :prose })
      assert_equal "DE CREATIONE HOMINI", tregear.first.section
      assert_match(/\AIma an profet Dauit in peswar vgans/, tregear.first.text)
      assert(tregear.all? { |line| line.text.length <= 1_600 }, "long paragraphs split at sentence ends")
    end
  end
end
