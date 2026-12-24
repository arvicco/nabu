# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# GiellaltDicts adapter tests: the GiellaLT dictionary repositories of the
# small Finnic languages (Livonian, Votic, Veps, Livvi), one dictionary
# shelf per repository. The fixture tree mirrors canonical/giellalt-dicts/
# (one directory per repository) with trimmed real files — see
# test/fixtures/giellalt-dicts/README.md.
#
# The dictionary shape cannot take the passage conformance suite
# (architecture §11), so its checks are mirrored here: manifest, round
# trip, (dictionary, entry_id) uniqueness and stability, NFC.
class GiellaltDictsTest < Minitest::Test
  FIXTURES = Nabu::TestSupport.fixtures("giellalt-dicts")

  def adapter = Nabu::Adapters::GiellaltDicts.new

  def documents
    adapter.discover(FIXTURES).map { |ref| adapter.parse(ref) }
  end

  def entry(slug, id)
    documents.select { |d| d.slug == slug }.flat_map(&:entries).find { |e| e.entry_id == id } ||
      flunk("no entry #{id} in #{slug}")
  end

  # --- manifest / capabilities ----------------------------------------------

  def test_manifest_records_the_cc_by_grant
    manifest = Nabu::Adapters::GiellaltDicts.manifest
    assert_equal "giellalt-dicts", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(/CC BY 4\.0/, manifest.license)
    assert_equal "giellalt-dict", manifest.parser_family
    assert_match(/GiellaLT/, manifest.credit)
  end

  def test_content_kind_routes_to_the_dictionary_loader
    assert_equal :dictionary, Nabu::Adapters::GiellaltDicts.content_kind
  end

  # --- discover --------------------------------------------------------------

  # The pairs of the Permic, Mordvin and Mari languages and of the Saami
  # languages (added 2026-12-24): each repository's LICENSE is the CC BY 4.0
  # legal code and its README states the CC BY 4.0 licence (read 2026-12-24).
  EASTERN_AND_SAAMI = %w[
    kpv-rus rus-kpv kpv-koi kpv-udm udm-fin fin-udm est-udm hun-udm udm-hun myv-deu deu-myv eng-myv
    est-myv mdf-rus rus-mdf rus-myv mdf-eng mdf-myv myv-mdf mhr-rus mrj-rus mhr-mrj mrj-mhr
    sme-nob nob-sme fin-sme fin-smn sma-fin sma-mul sma-sme sma-swe sme-eng sme-fin sme-sma sme-smj
    sme-smn smj-sme smn-fin smn-sme sms-mul swe-sma nob-sma nob-smj nob-sms sjd-sjt
  ].freeze

  # Left out: no licence stated (GitHub NOASSERTION, no LICENSE file), or no
  # dictionary file in src/ (only a README and LICENSE).
  LEFT_OUT = %w[
    fin-sms sjd-rus sjd-mul sje-mul koi-kpv udm-kpv myv-eng myv-est
    sme-spa smj-nob smj-nob-x-habmer sme-fin-x-vest fin-sme-x-vest
  ].freeze

  def test_discover_takes_src_and_inc_xml_of_every_listed_repository
    ids = adapter.discover(FIXTURES).map(&:id)
    assert_equal %w[
      giellalt-lav-liv:particles_lavliv giellalt-fin-liv:N_finliv giellalt-vot-rus:Num_votrus
      giellalt-rus-vot:CC_rusvot giellalt-rus-vep:V_rusvep giellalt-olo-rus:Num_olorus
      giellalt-rus-olo:misc_incoming_rusolo giellalt-rus-olo:A_rusolo
    ], ids.first(8)
    assert_equal ids.uniq, ids
    assert(adapter.discover(FIXTURES).all? { |ref| ref.source_id == "giellalt-dicts" })
  end

  def test_rejected_grains_are_not_discovered
    # The schema (dtd/) and the README are fetched for the record and never
    # parsed: the fixture pins one of each beside the accepted files.
    assert File.file?(File.join(FIXTURES, "dict-lav-liv", "dtd", "lavliv.dtd"))
    assert File.file?(File.join(FIXTURES, "dict-lav-liv", "README.md"))
    paths = adapter.discover(FIXTURES).map(&:path)
    refute(paths.any? { |p| p.end_with?(".dtd", ".md") })
  end

  def test_the_eastern_and_saami_repositories_are_listed_one_shelf_each
    repos = Nabu::Adapters::GiellaltDicts::REPOS
    EASTERN_AND_SAAMI.each do |pair|
      spec = repos.fetch("dict-#{pair}")
      from, to = pair.split("-", 2)
      assert_equal "giellalt-#{pair}", spec.slug
      assert_equal from, spec.language, "#{pair}: the shelf keeps upstream's direction"
      assert_equal to, spec.equivalents_language
      assert_equal :native, spec.mode
    end
    LEFT_OUT.each { |pair| refute repos.key?("dict-#{pair}"), pair }
    assert_equal 7 + EASTERN_AND_SAAMI.size, repos.size
  end

  def test_every_new_repository_yields_its_src_fixture_and_nothing_else
    by_repo = adapter.discover(FIXTURES).group_by { |ref| ref.metadata.fetch("repo") }
    EASTERN_AND_SAAMI.each do |pair|
      refs = by_repo.fetch("dict-#{pair}") { flunk "no fixture document for dict-#{pair}" }
      assert(refs.all? { |ref| File.basename(File.dirname(ref.path)) == "src" }, pair)
    end
  end

  def test_the_new_repositories_leave_inc_and_the_meta_file_unread
    # inc/ of these repositories holds unsorted incoming material (raw
    # exports, some not well-formed); src/meta.xml is the dictionary's
    # site metadata. One specimen of each is pinned beside the taken files.
    assert File.file?(File.join(FIXTURES, "dict-kpv-rus", "inc", "Other_kpvrus.xml"))
    assert File.file?(File.join(FIXTURES, "dict-sme-nob", "src", "meta.xml"))
    paths = adapter.discover(FIXTURES).map(&:path)
    refute(paths.any? { |p| p.end_with?("/dict-kpv-rus/inc/Other_kpvrus.xml", "/meta.xml") })
  end

  def test_the_sparse_cone_fetches_inc_only_where_it_is_read
    klass = Nabu::Adapters::GiellaltDicts
    assert_includes klass.sparse_for("dict-rus-vep"), "/inc/*.xml"
    refute_includes klass.sparse_for("dict-kpv-rus"), "/inc/*.xml"
    assert_includes klass.sparse_for("dict-kpv-rus"), "/src/*.xml"
  end

  def test_a_saami_entry_reads_in_upstreams_direction
    star = entry("giellalt-sme-eng", "X_smeeng:Boahji")
    assert_equal "pole-star", star.gloss
    assert_equal "sme", star.language
  end

  def test_discovery_skips_are_counted_and_none_in_the_fixtures
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 0, skips.skipped_by_rule
    assert_empty skips.notes
  end

  def test_an_entry_without_a_headword_is_skipped_and_reported
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "dict-vot-rus", "src"))
      File.write(File.join(dir, "dict-vot-rus", "src", "X_votrus.xml"), <<~XML)
        <r xml:lang="vot"><e><lg><l pos="N"> </l></lg><mg><tg xml:lang="rus"><t>x</t></tg></mg></e>
        <e><lg><l pos="N">kahs</l></lg><mg><tg xml:lang="rus"><t>два</t></tg></mg></e></r>
      XML
      skips = adapter.discovery_skips(dir)
      assert_equal 1, skips.skipped_by_rule
      assert_match(/X_votrus\.xml: 1 entry without a headword/, skips.notes.first)
      document = adapter.parse(adapter.discover(dir).first)
      assert_equal ["X_votrus:kahs"], document.entries.map(&:entry_id)
    end
  end

  # --- parse: languages and directions --------------------------------------

  def test_each_repository_is_one_shelf_with_its_language
    by_slug = documents.group_by(&:slug).transform_values { |docs| docs.map(&:language).uniq }
    expected = { "giellalt-lav-liv" => ["liv"], "giellalt-fin-liv" => ["liv"],
                 "giellalt-vot-rus" => ["vot"], "giellalt-rus-vot" => ["rus"],
                 "giellalt-rus-vep" => ["rus"], "giellalt-olo-rus" => ["olo"],
                 "giellalt-rus-olo" => ["rus"] }
    EASTERN_AND_SAAMI.each { |pair| expected["giellalt-#{pair}"] = [pair.split("-").first] }
    assert_equal expected, by_slug
  end

  def test_native_entries_keep_upstreams_direction
    kahs = entry("giellalt-vot-rus", "Num_votrus:kahs")
    assert_equal "kahs", kahs.headword
    assert_equal "два", kahs.gloss
    assert_equal "kahs (Num) — rus: два", kahs.body
    assert_equal({ "pos" => "Num", "translation_language" => "rus" }, kahs.annotations)
  end

  def test_livonian_files_are_keyed_by_the_livonian_word
    # Two Latvian headwords (vai, varbūt) share the Livonian agā.
    aga = entry("giellalt-lav-liv", "particles_lavliv:agā")
    assert_equal "agā", aga.headword
    assert_equal "vai; varbūt", aga.gloss
    assert_equal "agā (Pcle) — lav: vai; varbūt", aga.body
    assert_equal({ "pos" => "Pcle", "contlex" => ["PCLE_"], "equivalents_language" => "lav" }, aga.annotations)
  end

  def test_restrictions_ride_with_the_source_word
    dek = entry("giellalt-fin-liv", "N_finliv:dek")
    assert_equal "peite; vaippa (vaatekappale); aluksen kansi; kansi", dek.gloss
    assert_equal ["N_KEP"], dek.annotations["contlex"]
  end

  def test_rich_russian_entries_render_meanings_examples_and_numbering
    first, second = %w[A_rusolo:верховой A_rusolo:верховой:2].map { |id| entry("giellalt-rus-olo", id) }
    assert_equal "верховой (A) — (расположенные в верховьях реки) olo: ylä- e.g. верховые болота — yläsuot",
                 first.body
    assert_equal "račču-; raččuniekku; raččumies; račastai", second.gloss
    assert_match(/\Aверховой \(A\)\n1\. olo: račču- e\.g\. верховая езда/, second.body)
    assert_match(/^2\. \(в знач\. сущ\.\) olo: raččuniekku; raččumies; račastai$/, second.body)
  end

  def test_the_veps_translations_are_kept_verbatim_with_their_inflection_notes
    run = entry("giellalt-rus-vep", "V_rusvep:бегать")
    assert_equal "jokse|ta (-ndab, -nzi); (трусцой) hečkut|ada (-ab, -i)", run.gloss
    assert_match(/e\.g\. бегать взад и вперёд — jokseta edestagas/, run.body)
  end

  def test_an_empty_translation_leaves_the_gloss_nil
    assert_nil entry("giellalt-rus-olo", "misc_incoming_rusolo:более").gloss
  end

  # --- the loader contract ---------------------------------------------------

  def test_dictionary_entry_ids_are_unique_and_stable_across_parses
    keys = ->(docs) { docs.flat_map { |d| d.entries.map { |e| [d.slug, e.entry_id, e.body] } } }
    first = keys.call(documents)
    assert_equal first.map { |k| k.first(2) }.uniq.size, first.size
    assert_equal first, keys.call(documents)
  end

  def test_text_is_nfc
    documents.flat_map(&:entries).each do |e|
      [e.headword, e.headword_folded, e.body, e.gloss].compact.each do |text|
        assert text.unicode_normalized?(:nfc), "#{e.entry_id}: #{text.inspect}"
      end
    end
  end

  def test_registry_row_exists_wired_with_manual_sync_policy
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    row = registry["giellalt-dicts"]
    refute_nil row
    assert_equal Nabu::Adapters::GiellaltDicts, row.adapter_class
    assert row.wired, "wired once the first real sync was verified"
    assert_equal "manual", row.sync_policy
  end

  def test_discover_yields_nothing_before_a_first_fetch
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end
end
