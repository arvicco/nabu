# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Ops
  # Nabu::Ops::ModuleFunctions — the `function:` phrase a kind: module
  # registry row declares: what the module DOES, rendered in the site's
  # holdings cells where a corpus prints its counts (a module mints no
  # documents by design, so "nothing held yet" misdescribes it).
  class ModuleFunctionsTest < Minitest::Test
    def with_registry(yaml)
      Dir.mktmpdir("module-functions") do |root|
        path = File.join(root, "sources.yml")
        File.write(path, yaml)
        yield path
      end
    end

    def test_reads_the_function_phrase_of_each_module
      with_registry(<<~YAML) do |path|
        signs:
          adapter: TestAdapter
          kind: module
          function: "sign list behind the sign card"
        corpus:
          adapter: TestAdapter
      YAML
        functions = Nabu::Ops::ModuleFunctions.load(path)
        assert_equal({ "signs" => "sign list behind the sign card" }, functions.to_h)
        assert_equal "sign list behind the sign card", functions["signs"]
        assert_nil functions["corpus"]
        assert_empty functions.missing
      end
    end

    def test_names_the_modules_that_declare_no_function
      with_registry(<<~YAML) do |path|
        bare:
          adapter: TestAdapter
          kind: module
      YAML
        assert_equal %w[bare], Nabu::Ops::ModuleFunctions.load(path).missing
      end
    end

    def test_refuses_a_function_on_a_non_module_row
      with_registry(<<~YAML) do |path|
        corpus:
          adapter: TestAdapter
          function: "texts"
      YAML
        error = assert_raises(Nabu::ValidationError) { Nabu::Ops::ModuleFunctions.load(path) }
        assert_match(/corpus.*kind: module/, error.message)
      end
    end

    # Numbers in the phrase would be hand-typed headline figures that drift
    # (the site SSOT guards' rule); live counts ride the cell from the
    # catalog instead, so a digit is refused at load.
    def test_refuses_digits_multiline_blank_and_overlong_phrases
      ["\"index of 453 anchors\"", "\"two\\nlines\"", "\"  \"", "\"#{'x' * 81}\"", "[a, b]"].each do |bad|
        with_registry(<<~YAML) do |path|
          mod:
            adapter: TestAdapter
            kind: module
            function: #{bad}
        YAML
          assert_raises(Nabu::ValidationError, "must refuse #{bad}") { Nabu::Ops::ModuleFunctions.load(path) }
        end
      end
    end

    # The shipped registry: every feature module states its function, so
    # no site table reads a module as an empty corpus.
    def test_every_shipped_module_declares_its_function
      functions = Nabu::Ops::ModuleFunctions.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "sources"))
      assert_empty functions.missing,
                   "kind: module rows without a function: phrase (config/sources/<slug>.yml): " \
                   "#{functions.missing.join(', ')}"
    end
  end
end
