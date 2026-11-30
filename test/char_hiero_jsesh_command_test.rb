# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# `nabu char` on the Egyptian lane with the jsesh-signs module held beside
# unikemet: the card gains its JSesh section (MdC values, variant and part
# relations both ways, tags, the sign note, the CC BY credit), and a JSesh
# code Unicode never encoded (A1A) still answers a card. Canonical trees
# are built from the two trimmed-real fixtures in a tmp root.
class CharHieroJseshCommandTest < Minitest::Test
  def test_the_hiero_card_prints_the_jsesh_section
    with_sign_tree do |config|
      out, _err, status = with_config(config) { run_cli(%w[char A1]) }
      assert_nil status
      assert_match(/^JSesh:$/, out)
      assert_match(/values \(MdC\): i \(ideogram, keyboard\)  ·  z \(ideogram, palette\)/, out)
      assert_match(/variants: A1A A1B/, out)
      assert_match(/part of: A77/, out)
      assert_match(/tags: seated, holding nothing/, out)
      assert_match(/note \(en\): A1-\+l has various values/, out)
      assert_match(/JSesh signs_description\.xml \(Serge Rosmorduc\) · CC BY 4\.0/, out)
    end
  end

  def test_a_jsesh_only_code_gets_a_card_without_a_codepoint
    with_sign_tree do |config|
      out, _err, status = with_config(config) { run_cli(%w[char A1A]) }
      assert_nil status
      assert_match(%r{A1A \(Gardiner/JSesh\)}, out)
      assert_match(/no Unicode codepoint/, out)
      refute_match(/catalog:/, out, "no Unikemet catalog line for an unencoded sign")
      assert_match(/variant of: A1 \(partial, similar\)/, out)
    end
  end

  # The extended codes (outside the Gardiner shape) answer `nabu char`
  # because the held JSesh file names them; a code-like string it lacks
  # and a Latin word both get the honest miss line, never a card.
  def test_extended_jsesh_codes_answer_and_other_strings_do_not
    with_sign_tree do |config|
      %w[US1Z100EXT Aa13VARA G1000 nTrw nn].each do |code|
        out, _err, status = with_config(config) { run_cli(["char", code]) }
        assert_nil status
        assert_match(%r{ #{code} \(Gardiner/JSesh\)}, out)
        assert_match(/^JSesh:$/, out)
      end
      %w[US1Z999EXT amor].each do |text|
        out, _err, status = with_config(config) { run_cli(["char", text]) }
        assert_nil status
        assert_match(/#{text}: resolved neither as an OSL sign name/, out)
        refute_match(/JSesh:/, out)
      end
      json, = with_config(config) { run_cli(%w[char nTrw --json]) }
      assert_equal "nTrw", JSON.parse(json).dig("card", "jsesh_sign", "values", 0, "value")
    end
  end

  # `nabu info` routes the extended codes to the same card through the
  # same predicate; a code that is ALSO a language code (nn — Norwegian
  # Nynorsk) answers the language card, and a code no file names or a
  # Latin word gets no sign card.
  def test_info_routes_extended_jsesh_codes_to_the_sign_card
    with_sign_tree do |config|
      with_language_name(config, "nn", "Norwegian Nynorsk")
      with_config(config) do
        %w[US1Z100EXT Aa13VARA G1000 nTrw].each do |code|
          direct, = run_cli(["char", code])
          via_info, _err, status = run_cli(["info", code])
          assert_nil status
          assert_equal direct, via_info, "info hands #{code} to the char card verbatim"
          assert_match(/^JSesh:$/, via_info)
        end

        language, = run_cli(%w[language nn])
        via_info, _err, status = run_cli(%w[info nn])
        assert_nil status
        assert_equal language, via_info, "the language card wins the nn collision"
        refute_match(/JSesh:/, via_info)

        %w[US1Z999EXT amor].each do |text|
          out, err, status = run_cli(["info", text])
          assert_equal 1, status
          refute_match(/JSesh:/, out)
          assert_match(%r{not a known character, language/lect code, or script}, err)
        end
      end
    end
  end

  def test_the_json_contract_carries_the_jsesh_panel
    with_sign_tree do |config|
      out, = with_config(config) { run_cli(%w[char G43 --json]) }
      panel = JSON.parse(out)["card"]["jsesh_sign"]
      assert_equal [{ "code" => "Z7", "similar" => true, "linguistic" => "full" }], panel["variant_of"]
    end
  end

  private

  def with_sign_tree
    Nabu::Hieroglyphs.reset!
    Nabu::JseshSigns.reset!
    Dir.mktmpdir("nabu-hiero") do |root|
      canonical = File.join(root, "canonical")
      { "unikemet" => "Unikemet.txt", "jsesh-signs" => "signs_description.xml" }.each do |slug, file|
        FileUtils.mkdir_p(File.join(canonical, slug))
        FileUtils.cp(File.join(Nabu::TestSupport.fixtures(slug), file), File.join(canonical, slug, file))
      end
      config = Nabu::Config.new(
        canonical_dir: canonical, db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"), config_path: "(test)"
      )
      yield config
    end
  ensure
    Nabu::Hieroglyphs.reset!
    Nabu::JseshSigns.reset!
  end

  # A migrated catalog whose language records name +code+ — what makes
  # `nabu info` read it as a language.
  def with_language_name(config, code, name)
    FileUtils.mkdir_p(config.db_dir)
    db = Nabu::Store.connect(config.catalog_path)
    Nabu::Store.migrate!(db)
    db[:language_records].insert(lang_code: code, kind: "name", body: name, source: "test")
  ensure
    db&.disconnect
  end

  def with_config(config)
    original = Nabu::Config.method(:load)
    Nabu::Config.define_singleton_method(:load) { |*, **| config }
    yield
  ensure
    Nabu::Config.define_singleton_method(:load, original)
  end

  def run_cli(argv)
    status = nil
    out, err = capture_io do
      exc = begin
        Nabu::CLI.start(argv)
        nil
      rescue SystemExit => e
        e
      end
      status = exc&.status
    end
    [out, err, status]
  end
end
