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

  # -- a git-fetched document: its file in upstream's repository at the pin ----

  Pin = Nabu::Query::UpstreamPins::Pin
  SHA = "daa9bbe6fd77aaaabbbbccccddddeeeeffff0000"

  def with_checkout(slug = "perseus-greek")
    Dir.mktmpdir do |canonical|
      root = File.join(canonical, slug)
      FileUtils.mkdir_p(File.join(root, ".git"))
      FileUtils.mkdir_p(File.join(root, "data", "tlg0012", "tlg001"))
      yield root
    end
  end

  def blob(root, repo: "https://github.com/PerseusDL/canonical-greekLit", sha: SHA, pins: nil,
           file: "data/tlg0012/tlg001/tlg0012.tlg001.perseus-grc2.xml", slug: "perseus-greek")
    pins ||= [Pin.new(repo_url: repo, sha: sha, retrieved: nil, basis: nil)]
    Nabu::DocumentAddresses.git_blob(slug: slug, canonical_path: File.join(root, file), pins: pins)
  end

  def test_a_github_checkout_answers_the_files_blob_address_at_the_pin
    with_checkout do |root|
      assert_equal "https://github.com/PerseusDL/canonical-greekLit/blob/#{SHA}/" \
                   "data/tlg0012/tlg001/tlg0012.tlg001.perseus-grc2.xml", blob(root)
      assert_equal "https://github.com/PerseusDL/canonical-greekLit/blob/#{SHA}/data/a%20b.xml",
                   blob(root, repo: "https://github.com/PerseusDL/canonical-greekLit.git", file: "data/a b.xml"),
                   "a .git suffix is dropped and each path segment escaped"
    end
  end

  def test_a_gitlab_checkout_answers_the_gitlab_blob_form
    with_checkout do |root|
      assert_equal "https://gitlab.com/group/project/-/blob/#{SHA}/data/x.xml",
                   blob(root, repo: "https://gitlab.com/group/project", file: "data/x.xml")
    end
  end

  def test_no_blob_address_is_guessed
    with_checkout do |root|
      assert_nil blob(root, repo: "https://codeberg.org/a/b"), "a host whose blob form is not stated"
      assert_nil blob(root, sha: "v1.2"), "a pin that is no commit id"
      assert_nil blob(root, pins: []), "no pin"
      two = [Pin.new(repo_url: "https://github.com/a/b", sha: SHA, retrieved: nil, basis: nil),
             Pin.new(repo_url: "https://github.com/a/c", sha: SHA, retrieved: nil, basis: nil)]
      assert_nil blob(root, pins: two), "several repositories: which holds the file is not recorded"
      assert_nil blob(root, slug: "other"), "a file outside canonical/<slug>/"
      FileUtils.rm_rf(File.join(root, ".git"))
      assert_nil blob(root), "the tree is not the repository's checkout"
    end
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
