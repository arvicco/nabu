# frozen_string_literal: true

require "test_helper"

# `show … --parallel` over a parallel a source states (SuttaCentral's
# SN 56.11 ↔ Toh 337): the header says who states the parallel, the note
# says it is a parallel and not a translation, and the other side's block
# names the place the statement gives.
class ShowStatedParallelCliTest < Minitest::Test
  P = Nabu::Query::Parallel

  def result
    pali = P::Line.new(suffix: ":2.1", urn: "urn:nabu:suttacentral:sn56.11:2.1",
                       text: "“Dveme, bhikkhave, antā pabbajitena na sevitabbā.", withdrawn: false, anchor: nil)
    tibetan = P::Line.new(suffix: ":275a.6", urn: "urn:nabu:derge-kangyur:toh337:275a.6",
                          text: "༄༅། །རྒྱ་གར་སྐད་དུ། དྷརྨ་ཙཀྲ་སཱུ་ཏྲ།", withdrawn: false, anchor: nil)
    group = P::Group.new(kind: :block, anchor: ":275a.6–:277a.4", covers_first: ":2.1", covers_last: ":2.1",
                         originals: [pali], translation: tibetan, clipped: false,
                         shown_first: ":2.1", shown_last: ":2.1",
                         label: "folio lines 275a.6–277a.4 of the other text, the place SuttaCentral states")
    P::Result.new(left: P::Side.new(urn: "urn:nabu:suttacentral:sn56.11", title: "SN 56.11", language: "pli"),
                  right: P::Side.new(urn: "urn:nabu:derge-kangyur:toh337", title: "The Sūtra of the Wheel of Dharma",
                                     language: "xct"),
                  groups: [group], scope: ":2.1", other_languages: [], alignment: :stated,
                  alignment_note: "A parallel, not a translation of this text: SuttaCentral states …",
                  role: :parallel, stated_by: "SuttaCentral")
  end

  def test_the_view_says_who_states_the_parallel_and_names_the_place
    out, = capture_io { Nabu::CLI.new.send(:print_parallel, result) }

    assert_includes out, "parallel: urn:nabu:derge-kangyur:toh337 — The Sūtra of the Wheel of Dharma [xct]"
    assert_includes out, "aligned where SuttaCentral states the parallel: 0 paired, 1 block covering 1 line"
    assert_includes out, "A parallel, not a translation of this text"
    assert_includes out, "Dveme, bhikkhave, antā"
    assert_includes out, "xct [:275a.6–:277a.4 — covers :2.1–:2.1] — folio lines 275a.6–277a.4"
  end
end
