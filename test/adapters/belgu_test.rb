# frozen_string_literal: true

require "test_helper"
require "digest"
require "fileutils"
require "tmpdir"

# Belgü (belgu.org) — the Old Turkic runic inscriptions catalogue, read from
# the author's pinned GitHub release of the rendered site. The editions'
# terms are not open (bitig.kz ©, Uppsala CC BY-NC-SA, the catalogue and
# VATEC without a licence), so the fixture bytes live in the gitignored
# local/fixtures/belgu/ and every data-bearing case SKIPs when they are
# absent on a public clone.
#
# Fixture ground truth (retrieved 2026-12-11, local/fixtures/belgu/README.md):
# canonical/ mirrors the release tree — three accepted find pages (tb-488
# Uyuk-Arzhan, every source but VATEC; tb-547 El-Bazhy, the ◇ line and the
# unencoded signs; tb-170 the Irk Bitig with VATEC), trimmed at element
# boundaries; two rejected find pages (tb-16, no reading; tb-2, Brahmi
# readings only); one specimen of every other grain; idx/finds.json cut to
# the five finds.
class BelguTest < Minitest::Test
  include StoreTestDB
  include AdapterConformance

  SLUG = "belgu"
  ADAPTER = Nabu::Adapters::Belgu
  ROOT = Nabu::TestSupport.local_fixtures(SLUG)
  FIXTURES = File.join(ROOT, "canonical")
  URN = "urn:nabu:belgu:"
  ACCEPTED = %w[tb-170 tb-488 tb-547].freeze

  def conformance_adapter = ADAPTER.new
  def conformance_expected_source_id = SLUG

  def conformance_workdir
    require_fixtures!
    FIXTURES
  end

  def document(find)
    ref = ADAPTER.new.discover(conformance_workdir).find { |r| r.id == "#{URN}#{find}" }
    refute_nil ref, "no ref for #{find}"
    ADAPTER.new.parse(ref)
  end

  def passage(doc, suffix)
    doc.find { |p| p.urn == "#{doc.urn}:#{suffix}" } || flunk("no passage #{suffix} in #{doc.urn}")
  end

  # --- manifest + declarations (run everywhere, no bytes) ----------------------

  def test_manifest_is_nc_and_credits_belgu_and_its_editions
    manifest = ADAPTER.manifest
    assert_equal SLUG, manifest.id
    assert_equal "nc", manifest.license_class
    assert_match(/stay under their sources' terms/, manifest.license)
    assert_match(/CC BY-NC-SA 4\.0/, manifest.license)
    assert_match(/translations are not taken/, manifest.license)
    assert_includes manifest.credit, "belgu.org"
    assert_includes manifest.credit, "Türk Bitig Yazıtları Kataloğu"
    assert_equal "belgu-html", manifest.parser_family
  end

  def test_the_release_is_pinned_and_its_state_file_declared
    assert_includes ADAPTER::RELEASE_URL, "/releases/download/snapshot-2026-12-08/"
    assert_match(/\A\h{64}\z/, ADAPTER::RELEASE_SHA256)
    assert_equal [Nabu::ZipFetch::STATE_FILE], ADAPTER.materialized_paths
    assert_equal :http_zip, ADAPTER.remote_probe_strategy
    assert_equal [ADAPTER::RELEASE_URL], ADAPTER.http_probe_targets.map(&:zip_url)
  end

  def test_the_date_rule_reads_centuries_years_and_a_closing_year_span
    assert_equal({ "not_before" => 701, "not_after" => 900, "raw" => "8th–9th c." }, ADAPTER.date_claim("8th–9th c."))
    assert_equal({ "not_before" => 801, "not_after" => 900, "raw" => "9th c." }, ADAPTER.date_claim("9th c."))
    assert_equal({ "not_before" => 692, "not_after" => 693, "raw" => "692–693 CE" }, ADAPTER.date_claim("692–693 CE"))
    assert_equal({ "not_before" => 732, "not_after" => 732, "raw" => "732 CE" }, ADAPTER.date_claim("732 CE"))
    assert_equal 744, ADAPTER.date_claim("early and middle periods of the Uyghur Khaganate (744–840)")["not_before"]
    assert_equal({ "raw" => "Late Avar period" }, ADAPTER.date_claim("Late Avar period"), "prose rides raw only")
    assert_nil ADAPTER.date_claim("")
  end

  def test_an_editions_record_is_picked_by_source_and_catalogue_entry
    records = ["turkicacademy:katalog:iii-cilt-ii-bolum:TB-548:0:1", "bitig:oid60:1",
               "turkicacademy:katalog:iii-cilt-ii-bolum:TB-547::4"]
    assert_equal "bitig:oid60:1", ADAPTER.record_for("b", "Baz05", records)
    assert_equal records[2], ADAPTER.record_for("t1", "TBYK III/2 547", records)
    assert_equal records[0], ADAPTER.record_for("t2", "TBYK III/2 548", records)
    assert_nil ADAPTER.record_for("t3", "Vov", records), "two catalogue entries and no number: no guess"
    assert_nil ADAPTER.record_for("u1", "Kár23", records)
  end

  def test_the_source_is_registered_live
    entry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))[SLUG]
    refute_nil entry
    assert_equal ADAPTER, entry.adapter_class
    assert entry.wired, "live since the verified first sync of 2026-12-11"
  end

  # --- discover ------------------------------------------------------------------

  def test_discover_yields_the_find_pages_with_a_reading
    refs = ADAPTER.new.discover(conformance_workdir).to_a
    assert_equal ACCEPTED.map { |find| "#{URN}#{find}" }, refs.map(&:id)
    assert_equal({ "find" => "tb-488" }, refs[1].metadata)
  end

  def test_every_rejected_grain_is_skipped_by_rule_and_counted
    skips = ADAPTER.new.discovery_skips(conformance_workdir)
    assert_equal 0, skips.unrecognized, skips.notes.join("\n")
    # 2 find pages + the redirect stubs (2) + the tr twin + en/about + index.html/README.txt (2) + derived,
    # assets, img, files (1 each)
    assert_equal 12, skips.skipped_by_rule
    assert(skips.notes.any? { |n| n.start_with?("find page with no reading") && n.include?("tb-16") })
    assert(skips.notes.any? { |n| n.include?("another script") && n.include?("tb-2") })
    assert(skips.notes.any? { |n| n.start_with?("redirect stub") && n.include?("2 files") })
    assert(skips.notes.any? { |n| n.start_with?("the site in another interface language") })
    assert(skips.notes.any? { |n| n.start_with?("modern literature PDF") })
  end

  def test_a_stray_file_is_unrecognized_loudly
    staged do |dir|
      File.write(File.join(dir, "stray.dat"), "x")
      skips = ADAPTER.new.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
      assert_includes skips.notes, "unrecognized: stray.dat"
    end
  end

  # --- parse ---------------------------------------------------------------------

  def test_a_find_reads_edition_by_edition_runic_with_its_transcription
    uyuk = document("tb-488")
    assert_equal "Uyk-Arjan (E-2)", uyuk.title
    assert_equal "otk", uyuk.language
    assert_equal 15, uyuk.size, "bitig.kz 5 + Uppsala 5 + the catalogue 5"
    assert_equal %w[b.3 b.4 b.5 b.6 b.8 u1.1 u1.2 u1.5 u1.6 u1.7 t1.1 t1.4 t1.5 t1.6 t1.7],
                 uyuk.map { |p| p.urn.delete_prefix("#{uyuk.urn}:") }, "the page's edition order, row by row"
    karoly = passage(uyuk, "u1.7")
    assert_equal "𐰼𐱃𐰃𐰢:𐰴𐱁𐰴𐱈:𐰋𐰤", karoly.text
    assert_equal({ "edition" => "Károly 2023", "siglum" => "Kár23", "line" => "5",
                   "record" => "runiform:Uyuk_Arzhan:5:runiform", "section" => "Uyk-Arjan (е-2)",
                   "script" => "Orkh", "transcription" => "är atïm ...[1] bän", "runic_confidence" => "low" },
                 karoly.annotations)
  end

  def test_a_line_without_runic_reads_its_transcription
    catalogue = passage(document("tb-488"), "t1.1")
    assert_equal "Ešim, urïm azïšdïm", catalogue.text
    assert_equal ["Latn", "transcription", "TBYK III/1 2026"],
                 catalogue.annotations.values_at("script", "text_layer", "edition")
    refute catalogue.annotations.key?("transcription")
  end

  def test_the_diamond_line_keeps_its_font_keys_and_reads_its_transcription
    elbazhy = document("tb-547")
    diamond = passage(elbazhy, "b.58")
    assert_equal "..tašïq : benkü : men : etči berdi", diamond.text
    assert_equal "kYT : uKyb : nim : Cta : idrb", diamond.annotations["runic_legacy_keys"]
    assert_equal "Latn", diamond.annotations["script"]
    unencoded = passage(elbazhy, "t1.1")
    assert_includes unencoded.text, "⬚"
    assert_equal ["k"], unencoded.annotations["unencoded_signs"]
    assert_equal [1, 2], passage(elbazhy, "t1.4").annotations.values_at("signs_medium_confidence",
                                                                        "signs_low_confidence")
    assert_equal "turkicacademy:katalog:iii-cilt-ii-bolum:TB-548:0:1", passage(elbazhy, "t2.4").annotations["record"]
  end

  def test_vatec_lines_read_their_transcription
    irk = document("tb-170")
    assert_equal 10, irk.size, "bitig.kz 3 + the catalogue 3 + VATEC 4"
    vatec = passage(irk, "v1.69")
    assert_equal "tänsi .. män", vatec.text
    assert_equal ["VATEC 1999–2003", "vatec:Irk Bitig:Irk 01: 06(r):02", "Irk 01"],
                 vatec.annotations.values_at("edition", "record", "section")
  end

  def test_no_translation_reaches_a_passage
    ACCEPTED.each do |find|
      document(find).each do |p|
        refute(p.annotations.keys.any? { |k| k.include?("translation") }, p.urn)
        refute_match(/Cow year|My comrade|Er adım/, p.text)
      end
    end
  end

  def test_metadata_carries_the_axes_and_every_editions_credit
    meta = document("tb-488").metadata
    assert_equal({ "not_before" => 701, "not_after" => 900, "raw" => "8th–9th c." }, meta["date"])
    assert_equal({ "ancient" => "Arzhan / Köktön, Uyuk valley", "geo" => "52.08, 93.65", "coord_level" => "site",
                   "region" => "Yenisei" }, meta["place"])
    assert_equal({ "region" => { "value" => "Yenisei" } }, meta["facets"])
    assert_equal(["Baz05", "Kár23", "TBYK III/1"], meta["editions"].map { |e| e["siglum"] })
    assert_match(/Uppsala/, meta["editions"][1]["credit"])
    assert_equal(%w[BITIG UPPSALA TA REG], meta["source_records"].filter_map { |r| r["source"] })
    assert_equal "https://belgu.org/en/f/tb-488/", meta["page"]
    assert_equal "Taş anıt, geyik taşı", meta["material"]
    assert_equal [{ "catalogue" => "Uppsala", "id" => "Uyuk Arzhan" }], meta["cross_references"]
    district = document("tb-547").metadata["place"]
    assert_equal "district", district["coord_level"]
    refute district.key?("geo"), "a district centre mints no point"
    refute document("tb-170").metadata.key?("date"), "the Irk Bitig page states no date"
  end

  # --- search ----------------------------------------------------------------------

  # A runic line's transcription rides in its annotations, out of the main
  # index's reach; the declared "transcription" layer (Nabu::AnnotationKeys)
  # puts it in the annotations lane, so `search --annotations` finds the
  # runic passage by the Latin a reader types. Loaded through the real
  # Loader, the lane derived by the targeted builder, queried through the
  # search's own read side.
  def test_a_runic_lines_transcription_is_found_by_annotation_search
    require_fixtures!
    catalog = store_test_db
    fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    source = Nabu::Store::Source.create(slug: SLUG, name: SLUG, adapter_class: ADAPTER.name, license_class: "nc")
    Nabu::Store::Loader.new(db: catalog, source: source).load_from(ADAPTER.new, workdir: FIXTURES, full: true)
    Nabu::Store::AnnotationIndex.build_source!(catalog: catalog, fulltext: fulltext, slug: SLUG)
    hits = Nabu::Query::AnnotationSearch.new(catalog: catalog, fulltext: fulltext).run("atïm bän")
    assert_equal ["#{URN}tb-488:u1.7"], hits.map(&:urn)
    assert_equal "transcription", hits.first.layer
    assert_equal "𐰼𐱃𐰃𐰢:𐰴𐱁𐰴𐱈:𐰋𐰤", hits.first.text
  ensure
    fulltext&.disconnect
  end

  # --- fetch ---------------------------------------------------------------------

  def test_fetch_unpacks_the_pinned_release_into_the_workdir
    body = release_zip
    stub_request(:get, ADAPTER::RELEASE_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |dir|
      report = ADAPTER.new(release_sha256: Digest::SHA256.hexdigest(body)).fetch(dir)
      assert_equal Digest::SHA256.hexdigest(body), report.sha
      assert File.file?(File.join(dir, "en", "f", "tb-488", "index.html")), "the top folder maps onto the workdir"
      assert File.file?(File.join(dir, Nabu::ZipFetch::STATE_FILE))
      assert_equal ACCEPTED.map { |find| "#{URN}#{find}" }, ADAPTER.new.discover(dir).map(&:id)
    end
  end

  def test_fetch_refuses_a_release_that_misses_the_pin
    stub_request(:get, ADAPTER::RELEASE_URL).to_return(status: 200, body: release_zip)
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { ADAPTER.new(release_sha256: "0" * 64).fetch(dir) }
      assert_match(/misses its sha256 pin/, error.message)
      assert_empty Dir.glob(File.join(dir, "en", "**", "*")), "the tree is untouched"
    end
  end

  def test_fetch_wraps_http_failure_in_fetch_error
    stub_request(:get, ADAPTER::RELEASE_URL).to_return(status: 500)
    Dir.mktmpdir do |dir|
      assert_raises(Nabu::FetchError) { ADAPTER.new.fetch(dir) }
    end
  end

  private

  def require_fixtures!
    return if Nabu::TestSupport.local_fixtures?(SLUG)

    skip "#{SLUG} local fixtures absent (the editions' terms are not open — bytes live in local/fixtures/, " \
         "never in git)"
  end

  # A scratch copy of the canonical fixture tree.
  def staged
    require_fixtures!
    Dir.mktmpdir("belgu-test") do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "."), dir)
      yield dir
    end
  end

  # The fixture tree zipped under the release's single top folder.
  def release_zip
    require_fixtures!
    Dir.mktmpdir("belgu-zip") do |dir|
      top = File.join(dir, "belgu-offline-2026-12-08")
      FileUtils.cp_r(FIXTURES, top)
      Nabu::Shell.run("zip", "-q", "-r", File.join(dir, "release.zip"), "belgu-offline-2026-12-08", chdir: dir)
      File.binread(File.join(dir, "release.zip"))
    end
  end
end
