# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::WordClasses: closed-class lemmas where a part of speech is
  # held (Latin, through the LiLa form table), nothing claimed elsewhere.
  class WordClassesTest < Minitest::Test
    Record = Nabu::Lila::Record

    # LiLa's rows under the forms asked: et is a conjunction (and a noun),
    # hostis a noun, quis a hypolemma pronoun spelled otherwise.
    class Resolver
      ROWS = {
        "et" => [Record.new(lila_id: "1", form: "et", pos: "coordinating_conjunction", variants: [], hypolemma: false),
                 Record.new(lila_id: "2", form: "et", pos: "noun", variants: [], hypolemma: false)],
        "hostis" => [Record.new(lila_id: "3", form: "hostis", pos: "noun", variants: [], hypolemma: false)],
        "quo" => [Record.new(lila_id: "4", form: "qui", pos: "pronoun", variants: [], hypolemma: true)]
      }.freeze

      def lookup(form) = ROWS.fetch(form, [])
    end

    def classes = Nabu::Query::WordClasses.new(latin: Resolver.new)

    def test_a_latin_lemma_is_closed_class_by_its_lila_part_of_speech
      assert classes.held?("lat")
      assert classes.closed?("lat", "et"), "a conjunction lemma spelled et"
      refute classes.closed?("lat", "hostis")
      refute classes.closed?("lat", "quo"), "only a lemma spelled as the key, never a hypolemma of another form"
    end

    def test_no_part_of_speech_is_claimed_where_none_is_held
      refute classes.held?("grc")
      refute classes.closed?("grc", "και")
      refute Nabu::Query::WordClasses.new.held?("lat"), "an unbuilt Latin table holds nothing"
    end
  end
end
