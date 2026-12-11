# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

# Nabu::Adapters::Ambuda + the ambuda-tei family: Ambuda's TEI export
# (ambuda-xml.zip, the 2026-05-12 build — 344 TEI files + metadata.json).
# The fixture tree (test/fixtures/ambuda/README.md) carries six texts that
# document the format's shapes — a Bhāsa play (speakers, stage directions,
# sic/corr, footnotes, a Prakrit speech with its Sanskrit chāyā), a proofed
# CC0 Upaniṣad with a full header, a stotra with the print's (del)[add]
# emendations, a GRETIL-converted kāvya under GRETIL's licence, the
# headerless Mahābhārata, an unproofed text with an upstream language slip
# — plus the rejected grains: a Hindi translation, the plain-text twin and
# the headers-only corpus file.
class AmbudaTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  ADAPTER = Nabu::Adapters::Ambuda
  FIXTURES = Nabu::TestSupport.fixtures("ambuda")
  URN = "urn:nabu:ambuda"
  TEXTS = %w[akhilandeshvaristotram karnabharam kumarasambhavam mahabharatam mathamnayopanishat
             shrivyasayogicaritam].freeze

  def conformance_adapter = ADAPTER.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "ambuda"

  def documents
    @documents ||= begin
      adapter = ADAPTER.new
      adapter.discover(FIXTURES).to_h { |ref| [ref.id.delete_prefix("#{URN}:"), adapter.parse(ref)] }
    end
  end

  def doc(slug) = documents.fetch(slug)

  def passage(slug, citation)
    doc(slug).find { |p| p.urn == "#{URN}:#{slug}:#{citation}" } or flunk "no passage #{slug}:#{citation}"
  end

  # -- discovery -----------------------------------------------------------

  def test_discovers_the_sanskrit_texts_by_their_ambuda_slug
    assert_equal TEXTS, documents.keys.sort
  end

  def test_the_rejected_grains_skip_by_rule
    skips = ADAPTER.new.discovery_skips(FIXTURES)
    assert_equal 3, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |n| n.include?("ramarakshastotram-translation.xml") && n.include?("\"hi\"") })
    assert(skips.notes.any? { |n| n.include?("karnabharam.txt") && n.include?("skipped by rule") })
    assert(skips.notes.any? { |n| n.include?("tei-headers.xml") && n.include?("skipped by rule") })
  end

  def test_a_stray_file_or_a_missing_catalogue_is_unrecognized
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(FIXTURES, "mahabharatam.xml"), dir)
      File.write(File.join(dir, "notes.md"), "?")
      skips = ADAPTER.new.discovery_skips(dir)
      assert_equal 2, skips.unrecognized
      assert(skips.notes.any? { |n| n.include?("metadata.json missing") })
      assert(skips.notes.any? { |n| n.include?("notes.md") })
    end
  end

  # -- the grain and citations -----------------------------------------------

  def test_passage_counts_per_text
    counts = documents.transform_values(&:size)
    assert_equal({ "akhilandeshvaristotram" => 12, "karnabharam" => 16, "kumarasambhavam" => 5,
                   "mahabharatam" => 5, "mathamnayopanishat" => 11, "shrivyasayogicaritam" => 10 }, counts)
  end

  def test_a_unit_n_that_carries_the_div_path_is_cited_verbatim
    assert_equal(%w[1.1.0 1.1.1 1.1.2 1.2.1 1.2.2], doc("mahabharatam").map { |p| p.urn.split(":").last })
    assert passage("mahabharatam", "1.1.0").text.start_with?("नारायणं नमस्कृत्य नरं चैव नरोत्तमम् ।")
    assert_equal(%w[1.1 1.2 1.3 2.1 2.2], doc("kumarasambhavam").map { |p| p.urn.split(":").last })
  end

  def test_the_whole_text_div_adds_no_level_and_furniture_is_text
    citations = doc("karnabharam").first(5).map { |p| p.urn.split(":").last }
    assert_equal %w[subtitle1 subtitle2 title1 p1 1], citations
    assert_equal "॥ श्रीः ॥", passage("karnabharam", "subtitle1").text
    assert_equal "॥ इति श्री अखिलाण्डेश्वरीस्तोत्रं सम्पूर्णम् ॥", passage("akhilandeshvaristotram", "trailer").text
    assert_equal "॥ प्रथमोल्लासः ॥", passage("shrivyasayogicaritam", "head1").text
  end

  def test_verse_lines_join_with_a_space
    assert_equal "संग्रामे तुमुले जाते कर्णाय कलिताञ्जलिः । निवेदयति संभ्रान्तो भृत्यो दुर्योधनाज्ञया ॥ २ ॥",
                 passage("karnabharam", "2").text
  end

  # -- the layers ------------------------------------------------------------

  def test_corr_is_read_and_the_sic_rides_as_a_correction
    verse = passage("karnabharam", "1")
    assert verse.text.start_with?("नरमृगपतिवर्ष्मालोकनभ्रान्तनारी- नरदनुजसुपर्वत्रातपाताललोकः ।"),
           "corr क over sic के; the footnote anchor १ inside सुपर्व dropped"
    assert_equal [{ "sic" => "के", "corr" => "क" }], verse.annotations["corrections"]
  end

  def test_footnotes_drop
    refute(doc("karnabharam").any? { |p| p.text.include?("इत्यादर्शपुस्तकेषूपलभ्यते") })
  end

  def test_add_is_read_over_del_with_no_layout_space
    verse = passage("akhilandeshvaristotram", "7")
    assert_includes verse.text, "मान्धा[तृ]प्रमुखादिपूजितपदे मन्त्रा[र्थ]सिद्धिप्रदे"
    assert_equal [{ "del" => "(ता)", "add" => "[तृ]" }, { "del" => "(र्ध)", "add" => "[र्थ]" }],
                 verse.annotations["corrections"]
  end

  def test_speakers_and_stage_directions
    speech = passage("karnabharam", "p2")
    assert_equal "सूत्रधारः", speech.annotations["speaker"]
    assert_includes speech.text, "परिक्रम्य, कर्णं दत्वा ।", "the stage direction stays inline"
    assert_nil passage("karnabharam", "p3").annotations["speaker"], "a body-level direction has no speaker"
  end

  def test_a_prakrit_speech_is_pra_with_its_chaya
    speech = passage("karnabharam", "p47")
    assert_equal "pra", speech.language
    assert_equal "भो कण्ण ! महत्तरं भिक्खं याचेमि ।", speech.text
    assert_equal "भोः कर्ण ! महत्तरां भिक्षां याचे ।", speech.annotations["chaya"]
    assert_equal "san-Deva", passage("karnabharam", "p48").language
  end

  # lg5 carries <pb n="32"/> between its lines: the verse stays whole and
  # keeps no page (it began before the break); lg7 (upstream skips lg6)
  # starts on page 32.
  def test_the_printed_page_rides_on_the_units_after_a_pb
    refute passage("shrivyasayogicaritam", "lg5").annotations.key?("page")
    assert_includes passage("shrivyasayogicaritam", "lg5").text, "व्याप्तलोकेशलोकः । अंतर्वत्नीर्वितानैरतनुतनुरुचां"
    assert_equal "32", passage("shrivyasayogicaritam", "lg7").annotations["page"]
  end

  # -- document metadata and the licence law --------------------------------

  def test_every_document_is_devanagari_sanskrit
    assert_equal ["san-Deva"], documents.values.map(&:language).uniq
  end

  def test_the_licence_law
    assert_equal "nc", doc("kumarasambhavam").license_override, "GRETIL's own <licence> wins"
    assert_equal "open", doc("mathamnayopanishat").license_override, "the file's CC0 availability"
    assert_equal "open", doc("karnabharam").license_override, "the catalogue's CC0 1.0"
    assert_nil doc("mahabharatam").license_override, "the site's statement: the source class"
    assert_equal "the site's statement", doc("mahabharatam").metadata["license_basis"]
  end

  def test_the_header_and_catalogue_are_mined
    meta = doc("mathamnayopanishat").metadata
    assert_equal "(ऋषयः)", meta["author"]
    assert_equal ["anya-upanishadah"], meta["collection"]
    assert_equal "अप्रकाशिता उपनिषदः; Dr. C. Kunhan Raja and the Pandits of Adyar Library; आड्यार्पुस्तकालयः; 1938",
                 meta["edition"], "the TODO place placeholder is dropped"
    assert_equal "proofed once", meta["proofing"]
    assert_equal "Arun Prasad", meta["digitizer"]
    assert_equal "मठाम्नायोपनिषत्", doc("mathamnayopanishat").title
    assert_equal "Kumārasaṃbhava", doc("kumarasambhavam").title
    assert_equal "कालिदासः", doc("kumarasambhavam").metadata["author"]
    assert_equal "mahAbhAratam", doc("mahabharatam").title, "headerless: the catalogue's title verbatim"
  end

  def test_an_unproofed_text_is_marked_and_the_language_slip_is_absorbed
    meta = doc("shrivyasayogicaritam").metadata
    assert_equal "unproofed", meta["proofing"]
    assert meta["ocr_uncorrected"]
    assert_nil doc("karnabharam").metadata["ocr_uncorrected"]
  end

  def test_the_catalogue_edition_is_the_fallback
    assert_equal "स्तोत्रार्णवः; V. Chandrasekaran, M.A., L.T.; Government Oriental Manuscripts Library; Madras; 1961",
                 doc("akhilandeshvaristotram").metadata["edition"]
  end

  # -- load ------------------------------------------------------------------

  def test_loading_twice_is_idempotent
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "ambuda", name: "Ambuda", adapter_class: ADAPTER.name,
                                        license_class: "attribution")
    loader = Nabu::Store::Loader.new(db: catalog, source: source)
    loader.load_from(ADAPTER.new, workdir: FIXTURES, full: true)
    first = [catalog[:documents].count, catalog[:passages].count, catalog[:passages].select_map(:revision).uniq]
    assert_equal [6, 59, [1]], first
    loader.load_from(ADAPTER.new, workdir: FIXTURES, full: true)
    assert_equal first, [catalog[:documents].count, catalog[:passages].count,
                         catalog[:passages].select_map(:revision).uniq]
    assert_equal "nc", catalog[:documents].where(urn: "#{URN}:kumarasambhavam").get(:license_override)
  end

  # -- fetch (WebMock only) --------------------------------------------------

  def test_fetch_follows_the_redirect_and_unpacks_the_zip_flat
    cdn = "https://d2qwxvec4qlzjt.cloudfront.net/text-exports/ambuda-xml.zip"
    stub_request(:get, ADAPTER::ZIP_URL).to_return(status: 302, headers: { "Location" => cdn })
    stub_request(:get, cdn).to_return(status: 200, body: zip_body)
    Dir.mktmpdir do |workdir|
      report = ADAPTER.new.fetch(workdir)
      assert_instance_of Nabu::FetchReport, report
      assert_equal(TEXTS.map { |slug| "#{URN}:#{slug}" }, ADAPTER.new.discover(workdir).map(&:id))
      skips = ADAPTER.new.discovery_skips(workdir)
      assert skips.clean?, skips.notes.inspect
      assert_equal 1, skips.skipped_by_rule, "the Hindi translation"
    end
  end

  def test_fetch_wraps_http_failure
    stub_request(:get, ADAPTER::ZIP_URL).to_return(status: 500)
    Dir.mktmpdir { |workdir| assert_raises(Nabu::FetchError) { ADAPTER.new.fetch(workdir) } }
  end

  def test_the_probe_heads_the_zip
    assert_equal :http_zip, ADAPTER.remote_probe_strategy
    assert_equal [ADAPTER::ZIP_URL], ADAPTER.http_probe_targets.map(&:zip_url)
  end

  private

  # ambuda-xml.zip's shape: flat members at the zip root, metadata.json among them.
  def zip_body
    members = TEXTS.map { |slug| "#{slug}.xml" } + %w[ramarakshastotram-translation.xml metadata.json]
    Dir.mktmpdir do |dir|
      members.each { |name| FileUtils.cp(File.join(FIXTURES, name), dir) }
      zip_path = File.join(dir, "ambuda-xml.zip")
      Nabu::Shell.run("zip", "-q", zip_path, *members, chdir: dir)
      return File.binread(zip_path)
    end
  end
end
