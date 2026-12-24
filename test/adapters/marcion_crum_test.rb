# frozen_string_literal: true

require "test_helper"
require "digest"
require "fileutils"
require "tmpdir"

# The marcion-crum adapter: Crum's Coptic Dictionary from Marcion's own
# backup dump (cop-3357-8977-3.msql), one dictionary shelf ("crum",
# language cop). Dictionary sources skip the passage conformance suite
# (the baxter-sagart precedent); the dictionary-shape checks are here. The
# fixture is the real dump trimmed to eleven articles and every row filed
# under them (test/fixtures/marcion-crum/README.md).
class MarcionCrumTest < Minitest::Test
  FIXTURES = Nabu::TestSupport.fixtures("marcion-crum")
  KLASS = Nabu::Adapters::MarcionCrum
  PARSER = Nabu::Adapters::MarcionCrumParser

  def adapter = KLASS.new

  def parsed
    @parsed ||= begin
      refs = adapter.discover(FIXTURES).to_a
      assert_equal ["marcion-crum:cop-3357-8977-3.msql"], refs.map(&:id)
      adapter.parse(refs.first)
    end
  end

  def entry(id) = parsed.entries.find { |e| e.entry_id == id } || flunk("#{id} missing")

  # --- manifest + registry ----------------------------------------------------

  def test_manifest_quotes_the_gpl_and_credits_konvicka_and_crum
    manifest = KLASS.manifest
    assert_equal "marcion-crum", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_includes manifest.license, "GNU General Public License version 2.0 (GPLv2)"
    assert_includes manifest.license, "either version 2 of the License"
    assert_match(/Konvicka/, manifest.license)
    assert_match(/Crum, A Coptic Dictionary/, manifest.credit)
    assert_equal :dictionary, KLASS.content_kind
    assert_equal ["crum"], KLASS.materialized_paths
  end

  def test_registry_row_is_unwired_manual_on_the_egyptian_desk
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    row = registry["marcion-crum"]
    refute_nil row, "config/sources/ must register marcion-crum"
    assert_equal KLASS, row.adapter_class
    refute row.wired, "wired: false until the first real sync is verified"
    assert_equal "manual", row.sync_policy
    assert_equal %w[egyptian], row.axes
  end

  # --- grains -------------------------------------------------------------------

  def test_the_licence_and_the_section_headers_are_skipped_by_rule
    instance = adapter
    instance.parse(instance.discover(FIXTURES).first)
    skips = instance.discovery_skips(FIXTURES)
    assert_equal 0, skips.unrecognized
    assert_equal 1 + 5, skips.skipped_by_rule, skips.notes.inspect
    notes = skips.notes.join("\n")
    assert_match(%r{crum/GPLv2\.txt: the GPL v2 text}, notes)
    assert_match(/5 section-header rows \(type 99\) skipped by rule/, notes)
  end

  def test_the_archive_is_skipped_by_rule_and_a_stray_file_is_loud
    with_workdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "archive"))
      File.write(File.join(dir, "archive", KLASS::ARCHIVE_NAME), "x")
      File.write(File.join(dir, "crum", "notes.txt"), "x")
      skips = adapter.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
      notes = skips.notes.join("\n")
      assert_match(%r{archive/marcion-1\.8\.3-2-src\+data\.tar\.bz2: the delivery archive}, notes)
      assert_match(%r{crum/notes\.txt: not a recognized Marcion file}, notes)
    end
  end

  # --- reconciliation ---------------------------------------------------------------

  def test_every_article_and_every_non_header_row_loads
    # 11 coptwrd rows + 68 coptdrv rows, 5 of them section headers.
    assert_equal 11 + 63, parsed.count
    assert_equal(11, parsed.count { |e| e.annotations["entry_kind"] == "article" })
    assert_equal %w[crum cop], [parsed.slug, parsed.language]
  end

  # --- forms, dialects, senses, Greek --------------------------------------------------

  def test_an_article_carries_its_dialect_forms_in_coptic
    light = entry("w1")
    assert_equal "ⲟⲩⲟⲉⲓⲛ", light.headword
    assert_equal "light", light.gloss
    assert_includes light.body, "S ⲟⲩⲟⲉⲓⲛ · A, sA ⲟⲩⲁ(ⲉ)ⲓⲛⲉ · Sa, sA, F ⲟⲩⲁⲉⲓⲛ · B ⲟⲩⲱⲓⲛⲓ · O ⲟⲩⲟⲓⲛ"
    assert_equal({ "S" => ["ⲟⲩⲟⲉⲓⲛ"], "A,sA" => ["ⲟⲩⲁ(ⲉ)ⲓⲛⲉ"], "Sa,sA,F" => ["ⲟⲩⲁⲉⲓⲛ"], "B" => ["ⲟⲩⲱⲓⲛⲓ"],
                   "O" => ["ⲟⲩⲟⲓⲛ"], "NH" => ["ⲟⲩⲟⲉⲓⲛⲉ"] }, light.annotations["forms"])
    assert_equal "480a", light.annotations["crum"]
    assert_equal "noun male", light.annotations["word_class"]
  end

  def test_sigla_map_onto_the_registrys_coptic_nodes
    light = entry("w1")
    assert_equal %w[S A sA Sa F B O NH], light.annotations["dialects"]
    assert_equal %w[cop/sah cop/akh cop/lyc cop/fay cop/boh cop:old], light.annotations["lects"],
                 "Sa folds to Sahidic, sA is Lycopolitan, O Old Coptic; NH (a corpus) maps to nothing"
    assert_equal %w[cop/fay], entry("w1504").annotations["lects"].grep(/fay/), "Fb folds to Fayyumic"
  end

  def test_senses_keep_crums_greek_and_the_greek_list_rides_annotations
    light = entry("w1")
    assert_includes light.body, "light [gk: φως, φωτισμος]"
    assert_includes light.body, "dawn [gk: ανατολη, ορθρος]"
    assert_equal %w[φως φωτισμος ανατολη ορθρος φωτεινος], light.annotations["greek"]
  end

  def test_state_signs_print_as_crum_prints_them
    grow = entry("w92")
    assert_includes grow.body, "S, B, O ⲟⲓ†", "the qualitative + prints as Crum's dagger"
    assert_equal "increase, advance", grow.gloss, "the parenthetical comments drop from the gloss"
  end

  def test_the_link_notes_drop_and_text_notes_stay
    refute_includes entry("w1").body, "Ext"
    assert_includes entry("d7874").body, "(gen)"
  end

  # --- derivatives -----------------------------------------------------------------

  def test_a_derivative_points_at_its_parent_and_expands_the_abbreviation
    redeemer = entry("d1975")
    assert_equal "ⲣⲉϥⲥ.", redeemer.headword, "the headword is printed as Crum prints it"
    assert_equal "ⲣⲉϥⲥⲱⲧⲉ", redeemer.headword_folded, "the lookup key expands ⲥ. to the headword ⲥⲱⲧⲉ"
    assert_equal "redeemer", redeemer.gloss
    xref = redeemer.crossrefs.first
    assert_equal %w[subentry-of w4], [xref.kind, xref.target_id]
    assert_equal "w4", redeemer.annotations["article"]
  end

  def test_crums_dash_and_c_compose_onto_the_parent
    accept = entry("d5121")
    assert_equal "ϣⲱⲡ ⲉ-", accept.headword
    assert_equal "ϣⲱⲡ ⲉ", accept.headword_folded
    assert_equal "With following preposition:", accept.annotations["section"]
    assert_includes accept.body, "S, A, sA, B, F ― ⲉ-", "the printed form stays in the body"
    nested = entry("d6886")
    assert_equal "ⲣ ⲟⲩⲟⲉⲓⲛ ⲉϫⲛ-", nested.headword, "c ⲉϫⲛ- under ⲣ ⲟⲩ. composes on the expanded parent"
    assert_equal "d6884", nested.crossrefs.first.target_id
  end

  def test_an_article_lists_its_derivatives
    body = entry("w1").body
    assert_includes body, "Derivatives:\n  ⲁⲧⲟⲩ. — without light"
    assert_includes body, "    With prep or advb:"
  end

  def test_a_row_without_sigla_claims_no_dialect
    refute entry("d7874").annotations.key?("dialects"), "Crum omits the sigla his article already gave"
    refute entry("d7874").annotations.key?("lects")
  end

  # --- the dictionary conformance checks -------------------------------------------

  def test_ids_are_unique_and_stable_across_passes
    ids = parsed.map(&:entry_id)
    assert_equal ids.uniq, ids
    again = adapter.parse(adapter.discover(FIXTURES).first)
    assert_equal(parsed.map { |e| [e.entry_id, Nabu::Store::ContentHash.dictionary_entry(e)] },
                 again.map { |e| [e.entry_id, Nabu::Store::ContentHash.dictionary_entry(e)] })
  end

  def test_entry_output_is_nfc
    parsed.each do |e|
      assert e.headword.unicode_normalized?(:nfc), e.entry_id
      assert e.body.unicode_normalized?(:nfc), e.entry_id
    end
  end

  def test_an_escaped_quote_reads_through
    assert_equal "cargo, load", entry("w538").gloss
    assert_includes entry("w538").body, "(ship's) cargo, load"
  end

  def test_an_unknown_dump_line_is_a_parse_error
    with_workdir do |dir|
      File.open(File.join(dir, "crum", KLASS::DUMP_NAME), "a") { |f| f.puts "update `coptwrd` set x=1;" }
      assert_raises(Nabu::ParseError) { adapter.parse(adapter.discover(dir).first) }
    end
  end

  def test_the_transliteration_tables_follow_marcion
    parser = PARSER.new
    assert_equal "ϯ ⲉϫⲛ⸗", parser.coptic("T eJn=")
    assert_equal "ⲙⲟⲩϩ†", parser.coptic("mouH+")
    assert_equal "ψυχη", parser.greek("cuxh")
    assert_equal "λογος", parser.greek("logos"), "final sigma"
  end

  # --- fetch -----------------------------------------------------------------------

  def test_fetch_lands_the_archive_and_extracts_the_dump
    with_archive do |body|
      stub_request(:get, KLASS::ARCHIVE_URL).to_return(status: 200, body: body)
      Dir.mktmpdir do |dir|
        report = KLASS.new(archive_sha256: Digest::SHA256.hexdigest(body)).fetch(dir)
        assert_equal Digest::SHA256.hexdigest(body), report.sha
        assert File.file?(File.join(dir, "archive", KLASS::ARCHIVE_NAME))
        assert_equal File.read(File.join(FIXTURES, "crum", KLASS::DUMP_NAME)),
                     File.read(File.join(dir, "crum", KLASS::DUMP_NAME))
        assert File.file?(File.join(dir, "crum", "GPLv2.txt"))
        assert_equal 0, KLASS.new.discovery_skips(dir).unrecognized
      end
    end
  end

  def test_fetch_aborts_on_sha_drift_with_the_tree_untouched
    with_archive do |body|
      stub_request(:get, KLASS::ARCHIVE_URL).to_return(status: 200, body: body)
      Dir.mktmpdir do |dir|
        error = assert_raises(Nabu::FetchError) { KLASS.new.fetch(dir) }
        assert_match(/drifted.*re-pin/, error.message)
        refute File.exist?(File.join(dir, "archive", KLASS::ARCHIVE_NAME))
        refute Dir.exist?(File.join(dir, "crum"))
      end
    end
  end

  def test_the_pin_is_the_fixture_readmes
    assert_includes File.read(File.join(FIXTURES, "README.md")), KLASS::ARCHIVE_SHA256
  end

  private

  def with_workdir
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "crum"), dir)
      yield dir
    end
  end

  # A tar.bz2 carrying the fixture files at the real archive's member paths.
  def with_archive
    Dir.mktmpdir do |tmp|
      root = File.join(tmp, KLASS::MEMBER_ROOT)
      FileUtils.mkdir_p(File.join(root, "backup"))
      dump = File.join(root, "backup", KLASS::DUMP_NAME)
      FileUtils.cp(File.join(FIXTURES, "crum", KLASS::DUMP_NAME), dump)
      Nabu::Shell.run("bzip2", dump)
      FileUtils.cp(File.join(FIXTURES, "crum", "GPLv2.txt"), File.join(root, "GPLv2.txt"))
      archive = File.join(tmp, "a.tar.bz2")
      Nabu::Shell.run("tar", "-cjf", archive, "-C", tmp, "marcion-1.8.3-src")
      yield File.binread(archive)
    end
  end
end
