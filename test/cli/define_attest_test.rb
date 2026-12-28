# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"

# `nabu define WORD --senses` (or --attest): each sense of an entry with the held
# passages its own citations reach — the count of its citations and of
# those resolved, the earliest dated passage, the first passages oldest
# first with a snippet — and the entry's coverage with the reasons the
# rest missed. The real LSJ λόγος and μῆνις of the lexica fixtures; the
# cited texts are store rows dated on the timeline.
class DefineAttestTest < Minitest::Test
  HDT = "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2"
  ILIAD = "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2"

  def run_cli(argv)
    status = nil
    out, err = capture_io do
      Nabu::CLI.start(argv)
    rescue SystemExit => e
      status = e.status
    end
    [out, err, status]
  end

  # The listing cap lowered to +cap+ for the block.
  def listing(cap)
    original = Nabu::CLI.method(:sense_passages_listed)
    Nabu::CLI.define_singleton_method(:sense_passages_listed) { cap }
    yield
  ensure
    Nabu::CLI.define_singleton_method(:sense_passages_listed, original)
  end

  def with_config(config)
    original = Nabu::Config.method(:load)
    Nabu::Config.define_singleton_method(:load) { |*, **| config }
    yield
  ensure
    Nabu::Config.define_singleton_method(:load, original)
  end

  def test_each_sense_prints_its_counts_its_earliest_and_its_passages_with_snippets
    with_library do
      out, _err, status = run_cli(%w[define λόγος --lang grc --senses])
      assert_nil status
      assert_match(/^attestations by sense — λόγος \[grc\], A Greek-English Lexicon/, out)
      lines = out.lines(chomp: true)
      assert_includes lines, "    1. account of money handled — 9 citations, 3 in held passages; " \
                             "earliest Hdt. 3.142 (430 BCE)"
      assert_includes lines, "      · Hdt. 3.142 (430 BCE) → #{HDT}:3.142"
      assert_includes lines, "        τῶν χρημάτων ⟪λόγον⟫ ὑμῖν δώσω"
      assert_includes lines, "  I. computation, reckoning", "a numeral with no citation of its own heads its sub-senses"
      assert_includes lines, "    a. pl., without Art., talk — 15 citations, 1 in held passages; " \
                             "earliest Il. 15.393 (750–700 BCE)"
      coverage = lines.grep(/^coverage: /)
      assert_equal 1, coverage.size
      assert_match(/\Acoverage: 649 citations — 4 resolved to held passages, 645 not /, coverage.first)
      assert_match(/\(work not held \d+, passage not in the held edition \d+\)\z/, coverage.first)
      refute_match(/^λόγος, ὁ, verbal noun/, out, "the report stands in place of the entry's body")
    end
  end

  # Every passage of a sense is listed (to the cap), the first three with
  # snippets; past the cap the rest are counted; --long lifts both.
  def test_snippets_go_to_the_first_three_and_the_listing_cap_counts_the_rest
    with_library(aristotle: true) do
      out, _err, _status = run_cli(%w[define λόγος --lang grc --senses])
      lines = out.lines(chomp: true)
      fourth = lines.index("      · Lys. 24.26 → urn:cts:greekLit:tlg0540.tlg024.perseus-grc2:26") ||
               flunk("the fourth passage of the sense is listed:\n#{out}")
      refute_match(/^ {8}/, lines[fourth + 1], "no snippet under the fourth passage")
      capped, _err2, _status2 = listing(2) { run_cli(%w[define λόγος --lang grc --attest]) }
      assert_includes capped.lines(chomp: true), "      · … and 2 more (--long shows all)"
      long_out, _err3, _status3 = run_cli(%w[define λόγος --lang grc --senses --long])
      long_lines = long_out.lines(chomp: true)
      at = long_lines.index("      · Lys. 24.26 → urn:cts:greekLit:tlg0540.tlg024.perseus-grc2:26")
      assert_equal "        ⟪λόγον⟫", long_lines[at + 1], "--long gives every passage its snippet"
    end
  end

  def test_json_prints_the_tools_record_with_the_attestations
    with_library do
      out, _err, status = run_cli(%w[define λόγος --lang grc --senses --json])
      assert_nil status
      entry = JSON.parse(out).fetch("entries").find { |e| e.fetch("dictionary") == "lsj" }
      money = entry.fetch("attestations").fetch("senses").find { |sense| sense["path"] == "I.1" }
      assert_equal "Hdt. 3.142", money.dig("earliest", "label")
    end
  end

  def test_an_entry_none_of_whose_citations_resolve_says_so_and_why
    with_library do
      out, _err, _status = run_cli(%w[define μῆνις --lang grc --senses])
      lines = out.lines(chomp: true)
      assert_match(/^attestations by sense — μῆνις \[grc\]/, out)
      assert_includes lines, "  A. wrath — 22 citations, none in held passages"
      assert_includes lines, "coverage: 22 citations — 0 resolved to held passages, 22 not " \
                             "(work not held 17, passage not in the held edition 5)",
                      "the Herodotus and Iliad places μῆνις cites are not among the few held here"
    end
  end

  def with_library(aristotle: false)
    Dir.mktmpdir("nabu-define-attest") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources, config_path: File.join(root, "config", "nabu.yml"))
      FileUtils.mkdir_p([config.db_dir, config.canonical_dir])
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      lexica = Nabu::Store::Source.create(slug: "lexica", name: "Perseus Lexica", adapter_class: "Nabu::Adapters::Lexica",
                                          license_class: "attribution")
      Nabu::Store::DictionaryLoader.new(db: catalog, source: lexica)
                                   .load_from(Nabu::Adapters::Lexica.new, workdir: Nabu::TestSupport.fixtures("lexica"))
      texts = Nabu::Store::Source.create(slug: "perseus", name: "Perseus", adapter_class: "TestAdapter",
                                         license_class: "attribution")
      seed(catalog, texts, HDT, -430, { "3.142" => "τῶν χρημάτων λόγον ὑμῖν δώσω", "143" => "λόγον" })
      seed(catalog, texts, "urn:cts:greekLit:tlg0086.tlg003.perseus-grc2", -330, { "54.1" => "λόγον" }) if aristotle
      seed(catalog, texts, "urn:cts:greekLit:tlg0540.tlg024.perseus-grc2", nil, { "26" => "λόγον" })
      seed(catalog, texts, ILIAD, -750, { "15.393" => "τὸν ἔτερπε λόγοις" }, to: -700)
      catalog.disconnect
      with_config(config) { yield config }
    end
  end

  def seed(catalog, source, urn, from, passages, to: nil)
    doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: "grc",
                                       content_sha256: "x", revision: 1, withdrawn: false)
    if from
      catalog[:document_axes].insert(document_id: doc.id, not_before: from, not_after: to || from,
                                     date_class: "composition", axis_source: "test")
    end
    passages.each_with_index do |(citation, text), sequence|
      Nabu::Store::Passage.create(document_id: doc.id, urn: "#{urn}:#{citation}", sequence: sequence, language: "grc",
                                  text: text, text_normalized: "x", content_sha_raw: "x", revision: 1)
    end
  end
end
