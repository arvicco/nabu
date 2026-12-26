# frozen_string_literal: true

require "test_helper"

# Nabu::DocumentAddresses — the document's own address upstream, read
# from the metadata field a source's registry line names
# (config/document_addresses.yml). Only a held web address answers; a
# source without a line, a document without the field, or a value that
# is no web address answers nil — no address is ever built from a
# pattern.
class DocumentAddressesTest < Minitest::Test
  def addresses
    Nabu::DocumentAddresses.new("cantus" => "url", "theatre" => "permalink.url")
  end

  def test_the_named_field_answers_the_address
    assert_equal "https://cantusdatabase.org/chant/149265/",
                 addresses.url("cantus", '{"url":"https://cantusdatabase.org/chant/149265/"}')
  end

  def test_a_dotted_path_reaches_into_a_nested_field_and_a_hash_is_read_as_is
    assert_equal "http://gallica.bnf.fr/ark:/12148/x",
                 addresses.url("theatre", { "permalink" => { "url" => "http://gallica.bnf.fr/ark:/12148/x" } })
  end

  def test_nothing_is_invented
    assert_nil addresses.url("perseus-greek", '{"url":"https://example.org/a"}'), "a source without a line"
    assert_nil addresses.url("cantus", '{"title":"x"}'), "a document without the field"
    assert_nil addresses.url("cantus", '{"url":"chant/149265"}'), "a value that is no web address"
    assert_nil addresses.url("cantus", '{"url":["https://a.example/"]}'), "a list is not one address"
    assert_nil addresses.url("cantus", "not json")
    assert_nil addresses.url("cantus", nil)
  end

  def test_the_registry_file_loads_and_every_line_names_a_field
    registry = Nabu::DocumentAddresses.default
    refute_empty registry.fields
    registry.fields.each do |slug, field|
      assert_match(/\A[a-z0-9][a-z0-9-]*\z/, slug)
      assert_match(/\A[a-z_]+(\.[a-z_]+)*\z/, field, slug)
    end
  end

  # Every line names a registered source (a line for a slug the library
  # does not know reads nothing and only hides a typo).
  def test_every_line_names_a_registered_source
    registered = Dir[File.join(Nabu::Config::PROJECT_ROOT, "config", "sources", "*.yml")]
                 .map { |path| File.basename(path, ".yml") }
    Nabu::DocumentAddresses.default.fields.each_key do |slug|
      assert_includes registered, slug
    end
  end
end
