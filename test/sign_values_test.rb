# frozen_string_literal: true

require "test_helper"

# Nabu::SignValues: the sound values and letter order of the alphabets whose
# Unicode names give a letter's name but not its value (config/
# sign_values.yml). Expected readings from the handbooks the table names:
# Bordreuil & Pardee's Ugaritic abecedary (KTU 5.6), Wright's Gothic
# grammar §§1–3, Friedrich & Röllig's Phoenician alphabet.
class SignValuesTest < Minitest::Test
  def read(glyph)
    Nabu::SignValues.fields(glyph.ord).to_h { |field| [field.label, field.value] }
  end

  def test_ugaritic_values_and_the_abecedary_order
    assert_equal({ "sound value" => "ʾa", "position in the abecedary" => "1 of 30" }, read("𐎀"))
    assert_equal({ "sound value" => "ḫ", "position in the abecedary" => "4 of 30" }, read("𐎃"))
    assert_equal({ "sound value" => "s₂", "position in the abecedary" => "30 of 30" }, read("𐎝"))
    assert_empty read("𐎟"), "the word divider is no letter of the abecedary"
  end

  def test_gothic_values_and_the_numeral_letters
    assert_equal({ "sound value" => "ƕ", "position in the alphabet" => "25 of 27" }, read("𐍈"))
    assert_equal({ "sound value" => "þ", "position in the alphabet" => "9 of 27" }, read("𐌸"))
    assert_equal({ "position in the alphabet" => "18 of 27" }, read("𐍁"), "NINETY carries no sound value")
  end

  def test_phoenician_values
    assert_equal({ "sound value" => "ʿ", "position in the alphabet" => "16 of 22" }, read("𐤏"))
    assert_empty read("ᚠ"), "a script no table covers gives nothing"
  end

  def test_every_table_names_its_handbook_and_its_order
    Nabu::SignValues.table.each do |key, row|
      assert_operator row.fetch("source").size, :>, 10, "#{key} names its handbook"
      assert_includes %w[alphabet abecedary], row.fetch("position"), key
      Integer(row.fetch("first"), 16)
    end
  end
end
