# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "yaml"
require "digest"

# engishiki adapter tests: the National Museum of Japanese History's
# critical text of the Engishiki (TEI, r02) with its modern-Japanese and
# English translations as -ja / -en siblings. Fixtures are trimmed real
# files — books 8, 24 and 39 of the text, book 39 of both translations
# (test/fixtures/engishiki/README.md).
class EngishikiTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = File.join(Nabu::TestSupport.fixtures("engishiki"), "tree")
  KLASS = Nabu::Adapters::Engishiki
  BASE = "urn:nabu:engishiki"

  def conformance_adapter = KLASS.new(translations: true)
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "engishiki"

  def document(id)
    @documents ||= KLASS.new(translations: true).discover(FIXTURES).to_h do |ref|
      [ref.id, conformance_adapter.parse(ref)]
    end
    @documents.fetch("#{BASE}:#{id}")
  end

  def test_manifest_is_attribution_and_credits_the_museum_and_the_three_records
    manifest = KLASS.manifest
    assert_equal "attribution", manifest.license_class
    assert_match(/CC BY 4\.0/, manifest.license)
    assert_match(/National Museum of Japanese History/, manifest.license)
    %w[24578235 24618702 24618735].each { |record| assert_includes manifest.license, record }
  end

  # 20 books of the text, 8 of the Japanese, 2 of the English: 30 files.
  def test_the_pins_cover_every_file_the_three_records_list
    assert_equal 30, KLASS::FILES.size
    assert_equal([5, 8, 9, 10, 11, 14, 17, 21, 22, 23, 24, 25, 27, 29, 32, 36, 37, 39, 41, 42],
                 KLASS::FILES.select { |f| f[:layer] == "text" }.map { |f| f[:book] })
    assert_equal([9, 10, 11, 17, 22, 24, 32, 39], KLASS::FILES.select { |f| f[:layer] == "ja" }.map { |f| f[:book] })
    assert_equal([37, 39], KLASS::FILES.select { |f| f[:layer] == "en" }.map { |f| f[:book] })
    assert_equal "https://zenodo.org/api/records/24618735/files/engishiki_v39_en_r02_public.xml/content",
                 KLASS::FILES.last[:url]
  end

  def test_one_document_per_book_and_the_translations_as_siblings
    assert_equal %W[#{BASE}:v8 #{BASE}:v24 #{BASE}:v37 #{BASE}:v39 #{BASE}:v39-ja #{BASE}:v39-en],
                 KLASS.new(translations: true).discover(FIXTURES).map(&:id)
    assert_equal %W[#{BASE}:v8 #{BASE}:v24 #{BASE}:v37 #{BASE}:v39], KLASS.new.discover(FIXTURES).map(&:id),
                 "without the registry's translations flag only the text"
    assert_equal 0, KLASS.new.discovery_skips(FIXTURES).unrecognized
  end

  def test_the_book_carries_its_offices_and_its_composition
    v39 = document("v39")
    assert_equal "lzh", v39.language
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"),
                             overrides_path: File.join(Nabu::Config::PROJECT_ROOT, "config", "lect_overrides.yml"))
    assert_equal "zho/kanbun", lects.resolve("lzh", source: "engishiki"), "kanbun, the registry variety's own consumer"
    assert_equal "延喜式 巻39（正親・内膳） — Engishiki, book 39", v39.title
    assert_equal 39, v39.metadata["book"]
    assert_equal "正親・内膳", v39.metadata["offices"]
    assert_equal({ "not_before" => 905, "not_after" => 927, "class" => "composition" },
                 v39.metadata["date"].slice("not_before", "not_after", "class"))
    assert_equal 1, v39.metadata["empty_units"], "the empty colophon is counted, never a passage"
    assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES.fetch("engishiki")
  end

  # The passage is the unit — article, title, heading, colophon — under
  # upstream's xml:id; the translation passages share it, so --parallel
  # pairs them.
  def test_passages_are_the_units_under_upstreams_ids
    tails = document("v39").map { |p| p.urn.delete_prefix("#{BASE}:v39:") }
    assert_equal %w[shudai39 shikidai391 article391001 article391002 article391005 shikidai392 article392001
                    article392002 bidai39], tails
    assert_equal(tails, document("v39-ja").map { |p| p.urn.delete_prefix("#{BASE}:v39-ja:") })
    assert_equal(tails, document("v39-en").map { |p| p.urn.delete_prefix("#{BASE}:v39-en:") })
    first = document("v39").find { |p| p.urn.end_with?(":article391001") }
    assert_equal "条", first.annotations["unit"]
    assert_equal "諸王年満", first.annotations["caption"]
  end

  def test_the_translations_are_marked_and_point_at_their_book
    ja = document("v39-ja")
    assert_equal "jpn", ja.language
    assert_equal "translation", ja.metadata["kind"]
    assert_equal "#{BASE}:v39", ja.metadata["translation_of"]
    assert_nil ja.metadata["date"], "a translation is not the code's composition"
    en = document("v39-en")
    assert_equal "eng", en.language
    assert_equal "延喜式 巻39（正親・内膳） — Engishiki, book 39 — English translation", en.title
    assert_equal "The Ōharano Rite: this is the same as the Kasuga Rite.",
                 en.find { |p| p.urn.end_with?(":article392002") }.text
  end

  def test_the_registry_declares_the_siblings_and_the_kind
    config = YAML.safe_load_file(File.expand_path("../../config/sources/engishiki.yml", __dir__)).fetch("engishiki")
    assert_equal %w[-ja -en], config["siblings"]
    assert_equal true, config["translations"]
    map = YAML.safe_load_file(File.expand_path("../../config/kind_map.yml", __dir__)).dig("sources", "engishiki")
    assert_equal "legal/law", map["source_kind"]
  end

  # Book 37's text file is the one whose book div carries no @n (its
  # translation siblings do): the number is read from upstream's own
  # xml:id "volume37" instead, and still checked against the file name.
  def test_a_book_div_without_n_takes_its_number_from_its_xml_id
    v37 = document("v37")
    assert_equal 37, v37.metadata["book"]
    assert_equal "典薬", v37.metadata["offices"]
    tails = v37.map { |p| p.urn.delete_prefix("#{BASE}:v37:") }
    assert_equal %w[shudai37 shikidai371 article371010 bidai37 okugaki37], tails
    assert_includes v37.find { |p| p.urn.end_with?(":article371010") }.text, "凡九月九日、呉茱萸廿把"
  end

  def test_a_book_number_disagreeing_with_its_file_is_a_parse_error
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "."), dir)
      path = File.join(dir, "v8", "engishiki_v8_r02_public.xml")
      File.write(path, File.read(path).sub('n="8" type="巻"', 'n="9" type="巻"'))
      ref = KLASS.new.discover(dir).find { |r| r.id == "#{BASE}:v8" }
      assert_raises(Nabu::ParseError) { KLASS.new.parse(ref) }
    end
  end

  def test_fetch_downloads_every_file_and_checks_the_records_md5
    bodies = KLASS::FILES.to_h { |file| [file[:subdir], "<TEI>#{file[:subdir]}</TEI>"] }
    KLASS::FILES.each { |file| stub_request(:get, file[:url]).to_return(status: 200, body: bodies[file[:subdir]]) }
    md5 = bodies.transform_values { |body| Digest::MD5.hexdigest(body) }
    Dir.mktmpdir do |dir|
      report = KLASS.new(translations: true, md5: md5).fetch(dir)
      assert_match(/\A\h{64}\z/, report.sha)
      assert File.file?(File.join(dir, "v39_en", "engishiki_v39_en_r02_public.xml"))
      assert_equal 30, KLASS.new(translations: true).discover(dir).count
    end
  end

  def test_fetch_rejects_an_md5_drift_loudly
    KLASS::FILES.each { |file| stub_request(:get, file[:url]).to_return(status: 200, body: "<TEI/>") }
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { KLASS.new.fetch(dir) }
      assert_match(/md5/, error.message)
      assert_empty Dir.glob("**/*.xml", base: dir), "a failed pin never writes a file"
    end
  end

  def test_loads_idempotently_into_the_store
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "engishiki", name: "Engishiki", adapter_class: KLASS.name,
                                        license_class: "attribution")
    adapter = KLASS.new(translations: true)
    first = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 6, first.added
    assert_equal 0, first.errored
    passages = catalog[:passages].count
    assert_equal 6 + 6 + 5 + 9 + 9 + 9, passages
    second = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 6, second.skipped
    assert_equal passages, catalog[:passages].count
  end
end
