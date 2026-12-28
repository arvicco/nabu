# frozen_string_literal: true

require "json"
require "test_helper"
require "tmpdir"

# The command line's search hit line prints the same label parts the pages
# and the assistants' hit records carry (Query::RecordLabels): language or
# lect by name · date · kind · place · licence class, the parts held.
class SearchHitLabelsCliTest < Minitest::Test
  def run_cli(argv)
    out, = capture_io do
      Nabu::CLI.start(argv)
    rescue SystemExit
      nil
    end
    out
  end

  def stub_singleton(klass, name, value)
    original = klass.method(name)
    klass.define_singleton_method(name) { |*, **| value }
    yield
  ensure
    klass.define_singleton_method(name, original)
  end

  def with_library(&)
    Dir.mktmpdir("nabu-hit-labels") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources, config_path: File.join(root, "config", "nabu.yml"))
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      seed(catalog)
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext, alignments: nil)
      fulltext.disconnect
      catalog.disconnect
      stub_singleton(Nabu::Config, :load, config) do
        stub_singleton(Nabu::Lects, :load_default, LabelRegistry.lects, &)
      end
    end
  end

  def seed(catalog)
    source = catalog[:sources].insert(slug: "oracc", name: "oracc", adapter_class: "X", license_class: "open")
    document = catalog[:documents].insert(source_id: source, urn: "urn:nabu:oracc:letter", title: "Letter",
                                          language: "akk", content_sha256: "x", revision: 1, withdrawn: false)
    catalog[:passages].insert(document_id: document, urn: "urn:nabu:oracc:letter:1", sequence: 0, language: "akk",
                              text: "ana belija qibima", text_normalized: "ana belija qibima",
                              content_sha_raw: "x", revision: 1, withdrawn: false, annotations_json: "{}")
    catalog[:document_facets].insert(document_id: document, facet: "lect", value: "akk:ob")
    catalog[:document_facets].insert(document_id: document, facet: "kind", value: "letter")
    catalog[:document_axes].insert(document_id: document, not_before: -1800, not_after: -1750,
                                   date_class: "artifact", axis_source: "test", place_name: "Sippar")
    catalog[:document_facets].insert(document_id: document, facet: "author", value: "Abi-ili")
    bare = catalog[:documents].insert(source_id: source, urn: "urn:nabu:oracc:bare", title: nil,
                                      language: "akk", content_sha256: "y", revision: 1, withdrawn: false)
    catalog[:passages].insert(document_id: bare, urn: "urn:nabu:oracc:bare:1", sequence: 0, language: "akk",
                              text: "belija ul idi", text_normalized: "belija ul idi",
                              content_sha_raw: "y", revision: 1, withdrawn: false, annotations_json: "{}")
    addressed = catalog[:documents].insert(source_id: source, urn: "urn:nabu:oracc:addr", title: "urn:nabu:oracc:addr",
                                           language: "akk", content_sha256: "z", revision: 1, withdrawn: false)
    catalog[:passages].insert(document_id: addressed, urn: "urn:nabu:oracc:addr:1", sequence: 0, language: "akk",
                              text: "belija addi", text_normalized: "belija addi",
                              content_sha_raw: "z", revision: 1, withdrawn: false, annotations_json: "{}")
    seed_masorah(catalog)
  end

  # A Masorah note and the verse it stands beside (shapes from the live
  # catalogue, Codex Parma 3289 fol. 33r, note 22, on Genesis 31:26).
  def seed_masorah(catalog)
    oshb = catalog[:sources].insert(slug: "oshb", name: "oshb", adapter_class: "X", license_class: "open")
    genesis = catalog[:documents].insert(source_id: oshb, urn: "urn:nabu:oshb:gen", title: "Genesis",
                                         language: "hbo", content_sha256: "g", revision: 1, withdrawn: false)
    catalog[:passages].insert(document_id: genesis, urn: "urn:nabu:oshb:gen:31.26", sequence: 0, language: "hbo",
                              text: "וַיֹּאמֶר לָבָן לְיַעֲקֹב", text_normalized: "ויאמר לבן ליעקב",
                              content_sha_raw: "g", revision: 1, withdrawn: false, annotations_json: "{}")
    cm = catalog[:sources].insert(slug: "corpus-masoreticum", name: "cm", adapter_class: "X", license_class: "open")
    page = catalog[:documents].insert(source_id: cm, urn: "urn:nabu:corpus-masoreticum:codex-parma-3289:fol-033r",
                                      title: "Masorah", language: "hbo", content_sha256: "m", revision: 1,
                                      withdrawn: false)
    on = [{ "ref" => "Genesis 31:26", "urn" => "urn:nabu:oshb:gen:31.26" }]
    catalog[:passages].insert(document_id: page, urn: "urn:nabu:corpus-masoreticum:codex-parma-3289:fol-033r.22",
                              sequence: 0, language: "hbo", text: "כשביות לית", text_normalized: "כשביות לית",
                              content_sha_raw: "m", revision: 1, withdrawn: false,
                              annotations_json: JSON.generate("on" => on))
  end

  # A hit on a note names the verse the note stands beside, with its words.
  def test_a_masorah_note_hit_shows_the_verse_it_stands_beside
    with_library do
      out = run_cli(%w[search כשביות])
      assert_match(/^  beside: Genesis 31:26 — .*וַיֹּאמֶר לָבָן לְיַעֲקֹב/, out)
      refute_match(/beside:.*\n.*beside:/, out)
    end
  end

  # A title that is only the document's own address is no title.
  def test_an_address_standing_as_title_prints_no_work_line
    with_library do
      lines = run_cli(%w[search belija]).lines.map(&:chomp)
      at = lines.index { |text| text.start_with?("urn:nabu:oracc:addr:1 ") }
      refute lines[at + 1].start_with?("  from:"), lines[at + 1]
    end
  end

  # Under the hit's header, the work it comes from: title — author, the
  # parts held; no line when the document holds neither.
  def test_a_hit_names_the_work_it_comes_from
    with_library do
      lines = run_cli(%w[search belija]).lines.map(&:chomp)
      at = lines.index { |text| text.start_with?("urn:nabu:oracc:letter:1 ") }
      assert_equal "  from: Letter — Abi-ili", lines[at + 1]
      bare = lines.index { |text| text.start_with?("urn:nabu:oracc:bare:1 ") }
      refute lines[bare + 1].start_with?("  from:"), "no title, no author: no line"
    end
  end

  def test_the_hit_line_names_the_lect_date_kind_place_and_licence
    with_library do
      out = run_cli(%w[search belija])
      line = out.lines.find { |text| text.start_with?("urn:nabu:oracc:letter:1 ") }.chomp
      assert_match(/\A\S+ \[akk\]  · Old Babylonian Akkadian · .+ \(artifact\) · letter · Sippar · open\z/, line)
    end
  end
end
