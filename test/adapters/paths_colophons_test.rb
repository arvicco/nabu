# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "digest"

# PAThs colophons: the Coptic colophon TEI files of paths-erc/coptic-texts,
# one document per colophon file. The fixtures are whole real files in
# upstream's tree shape (test/fixtures/paths-colophons/README.md names
# every grain): ten colophons chosen for their quirks, the Scriptorium-held
# life cc0256.xml and the XSD as rejected-grain specimens. No network:
# fetch runs against a WebMock stub of the commit-addressed archive, built
# from the fixtures in GitHub's zip shape.
class PathsColophonsTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("paths-colophons")
  ADAPTER = Nabu::Adapters::PathsColophons
  URN = "urn:nabu:paths-colophons:colophon"
  NUMBERS = [1, 2, 16, 31, 80, 83, 85, 104, 115, 148, 184, 230].freeze

  def conformance_adapter
    ADAPTER.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "paths-colophons"
  end

  def document(number)
    adapter = ADAPTER.new
    adapter.parse(adapter.discover(FIXTURES).find { |ref| ref.id == "#{URN}.#{number}" })
  end

  def document_text(number) = document(number).passages.map(&:text).join(" ")

  # --- manifest and pin -------------------------------------------------------

  def test_manifest_quotes_the_readme_licence
    manifest = ADAPTER.manifest
    assert_equal "paths-colophons", manifest.id
    assert_equal "nc", manifest.license_class
    assert_includes manifest.license, "All the documents are licensed CC BY-NC-SA 4.0 " \
                                      "(https://creativecommons.org/licenses/by-nc-sa/4.0/)."
    assert_equal "https://github.com/paths-erc/coptic-texts", manifest.upstream_url
  end

  def test_the_pin_is_commit_addressed
    assert_equal "65f8d1dfab5657ba2b5c4e77ecb81e74c55e24bd", ADAPTER::COMMIT
    assert_equal "https://codeload.github.com/paths-erc/coptic-texts/zip/#{ADAPTER::COMMIT}", ADAPTER::ZIP_URL
    assert_equal "36390c882634dbca1387bec5f29b1fae9e8539acaa7ffd6e958b8177fb854236", ADAPTER::ZIP_SHA256
  end

  # --- discover: grains -------------------------------------------------------

  def test_discover_mints_one_document_per_colophon_file_by_its_number
    assert_equal NUMBERS.map { |n| "#{URN}.#{n}" }, ADAPTER.new.discover(FIXTURES).map(&:id)
  end

  def test_the_scriptorium_held_lives_and_the_furniture_skip_by_rule
    skips = ADAPTER.new.discovery_skips(FIXTURES)
    # cc0256.xml + paths-schema.xsd + README.md (this dir's README stands
    # where upstream's README.md sits)
    assert_equal 3, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert skips.clean?
    assert(skips.notes.any? do |note|
      note.start_with?("cc0256.xml: skipped by rule — a long hagiographic text already held in Coptic " \
                       "SCRIPTORIUM's life-phib corpus")
    end)
    assert(skips.notes.any? { |note| note.start_with?("paths-schema.xsd: skipped by rule — the XSD") })
  end

  def test_an_unknown_file_counts_unrecognized
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "colophons"))
      FileUtils.cp(File.join(FIXTURES, "colophons", "paths.colophons.1.xml"), File.join(dir, "colophons"))
      File.write(File.join(dir, "colophons", "notes.txt"), "x")
      skips = ADAPTER.new.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
      assert_equal ["#{URN}.1"], ADAPTER.new.discover(dir).map(&:id)
    end
  end

  # --- parse ------------------------------------------------------------------

  def test_a_colophon_is_its_verbatim_paragraph_with_persons_places_and_roles
    doc = document(1)
    assert_equal "cop", doc.language
    assert_equal "PAThs colophon 1", doc.title
    passage = doc.first
    assert_equal "#{URN}.1:1", passage.urn
    assert passage.text.start_with?("ⲡ⳪ ⲓⲥ ⲡⲉⲭ̅ⲥ̅ ⲡ[ⲉ]ⲛ̣ⲁ̇ⲗⲏⲑⲓ|ⲛⲟⲥ ⲛ̇ⲛⲟⲩⲧⲉ"), "line dividers and brackets kept"
    assert_includes passage.text, "Δι’ ἐμοῦ Μαθέος ἐλαχ(ίστου) δια(κόνου)"
    donor = passage.annotations.fetch("persons").first
    assert_equal({ "name" => "ⲡⲁⲛⲁⲛⲧⲱⲗⲉⲟⲥ ⲡ̣[ϣⲏ]ⲛⲁ̣ⲓⲱ̣[-] ⲡϣⲏⲛϩ[ⲟ]ⲩⲙⲓⲥ[ⲉ] ⲡⲉϣϫⲓⲧ", "type" => "donor",
                   "paths_id" => "paths.persons.61" }, donor)
    assert_includes passage.annotations.fetch("roles"), { "name" => "ⲯⲁⲗⲙⲁⲇⲟⲥ", "type" => "ecclesiastical" }
    assert_equal %w[paths.persons.61 paths.persons.1], doc.metadata["paths_person_ids"]
  end

  def test_the_named_places_ride_with_their_paths_ids
    places = document(1).metadata.fetch("place")
    assert_equal({ "name" => "ⲧⲁⲗⲓ̇ⲧ", "type" => "city_village", "paths_id" => "paths.places.345" }, places.first)
    monastery = places.find { |place| place["type"] == "monastery" }
    assert_equal "ⲡⲉⲡⲣⲟⲫⲏ̣ⲧⲏⲥ ⲁ̇ⲡⲁ ϣⲉⲛⲟⲩⲧⲉ ⲙ̇ⲡ̇ⲧⲟⲟⲩ ⲛⲁⲧⲣⲏⲡⲉ", monastery["name"], "line divider joined"
    assert_equal 5, places.size, "deduplicated by PAThs id (ⲡⲓⲟⲙ is named twice)"
  end

  def test_the_era_of_the_martyrs_year_converts_to_signed_years
    # "Κατὰ χρώνου τῶν ἁγίων μαρτ(ύρων) χ̅ν̅ϛ̅" — AM 656 = 939/940 CE
    date = document(1).metadata.fetch("date")
    assert_equal 939, date["not_before"]
    assert_equal 940, date["not_after"]
    assert date["raw"].start_with?("AM 656: ")
  end

  def test_the_numeral_before_the_era_and_the_fused_ordinal_are_read
    # "ϩⲛ̄ⲧⲙⲉϩ ⲯⲋ̇ ⲛ̇ⲣⲟⲙⲡⲉ ⲛ̇ⲇⲓⲟⲕⲗ(ⲏⲧⲓⲁⲛⲟⲥ)" — AM 706
    assert_equal [989, 990], document(2).metadata.fetch("date").values_at("not_before", "not_after")
    # "ϩⲱ︦ⲡ︦ⲅ︦" fused to the ordinal ⲧⲙⲉϩ — AM 883 (1166/1167); the same
    # colophon's second date, "ⲭⲣ(ⲓⲥⲧⲓⲁⲛⲱⲛ) ⲙ(ⲁ)ⲣ(ⲧⲩⲣⲱⲛ) ⲱⲡⲑ", reads in its
    # editors' expansion — AM 889 (1172/1173) — so both bound the date.
    assert_equal [1166, 1173], document(80).metadata.fetch("date").values_at("not_before", "not_after")
    assert_match(/AM 889: /, document(80).metadata.fetch("date")["raw"])
  end

  def test_a_thousands_numeral_reads_with_the_lower_numeral_sign
    # Bohairic "ⲛⲓⲣⲟⲙⲡⲓ ⲛ̇ⲛⲓⲙⲁⲣⲧⲩⲣⲟⲥ ͵ⲁ︦ⲟ︦ⲇ︦" — AM 1074
    assert_equal [1357, 1358], document(184).metadata.fetch("date").values_at("not_before", "not_after")
  end

  # Colophon 31 dates itself by the Hijra only ("ἔτους Σαρακη[νῶν] τμθ"):
  # AH 349, which opens in March 960 and closes in February 961.
  def test_a_hijra_year_dates_a_colophon_that_states_no_martyrs_year
    date = document(31).metadata.fetch("date")
    assert_equal [960, 961], date.values_at("not_before", "not_after")
    assert date["raw"].start_with?("AH 349 (960–961): "), date["raw"]
  end

  # Colophon 115 states the world year 6517 (Alexandrian count, 1024/1025)
  # beside the martyrs' year 741 (1024/1025): the martyrs' year bounds the
  # date and the world year rides converted in the raw.
  def test_the_world_year_beside_the_martyrs_year_rides_converted_in_the_raw
    date = document(115).metadata.fetch("date")
    assert_equal [1024, 1025], date.values_at("not_before", "not_after")
    assert_match(/AM 741: /, date["raw"])
    assert_match(/AW 6517 \(1024–1025\): /, date["raw"])
  end

  # Colophon 80 names the Saracens' year 560 (1164/1165) after its
  # martyrs' years: the Hijra converts into the raw, the bounds stay.
  def test_a_hijra_year_beside_the_martyrs_year_never_moves_the_bounds
    date = document(80).metadata.fetch("date")
    assert_equal [1166, 1173], date.values_at("not_before", "not_after")
    assert_match(/AH 560 \(1164–1165\): /, date["raw"])
  end

  # Colophon 85's Saracens' year is lost in a lacuna ("Σαρακινός [ ̣ ̣]"):
  # nothing beyond the gap is read as its numeral.
  def test_a_hijra_formula_before_a_lacuna_dates_nothing
    assert_empty ADAPTER::EraDates.hijri_years(document_text(85))
  end

  # An indiction is the year's place in a fifteen-year cycle, never a year:
  # it converts to nothing and stays in the text.
  def test_an_indiction_alone_converts_to_nothing
    assert_nil ADAPTER::EraDates.envelope("ἐγράφη μηνὶ Παῦνι ιε ἰνδικτιῶνος ἕκτης")
  end

  def test_an_era_less_colophon_is_undated
    refute document(230).metadata.key?("date")
    refute document(104).metadata.key?("date")
  end

  def test_the_era_reader_rejects_words_that_are_not_numerals
    era = ADAPTER::EraDates
    assert_equal 656, era.numeral("χνϛ")
    assert_equal 1074, era.numeral("͵ⲁⲟⲇ")
    assert_nil era.numeral("ⲧⲟⲛ"), "two tens letters are no numeral"
    assert_nil era.numeral("ⲁⲅⲓⲟⲛ")
    assert_equal [], era.years("ⲡⲙⲁⲣⲧⲩⲣⲟⲥ ⲛ̄ϫⲱⲱⲣⲉ"), "the martyr saint is no era"
  end

  def test_folio_paragraphs_are_cited_by_their_folio
    doc = document(104)
    assert_equal %w[16v 23v 28v 58v 86r 91r 138v 167v].map { |fol| "#{URN}.104:#{fol}" }, doc.map(&:urn)
    assert_equal "16v", doc.first.annotations["fol"]
  end

  def test_a_wholly_greek_colophon_is_grc
    doc = document(83)
    assert_equal "grc", doc.language
    assert_equal "grc", doc.first.language
    assert doc.first.text.start_with?("Ἰωσήφ ἐλάχ(ιστος) διάκονου")
  end

  def test_the_upstream_title_rides_verbatim_where_it_names_another_file
    doc = document(230)
    assert_equal "PAThs colophon 230", doc.title
    assert_equal "paths.colophons 197", doc.metadata["upstream_title"]
    assert_equal "l. 11 ⲙ]ⲁⲕ̣ⲁⲣⲓⲟⲥ ⲫⲟⲓⲃⲁⲙⲟⲛ", doc.first.text
  end

  def test_malformed_files_parse_in_recovery_and_say_so
    doc = document(148) # no closing </TEI>
    assert_match(/\A1 libxml error\(s\); first: .*Premature end of data/, doc.metadata["xml_recovered"])
    assert_equal "ⲡ⳪︦ ⲛⲁⲓ ⲙ̇ⲡⲉⲕⲃⲱⲕ ⲭⲁⲏⲗ ⲩ(ⲓ)ⲟ(ⲥ) ⲙⲁⲧⲟⲓ ⲁⲙⲏⲛ", doc.first.text
    refute document(1).metadata.key?("xml_recovered")
  end

  def test_text_a_recovering_parse_drops_is_reread_from_the_markup
    # paths.colophons.85: `<persName type="copyist" "paths.persons.9">` (an
    # attribute without a name) — libxml's recovery keeps only the first
    # line; the markup reading holds the whole colophon.
    passage = document(85).first
    assert_includes passage.text, "ἁμαρτωλοὺς⸳Αὐρίλλιος⸳Βίκτωρ"
    assert_includes passage.text, "πόλ(εως) Λατ(οῦς) ἔγραψας βύβλος"
    assert_equal "markup-stripped (the recovering parse lost text)", passage.annotations["text_source"]
  end

  def test_two_paragraphs_make_two_passages
    doc = document(16)
    assert_equal ["#{URN}.16:1", "#{URN}.16:2"], doc.map(&:urn)
    assert doc.first.text.start_with?("A: ⲉⲅⲣⲁⲫⲏ ⲙ(ⲏⲛⲓ) ⲫⲁⲙ(ⲉⲛⲱ)ⲑ")
    assert_equal [{ "name" => "ⲡⲉⲣ(5)ⲡⲙⲉⲉⲟⲩ ⲉⲙⲡϩⲁⲅⲓⲟⲥ ⲙⲉⲣⲕⲟⲩⲣⲓⲟⲥ", "type" => "liturgies_ceremonies" }],
                 doc.to_a.last.annotations["dates"]
  end

  # --- fetch -------------------------------------------------------------------

  def test_fetch_lands_the_archive_tree_and_verifies_the_pin
    body = zip_body
    stub_request(:get, ADAPTER::ZIP_URL).to_return(status: 200, body: body,
                                                   headers: { "Content-Type" => "application/zip" })
    Dir.mktmpdir do |dir|
      adapter = ADAPTER.new(pin: Digest::SHA256.hexdigest(body))
      report = adapter.fetch(dir)
      assert_equal ADAPTER::COMMIT, report.sha
      assert File.exist?(File.join(dir, "colophons", "paths.colophons.1.xml")), "the top dir maps onto the workdir"
      assert_equal NUMBERS.map { |n| "#{URN}.#{n}" }, adapter.discover(dir).map(&:id)
      assert ADAPTER.new.discovery_skips(dir).clean?, "the fetcher's state file is not a stray"
    end
  end

  def test_fetch_rejects_a_sha_drift_with_the_tree_untouched
    stub_request(:get, ADAPTER::ZIP_URL).to_return(status: 200, body: zip_body,
                                                   headers: { "Content-Type" => "application/zip" })
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { ADAPTER.new.fetch(dir) }
      assert_match(/sha256 pin/, error.message)
      assert_empty Dir.children(dir)
    end
  end

  def test_fetch_wraps_http_failure_in_fetch_error
    stub_request(:get, ADAPTER::ZIP_URL).to_return(status: 500)
    Dir.mktmpdir do |dir|
      assert_raises(Nabu::FetchError) { ADAPTER.new.fetch(dir) }
    end
  end

  # --- registry ------------------------------------------------------------------

  def test_registry_resolves_the_source_unwired
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["paths-colophons"]
    refute_nil entry, "paths-colophons must be registered in config/sources/"
    assert_equal ADAPTER, entry.adapter_class
    assert entry.wired, "live since the verified first sync of 2026-11-30"
    assert_equal ADAPTER.manifest, entry.manifest
  end

  private

  # The fixture tree in GitHub's archive shape: one top directory named
  # <repo>-<commit>.
  def zip_body
    Dir.mktmpdir do |staging|
      top = "coptic-texts-#{ADAPTER::COMMIT}"
      FileUtils.cp_r(FIXTURES, File.join(staging, top))
      FileUtils.rm_f(File.join(staging, top, "manifest.yml"))
      zip = File.join(staging, "archive.zip")
      Nabu::Shell.run("zip", "-q", "-r", zip, top, chdir: staging)
      File.binread(zip)
    end
  end
end
