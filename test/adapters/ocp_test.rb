# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Nabu::Adapters::Ocp: the Online Critical Pseudepigrapha — one git
# repository, the editions in static/docs/ in the grammateus XML; one
# document per version (per language for a parallel text), the base text
# as passage text, the witness-tagged variants and the project's English
# and French translations as annotation layers.
#
# Fixtures (trimmed real files, retrieved 2026-12-20; test/fixtures/ocp/
# README.md): 1 Enoch (Ge'ez, Latin, Greek + their translations), the
# Psalms of Solomon (an untitled version with a 13-witness apparatus),
# 4Q548 (Qumran Aramaic), the Life of Adam and Eve (two Latin editions),
# the Testament of Abraham and its twin TAbA.xml, Psalm 151 (a polyglot),
# Theophilus (Greek and English in one version), the Citharismus (the
# second dialect), the Death of Joseph (a TEI diplomatic transcription),
# the Apocalypse of Daniel with its lemmatized twin ApDan_TEI.xml (a token
# layer, not a document), and the rejected grains: tei/, drafts/, backups/.
class OcpTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  KLASS = Nabu::Adapters::Ocp
  FIXTURES = Nabu::TestSupport.fixtures("ocp")
  DOCS = File.join(FIXTURES, "static", "docs")

  ENOCH_GEZ = "urn:nabu:ocp:1en.ethiopic"
  ENOCH_GRC = "urn:nabu:ocp:1en.greek"
  ENOCH_LAT = "urn:nabu:ocp:1en.latin-fragments"
  PSSSOL = "urn:nabu:ocp:psssol.greek"
  QUMRAN_4Q548 = "urn:nabu:ocp:4q548.aramaic"
  PS151 = "urn:nabu:ocp:ps151.polyglot-hebrew-greek-latin"
  THEOPH = "urn:nabu:ocp:theoph.greek-and-english.grc"
  CITH = "urn:nabu:ocp:cithdavid.citharismus-regis-david-contra-daemonium-saulis-latin"
  DEATHJOS = "urn:nabu:ocp:deathjos.diplomatic"
  APDAN = "urn:nabu:ocp:apdan.greek"

  def conformance_adapter = KLASS.new

  def conformance_workdir = FIXTURES

  def conformance_expected_source_id = "ocp"

  def adapter = @adapter ||= KLASS.new

  def ref_for(urn, workdir = FIXTURES)
    adapter.discover(workdir).find { |ref| ref.id == urn } || flunk("no ref #{urn}")
  end

  def parsed(urn) = adapter.parse(ref_for(urn))

  def passage(document, urn) = document.passages.find { |p| p.urn == urn } || flunk("no passage #{urn}")

  # -- manifest ---------------------------------------------------------------

  def test_manifest_is_cc_by_attribution_in_the_grammateus_family
    manifest = KLASS.manifest
    assert_equal "attribution", manifest.license_class
    assert_match(/CC BY 4\.0/, manifest.license)
    assert_equal "grammateus", manifest.parser_family
    assert_equal [KLASS::REPO_URL], KLASS.upstream_repo_urls
  end

  # -- discovery: one document per version ------------------------------------

  def test_discover_yields_one_document_per_source_version_and_language
    assert_equal [ENOCH_GEZ, ENOCH_LAT, ENOCH_GRC, QUMRAN_4Q548,
                  "urn:nabu:ocp:adameve.greek", "urn:nabu:ocp:adameve.latin-meyer",
                  "urn:nabu:ocp:adameve.latin-mozley", APDAN, CITH, DEATHJOS,
                  "#{PS151}.hbo", "#{PS151}.grc", "#{PS151}.lat", PSSSOL,
                  "urn:nabu:ocp:tabr.recension-a", "urn:nabu:ocp:tabr.recension-b", THEOPH],
                 adapter.discover(FIXTURES).map(&:id)
  end

  def test_translation_versions_are_layers_never_documents
    refute(adapter.discover(FIXTURES).any? { |ref| ref.id.match?(/english|french/) && ref.id != THEOPH })
  end

  def test_the_rejected_grains_are_counted_by_rule
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 0, skips.unrecognized
    assert_equal [
      "static/docs/tei/Theoph.xml: TEI export of a grammateus file (the rejected serialization)",
      "static/docs/drafts/4Q548.xml: upstream draft (work in progress)",
      "static/docs/backups/TAdam.xml.bak: upstream backup copy",
      "static/docs/ApDan_TEI.xml: the lemmatized twin of ApDan.xml — its tokens ride #{APDAN} as a token layer",
      "static/docs/TAbA.xml: twin of TAbr.xml (the same version, served again)"
    ], skips.notes
    assert_equal 5, skips.skipped_by_rule
  end

  # -- the TEI diplomatic transcription (DeathJos.xml) -------------------------

  def test_a_tei_diplomatic_transcription_is_one_document_cited_by_folio_and_column
    death = parsed(DEATHJOS)
    assert_equal "gez", death.language
    assert_equal(%w[162r.a 162r.b 168r.a 168r.a-lower 168r.b],
                 death.passages.map { |p| p.urn.delete_prefix("#{DEATHJOS}:") })
    assert_equal "Death of Joseph, CAVT 117 (EMML 1939, fols. 162r–168r)", death.title
  end

  def test_the_diplomatic_lines_join_without_a_separator_and_a_gap_is_marked
    death = parsed(DEATHJOS)
    first = passage(death, "#{DEATHJOS}:162r.a")
    assert_match(/\Aፈ፡ምድረ፡ግብጽ፡ወስብሐት፡ለእግዚእብሔር፡ለዓለም፡አሜን።በስመ፡/, first.text)
    assert_includes first.text, "ግብጽ፡[…]፡ብእሲ፡"
    assert_equal "162r.a", first.annotations["ref"]
    refute_match(/\s/, first.text)
  end

  def test_a_column_the_draft_translates_carries_the_translation
    death = parsed(DEATHJOS)
    assert_match(/\A\.\.\.the land of Egypt, and glory to God forever, Amen\. In the name of God/,
                 passage(death, "#{DEATHJOS}:162r.a").annotations["translation"])
    assert_nil passage(death, "#{DEATHJOS}:168r.b").annotations["translation"]
  end

  def test_the_draft_status_witness_and_manuscript_date_ride_the_metadata
    meta = parsed(DEATHJOS).metadata
    assert_equal ["DeathJos", "Ken Penner"], meta.values_at("work", "editor")
    assert_match(/\ADraft edition \(THREAD3 trial\), not yet reviewed\./, meta["edition_status"])
    assert_equal([{ "abbrev" => "EMML 1939", "language" => "gez" }], meta["witnesses"])
    assert_equal({ "not_before" => 1351, "not_after" => 1435,
                   "raw" => "Date: late 14th or early 15th century (Isaac 1990).",
                   "basis" => "header", "class" => "artifact" }, meta["date"])
    assert_equal %w[translation], meta["translations"]
  end

  # -- the lemmatized twin (ApDan_TEI.xml): a gold token layer -----------------

  def test_the_tagged_twin_tokens_ride_the_held_greek_text
    apdan = parsed(APDAN)
    first = passage(apdan, "#{APDAN}:2.1")
    assert_equal "Καὶ κατασφάξουσιν οὗτοι πάντες πλῆθος τῶν Ῥωμαίων.", first.text
    assert_equal 7, first.annotations["tokens"].size
    assert_equal({ "form" => "κατασφάξουσιν", "lemma" => "κατασφάζω", "pos" => "verb", "msd" => "VFAI3P" },
                 first.annotations["tokens"][1])
    lemmas = passage(apdan, "#{APDAN}:2.2").annotations["tokens"].map { |token| token["lemma"] }
    assert_equal %w[καί ἀποσυνάγω πρός ὁ θάλασσα], lemmas
  end

  def test_a_verse_the_twin_does_not_carry_has_no_tokens
    assert_nil passage(parsed(APDAN), "#{APDAN}:2.3").annotations["tokens"]
  end

  def test_the_twin_makes_the_document_non_commercial_and_credits_its_taggers
    apdan = parsed(APDAN)
    assert_equal "nc", apdan.license_override
    layer = apdan.metadata.fetch("token_layer")
    assert_equal "ApDan_TEI.xml", layer["file"]
    assert_equal "Creative Commons Attribution-NonCommercial 4.0 International (CC BY-NC 4.0)", layer["licence"]
    assert_equal "Ken M. Penner", layer["annotator"]
    assert_match(/Old Testament Greek Pseudepigrapha with Morphology/, layer["source"])
    assert_equal [2, 12, 0], layer.values_at("passages", "tokens", "mismatched")
  end

  def test_a_verse_whose_words_disagree_with_the_twin_keeps_no_tokens
    Dir.mktmpdir do |dir|
      docs = File.join(dir, "static", "docs")
      FileUtils.mkdir_p(docs)
      FileUtils.cp(File.join(DOCS, "ApDan.xml"), docs)
      twin = File.read(File.join(DOCS, "ApDan_TEI.xml")).sub(">θάλασσαν<", ">γῆν<")
      File.write(File.join(docs, "ApDan_TEI.xml"), twin)
      apdan = adapter.parse(ref_for(APDAN, dir))
      assert_nil passage(apdan, "#{APDAN}:2.2").annotations["tokens"]
      refute_nil passage(apdan, "#{APDAN}:2.1").annotations["tokens"]
      assert_equal [1, 1], apdan.metadata.fetch("token_layer").values_at("passages", "mismatched")
    end
  end

  def test_without_the_twin_the_document_keeps_the_repository_licence
    Dir.mktmpdir do |dir|
      docs = File.join(dir, "static", "docs")
      FileUtils.mkdir_p(docs)
      FileUtils.cp(File.join(DOCS, "ApDan.xml"), docs)
      apdan = adapter.parse(ref_for(APDAN, dir))
      assert_nil apdan.license_override
      assert_nil apdan.metadata["token_layer"]
      assert_nil passage(apdan, "#{APDAN}:2.1").annotations["tokens"]
    end
  end

  def test_a_twin_is_discovered_when_its_combined_file_is_gone
    Dir.mktmpdir do |dir|
      docs = File.join(dir, "static", "docs")
      FileUtils.mkdir_p(docs)
      FileUtils.cp(File.join(DOCS, "TAbA.xml"), docs)
      assert_equal ["urn:nabu:ocp:taba.greek"], adapter.discover(dir).map(&:id)
    end
  end

  def test_a_version_without_units_is_skipped_by_rule
    Dir.mktmpdir do |dir|
      docs = File.join(dir, "static", "docs")
      FileUtils.mkdir_p(docs)
      xml = File.read(File.join(DOCS, "Theoph.xml"))
      File.write(File.join(docs, "Theoph.xml"), xml.gsub(%r{<unit id="0">.*?</unit>}m, ""))
      assert_empty adapter.discover(dir).to_a
      assert_equal ["static/docs/Theoph.xml version 0 (Greek and English): #{KLASS::EMPTY_VERSION}"],
                   adapter.discovery_skips(dir).notes
    end
  end

  def test_a_file_that_will_not_parse_reaches_quarantine
    Dir.mktmpdir do |dir|
      docs = File.join(dir, "static", "docs")
      FileUtils.mkdir_p(docs)
      File.write(File.join(docs, "Broken.xml"), "<book filename=\"Broken\"><version>")
      ref = adapter.discover(dir).first
      assert_equal "urn:nabu:ocp:broken", ref.id
      assert_raises(Nabu::ParseError) { adapter.parse(ref) }
    end
  end

  # -- text and apparatus -----------------------------------------------------

  def test_the_base_text_joins_option_zero_of_every_unit_in_the_verse
    enoch = parsed(ENOCH_GEZ)
    assert_equal "gez", enoch.language
    verse = passage(enoch, "#{ENOCH_GEZ}:1.3")
    assert_equal "በእንተ፡​ኅሩያን፡​እቤ፡​ወአውሣእኩ፡​በእንቲአሆሙ፡​ምስለ፡​ዘይወጽእ፡​ቅዱስ፡​ " \
                 "ወዓቢይ፡​ እማኅደሩ", verse.text
    assert_equal "1:3", verse.annotations["ref"]
  end

  def test_every_other_reading_rides_the_variants_layer_with_its_witnesses
    verse = passage(parsed(ENOCH_GEZ), "#{ENOCH_GEZ}:1.3")
    assert_equal [{ "unit" => "6", "lemma" => "ወዓቢይ፡​", "lemma_mss" => ["p"], "mss" => ["Bertalotto"],
                    "text" => "ወዐቢይ፡​" }], verse.annotations["variants"]
  end

  def test_an_omission_is_an_empty_variant_and_a_lemma_can_be_empty
    superscription = passage(parsed(PSSSOL), "#{PSSSOL}:1.0")
    assert_equal "Σοφἰα Σολομῶντος", superscription.text
    unit2 = superscription.annotations["variants"].select { |v| v["unit"] == "2" }
    assert_equal([["", %w[336], "τῶ"], ["", %w[471], ""]], unit2.map { |v| [v["lemma"], v["mss"], v["text"]] })
  end

  def test_the_variants_key_is_the_registered_apparatus_layer
    assert_equal([%w[variants text]], Nabu::AnnotationKeys.specs_for("ocp").map { |s| [s.key, s.field] })
    layers = Nabu::AnnotationKeys.layers(passage(parsed(PSSSOL), "#{PSSSOL}:1.2").annotations,
                                         Nabu::AnnotationKeys.specs_for("ocp"))
    assert_equal [%w[variants ἐπλήσθη]], layers
  end

  # -- translations -----------------------------------------------------------

  def test_the_paired_translation_versions_ride_as_translation_layers
    verse = passage(parsed(ENOCH_GRC), "#{ENOCH_GRC}:1.3")
    assert_match(/\AAnd concerning the chosen I speak now/, verse.annotations["translation"])
    assert_match(/\AEt au sujet des élus je parle maintenant/, verse.annotations["translation_fr"])
    assert_equal %w[translation translation_fr], Nabu::TranslationKeys.specs_for("ocp").map(&:key)
  end

  def test_each_source_version_takes_its_own_translation
    gez = passage(parsed(ENOCH_GEZ), "#{ENOCH_GEZ}:1.1").annotations["translation"]
    grc = passage(parsed(ENOCH_GRC), "#{ENOCH_GRC}:1.1").annotations["translation"]
    assert_match(/to remove all the wicked and ungodly\.\z/, gez)
    assert_match(/and the righteous will be saved\.\z/, grc)
  end

  def test_a_bilingual_versions_english_witness_is_its_translation
    theoph = parsed(THEOPH)
    assert_equal "grc", theoph.language
    verse = theoph.passages.first
    assert_match(/\AΘεόφιλος δὲ ἱστορεῖ/, verse.text)
    assert_match(/\ATheophilus relates that King Solomon/, verse.annotations["translation"])
    assert_nil verse.annotations["variants"], "the English reading is no variant"
    assert_equal(["Denis"], theoph.metadata["witnesses"].map { |w| w["abbrev"] })
  end

  def test_a_polyglot_is_one_document_per_language_split_by_witness
    hebrew, greek, latin = %w[hbo grc lat].map { |code| parsed("#{PS151}.#{code}") }
    assert_equal %w[hbo grc lat], [hebrew, greek, latin].map(&:language)
    assert_match(/\Aהללויה לדויד בן ישי/, hebrew.passages.first.text)
    assert_match(/\AΟὗτος ὁ ψαλμὸς ἰδιόγραφος/, greek.passages.first.text)
    assert_match(/\AHic psalmus proprie scriptus est David/, latin.passages.first.text)
    assert_equal "Psalm 151 (Hebrew, Greek, Latin) — Polyglot (Hebrew, Greek, Latin), Hebrew", hebrew.title
  end

  def test_the_second_dialect_parses_alike
    cith = parsed(CITH)
    assert_equal "lat", cith.language
    assert_equal 1, cith.passages.size
    assert_match(/\ATenebrae et silentium erant/, cith.passages.first.text)
    assert_match(/\ADarkness and silence were before the world/, cith.passages.first.annotations["translation"])
  end

  # -- languages, editions, metadata ------------------------------------------

  def test_languages_map_onto_registry_anchors
    assert_equal({ ENOCH_GEZ => "gez", ENOCH_LAT => "lat", ENOCH_GRC => "grc", QUMRAN_4Q548 => "arc" },
                 [ENOCH_GEZ, ENOCH_LAT, ENOCH_GRC, QUMRAN_4Q548].to_h { |urn| [urn, parsed(urn).language] })
    assert_equal "syc", KLASS.language_code("Syriac")
    assert_equal "hbo", KLASS.language_code("Hebrew")
  end

  def test_two_latin_editions_of_one_work_are_two_documents
    meyer = parsed("urn:nabu:ocp:adameve.latin-meyer")
    mozley = parsed("urn:nabu:ocp:adameve.latin-mozley")
    assert_equal(["Latin (Meyer)", "Latin (Mozley)"], [meyer, mozley].map { |d| d.metadata["version_title"] })
    assert_equal(%w[AdamEve AdamEve], [meyer, mozley].map { |d| d.metadata["work"] })
  end

  def test_document_metadata_carries_the_work_witnesses_and_rights_note
    enoch = parsed(ENOCH_GEZ)
    assert_equal "1 Enoch — Ethiopic", enoch.title
    meta = enoch.metadata
    assert_equal ["1En", "1 Enoch", "Ethiopic", %w[Chapter Verse]],
                 meta.values_at("work", "book_title", "version_title", "divisions")
    assert_equal(%w[p Bertalotto], meta["witnesses"].map { |w| w["abbrev"] })
    assert_equal %w[eng fra], meta["translations"]
    assert_equal [6, 6], meta.values_at("apparatus_units", "variant_readings")
    assert_match(/\AThe text of the Greek and Latin witnesses to 1 Enoch transcribed in the OCP is in the public/,
                 meta["rights_note"])
  end

  def test_a_greek_version_the_tlg_numbers_carries_its_work
    assert_equal "tlg1463.tlg001", parsed(ENOCH_GRC).metadata["tlg"]
    assert_nil parsed(ENOCH_GEZ).metadata["tlg"]
    assert_equal "tlg1701.tlg002", parsed("urn:nabu:ocp:tabr.recension-b").metadata["tlg"]
  end

  # -- dates ------------------------------------------------------------------

  def test_the_original_language_version_carries_the_composition_date
    hebrew = parsed("#{PS151}.hbo")
    assert_equal({ "not_before" => -300, "not_after" => -101,
                   "raw" => "Composed in Hebrew in Hellenistic Judaea (likely 3rd-2nd century BCE)",
                   "basis" => "introduction", "class" => "composition" }, hebrew.metadata["date"])
    greek = parsed("#{PS151}.grc")
    assert_nil greek.metadata["date"], "the Septuagint's Greek is a translation"
    assert_equal hebrew.metadata["date"], greek.metadata["work_date"]
  end

  def test_a_manuscript_dated_edition_is_dated_as_artifact
    assert_equal "artifact", parsed(QUMRAN_4Q548).metadata.dig("date", "class")
  end

  def test_every_dated_raw_is_the_introductions_own_wording
    intros = JSON.parse(File.read(File.join(DOCS, "intros.json"))).fetch("documents")
    KLASS::WORK_DATES.each do |work, entry|
      intro = intros["#{work}.xml"] or next
      text = intro.fetch("fields").values.join(" ").gsub(/<[^>]+>/, " ").gsub("&nbsp;", " ").gsub(/\s+/, " ")
      assert_includes text, entry.fetch(:raw), work
    end
  end

  def test_the_source_registers_in_the_dating_lane
    assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES["ocp"]
  end

  # -- idempotency ------------------------------------------------------------

  def test_loading_the_fixtures_twice_changes_nothing
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "ocp", name: "OCP", adapter_class: KLASS.name,
                                        license_class: "attribution")
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(KLASS.new, workdir: FIXTURES)
    assert_equal 17, first.added
    passages = db[:passages].count
    second = Nabu::Store::Loader.new(db: db, source: source).load_from(KLASS.new, workdir: FIXTURES)
    assert_equal [0, 17], [second.added, second.skipped]
    assert_equal passages, db[:passages].count
  ensure
    db&.disconnect
  end

  # -- fetch (local git only, no network) -------------------------------------

  def test_fetch_sparse_clones_the_editions_directory
    Dir.mktmpdir("nabu-ocp-fetch") do |root|
      upstream = build_upstream(root)
      work = File.join(root, "canonical")
      ocp = pointing_at(upstream)

      report = ocp.fetch(work)

      assert_equal git(upstream, "rev-parse", "HEAD"), report.sha
      assert File.file?(File.join(work, "static", "docs", "Theoph.xml"))
      assert File.file?(File.join(work, "README.md")), "the licence provenance rides the cone"
      refute File.exist?(File.join(work, "controllers")), "the reader software stays outside the cone"
      assert_equal [THEOPH], ocp.discover(work).map(&:id)
      assert_equal report.sha, ocp.fetch(work).sha, "second call: the pull path"
    end
  end

  def test_fetch_wraps_shell_failure_in_fetch_error
    Dir.mktmpdir do |root|
      ocp = pointing_at(File.join(root, "does-not-exist"))
      assert_raises(Nabu::FetchError) { ocp.fetch(File.join(root, "work")) }
    end
  end

  private

  def build_upstream(root)
    upstream = File.join(root, "upstream")
    FileUtils.mkdir_p(File.join(upstream, "static", "docs"))
    FileUtils.mkdir_p(File.join(upstream, "controllers"))
    Nabu::Shell.run("git", "init", "-q", upstream)
    FileUtils.cp(File.join(DOCS, "Theoph.xml"), File.join(upstream, "static", "docs"))
    File.write(File.join(upstream, "controllers", "default.py"), "# reader")
    File.write(File.join(upstream, "README.md"), "readme")
    git(upstream, "add", ".")
    git(upstream, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "seed")
    upstream
  end

  def pointing_at(url)
    ocp = KLASS.new
    ocp.define_singleton_method(:repo_url) { url }
    ocp
  end

  def git(dir, *)
    Nabu::Shell.run("git", "-C", dir, *).strip
  end
end
