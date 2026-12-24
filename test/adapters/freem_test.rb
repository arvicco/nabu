# frozen_string_literal: true

require "test_helper"
require "digest"

# FreEM LPM adapter tests: presto_max's texts by their marker rows (and the
# one unmarked text a bare header row opens), CornMol's plays from their
# train/dev/test excerpts, presto_gold whole, setaf and Gallicorpora one
# document per file; superseded versions, frantext_oa and the out-of-domain
# sets skipped by rule; the fetch materializes the taken LFS payloads only
# (WebMock; no network). Fixtures: test/fixtures/freem/README.md.
class FreemTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("freem")
  PREFIX = "urn:nabu:freem:"

  URNS = %w[
    presto:1536_flores_deplourable presto:1578_lery_bresil presto:1580_montaigne_essais presto:untitled-1
    cornmol:corneillep_suivante cornmol:moliere_tartuffe presto-gold setaf:crrpv19_faictz
    gallicorpora:bpt6k10516302 gallicorpora:btv1b8613380t
  ].map { |tail| "#{PREFIX}#{tail}" }.freeze

  def conformance_adapter = Nabu::Adapters::Freem.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "freem"

  def parse(tail, workdir: FIXTURES)
    adapter = Nabu::Adapters::Freem.new
    adapter.parse(adapter.discover(workdir).find { |ref| ref.id == "#{PREFIX}#{tail}" } || flunk("no #{tail}"))
  end

  def test_manifest_is_the_non_commercial_repository
    manifest = Nabu::Adapters::Freem.manifest
    assert_equal "freem", manifest.id
    assert_equal "nc", manifest.license_class
    assert_match(/Presto and LGeRM data/, manifest.license)
    assert_equal "https://github.com/FreEM-corpora/FreEMlpm", manifest.upstream_url
    assert_equal "freem-tsv", manifest.parser_family
  end

  def test_discover_takes_every_taken_grain_in_order
    assert_equal URNS, Nabu::Adapters::Freem.new.discover(FIXTURES).map(&:id)
  end

  def test_every_rejected_grain_is_skipped_by_rule
    skips = Nabu::Adapters::Freem.new.discovery_skips(FIXTURES)
    assert_equal 5, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    notes = skips.notes.join("\n")
    assert_match(/3 superseded version/, notes)
    assert_match(/1 Frantext open-data file/, notes)
    assert_match(/1 out-of-domain test file/, notes)
  end

  def test_an_unmaterialized_pointer_is_reported_never_parsed
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "Data/presto_max"))
      FileUtils.cp(File.join(FIXTURES, "Data/presto_max/presto_max_v7.txt"),
                   File.join(dir, Nabu::Adapters::Freem::PRESTO_MAX))
      adapter = Nabu::Adapters::Freem.new
      assert_empty adapter.discover(dir).to_a
      skips = adapter.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
      assert_match(/presto_max_v7\.1\.txt: unmaterialized Git LFS pointer/, skips.notes.join)
    end
  end

  # -- presto_max --------------------------------------------------------------

  def test_a_presto_text_dated_by_its_file_name_with_silver_lemmas_and_entities
    document = parse("presto:1536_flores_deplourable")
    assert_equal "fra", document.language
    assert_equal "Flores, Deplourable (1536)", document.title
    assert_equal 3, document.size
    meta = document.metadata
    assert_equal({ "not_before" => 1536, "not_after" => 1536, "raw" => "1536", "class" => "edition",
                   "basis" => "presto_max file name (1536_Flores_Deplourable.tsv)" }, meta["date"])
    assert_equal "Flores", meta["author_label"]
    assert_equal({ "collection" => { "value" => "presto-max" } }, meta["facets"])
    assert_nil document.license_override
    second = document.to_a[1]
    assert_equal "#{PREFIX}presto:1536_flores_deplourable:2", second.urn
    assert second.text.start_with?("BRief traictie par Jehan de Flores pour lequel changea son nom en Grimalte,")
    assert_equal "silver", second.annotations["lemma_tier"]
    assert_includes second.annotations["entities"],
                    { "type" => "pers", "subtype" => "pers.ind", "text" => "Jehan de Flores",
                      "key" => "Jean de Flores" }
    assert_includes second.annotations["entities"],
                    { "type" => "pers", "subtype" => "pers.ind", "text" => "Boccace", "key" => "Boccace",
                      "identity" => "Q1402" }
  end

  def test_upstreams_truncated_lery_is_kept_as_delivered
    document = parse("presto:1578_lery_bresil")
    assert_equal ["HISTOIRE D'UN VOYAGE, FAIT EN LA TERRE DU BRESIL, AUTREMENT DITE AMERIQUE.",
                  "Contenant la navigation"], document.map(&:text)
    brazil = document.first.annotations["entities"].find { |entity| entity["text"] == "BRESIL" }
    assert_equal({ "type" => "loc", "subtype" => "loc.adm.nat", "key" => "Brésil" },
                 brazil.slice("type", "subtype", "key"))
  end

  def test_a_header_row_after_no_marker_opens_an_untitled_text
    document = parse("presto:untitled-1")
    assert document.title.start_with?("Untitled presto_max text: Title Page ENCYCLOPÉDIE, ou DICTIONNAIRE")
    assert_nil document.metadata["date"]
    assert_match(/no marker row/, document.metadata["date_note"])
    assert_equal 2, document.size
    assert_equal 2, parse("presto:1580_montaigne_essais").size, "Montaigne ends where the bare header begins"
  end

  # -- CornMol -----------------------------------------------------------------

  def test_a_cornmol_play_reads_its_three_excerpts_as_a_witness
    document = parse("cornmol:corneillep_suivante")
    assert_equal "CORNEILLEP_SUIVANTE — CornMol gold excerpts", document.title
    assert_equal(%w[train.1 train.2 train.3 dev.1 test.1],
                 document.map { |passage| passage.urn.delete_prefix("#{document.urn}:") })
    first = document.first
    assert_equal "Ami, j'ai beau rêver, toute ma rêverie Ne me fait rien comprendre en ta galanterie.", first.text
    assert_equal "train", first.annotations["excerpt"]
    refute first.annotations.key?("lemma_tier"), "CornMol is gold: the source default"
    assert_equal({ "form" => "j'", "lemma" => "je", "pos" => "PROper", "msd" => "PERS.=1|NOMB.=s|GENRE=x|CAS=n" },
                 first.annotations["tokens"][2])
    meta = document.metadata
    assert_equal "urn:nabu:theatre-classique:corneillep_suivante", meta["witness_of"]
    assert_equal "CORNEILLEP", meta["author_label"]
    assert_equal({ "not_before" => 1601, "not_after" => 1700, "raw" => "17th c.", "class" => "composition",
                   "basis" => "FreEM's subcorpus label \"CORNMOL (17th c.)\"" }, meta["date"])
  end

  # -- presto_gold, setaf, Gallicorpora -------------------------------------

  def test_presto_gold_is_one_gold_document
    document = parse("presto-gold")
    assert_equal 5, document.size
    assert_equal "#{PREFIX}presto-gold:4", document.to_a[3].urn
    refute document.first.annotations.key?("lemma_tier")
    assert_nil document.license_override
  end

  def test_setaf_is_attribution_and_gold
    document = parse("setaf:crrpv19_faictz")
    assert_equal "Faictz (CRRPV19)", document.title
    assert_equal "attribution", document.license_override
    assert_equal "fra", document.language
    assert document.first.text.start_with?("¶ Les faictz de Jesus Christ et du Pape")
    refute document.first.annotations.key?("lemma_tier")
  end

  def test_gallicorpora_dates_by_century_and_stages_the_15th_on_middle_french
    early = parse("gallicorpora:bpt6k10516302")
    assert_equal "frm", early.language
    assert(early.all? { |passage| passage.language == "frm" })
    assert_equal "Gallica bpt6k10516302 (15th-c. print)", early.title
    assert_equal 1401, early.metadata["date"]["not_before"]
    assert_equal 1500, early.metadata["date"]["not_after"]
    assert_equal "https://gallica.bnf.fr/ark:/12148/bpt6k10516302", early.metadata["gallica_url"]
    assert_equal "attribution", early.license_override
    assert_equal "silver", early.first.annotations["lemma_tier"]
    latin = early.flat_map { |passage| passage.annotations["tokens"] }.find { |token| token["form"] == "Sit" }
    assert_equal({ "form" => "Sit", "lemma_tag" => "@latin", "pos" => "OUT" }, latin)
    assert_equal "fra", parse("gallicorpora:btv1b8613380t").language
  end

  # -- fetch (WebMock; no network ever) -----------------------------------------

  def test_fetch_materializes_only_the_taken_lfs_payloads
    Dir.mktmpdir do |dir|
      payload = File.binread(File.join(FIXTURES, "Data/presto_gold/presto_gold_v2.tsv"))
      oid = Digest::SHA256.hexdigest(payload)
      upstream = File.join(dir, "upstream")
      build_upstream_repo(upstream,
                          "Data/presto_gold/presto_gold_v2.tsv" => pointer(oid, payload.bytesize),
                          "Data/presto_gold/presto_gold.tsv" => pointer("cd" * 32, 9))
      stub_request(:post, "https://github.com/FreEM-corpora/FreEMlpm.git/info/lfs/objects/batch")
        .to_return(status: 200, body: JSON.generate(
          objects: [{ oid: oid, size: payload.bytesize, actions: { download: { href: "https://lfs.test/pg" } } }]
        ))
      stub_request(:get, "https://lfs.test/pg").to_return(status: 200, body: payload)

      workdir = File.join(dir, "canonical")
      adapter = Nabu::Adapters::Freem.new
      adapter.define_singleton_method(:git_fetch!) do |workdir:, **_options|
        Nabu::Shell.run("git", "clone", "--quiet", upstream, workdir)
        Nabu::FetchReport.new(sha: "abc123", fetched_at: Time.now)
      end
      report = adapter.fetch(workdir)
      assert_match(/presto_gold_v2\.tsv=#{oid[0, 8]}/, report.notes)
      assert_equal payload, File.binread(File.join(workdir, "Data/presto_gold/presto_gold_v2.tsv"))
      assert Nabu::LfsFetch.pointer?(File.join(workdir, "Data/presto_gold/presto_gold.tsv")),
             "a superseded version is never materialized"
      assert_equal ["#{PREFIX}presto-gold"], adapter.discover(workdir).map(&:id)
    end
  end

  private

  def pointer(oid, size) = "version https://git-lfs.github.com/spec/v1\noid sha256:#{oid}\nsize #{size}\n"

  def build_upstream_repo(dir, files)
    files.each do |name, content|
      FileUtils.mkdir_p(File.dirname(File.join(dir, name)))
      File.write(File.join(dir, name), content)
    end
    Nabu::Shell.run("git", "-C", dir, "init", "--quiet")
    Nabu::Shell.run("git", "-C", dir, "add", ".")
    Nabu::Shell.run("git", "-C", dir, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "--quiet", "-m", "seed")
  end
end
