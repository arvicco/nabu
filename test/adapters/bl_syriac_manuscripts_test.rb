# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Nabu::Adapters::BlSyriacManuscripts: The Digital Wright — the Syriac
# manuscripts of the British Library as catalogue records (TEI msDesc after
# Wright's catalogue) whose Syriac quotations (rubrics, final rubrics,
# incipits, colophons, the quotes of the additions) are the passages, dated
# from origDate and placed from origPlace. Fixture: five real records and
# the one rejected grain (the editors' oXygen project file) — see
# test/fixtures/bl-syriac-manuscripts/README.md.
class BlSyriacManuscriptsTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  PREFIX = "urn:nabu:bl-syriac-manuscripts:"
  EXODUS = "#{PREFIX}1".freeze # Add. 12133: two parts, Estrangela, additions
  SUPPLICATIONS = "#{PREFIX}587".freeze # Add. 14715: three parts, the one origPlace
  PARADISE = "#{PREFIX}827".freeze    # Add. 17175: one rubric
  GOSPELS = "#{PREFIX}1110".freeze    # Add. 17922: AG, AH and AD dates
  GRAMMAR = "#{PREFIX}1145".freeze    # Add. 25876: East Syriac, a Turkish quote

  def conformance_adapter = Nabu::Adapters::BlSyriacManuscripts.new

  def conformance_workdir = Nabu::TestSupport.fixtures("bl-syriac-manuscripts")

  def conformance_expected_source_id = "bl-syriac-manuscripts"

  # A catalogue-only record is a document without passages (hmml precedent).
  def conformance_metadata_only?(document) = document.metadata["text_layer"] == "none"

  def adapter = conformance_adapter

  def workdir = conformance_workdir

  # -- discover: the selection rule -----------------------------------------------

  def test_discover_yields_every_record_in_number_order
    assert_equal [EXODUS, SUPPLICATIONS, PARADISE, GOSPELS, GRAMMAR], adapter.discover(workdir).map(&:id)
  end

  def test_the_project_file_skips_by_rule_and_is_named
    skips = adapter.discovery_skips(workdir)
    assert_equal 1, skips.skipped_by_rule, "BL-data.xpr"
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |n| n.include?("1 files in data/tei that are not manuscript records") })
  end

  def test_a_record_under_any_other_licence_is_unrecognized_loudly
    with_copy("827.xml", %r{creativecommons\.org/licenses/by/3\.0/}, "creativecommons.org/licenses/by-nc/3.0/") do |dir|
      skips = adapter.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
      assert_match(/827\.xml/, skips.notes.last)
      assert_empty adapter.discover(dir).to_a
    end
  end

  def test_a_tei_file_without_an_msdesc_is_not_a_record
    with_copy("827.xml", %r{<msDesc xml:id="manuscript-827">.*</msDesc>}m, "") do |dir|
      assert_equal 1, adapter.discovery_skips(dir).skipped_by_rule
      assert_empty adapter.discover(dir).to_a
    end
  end

  def test_manifest_is_attribution_per_the_in_file_grant
    assert_equal "attribution", adapter.manifest.license_class
    assert_match(/CC BY 3\.0/, adapter.manifest.license)
    assert_equal "srophe-msdesc", adapter.manifest.parser_family
  end

  # -- passages: the quotations ------------------------------------------------------

  def test_rubrics_cite_their_msitem_part_and_work
    rubric = passage(EXODUS, "p1a1.rubric")
    assert_equal "syc", rubric.language
    assert_equal "ܡܦܩܢܐ̇ ܣܦܪܐ ܕܬܪ̈ܝܼܢ ܕܐܘܪܝܬܐ", rubric.text, "the folio locus is dropped"
    assert_equal({ "kind" => "rubric", "item" => "p1a1", "part" => "Part1", "locus" => "3b",
                   "work" => "http://syriaca.org/work/2" }, rubric.annotations)
    assert_equal "final-rubric", passage(EXODUS, "p1a1.final-rubric").annotations["kind"]
  end

  def test_the_quotes_of_an_addition_cite_it_and_disambiguate
    first = passage(EXODUS, "p1addition1.quote")
    second = passage(EXODUS, "p1addition1.quote:b2")
    assert first.text.start_with?("ܫܘܒܚܐ ܠܬܠܝܬܝܘܬܐ̇")
    assert second.text.start_with?("ܨܠܘ ܥܠ ܡ̇ܢ")
    assert_equal "p1addition1", second.annotations["addition"]
    assert_equal "107b", second.annotations["locus"]
  end

  def test_a_quotation_keeps_the_cataloguers_sic_and_is_flagged
    quote = passage(EXODUS, "p1addition4.quote")
    assert_includes quote.text, "(sic)"
    assert quote.annotations["mixed_script"]
  end

  def test_greek_and_english_quotes_and_prose_glosses_are_not_taken
    document = parse(EXODUS)
    refute(document.any? { |p| p.text.include?("περιοδευτής") })
    refute(document.any? { |p| p.text.include?("Joshua the son of Nun is ended") })
    refute(document.any? { |p| p.text == "ܩܪܝܢܐ" }, "a <foreign> gloss in the prose is not a quotation")
    assert_equal 11, document.count
  end

  def test_the_east_syriac_tag_rides_the_script_annotation
    incipit = passage(GRAMMAR, "a1.rubric")
    assert_equal "syc", incipit.language
    assert_equal "east-syriac", incipit.annotations["script"]
    assert_equal "syr-Syrn", incipit.annotations["lang_tag"]
  end

  # Turkish in Syriac script (Turkish Garshuni) in Wright's catalogue
  # (1870–72) predates the 1928 alphabet law, so it is Ottoman Turkish in
  # Syriac script — the registry's ota~syrc, through the ota-Syrc tag.
  def test_turkish_in_syriac_script_is_ottoman_in_syriac_script
    document = parse(GRAMMAR)
    assert_nil document.metadata["skipped_units"]
    note = passage(GRAMMAR, "addition6.quote")
    assert_equal "ota-Syrc", note.language
    assert_equal "tr-Syrn", note.annotations["lang_tag"]
    assert_equal "east-syriac", note.annotations["script"]
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"),
                             overrides_path: File.join(Nabu::Config::PROJECT_ROOT, "config", "lect_overrides.yml"))
    resolution = lects.resolution("ota-Syrc", source: "bl-syriac-manuscripts")
    assert_equal %w[ota~syrc codemap], [resolution.id, resolution.basis]
  end

  def test_garshuni_is_stored_as_arabic_in_syriac_script
    document = parse_copy("827.xml", '<rubric xml:lang="syr">', '<rubric xml:lang="ar-Syrc">')
    assert_equal ["ara-Syrc"], document.map(&:language)
    assert_equal "syriac", document.first.annotations["script"]
  end

  def test_a_description_language_tag_on_syriac_text_reads_as_syc
    document = parse_copy("827.xml", '<rubric xml:lang="syr">', '<rubric xml:lang="en">')
    assert_equal ["syc"], document.map(&:language)
    assert_equal "en", document.first.annotations["lang_tag"]
  end

  def test_an_english_rendering_quoting_a_syriac_word_is_not_taken
    document = parse_copy("827.xml", '<rubric xml:lang="syr">ܢܘܗܪ̈ܐ',
                          '<rubric xml:lang="en">The illustrations of the Book of the Paradise, ܢܘܗܪ̈ܐ')
    assert_equal "none", document.metadata["text_layer"]
  end

  def test_a_record_quoting_nothing_is_a_catalogue_only_document
    document = parse_copy("827.xml", %r{<rubric xml:lang="syr">.*?</rubric>}m, "")
    assert_equal 0, document.count
    assert_equal "none", document.metadata["text_layer"]
    assert_equal "syc", document.language
  end

  # -- the document: dates, place, scripts, genres -------------------------------------

  def test_the_title_is_the_shelfmark_and_the_contents_note
    assert_equal 'London, BL, Add. 17175 — Part of an Abridgment of the, "Illustrations of the Book of ' \
                 'the Paradise."', parse(PARADISE).title
    title = parse(EXODUS).title
    assert title.start_with?("London, BL, Add. 12133 — The book of Exodus"), "a composite takes its parts' notes"
    refute_match(/does not have a summary/, title)
  end

  def test_origdate_is_the_envelope_over_every_part
    date = parse(EXODUS).metadata["date"]
    assert_equal [700, 800], date.values_at("not_before", "not_after")
    assert_includes date["raw"], "early 8th century"
  end

  def test_a_gregorian_date_wins_over_the_era_year_beside_it
    part1 = parse(SUPPLICATIONS).metadata["parts"].first
    assert_equal [1257, 1257], part1["date"].values_at("not_before", "not_after")
    assert_includes part1["date"]["raw"], "AG 1568"
    assert_equal "Gregorian; Seleucid", part1["date"]["calendars"]
  end

  def test_three_calendars_keep_the_gregorian_bounds
    date = parse(GOSPELS).metadata["date"]
    assert_equal [1222, 1223], date.values_at("not_before", "not_after")
    assert_includes date["raw"], "AH 619"
  end

  def test_a_seleucid_year_alone_converts
    gregorian = '<origDate calendar="Gregorian" notBefore="1222" notAfter="1223">AD 1222—3</origDate>'
    hijri = %r{<origDate calendar="Hijri-qamari"[^>]*>AH 619</origDate>}
    document = parse_copy("1110.xml", gregorian, "", also: [hijri, ""])
    assert_equal [1222, 1223], document.metadata["date"].values_at("not_before", "not_after"), "AG 1534"
  end

  def test_a_hijri_year_alone_converts
    gregorian = '<origDate calendar="Gregorian" notBefore="1222" notAfter="1223">AD 1222—3</origDate>'
    seleucid = %r{<origDate calendar="Seleucid"[^>]*>AG 1534</origDate>}
    document = parse_copy("1110.xml", gregorian, "", also: [seleucid, ""])
    assert_equal [1222, 1223], document.metadata["date"].values_at("not_before", "not_after"), "AH 619"
  end

  def test_origplace_is_the_place_with_its_syriaca_uri
    metadata = parse(SUPPLICATIONS).metadata
    assert_equal({ "ancient" => "Convent of S. Mary Deipara", "ref" => "http://syriaca.org/place/360" },
                 metadata["place"])
    assert_equal [%w[syriaca 360]], Nabu::PlaceRefs.ids(metadata["place"]["ref"])
    assert_equal "Part1", metadata["orig_places"].first["part"]
  end

  def test_the_repository_is_metadata_never_the_origin
    metadata = parse(PARADISE).metadata
    assert_nil metadata["place"]
    assert_equal({ "name" => "British Library", "settlement" => "London", "country" => "United Kingdom",
                   "collection" => "Oriental Manuscripts" }, metadata["repository"])
    assert_equal({ "value" => "British Library" }, metadata.dig("facets", "repository"))
  end

  def test_the_main_hands_script_rides_metadata_and_the_facet_by_name
    assert_equal ["Estrangela"], parse(EXODUS).metadata["scripts"]
    assert_equal ["East Syriac"], parse(GRAMMAR).metadata.dig("facets", "script", "values")
    hands = parse(SUPPLICATIONS).metadata["hands"]
    assert_includes hands, { "id" => "p1handNote2", "scope" => "minor", "script" => "hy" }
  end

  def test_the_wright_taxonomy_keywords_are_the_genres_without_the_part_refs
    assert_equal ["Hymns", "Sacerdotals", "Choral Books"], parse(SUPPLICATIONS).metadata["genres"]
    assert_equal ["Collected Lives"], parse(PARADISE).metadata.dig("facets", "genre", "values")
  end

  def test_contents_carry_the_syriaca_work_and_person_uris
    metadata = parse(SUPPLICATIONS).metadata
    item = metadata["contents"].find { |i| i["item"] == "p2a2" } || flunk("no p2a2")
    assert_equal "http://syriaca.org/person/113", item["authors"].first["ref"]
    assert(metadata["authors"].any? { |a| a["ref"] == "http://syriaca.org/person/51" })
    assert_includes parse(EXODUS).metadata["works"], "http://syriaca.org/work/141"
  end

  def test_the_wright_entry_rides_the_record_and_each_part
    assert_equal({ "roman" => "DCCCCXXXII", "number" => "932", "volume" => "3", "page" => "1080" },
                 parse(PARADISE).metadata["wright_entry"])
    parts = parse(EXODUS).metadata["parts"]
    assert_equal(%w[IX LI], parts.map { |p| p.dig("wright_entry", "roman") })
    assert_equal "https://bl.syriac.uk/ms/2", parts.first["uri"]
  end

  # -- store: idempotent load -------------------------------------------------------------

  def test_loads_idempotently_into_the_store
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "bl-syriac-manuscripts", name: "Digital Wright",
                                        adapter_class: "Nabu::Adapters::BlSyriacManuscripts",
                                        license_class: "attribution")
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: workdir)
    assert_equal 5, first.added
    assert_equal 0, first.errored
    passages = db[:passages].count
    second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: workdir)
    assert_equal 5, second.skipped
    assert_equal passages, db[:passages].count
    assert_equal [1], db[:passages].distinct.select_map(:revision)
  ensure
    db&.disconnect
  end

  # -- fetch (local git only, no network) ------------------------------------------------

  def test_fetch_clones_only_the_data_directory
    Dir.mktmpdir("nabu-bl-syr-fetch") do |root|
      upstream = File.join(root, "upstream")
      FileUtils.mkdir_p(File.join(upstream, "data", "tei"))
      FileUtils.cp(File.join(workdir, "data", "tei", "827.xml"), File.join(upstream, "data", "tei"))
      FileUtils.mkdir_p(File.join(upstream, "modules"))
      File.write(File.join(upstream, "modules", "app.xql"), "xquery version '3.1';")
      Nabu::Shell.run("git", "init", "-q", upstream)
      Nabu::Shell.run("git", "-C", upstream, "add", ".")
      Nabu::Shell.run("git", "-C", upstream, "-c", "user.email=test@test", "-c", "user.name=test",
                      "commit", "-q", "-m", "seed")
      work = File.join(root, "canonical")
      fetcher = adapter
      fetcher.define_singleton_method(:repo_url) { upstream }
      report = fetcher.fetch(work)

      assert_match(/\A[0-9a-f]{40}\z/, report.sha)
      assert File.file?(File.join(work, "data", "tei", "827.xml"))
      refute File.exist?(File.join(work, "modules", "app.xql")), "outside the cone"
      assert_equal [PARADISE], fetcher.discover(work).map(&:id)
    end
  end

  private

  def parse(urn)
    ref = adapter.discover(workdir).find { |r| r.id == urn } || flunk("no ref #{urn}")
    adapter.parse(ref)
  end

  def passage(urn, citation)
    parse(urn).find { |p| p.urn == "#{urn}:#{citation}" } || flunk("no passage #{citation}")
  end

  # A copy of one real record with substitutions, in a fresh workdir.
  def with_copy(name, from, to, also: nil)
    Dir.mktmpdir("nabu-bl-syr") do |dir|
      body = File.read(File.join(workdir, "data", "tei", name))
      [[from, to], also].compact.each do |pattern, replacement|
        refute_equal body, body.sub(pattern, replacement), "the substitution #{pattern.inspect} must apply"
        body = body.sub(pattern, replacement)
      end
      FileUtils.mkdir_p(File.join(dir, "data", "tei"))
      File.write(File.join(dir, "data", "tei", name), body)
      yield dir
    end
  end

  def parse_copy(name, from, to, also: nil)
    with_copy(name, from, to, also: also) do |dir|
      fresh = Nabu::Adapters::BlSyriacManuscripts.new
      return fresh.parse(fresh.discover(dir).first)
    end
  end
end
