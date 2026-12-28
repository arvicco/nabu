# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"

# The Tosefta in the Digital Mishnah Project's repository (tosefta/ in the
# digital-mishnah clone): one document per witness per tractate, one
# passage per halakhah cited <chapter>.<halakhah>, the Lieberman work it
# lines up with, every other file of tosefta/ skipped by rule. The files
# state no licence, so the fixtures are restricted
# (local/fixtures/digital-mishnah-tosefta/, trimmed real files in
# upstream's own layout; README there) and the tests that read them skip
# when it is absent. No network: the fetch reads a local git repo.
class DigitalMishnahToseftaTest < Minitest::Test
  include AdapterConformance

  SLUG = "digital-mishnah-tosefta"
  ADAPTER = Nabu::Adapters::DigitalMishnahTosefta
  CLONE = Nabu::TestSupport.local_fixtures(SLUG)
  URN = "urn:nabu:digital-mishnah-tosefta:S00040:"

  def conformance_adapter = adapter

  def conformance_workdir
    require_fixtures!
    File.join(CLONE, "work")
  end

  def conformance_expected_source_id = SLUG

  def adapter = ADAPTER.new(clone_dir: CLONE)

  def document(tail)
    ref = adapter.discover(conformance_workdir).find { |r| r.id == "#{URN}#{tail}" }
    refute_nil ref, "no ref for #{tail}"
    adapter.parse(ref)
  end

  def passage(document, citation)
    document.find { |p| p.urn == "#{document.urn}:#{citation}" } or flunk("no #{citation} in #{document.urn}")
  end

  # --- manifest and registry ----------------------------------------------------

  def test_manifest_holds_the_unlicensed_files_for_private_research
    manifest = ADAPTER.manifest
    assert_equal SLUG, manifest.id
    assert_equal "research_private", manifest.license_class
    assert_includes manifest.license, "state no licence"
    assert_equal "https://github.com/umd-mith/mishnah-data", manifest.upstream_url
    assert_equal "digital-mishnah-tei", manifest.parser_family
    assert_equal ["digital-mishnah.pin.json"], ADAPTER.materialized_paths
    assert_empty ADAPTER.upstream_repo_urls, "the clone's liveness is digital-mishnah's probe"
  end

  def test_registry_resolves_the_source_reading_the_mishnah_clone
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry[SLUG]
    refute_nil entry
    assert_equal ADAPTER, entry.adapter_class
    assert_equal ["digital-mishnah"], entry.requires
  end

  def test_the_tractate_table_is_the_toseftas_own_numbering
    assert_equal 61, ADAPTER::TRACTATES.size
    assert_equal "Terumot", ADAPTER::TRACTATES.fetch([1, 4]).title, "Terumot precedes Sheviit and Kilayim"
    assert_equal "Kelim Bava Batra", ADAPTER::TRACTATES.fetch([6, 3]).title
    assert_equal "pesahim", ADAPTER::TRACTATES.fetch([2, 3]).slug, "Pisha under the Mishnah source's slug"
    assert_equal 61, ADAPTER::TRACTATES.values.map(&:slug).uniq.size
    works = ADAPTER::TRACTATES.values.filter_map(&:work)
    assert_equal 33, works.size, "Lieberman's edition runs Zeraim through Bava Batra"
    assert_equal "tosefta-taanit-lieberman", ADAPTER::TRACTATES.fetch([2, 9]).work
    assert_nil ADAPTER::TRACTATES.fetch([4, 4]).work, "Sanhedrin: past Lieberman, no join on a guess"
  end

  # --- discover -------------------------------------------------------------------

  def test_discover_mints_one_ref_per_witness_and_tractate
    ids = adapter.discover(conformance_workdir).map(&:id)
    assert_equal %W[#{URN}bava-batra #{URN}berakhot #{URN}qiddushin #{URN}sanhedrin #{URN}shabbat], ids
  end

  def test_the_reference_text_and_the_splits_skip_by_rule
    skips = adapter.discovery_skips(conformance_workdir)
    assert_equal 0, skips.unrecognized
    %w[ref-t.xml ref-t-old.xml ref-t-temp.xml ref-t-working.xml].each do |name|
      assert(skips.notes.any? { |n| n.start_with?("tosefta/#{name}: the project's reference text") }, name)
    end
    assert(skips.notes.any? { |n| n.start_with?("tosefta/S00040/: 1 file — per-tractate splits of the witness") })
    assert(skips.notes.any? { |n| n.start_with?("tosefta/ref-t/: 1 file — the reference text split") })
    assert_equal 6, skips.skipped_by_rule
  end

  def test_a_stray_file_in_tosefta_is_unrecognized_loudly
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "tosefta", "derivative"))
      File.write(File.join(dir, "tosefta", "derivative", "x.xml"), "<x/>")
      File.write(File.join(dir, "tosefta", "notes.txt"), "x")
      skips = ADAPTER.new(clone_dir: dir).discovery_skips(dir)
      assert_equal 2, skips.unrecognized
    end
  end

  def test_an_absent_clone_yields_nothing
    Dir.mktmpdir do |dir|
      absent = ADAPTER.new(clone_dir: File.join(dir, "absent"))
      assert_empty absent.discover(dir).to_a
      assert_equal 0, absent.discovery_skips(dir).skipped_by_rule
    end
  end

  # --- documents, passages, the reading ------------------------------------------------

  def test_a_tractate_is_cited_by_chapter_and_halakhah
    berakhot = document("berakhot")
    assert_equal %W[#{URN}berakhot:1.1 #{URN}berakhot:1.9 #{URN}berakhot:6.2], berakhot.map(&:urn)
    assert_equal "hbo", berakhot.language
    assert_equal "Tosefta Berakhot — Text of Tosefta from the Vienna MS (S00040)", berakhot.title
    assert_equal %W[#{URN}qiddushin:1.14 #{URN}qiddushin:1.14b], document("qiddushin").map(&:urn)
  end

  def test_each_w_is_one_word_and_doubtful_letters_stay_verbatim
    text = passage(document("berakhot"), "1.1").text
    assert text.start_with?("מאמתי קורין את שמע בערבין משעה שבני אדן נכנסין לוכל פיתן"), text
    assert_includes text, "זכ לוכל ?ב?תרומתן וסימן", "upstream's ?…? marks kept"
    assert_includes text, "אחת עד שלא עלה עמוד השחר", "the second hand's addition reads through"
  end

  def test_the_second_hands_deletions_read_in_double_brackets
    assert_includes passage(document("berakhot"), "1.9").text, "חוץ מברכה ⟦?לש?מע⟧ הסמוכה לשמע"
    # the anchor's id does not match its spanTo ("#wit.tt5588" → "S00040.tt5588"): closed by position
    assert_includes passage(document("shabbat"), "3.9").text, "המערה ממיח⟦ל⟧ם למיחם"
    # spanTo "#S00400.tt22065" → anchor "wit.tt22065"
    assert_includes passage(document("qiddushin"), "1.14").text, "⟦בחטט⟧ בחטא"
  end

  def test_a_deletion_over_damage_with_no_legible_letters_leaves_no_brackets
    text = passage(document("berakhot"), "6.2").text
    assert_includes text, "כמה מ יני חתיכות"
    refute_match(/⟦\s*⟧/, text)
  end

  def test_a_damage_gap_reads_as_the_lacuna_marker
    assert passage(document("bava-batra"), "4.2").text.start_with?("[…] את פרומביא")
  end

  def test_the_document_names_its_tractate_and_the_lieberman_work
    meta = document("berakhot").metadata
    assert_equal "S00040", meta["siglum"]
    assert_equal "Tosefta", meta["genre"]
    assert_equal "Berakhot", meta["tractate"]
    assert_equal "1.1", meta["dm_ref"]
    assert_equal "tosefta-berakhot-lieberman", meta["tosefta_work"]
    assert_equal({ "value" => "seder-zeraim", "raw" => "Zeraim" }, meta.dig("facets", "seder"))
    assert_equal "tosefta-bava-batra-lieberman", document("bava-batra").metadata["tosefta_work"]
    sanhedrin = document("sanhedrin").metadata
    assert_nil sanhedrin["tosefta_work"]
    assert_equal "4.4", sanhedrin["dm_ref"]
    assert_equal "tosefta-sanhedrin", sanhedrin["tosefta_witness_of"],
                 "past Lieberman the witness names Sefaria's Tosefta tractate as the work it witnesses"
    assert_nil meta["tosefta_witness_of"], "a tractate sharing Lieberman's numbering names the work itself"
  end

  # The 28 tractates past Bava Batra each name the tractate of Sefaria's
  # Tosefta (its Vilna-based edition, the segment the held urns carry) as
  # the work they witness — a witness joins the work without claiming its
  # numbering.
  def test_every_tractate_past_lieberman_names_the_tractate_it_witnesses
    past = ADAPTER::TRACTATES.values.reject(&:work)
    assert_equal 28, past.size
    assert(past.all? { |tractate| tractate.witness_of.to_s.match?(/\Atosefta-[a-z-]+\z/) })
    assert_equal 28, past.map(&:witness_of).uniq.size
    { "hullin" => "tosefta-chullin", "kelim-bava-qamma" => "tosefta-kelim-kamma", "ohalot" => "tosefta-oholot",
      "toharot" => "tosefta-tahorot", "uqtsin" => "tosefta-oktzin" }.each do |slug, segment|
      assert_equal segment, past.find { |tractate| tractate.slug == slug }.witness_of, slug
    end
    assert(ADAPTER::TRACTATES.values.select(&:work).none?(&:witness_of))
  end

  def test_every_document_is_held_research_private_with_the_note
    %w[berakhot sanhedrin].each do |tail|
      doc = document(tail)
      assert_nil doc.license_override, "research_private is the source class"
      assert_equal "no licence statement in the file", doc.metadata["licence_note"]
      assert_nil doc.metadata["licence"]
      assert_nil doc.metadata["date"], "the file carries no date"
    end
  end

  # --- fetch (offline: the digital-mishnah clone, a local git repo) -----------------

  def test_fetch_records_the_clones_head_in_the_pin_file
    require_fixtures!
    Dir.mktmpdir do |root|
      clone = File.join(root, "digital-mishnah")
      FileUtils.mkdir_p(clone)
      FileUtils.cp_r(File.join(CLONE, "tosefta"), clone)
      git(clone, "init", "-q")
      git(clone, "add", ".")
      git(clone, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "seed")
      workdir = File.join(root, SLUG)
      report = ADAPTER.new.fetch(workdir)
      sha = git(clone, "rev-parse", "HEAD")
      assert_equal sha, report.sha
      assert_equal({ "source" => "digital-mishnah", "sha" => sha },
                   JSON.parse(File.read(File.join(workdir, "digital-mishnah.pin.json"))))
      assert_equal 5, ADAPTER.new.discover(workdir).count, "no-arg construction reads the clone beside"
    end
  end

  def test_fetch_without_the_clone_names_the_source_to_sync_first
    Dir.mktmpdir do |root|
      error = assert_raises(Nabu::FetchError) { ADAPTER.new.fetch(File.join(root, SLUG)) }
      assert_includes error.message, "sync digital-mishnah first"
    end
  end

  private

  def require_fixtures!
    return if Nabu::TestSupport.local_fixtures?(SLUG)

    skip "#{SLUG} local fixtures absent (the Tosefta files state no licence — bytes live in local/fixtures/, " \
         "never in git)"
  end

  def git(dir, *)
    Nabu::Shell.run("git", "-C", dir, *).strip
  end
end
