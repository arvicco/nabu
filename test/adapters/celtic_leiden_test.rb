# frozen_string_literal: true

require "test_helper"

# CelticLeiden::SuppliedBrackets — the Leiden brackets an EpiDoc walker
# prints around <supplied> letters. Element shapes are the ones the IIP
# records carry (test/fixtures/iip): reason="lost" restorations inside a
# word, several in a row, and a gap beside them.
class CelticLeidenTest < Minitest::Test
  Brackets = Nabu::Adapters::CelticLeiden::SuppliedBrackets

  def supplied(reason = "lost")
    Nokogiri::XML(%(<supplied reason="#{reason}">x</supplied>)).root
  end

  # Walk a list of steps: a String is text, [:supplied, reason, *steps] a
  # supplied element, :gap the walker's gap marker.
  def render(*steps)
    buffer = +""
    brackets = Brackets.new
    walk = lambda do |items|
      items.each do |item|
        case item
        in String then brackets.append(item, buffer)
        in :gap then buffer << "[…]"
        in [:supplied, reason, *inner]
          brackets.enter(supplied(reason))
          walk.call(inner)
          brackets.leave(buffer)
        end
      end
    end
    walk.call(steps)
    buffer
  end

  def test_lost_letters_inside_a_word_take_square_brackets
    assert_equal "θάρσ[ει]", render("θάρσ", [:supplied, "lost", "ει"])
  end

  def test_omitted_letters_take_angle_brackets
    assert_equal "ἔτ⟨η⟩", render("ἔτ", [:supplied, "omitted", "η"])
  end

  def test_other_reasons_read_through
    assert_equal "ab", render("a", [:supplied, "subaudible", "b"])
    assert_equal "ab", render("a", [:supplied, "undefined", "b"]), "letters an earlier editor saw"
  end

  def test_the_bracket_never_opens_or_closes_on_whitespace
    assert_equal "το [δούλου] σου", render("το", [:supplied, "lost", " δούλου "], "σου")
  end

  def test_neighbouring_restorations_print_as_one
    assert_equal "το[ῦ δούλου σου] […]ά",
                 render("το", [:supplied, "lost", "ῦ"], " ", [:supplied, "lost", "δούλου"], " ",
                        [:supplied, "lost", "σου"], " ", :gap, "ά")
  end

  def test_a_gap_between_restorations_keeps_them_apart
    assert_equal "[α][…][β]", render([:supplied, "lost", "α"], :gap, [:supplied, "lost", "β"])
  end

  def test_a_nested_restoration_is_marked_once
    assert_equal "[αβγ]", render([:supplied, "lost", "α", [:supplied, "lost", "β"], "γ"])
  end

  def test_a_supplied_space_prints_no_brackets
    assert_equal "a b", render("a", [:supplied, "lost", " "], "b")
  end

  # The index joins a word across a bracket only between letters: a
  # bracket that would stand beside a digit inside a word is not printed.
  def test_no_bracket_splits_a_word_with_a_digit
    assert_equal "ב4 למלך", render("ב", [:supplied, "lost", "4"], " למלך")
    assert_equal "10", render([:supplied, "lost", "1"], "0")
    assert_equal "[1] 0", render([:supplied, "lost", "1"], " 0")
  end

  # A private-use letter (AIO writes Attic signs so) is a word character
  # to the index's tokenizer but not a letter the bracket join reads.
  def test_no_bracket_splits_a_word_at_a_private_use_letter
    assert_equal "δ\u{E000}μος", render("δ\u{E000}", [:supplied, "lost", "μος"])
    assert_equal "δὲ\u{E000}ναι", render("δ", [:supplied, "lost", "ὲ\u{E000}"], "ναι")
  end

  # The streaming walkers (DDbDP, EDH) hand the element over as the
  # Nokogiri::XML::Reader positioned on it, not as a DOM node.
  def test_a_reader_positioned_on_the_element_gives_the_reason
    marks = %w[lost omitted subaudible].map do |reason|
      reader = Nokogiri::XML::Reader(%(<supplied reason="#{reason}">x</supplied>))
      reader.read
      Nabu::Adapters::CelticLeiden.supplied_marks(reader)
    end
    assert_equal [%w[[ ]], %w[⟨ ⟩], nil], marks
  end
end
