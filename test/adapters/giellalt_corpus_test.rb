# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Nabu::Adapters::GiellaltCorpus: the public ("free part") corpus
# repositories of GiellaLT — North, Inari, South, Lule, Skolt, Kildin, Pite
# and Ume Sámi, Meänkieli and Kven — one sparse GitFetch per repo into
# canonical/giellalt-corpus/<repo>/, the converted/ tree only. The parse
# contract is the giellalt-xml family's own test; this file pins the
# roster, discovery and its rule skips, identity, the document metadata,
# idempotency and fetch.
#
# Fixtures: twelve whole real files from all ten repositories plus one
# real specimen per rejected grain (test/fixtures/giellalt-corpus/README.md).
class GiellaltCorpusTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("giellalt-corpus")
  PREFIX = "urn:nabu:giellalt-corpus:"
  PHM = "#{PREFIX}sme:hist/bible/nt/58phmsme1895.sfm".freeze
  LEEM = "#{PREFIX}sme:hist/ficti/En_kort_Tale_i_Lappernes_Spraag.sme.pdf".freeze
  BORG = "#{PREFIX}smn:hist_orig/ficti/borg1861.pdf".freeze
  HALASZ = "#{PREFIX}sje:ficti/sje18930000a-halasz1893a-22.txt".freeze
  LULE = "#{PREFIX}smj:hist/news/laakkaamus_samita/lakkamus_samita_3_1906.pdf".freeze
  KVEN = "#{PREFIX}fkv:bible/nt/johannes_3_16.doc".freeze

  def conformance_adapter = Nabu::Adapters::GiellaltCorpus.new

  def conformance_workdir = FIXTURES

  def conformance_expected_source_id = "giellalt-corpus"

  def adapter = Nabu::Adapters::GiellaltCorpus.new

  def ref_for(urn)
    adapter.discover(FIXTURES).find { |ref| ref.id == urn } || flunk("no ref #{urn}")
  end

  # -- manifest + roster --------------------------------------------------------

  def test_manifest_quotes_the_redistribution_statement_and_credits_giellalt
    manifest = Nabu::Adapters::GiellaltCorpus.manifest
    assert_equal "giellalt-corpus", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_equal "giellalt-xml", manifest.parser_family
    assert_equal "https://github.com/giellalt", manifest.upstream_url
    assert_match(/texts that we can redistribute/, manifest.license)
    %w[GiellaLT Giellatekno Divvun].each { |name| assert_includes manifest.credit, name }
  end

  def test_the_roster_is_the_saami_and_finnic_corpus_repos_with_their_languages
    repos = Nabu::Adapters::GiellaltCorpus::REPOS
    assert_equal %w[corpus-fit corpus-fkv corpus-sjd corpus-sje corpus-sju corpus-sma corpus-sme corpus-smj
                    corpus-smn corpus-sms], repos.keys.sort
    assert_equal "sme", repos.fetch("corpus-sme")
    %w[corpus-vep corpus-olo corpus-vro].each do |repo|
      refute repos.key?(repo), "#{repo} holds only a Wikipedia dump — nothing the adapter takes"
    end
    assert_equal repos.keys.map { |repo| "https://github.com/giellalt/#{repo}" },
                 Nabu::Adapters::GiellaltCorpus.upstream_repo_urls
  end

  # -- discover -------------------------------------------------------------------

  def test_discover_mints_language_and_converted_path_urns_across_the_repos
    refs = adapter.discover(FIXTURES).to_a
    assert_equal 12, refs.size
    assert_includes refs.map(&:id), PHM
    assert_includes refs.map(&:id), HALASZ
    phm = refs.find { |ref| ref.id == PHM }
    assert_equal "corpus-sme", phm.metadata["repo"]
    assert_equal "sme", phm.metadata["language"]
    assert_equal "converted/hist/bible/nt/58phmsme1895.sfm.xml", phm.metadata["repo_path"]
    assert(refs.all? { |ref| ref.source_id == "giellalt-corpus" })
  end

  # The rejected grains, pinned by REAL specimens: the whole-Wikipedia dumps
  # re-wrapped as one file (converted/wikipedia/) and the spell-checker test
  # texts with inline error-correction markup (converted/speccorp/). The
  # fixture tree reconciles: every file is a document or a censused skip.
  def test_rejected_grain_specimens_skip_by_rule_and_the_tree_reconciles
    skips = adapter.discovery_skips(FIXTURES)
    notes = skips.notes.join("\n")
    assert_match(%r{corpus-fit/converted/wikipedia/fitwiki\.txt\.xml: a Wikipedia dump}, notes)
    assert_match(%r{corpus-smn/converted/speccorp/wikipedia/hiller\.correct\.txt\.xml: a spell-checker test}, notes)
    assert_equal 2, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    files = Dir.glob("*/converted/**/*", base: FIXTURES).select { |rel| File.file?(File.join(FIXTURES, rel)) }
    assert_equal files.size, adapter.discover(FIXTURES).count + skips.skipped_by_rule + skips.unrecognized
  end

  def test_a_file_that_is_not_converted_xml_is_unrecognized_never_dropped
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "corpus-sme", "converted", "admin"))
      File.write(File.join(dir, "corpus-sme", "converted", "admin", "notes.txt"), "x")
      skips = adapter.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
      assert_match(%r{corpus-sme/converted/admin/notes\.txt}, skips.notes.join)
    end
  end

  # -- parse --------------------------------------------------------------------

  def test_parse_carries_the_header_and_the_folder_genre
    document = adapter.parse(ref_for(PHM))
    assert_equal "sme", document.language
    assert_equal "Bibal daihe Basse čala mi sistes doalla boares ja ođđa testamenta kanonalaš girjid", document.title
    meta = document.metadata
    assert_equal 1895, meta["year"]
    assert_equal "hist/bible", meta["corpus_genre"]
    assert_equal "hist/bible/nt", meta["subcorpus"]
    assert_equal "corpus-sme", meta["repo"]
    assert_equal "friis", meta["orthography"]
    refute meta.key?("declared_languages"), "the parser's working list stays out of the catalog"
    assert_equal "#{PHM}:1", document.passages.first.urn
  end

  def test_a_titleless_header_falls_back_to_the_file_name
    document = adapter.parse(ref_for(LULE))
    assert_equal "lakkamus_samita_3_1906", document.title
    assert_equal "hist/news", document.metadata["corpus_genre"]
    refute document.metadata.key?("year"), "the 1906 issue's header carries no year; the file name is not read"
  end

  def test_fixture_passage_counts_and_languages
    counts = adapter.discover(FIXTURES).to_h { |ref| [ref.id.delete_prefix(PREFIX), adapter.parse(ref).size] }
    assert_equal 3, counts.fetch("sme:hist/bible/nt/58phmsme1895.sfm")
    assert_equal 1, counts.fetch("sje:ficti/sje18930000a-halasz1893a-22.txt")
    assert_equal 1, counts.fetch("sms:facta/lundui.fi/perinnetalo.pdf")
    languages = adapter.parse(ref_for(BORG)).map(&:language).uniq.sort
    assert_equal %w[fin smn swe], languages
    assert_equal ["Terje Aaronsen"], adapter.parse(ref_for(KVEN)).metadata["translators"]
  end

  # -- the store: idempotency ---------------------------------------------------

  def test_double_load_is_idempotent
    catalog = store_test_db
    first = load_fixtures(catalog)
    assert_equal 12, first.added
    assert_equal 0, first.errored
    counts = [catalog[:documents].count, catalog[:passages].count]
    revisions = catalog[:documents].select_hash(:urn, :revision)
    load_fixtures(catalog)
    assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
    assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
  end

  # -- fetch (local git only, no network) ---------------------------------------

  def test_fetch_sparse_clones_only_the_converted_tree_of_every_repo
    Dir.mktmpdir("nabu-giellalt-fetch") do |root|
      upstreams = build_upstreams(root)
      work = File.join(root, "canonical")
      giellalt = pointing_at(upstreams)

      report = giellalt.fetch(work)

      assert_instance_of Nabu::FetchReport, report
      expected = upstreams.values.to_h { |up| [up, git(up, "rev-parse", "HEAD")] }
      assert_equal expected, report.repos, "one ledger pin per repo, keyed by repo url"
      upstreams.each_key do |repo|
        assert File.file?(File.join(work, repo, "converted", "ficti", "a.xml"))
        refute File.exist?(File.join(work, repo, "analysed")), "the analysed tree stays outside the cone"
        refute File.exist?(File.join(work, repo, "tmx")), "the translation memories stay outside the cone"
      end
      assert_equal upstreams.size, giellalt.discover(work).count
      assert_equal report.repos, giellalt.fetch(work).repos, "second call: the pull path"
    end
  end

  def test_fetch_wraps_shell_failure_in_fetch_error
    Dir.mktmpdir do |root|
      giellalt = pointing_at({ "corpus-sme" => File.join(root, "does-not-exist") })
      assert_raises(Nabu::FetchError) { giellalt.fetch(File.join(root, "work")) }
    end
  end

  private

  def load_fixtures(catalog)
    source = Nabu::Store::Source.find(slug: "giellalt-corpus") ||
             Nabu::Store::Source.create(slug: "giellalt-corpus", name: "GiellaLT corpora",
                                        adapter_class: "Nabu::Adapters::GiellaltCorpus",
                                        license_class: "attribution")
    Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
  end

  def build_upstreams(root)
    seed = File.read(File.join(FIXTURES, "corpus-sje", "converted", "ficti", "sje18930000a-halasz1893a-22.txt.xml"))
    %w[corpus-sje corpus-fkv].to_h do |repo|
      upstream = File.join(root, "upstream-#{repo}")
      %w[converted/ficti analysed/ficti tmx].each { |sub| FileUtils.mkdir_p(File.join(upstream, sub)) }
      File.write(File.join(upstream, "converted", "ficti", "a.xml"), seed)
      File.write(File.join(upstream, "analysed", "ficti", "a.xml"), seed)
      File.write(File.join(upstream, "tmx", "a.tmx"), "tmx")
      File.write(File.join(upstream, "README.md"), "readme")
      Nabu::Shell.run("git", "init", "-q", upstream)
      git(upstream, "add", ".")
      git(upstream, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "seed")
      [repo, upstream]
    end
  end

  def pointing_at(upstreams)
    giellalt = Nabu::Adapters::GiellaltCorpus.new
    roster = upstreams.keys.to_h { |repo| [repo, Nabu::Adapters::GiellaltCorpus::REPOS.fetch(repo)] }
    giellalt.define_singleton_method(:repos) { roster }
    giellalt.define_singleton_method(:repo_url_for) { |repo| upstreams.fetch(repo) }
    giellalt
  end

  def git(dir, *)
    Nabu::Shell.run("git", "-C", dir, *).strip
  end
end
