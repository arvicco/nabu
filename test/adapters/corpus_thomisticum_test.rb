# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"
require "tmpdir"
require "json"

module Adapters
  # Nabu::Adapters::CorpusThomisticum: the complete works of Thomas Aquinas
  # in Enrique Alarcón's Corpus Thomisticum (corpusthomisticum.org,
  # Fundación Tomás de Aquino) — the Busa texts after the Leonine and
  # Parma editions, with the works the site lists as probable, doubtful and
  # falsely ascribed. The site reserves all rights → research_private, so
  # the fixture bytes live under the gitignored local/fixtures/
  # corpus-thomisticum/ (its README records retrieval and recipe), and
  # every data-bearing case skips when they are absent; on the owner's box
  # StrictSkips makes a skip fail.
  #
  # Fixtures: the works index whole (the census), the first two pages of
  # the Summa theologiae prima pars (one document across two pages), the
  # first lectio of the Physics commentary, a chapter range of Peter of
  # Auvergne's continuation of the De caelo commentary (another hand),
  # the prayer "Adoro te devote" (authenticity probable), an Italian poem
  # the site lists as falsely ascribed, and the prologue of the second
  # book on the Sentences (a twin of a held book, skipped by rule).
  class CorpusThomisticumTest < Minitest::Test
    include AdapterConformance
    include PacedCrawlUnservedWiring
    include StoreTestDB

    SLUG = "corpus-thomisticum"
    FIXTURES = Nabu::TestSupport.local_fixtures(SLUG)
    PREFIX = "urn:nabu:corpus-thomisticum:"
    PAGE = %r{corpusthomisticum\.org/(?!iopera)[a-z0-9]+\.html\z}
    ST1 = "#{PREFIX}sth1".freeze
    PHYSICS = "#{PREFIX}cpy011".freeze
    PETER = "#{PREFIX}xcm".freeze
    ADORO = "#{PREFIX}pat".freeze
    TANTO = "#{PREFIX}xtv".freeze

    def adapter(**) = Nabu::Adapters::CorpusThomisticum.new(**)

    # The unserved law over the lane's real engine (PacedCrawlUnservedWiring).
    def pcu_lane(dir)
      lane = adapter
      [lane.paced_crawls(dir).values.first, ->(id) { lane.send(:page_path, dir, id) }]
    end

    def conformance_adapter = Nabu::Adapters::CorpusThomisticum.new
    def conformance_expected_source_id = SLUG

    def conformance_workdir
      require_fixtures!
      FIXTURES
    end

    def require_fixtures!
      skip "restricted fixtures absent (local/fixtures/#{SLUG})" unless Nabu::TestSupport.local_fixtures?(SLUG)
    end

    def index_html
      require_fixtures!
      File.binread(File.join(FIXTURES, "map", "iopera.html"))
    end

    def index = Nabu::Adapters::CorpusThomisticumIndex.parse(index_html)

    def document(urn)
      require_fixtures!
      ref = adapter.discover(FIXTURES).find { |r| r.id == urn } || flunk("no fixture ref #{urn}")
      adapter.parse(ref)
    end

    # --- manifest --------------------------------------------------------------

    def test_manifest_is_research_private_with_the_reservation_quoted
      manifest = Nabu::Adapters::CorpusThomisticum.manifest
      assert_equal SLUG, manifest.id
      assert_equal "research_private", manifest.license_class
      assert_match(/Fundación Tomás de Aquino/, manifest.license)
      assert_match(/Iura omnia asservantur/, manifest.license)
      assert_equal "corpus-thomisticum-html", manifest.parser_family
    end

    # --- the index: census and grains -----------------------------------------

    def test_the_index_census_takes_624_text_pages_and_rejects_41_links
      census = index
      assert_equal 624, census.taken.size
      assert_equal({ "editor-note" => 31, "external" => 7, "schema" => 2, "question-index" => 1 },
                   census.rejected.group_by(&:grain).transform_values(&:size))
      assert_equal 665, census.taken.size + census.rejected.size, "every distinct work link is accounted for"
      assert_equal %w[snp0000 snp0001 snp1001], census.taken.first(3).map(&:stem)
    end

    def test_the_index_keeps_the_sites_authenticity_classes
      by_stem = index.taken.to_h { |entry| [entry.stem, entry] }
      assert_equal "authentic", by_stem.fetch("sth1001").authenticity
      assert_equal "other-hand", by_stem.fetch("xcm").authenticity
      assert_equal "probable", by_stem.fetch("pat").authenticity
      assert_equal "spurious", by_stem.fetch("xtv").authenticity
      assert_equal "dubious", by_stem.fetch("dp3").authenticity
      # dtb is listed red under the Liber de sortibus and again among the
      # doubtful works
      assert_equal "dubious", by_stem.fetch("dtb").authenticity
      # listed twice — under De veritate (red) and among the probable works:
      # the authenticity section's verdict wins
      assert_equal "probable", by_stem.fetch("plv").authenticity
    end

    def test_the_index_group_and_section_ride_each_entry
      by_stem = index.taken.to_h { |entry| [entry.stem, entry] }
      assert_equal "Summa Theologiae", by_stem.fetch("sth1001").group
      assert_equal "Prima pars", by_stem.fetch("sth1001").part
      assert_equal "OPERA MAIORA", by_stem.fetch("sth1001").section
      assert_equal "In Aristotelem", by_stem.fetch("cpy011").group
      assert_equal "Carmina", by_stem.fetch("xtv").group
      assert_equal "OPERA ALIQUA FALSE ADSCRIPTA THOMAE", by_stem.fetch("xtv").section
    end

    # --- discover + skips -----------------------------------------------------

    def test_discover_groups_pages_into_works_in_index_order
      refs = adapter.discover(conformance_workdir).to_a
      assert_equal [ST1, PHYSICS, PETER, ADORO, TANTO], refs.map(&:id)
      assert_equal %w[sth1001 sth1002], refs.first.metadata.fetch("pages")
    end

    def test_rejected_grains_and_twins_are_skipped_by_rule
      skips = adapter.discovery_skips(conformance_workdir)
      assert_equal 0, skips.unrecognized
      assert_equal 42, skips.skipped_by_rule, "41 rejected index links + the held twin Sentences book 2"
      assert(skips.notes.any? { |note| note.include?("snp2: twin of the held urn:nabu:alim:437") })
      assert(skips.notes.any? { |note| note.include?("editor-note") && note.include?("ccm3n") })
    end

    def test_a_stray_page_is_unrecognized
      Dir.mktmpdir do |dir|
        FileUtils.cp_r(Dir.glob(File.join(conformance_workdir, "*")), dir)
        File.write(File.join(dir, "pages", "zzz.html"), "<html></html>")
        skips = adapter.discovery_skips(dir)
        assert_equal 1, skips.unrecognized
        assert_includes skips.notes, "non-corpus file: pages/zzz.html"
      end
    end

    # --- parse ------------------------------------------------------------------

    def test_summa_prima_pars_spans_its_pages_with_citable_passages
      doc = document(ST1)
      assert_equal "lat", doc.language
      assert_equal "Summa Theologiae — Prima pars", doc.title
      assert_equal 89, doc.passages.size
      first = doc.passages.first
      assert_equal "#{ST1}:I.q.1.pr", first.urn
      assert first.text.start_with?("Et ut intentio nostra sub aliquibus certis limitibus")
      assert_equal({ "ref" => "I q. 1 pr.", "paragraph" => 28_232, "page" => "sth1001" }, first.annotations)
      article = doc.passages.find { |p| p.urn == "#{ST1}:I.q.1.a.2.co" } || flunk("ST I q.1 a.2 co. missing")
      assert article.text.start_with?("Respondeo dicendum sacram doctrinam esse scientiam.")
      assert_equal "#{ST1}:I.q.2.pr", doc.passages[66].urn
      assert_equal "sth1002", doc.passages[66].annotations.fetch("page")
    end

    def test_summa_metadata_names_author_edition_authenticity_and_date
      meta = document(ST1).metadata
      assert_equal "Thomas Aquinas", meta.fetch("author")
      assert_equal "Sancti Thomae de Aquino", meta.fetch("author_header")
      assert_equal "authentic", meta.fetch("authenticity")
      assert_equal "Summa Theologiae", meta.fetch("genre")
      assert_equal "OPERA MAIORA", meta.fetch("index_section")
      assert_equal %w[sth1001 sth1002], meta.fetch("pages")
      assert_equal "Textum Leoninum Romae 1888 editum et automato translatum a Roberto Busa SJ in taenias " \
                   "magneticas denuo recognovit Enrique Alarcón atque instruxit", meta.fetch("edition")
      assert_equal({ "not_before" => 1225, "not_after" => 1274, "class" => "composition",
                     "raw" => "author 1225–1274" }, meta.fetch("date"))
    end

    def test_a_commentary_cites_book_lectio_and_number
      doc = document(PHYSICS)
      assert_equal "Commentaria in octo libros Physicorum", doc.title
      assert_equal 11, doc.passages.size
      assert_equal "#{PHYSICS}:In.Physic.lib.1.l.1.n.1", doc.passages.first.urn
      assert_equal "Textum Leoninum Taurini 1954 editum et automato translatum a Roberto Busa SJ in taenias " \
                   "magneticas denuo recognovit Enrique Alarcón atque instruxit", doc.metadata.fetch("edition")
    end

    def test_another_hands_continuation_keeps_its_own_author_and_no_thomas_date
      doc = document(PETER)
      meta = doc.metadata
      assert_equal "Petri de Alvernia", meta.fetch("author")
      assert_equal "other-hand", meta.fetch("authenticity")
      refute meta.key?("date"), "a continuation by another hand is not dated by Thomas's life"
      assert_equal 8, doc.passages.size
      assert_equal "Petrus de Alvernia, In De caelo continuatio, lib. 3 cap. 8", doc.passages.first.annotations["ref"]
    end

    def test_a_probable_work_carries_the_pages_own_verdict
      meta = document(ADORO).metadata
      assert_equal "probable", meta.fetch("authenticity")
      assert_equal "authenticitate probabilis", meta.fetch("authenticity_note")
      assert_equal "Preces", meta.fetch("genre")
      assert_equal 1225, meta.fetch("date").fetch("not_before")
    end

    def test_the_italian_poem_is_italian_and_undated
      doc = document(TANTO)
      assert_equal "it", doc.language
      assert_equal "Ignoti Auctoris", doc.metadata.fetch("author")
      assert_equal "spurious", doc.metadata.fetch("authenticity")
      refute doc.metadata.key?("date")
      assert doc.passages.first.text.start_with?("Tanto ha virtù ziaschun quanto ha intellecto")
      assert_equal "it", doc.passages.first.language
    end

    def test_citation_slugs
      slug = Nabu::Adapters::CorpusThomisticumPageParser.method(:citation_slug)
      assert_equal "I.II.q.1.a.1.arg.1", slug.call("I-II q. 1 a. 1 arg. 1")
      assert_equal "Super.Sent.lib.2.pr", slug.call("Super Sent., lib. 2 pr.")
      assert_equal "Tanto.ha.virtù.ziaschun", slug.call("Tanto ha virtù ziaschun")
    end

    def test_load_twice_is_idempotent
      require_fixtures!
      db = store_test_db
      source = Nabu::Store::Source.create(slug: SLUG, name: "Corpus Thomisticum",
                                          adapter_class: "Nabu::Adapters::CorpusThomisticum",
                                          license_class: "research_private")
      first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
      assert_equal 5, first.added
      assert_equal 0, first.errored
      passages = db[:passages].count
      assert_equal 89 + 11 + 8 + 1 + 1, passages
      second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
      assert_equal 5, second.skipped
      assert_equal passages, db[:passages].count
    ensure
      db&.disconnect
    end

    # --- fetch: the index, then the paced page lane (no network) ---------------

    def test_fetch_reads_the_index_then_the_text_pages_it_lists
      census = index_html
      page = File.binread(File.join(FIXTURES, "pages", "snp2000.html"))
      stub_request(:get, Nabu::Adapters::CorpusThomisticum::INDEX_URL).to_return(status: 200, body: census)
      stub_request(:get, PAGE).to_return(status: 200, body: page)
      Dir.mktmpdir do |dir|
        report = adapter(delay: 0, slice: 3).fetch(dir)
        assert File.file?(File.join(dir, "map", "iopera.html"))
        assert_equal %w[snp0000.html snp0001.html snp1001.html], Dir.children(File.join(dir, "pages")).sort
        assert_match(/census/, report.notes)
        assert_not_requested :get, "https://www.corpusthomisticum.org/snp1002n.html"
      end
    end

    def test_a_page_without_numbered_paragraphs_is_denied_not_stored
      stub_request(:get, Nabu::Adapters::CorpusThomisticum::INDEX_URL).to_return(status: 200, body: index_html)
      stub_request(:get, PAGE).to_return(status: 200, body: "<html>x</html>")
      Dir.mktmpdir do |dir|
        adapter(delay: 0, slice: 1).fetch(dir)
        refute File.exist?(File.join(dir, "pages", "snp0000.html"))
        ledger = JSON.parse(File.read(File.join(dir, Nabu::Adapters::CorpusThomisticum::LEDGER_FILE)))
        assert_equal ["snp0000"], ledger.fetch("denied")
      end
    end

    # A crawl of a never-synced tree fetches its own list (the index, one
    # GET), so a crawl start never needs a sync first.
    def test_the_crawl_list_hook_fetches_the_index_once
      census = index_html
      stub_request(:get, Nabu::Adapters::CorpusThomisticum::INDEX_URL).to_return(status: 200, body: census)
      Dir.mktmpdir do |dir|
        crawler = adapter(delay: 0)
        assert Nabu::PacedCrawl.seeds_census?(crawler)
        assert crawler.paced_crawls(dir).values.all?(&:universe_empty?)
        assert_equal "index: 624 text page(s)", crawler.ensure_crawl_census!(dir)
        refute crawler.paced_crawls(dir).values.any?(&:universe_empty?)
        assert_nil crawler.ensure_crawl_census!(dir), "a held index is not fetched again"
        assert_requested :get, Nabu::Adapters::CorpusThomisticum::INDEX_URL, times: 1
        refute Dir.exist?(File.join(dir, "pages")), "the hook fetches no page"
      end
    end

    def test_the_schedule_is_declared
      schedule = Nabu::Adapters::CorpusThomisticum::PAGE_CRAWL.schedule
      assert_equal :per_phase, schedule.cadence
      assert_equal 2, schedule.slices_per_phase
    end

    # The site's bytes are UTF-8 or ISO-8859-1: either decodes, none raises.
    def test_a_page_reads_as_utf8_or_else_as_latin1
      index = Nabu::Adapters::CorpusThomisticumIndex.new
      assert_equal "caf\u00e9", index.latin1("caf\xC3\xA9".b)
      assert_equal "caf\u00e9", index.latin1("caf\xE9".b)
      assert_equal Encoding::UTF_8, index.latin1("caf\xE9".b).encoding
    end
  end
end
