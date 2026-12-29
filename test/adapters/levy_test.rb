# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"
require "digest"

# Levy adapter tests: Jacob Levy's Wörterbuch über die Talmudim und
# Midraschim and Chaldäisches Wörterbuch über die Targumim in Itkin's
# digital edition (Zenodo 24724900, v1.3.0, CC BY 4.0) — two shelves on the
# safran-json family. Dictionary sources skip the passage conformance
# suite (the oncoj-lexicon precedent); the dictionary-grain invariants
# (valid manifest, unique and stable entry ids and content, the text law)
# are asserted here. Fixture: test/fixtures/levy/README.md — the deposit's
# tree with both JSON files cut to real entries and one specimen per
# rejected grain.
class LevyTest < Minitest::Test
  FIXTURES = Nabu::TestSupport.fixtures("levy")
  ADAPTER = Nabu::Adapters::Levy

  def adapter = ADAPTER.new

  def shelves
    adapter.discover(FIXTURES).to_h { |ref| [ref.metadata.fetch("dictionary"), adapter.parse(ref)] }
  end

  def talmudim = shelves.fetch("levy-talmudim")
  def targumim = shelves.fetch("levy-targumim")

  def entry(shelf, headword_key)
    shelf.find { |e| e.key_raw == headword_key } || flunk("no entry #{headword_key}")
  end

  def upstream(file)
    JSON.parse(File.read(File.join(FIXTURES, "data", file)))["entries"]
  end

  # --- manifest -------------------------------------------------------------

  def test_manifest_quotes_the_licence_and_names_the_machine_transcription
    manifest = ADAPTER.manifest
    assert_equal "levy", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_includes manifest.license, "Creative Commons Attribution 4.0 International License (CC BY 4.0)"
    assert_includes manifest.license, "are in the public domain"
    assert_equal "safran-json", manifest.parser_family
    assert_equal "https://zenodo.org/records/24724900", manifest.upstream_url
    assert_includes manifest.credit, "doi:10.5281/zenodo.24724900"
    assert_includes manifest.credit, "not proofread completely"
    assert manifest.is_a?(Nabu::SourceManifest)
  end

  def test_content_kind_routes_to_the_dictionary_loader
    assert_equal :dictionary, ADAPTER.content_kind
    assert_equal :http_zip, ADAPTER.remote_probe_strategy
    assert_equal ADAPTER::ZIP_URL, ADAPTER.http_probe_targets.first.zip_url
  end

  # --- discover / skips -------------------------------------------------------

  def test_discover_yields_one_ref_per_dictionary_file
    refs = adapter.discover(FIXTURES).to_a
    assert_equal ["levy-talmudim:data/levy-talmud-midrasch.json", "levy-targumim:data/levy-targumim.json"],
                 refs.map(&:id)
    assert(refs.all? { |ref| ref.source_id == "levy" })
  end

  def test_discover_yields_nothing_before_the_fetch
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end

  def test_every_rejected_grain_is_skipped_by_rule_and_counted
    skips = adapter.discovery_skips(FIXTURES)
    assert skips.clean?, skips.notes.join("; ")
    # 2 abbreviation lists, 1 DSL specimen, 2 portrait files, and the
    # documentation: README.md (this fixture's, at the deposit's README
    # path), README.de.md, LICENSE.md, CITATION.cff and the fixture's
    # manifest.yml.
    assert_equal 10, skips.skipped_by_rule
    assert(skips.notes.any? { |note| note.start_with?("1 file(s) dsl/*.dsl") })
    assert(skips.notes.any? { |note| note.start_with?("2 file(s) abbreviations/*.json") })
  end

  # --- the known entry: אָב II, "Vater" ---------------------------------------

  def test_the_father_entry_reads_as_printed
    e = talmudim.entries.first
    assert_equal "00001", e.entry_id
    assert_equal "heb", e.language
    assert_equal "אָב", e.key_raw
    assert_equal "אָב", e.headword
    assert_equal "אב", e.headword_folded
    assert_equal "Vater, Ahn, Stammvater", e.gloss
    assert e.body.start_with?("אָב II m. St. c. אֲבִי (=bh.) 1) Vater, Ahn, Stammvater. Exod. r. sect. 46 Ende")
    assert_equal({ "homograph" => "II" }, e.annotations)
  end

  def test_the_father_entry_numbers_its_senses_and_places_its_citations
    e = talmudim.entries.first
    assert_equal %w[1 2 3], e.senses.map(&:label)
    assert_equal "Oberhaupt, Lehrer, Fürst", e.senses[1].gloss
    isaiah = e.citations.first
    assert_equal "Isaiah 63:16", isaiah.urn_raw
    assert_equal "urn:nabu:oshb:isa", isaiah.cts_work, "a Tanakh ref cites the held Masoretic text"
    assert_equal "63.16", isaiah.citation
    assert_equal 0, isaiah.sense
    yerushalmi = e.citations.find { |c| c.urn_raw == "Jerusalem Talmud Nedarim 5:3:3" }
    assert_nil yerushalmi.cts_work, "a Talmud ref is kept as upstream resolved it, no work key"
    assert_equal 1, yerushalmi.sense
    assert_equal e.citations.map(&:urn_raw).uniq, e.citations.map(&:urn_raw)
  end

  def test_a_bavli_reference_is_kept_as_resolved
    e = entry(talmudim, "אַבְלוֹסְמוֹס")
    assert_equal ["Zevachim 94a"], e.citations.map(&:urn_raw)
    assert_equal "eingewirkt, eingesetzt", e.gloss
  end

  # --- language per entry: Levy's "ch." label ----------------------------------

  def test_a_ch_labelled_entry_is_aramaic
    e = talmudim.entries[1]
    assert_equal "arc", e.language
    assert_equal({ "language" => "arc", "labels" => ["ch."], "homograph" => "III" }, e.annotations)
    assert_equal "Vater, Ahn, Stammvater", e.gloss
    assert_equal "Daniel 4:9", entry(talmudim, "אִיבָּא").citations.first.urn_raw
  end

  def test_the_label_after_a_variant_spelling_and_the_long_label_count
    assert_equal "arc", entry(talmudim, "אַגָּנָא").language
    long = entry(talmudim, "אוֹרִיכוּתָא, אוֹרְכוּתָא")
    assert_equal "arc", long.language
    assert_equal ["chald."], long.annotations["labels"]
    assert_equal %w[אוריכותא אורכותא], long.annotations["heads"]
    assert_equal "אוֹרִיכוּתָא", long.headword
  end

  def test_a_ch_after_a_see_pointer_names_the_target_not_the_entry
    e = entry(talmudim, "אדדם")
    assert_equal "heb", e.language
    refute e.annotations.key?("labels")
  end

  def test_the_talmud_shelf_counts_its_languages
    assert_equal({ "heb" => 6, "arc" => 4 }, talmudim.map(&:language).tally)
    assert_equal "heb", talmudim.language
  end

  # --- text law -------------------------------------------------------------

  def test_aramaic_entries_keep_their_pointing_byte_verbatim_and_hebrew_ones_are_nfc
    raw_bold = upstream("levy-talmud-midrasch.json")[1]["html"][%r{<b>(.*?)</b>}, 1]
    assert_equal raw_bold, talmudim.entries[1].key_raw
    talmudim.each do |e|
      next if e.language == "arc"

      assert e.body.unicode_normalized?(:nfc), "#{e.entry_id}: a Hebrew entry is NFC"
    end
  end

  # --- crossrefs --------------------------------------------------------------

  def test_a_bare_see_entry_points_by_folded_headword
    e = entry(talmudim, "אבלושא")
    assert_equal 1, e.crossrefs.size
    ref = e.crossrefs.first
    assert_equal "see", ref.kind
    assert_equal "אָכְלוּשָׁא", ref.target
    assert_equal "אכלושא", ref.target_folded
    assert_empty e.citations
  end

  # A "s. …" pointer inside an article (אָב III: "… angewandt, s. גֵּר.")
  # or after its locus (אדדם: "…, 23ᵃ, s. דדי ch.") links like a bare
  # see-entry; "s." before a number or a German word ("s. 16", "s. d. W.")
  # points at nothing in the shelf.
  def test_a_see_pointer_inside_an_article_links_its_target
    assert_equal ["גר"], talmudim.find { |e| e.entry_id == "00002" }.crossrefs.map(&:target_folded)
    assert_equal ["דדי"], entry(talmudim, "אדדם").crossrefs.map(&:target_folded)
    assert_empty entry(talmudim, "אַבְמָכוֹס").crossrefs, "s. 16 / s. 17 are page numbers"
  end

  def test_a_supplement_stays_in_the_body_and_numbers_nothing
    e = entry(talmudim, "אַבְמָכוֹס")
    assert_equal "Nachtrag (Goldschmidt), S. 11ᵇ: Z. 5 v. u. st. s. 16 lies s. 17.", e.body.split("\n").last
    assert_empty e.senses
    assert_equal ["Jerusalem Talmud Sanhedrin 3:9:21"], e.citations.map(&:urn_raw)
  end

  # --- the Targum shelf -------------------------------------------------------

  def test_the_targum_shelf_is_aramaic_and_keeps_its_targum_references
    assert_equal "arc", targumim.language
    assert(targumim.all? { |e| e.language == "arc" })
    e = entry(targumim, "אִדְּרוֹן")
    assert_equal "Zimmer, Kammer, inneres Gemach", e.gloss
    onkelos = e.citations.find { |c| c.urn_raw == "Onkelos Genesis 43:29" }
    assert_nil onkelos.cts_work, "a Targum ref names the Targum quoted; held per version, no work key"
    assert_includes e.citations.map(&:urn_raw), "Chullin 52b"
    assert e.body.end_with?("Nachtrag (Fleischer), S. 12ᵇ: Z. 9 v. u. „endurûm“ schr. „enderûn“.")
  end

  def test_targum_multi_head_entries_and_see_entries
    arm = entry(targumim, "אֶדְרְעָא, אֶדְרַע")
    assert_equal "Arm, brachium", arm.gloss
    assert_equal %w[אדרעא אדרע], arm.annotations["heads"]
    assert_equal "Targum Jerusalem, Genesis 49:24", arm.citations.first.urn_raw
    see = entry(targumim, "אַבְהָתָנָא")
    assert_equal ["אכתנא"], see.crossrefs.map(&:target_folded)
  end

  # --- dictionary-grain invariants ---------------------------------------------

  def test_entry_ids_are_ordinals_unique_and_stable_across_two_parses
    first = shelves.transform_values { |doc| doc.map { |e| [e.entry_id, Nabu::Store::ContentHash.dictionary_entry(e)] } }
    second = shelves.transform_values { |doc| doc.map { |e| [e.entry_id, Nabu::Store::ContentHash.dictionary_entry(e)] } }
    assert_equal first, second
    assert_equal (1..10).map { |n| format("%05d", n) }, first.fetch("levy-talmudim").map(&:first)
    assert_equal 6, first.fetch("levy-targumim").size
  end

  # The scenario's entry: Levy's Targum dictionary on the Memra, "Wort".
  def test_the_memra_entry_is_glossed_with_wort
    memra = entry(targumim, "מֵימְרָא, מֵימַר")
    assert_equal "arc", memra.language
    assert_equal "מימרא", memra.headword_folded
    assert_equal "Wort, Ausspruch", memra.gloss
    assert_equal %w[מימרא מימר], memra.annotations["heads"]
  end

  def test_a_file_without_an_entries_list_is_a_parse_error
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "data"))
      File.write(File.join(dir, "data", "levy-targumim.json"), "{\"title\": \"x\"}")
      ref = adapter.discover(dir).first
      assert_raises(Nabu::ParseError) { adapter.parse(ref) }
    end
  end

  # --- fetch (WebMock only, no network) -----------------------------------------

  def zip_body
    @zip_body ||= Dir.mktmpdir do |tmp|
      stage = File.join(tmp, "stage", "mitkin89-levy-dictionaries-b18f487")
      FileUtils.mkdir_p(File.join(stage, "data"))
      FileUtils.cp(File.join(FIXTURES, "data", "levy-targumim.json"), File.join(stage, "data"))
      FileUtils.cp(File.join(FIXTURES, "LICENSE.md"), stage)
      zip = File.join(tmp, "levy.zip")
      Dir.chdir(File.join(tmp, "stage")) { Nabu::Shell.run("zip", "-qr", zip, "mitkin89-levy-dictionaries-b18f487") }
      File.binread(zip)
    end
  end

  def test_fetch_lands_the_tree_under_the_pin
    stub_request(:get, ADAPTER::ZIP_URL).to_return(status: 200, body: zip_body)
    Dir.mktmpdir do |workdir|
      report = ADAPTER.new(pin: Digest::SHA256.hexdigest(zip_body)).fetch(workdir)
      assert_includes report.notes, "zenodo sha256 pin verified"
      assert_equal ["levy-targumim:data/levy-targumim.json"], ADAPTER.new.discover(workdir).map(&:id)
    end
  end

  def test_fetch_refuses_an_artifact_off_the_pin_and_leaves_the_tree
    stub_request(:get, ADAPTER::ZIP_URL).to_return(status: 200, body: zip_body)
    Dir.mktmpdir do |workdir|
      error = assert_raises(Nabu::FetchError) { ADAPTER.new.fetch(workdir) }
      assert_includes error.message, "re-pin ZIP_SHA256"
      assert_empty ADAPTER.new.discover(workdir).to_a
    end
  end

  def test_fetch_pins_the_v1_3_0_deposit
    assert_equal "992a72857ef7145da79b2699751bf85f5c2edf9c4c5d4b326632a8b6f31cd9fc", ADAPTER::ZIP_SHA256
    assert_match %r{\Ahttps://zenodo\.org/api/records/24724900/files/}, ADAPTER::ZIP_URL
  end
end
