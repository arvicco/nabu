# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"

# arak29-bible: the Classical Armenian Bible of the Arak29 Charitable
# Foundation's site (arak29.org/bible/book/), the 1895 Constantinople print,
# one HTML page per chapter with every word linked to its dictionary form.
# The site states no licence (footer "Copyright (C) 2023"), so the fixture
# bytes live under the gitignored local/fixtures/arak29-bible/ and every
# data-bearing case SKIPs when they are absent (the bokselskap mold).
#
# Fixture ground truth (retrieved 2026-12-11, local/fixtures/arak29-bible/
# README.md): canonical/book/ is the fetch's tree — index.html (the book
# index trimmed to the sample books' links: Gen 1, Ex 39 (its note page
# link dropped), 3Kings 1 (not held — a book awaiting the crawl, in both
# its arm and kjv blocks), Esther 13 and 13_1, Ps 9 and 22, Tob 1 (a
# deuterocanonical book in its div.arm-blue block, not held), Jn 1,
# Philem 1, and the footnote block's links for those books bar Ex plus the
# variant-series specimen Gen.); the chapter pages verbatim — Ex 39 (a
# verse label printed twice: its 39:37 is labelled 39:34) and Ps 9 (the
# Greek Psalm 9, whose second half restarts at 9:1) are the regression
# pages for the repeated-label rule;
# the linked note pages trimmed to their first entries (Ps's also keeps
# entries 129 and 130, the notes Ps 22 points to); three rejected-grain
# specimens: fn_Gen_1.htm (a one-note popup), tFootnotes_Gen..htm (the
# unanchored variant-reading series) and w19641.htm (a word concordance
# page, trimmed).
class Arak29BibleTest < Minitest::Test
  include StoreTestDB
  include AdapterConformance
  include PacedCrawlUnservedWiring

  # The unserved law over the lane's real engine (PacedCrawlUnservedWiring).
  def pcu_lane(dir)
    lane = adapter
    [lane.paced_crawls(dir).values.first, ->(id) { lane.send(:page_path, dir, id) }]
  end

  SLUG = "arak29-bible"
  ADAPTER = Nabu::Adapters::Arak29Bible
  ROOT = Nabu::TestSupport.local_fixtures(SLUG)
  FIXTURES = File.join(ROOT, "canonical")
  URN = "urn:nabu:arak29-bible:"
  PAGES = "https://arak29.org/bible/book"
  HELD = %w[tGen_1.htm tFootnotes_Gen.htm tEx_39.htm tPs_9.htm tEsther_13.htm tEsther_13_1.htm tFootnotes_Esther.htm
            tPs_22.htm tFootnotes_Ps.htm tJn_1.htm tFootnotes_Jn.htm tPhilem_1.htm tFootnotes_Philem.htm].freeze

  def conformance_adapter = adapter
  def conformance_expected_source_id = SLUG

  def conformance_workdir
    require_fixtures!
    FIXTURES
  end

  def adapter(**knobs) = ADAPTER.new(delay: 0, sleeper: ->(_seconds) {}, **knobs)

  def document(osis)
    ref = adapter.discover(conformance_workdir).find { |r| r.id == "#{URN}#{osis}" }
    refute_nil ref, "no ref for #{osis}"
    adapter.parse(ref)
  end

  def verse(doc, tail)
    doc.find { |p| p.urn == "#{doc.urn}:#{tail}" } || flunk("no passage #{tail} in #{doc.urn}")
  end

  # --- manifest + declarations (run everywhere, no bytes) ----------------------

  def test_manifest_is_nc_and_credits_the_foundation
    manifest = ADAPTER.manifest
    assert_equal SLUG, manifest.id
    assert_equal "nc", manifest.license_class
    assert_match(/Copyright \(C\) 2023/, manifest.license, "the footer quoted verbatim")
    assert_match(/public domain/i, manifest.license, "the 1895 print is public domain")
    assert_includes manifest.credit, "Arak29"
    assert_equal "https://arak29.org/bible/book/", manifest.upstream_url
  end

  def test_the_lane_paces_one_request_in_five_seconds_in_four_slices
    spec = ADAPTER::PAGE_CRAWL
    assert_in_delta 5.0, spec.delay, 0.001
    assert_equal 360, spec.slice, "a slice is half an hour at that pace"
    assert_equal 4, spec.schedule.slices_per_phase, "four slices take the 1,410-page census"
    refute_predicate spec.schedule, :suspended?
    assert_equal %w[denied no-text timeout-stuck server-error], spec.class_names
  end

  def test_every_upstream_book_code_maps_to_an_osis_id
    assert_equal 75, ADAPTER::BOOKS.size, "the index's 75 books"
    assert_equal "1sam", ADAPTER.osis("1Kings"), "the Armenian Kingdoms numbering: 1 Kingdoms = 1 Samuel"
    assert_equal "1kgs", ADAPTER.osis("3Kings")
    assert_equal "john", ADAPTER.osis("Jn")
    assert_equal "phlm", ADAPTER.osis("Philem")
    assert_nil ADAPTER.osis("Footnotes")
  end

  def test_a_word_title_splits_into_lemma_morphology_and_gloss
    assert_equal({ "lemma" => "սկիզբն", "morph" => "noun.abl.sg", "gloss" => "beginning" },
                 ADAPTER.analysis("սկիզբն: noun.abl.sg. Eng: beginning\n"))
    assert_equal({ "lemma" => "Յիսուս", "morph" => "prop" }, ADAPTER.analysis("Յիսուս: prop."),
                 "proper names carry no gloss")
    assert_equal({ "lemma" => "ի", "morph" => "prep" }, ADAPTER.analysis("ի: prep. Eng:\n"), "an empty gloss is none")
    assert_equal({ "analysis" => "unparsed" }, ADAPTER.analysis("unparsed"), "an odd title rides verbatim")
  end

  # --- the index -------------------------------------------------------------------

  def test_the_index_reads_books_pages_and_note_series_in_its_own_order
    index = ADAPTER.index(File.read(page("index.html")))
    assert_equal %w[Gen Ex 3Kings Esther Ps Tob Jn Philem], index.books.map(&:code),
                 "the kjv duplicate block folds; the deuterocanon's div.arm-blue blocks are books too"
    esther = index.books.find { |book| book.code == "Esther" }
    assert_equal %w[13 13_1], esther.pages
    assert_equal %w[Եսթեր Esther], [esther.armenian_title, esther.english_title]
    assert_equal "tFootnotes_Gen.htm", index.notes["Gen"]
    assert_equal ["tFootnotes_Gen..htm"], index.variants
    assert_equal [1895, "Constantinople"], [index.year, index.place]
    assert_equal %w[tGen_1.htm tFootnotes_Gen.htm tEx_39.htm t3Kings_1.htm tFootnotes_3Kings.htm tEsther_13.htm
                    tEsther_13_1.htm tFootnotes_Esther.htm tPs_9.htm tPs_22.htm tFootnotes_Ps.htm tTob_1.htm
                    tFootnotes_Tob.htm tJn_1.htm tFootnotes_Jn.htm tPhilem_1.htm tFootnotes_Philem.htm],
                 index.universe, "chapters, then the book's note page"
  end

  # --- discover --------------------------------------------------------------------

  def test_discover_yields_the_complete_books_and_skips_the_rejected_grains_by_rule
    refs = adapter.discover(conformance_workdir).to_a
    assert_equal %w[gen exod esth ps tob john phlm].map { |osis| "#{URN}#{osis}" }, refs.map(&:id)
    skips = adapter.discovery_skips(conformance_workdir)
    assert_equal 4, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    notes = skips.notes.join("\n")
    assert_match(/3Kings: awaiting the crawl — 0 of 2 pages held/, notes)
    assert_match(%r{book/fn_Gen_1\.htm: a one-note popup}, notes)
    assert_match(%r{book/tFootnotes_Gen\.\.htm: the unanchored variant-reading series}, notes)
    assert_match(%r{book/w19641\.htm: a word concordance page}, notes)
  end

  def test_a_stray_file_is_unrecognized_loudly
    staged do |dir|
      File.write(File.join(dir, "book", "notes.txt"), "x")
      File.write(File.join(dir, "book", "tGen_2.htm"), "x")
      skips = adapter.discovery_skips(dir)
      assert_equal 2, skips.unrecognized
      assert_match(%r{book/tGen_2\.htm: a chapter page the held index does not list}, skips.notes.join("\n"))
    end
  end

  def test_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty adapter.discover(dir).to_a
      assert_equal 0, adapter.discovery_skips(dir).unrecognized
    end
  end

  def test_a_refused_page_completes_its_book_and_is_named_missing
    staged do |dir|
      FileUtils.rm(File.join(dir, "book", "tFootnotes_Philem.htm"))
      refute_includes adapter.discover(dir).map(&:id), "#{URN}phlm", "its note page is still to come"
      File.write(File.join(dir, ".arak29-bible-crawl.json"), JSON.generate("denied" => ["tFootnotes_Philem.htm"]))
      ref = adapter.discover(dir).find { |r| r.id == "#{URN}phlm" }
      doc = adapter.parse(ref)
      assert_equal ["tFootnotes_Philem.htm"], doc.metadata["missing_pages"]
      assert_equal 25, doc.size
      assert_equal [{ "n" => 1 }, { "n" => 2 }, { "n" => 3 }], doc.flat_map { |p| p.annotations.fetch("notes", []) },
                   "a marker whose note page never came keeps its number"
    end
  end

  # --- parse -----------------------------------------------------------------------

  def test_a_verse_is_its_text_with_every_word_analysed
    gen = document("gen")
    assert_equal 31, gen.size
    first = verse(gen, "1.1")
    assert_equal "xcl", first.language
    assert_equal "Ի սկզբանէ արար Աստուած զերկին եւ զերկիր:", first.text
    tokens = first.annotations["tokens"]
    assert_equal(%w[Ի սկզբանէ արար Աստուած զերկին եւ զերկիր], tokens.map { |t| t["form"] })
    assert_equal({ "form" => "սկզբանէ", "lemma" => "սկիզբն", "morph" => "noun.abl.sg", "gloss" => "beginning",
                   "lemma_id" => "10162", "form_id" => "39918" }, tokens[1])
  end

  def test_the_editions_notes_attach_to_their_verse_and_the_markers_leave_the_text
    gen = document("gen")
    second = verse(gen, "1.2")
    expected = "Եւ երկիր էր աներեւոյթ եւ անպատրաստ``, եւ խաւար ի վերայ անդնդոց. " \
               "եւ Հոգի Աստուծոյ շրջէր ի վերայ ջուրց:"
    assert_equal expected, second.text, "the [1] marker leaves the text; the site's grave accents stay verbatim"
    assert_equal [{ "n" => 1, "text" => "Եբրայեցերէն, ամայի եւ թափուր:" }], second.annotations["notes"]
    assert_equal(22, gen.sum { |p| p.annotations.fetch("notes", []).size })
    assert_equal({ "markers" => 22, "resolved" => 22 }, gen.metadata["notes"])
  end

  def test_the_psalms_keep_the_greek_numbering_and_the_kjv_crosswalk
    ps = document("ps")
    assert_equal 39 + 6, ps.size
    title = verse(ps, "22.1")
    assert_equal "Ի կատարած. Սաղմոս Դաւթի:", title.text, "the superscription is verse 1"
    assert_equal "22:0", title.annotations["kjv_verse"]
    assert_equal "Chapter [23]", title.annotations["kjv_ref"]
    assert_equal "22:1", verse(ps, "22.2").annotations["kjv_verse"]
    noted = ps.select { |p| p.urn.include?(":22.") }.flat_map { |p| p.annotations.fetch("notes", []) }
    assert_equal [{ "n" => 129, "text" => "Եբր. ի մէջ ձորոյ:" }, { "n" => 130, "text" => "Եբր. բաժակ իմ լի է:" }], noted
  end

  def test_a_split_chapter_page_cites_under_its_own_label
    esth = document("esth")
    assert_equal 8 + 11, esth.size
    assert_equal "13.8", esth.to_a[7].urn.split(":").last
    assert_equal "[3:14]", esth.to_a[7].annotations["kjv_ref"], "the site's own crosswalk: this 13:8 is KJV 3:14"
    continued = esth.to_a[8]
    assert_equal "13_1.8", continued.urn.split(":").last, "the continuation page's verses never collide with 13:8"
    assert_equal "13_1", continued.annotations["page"]
    assert_equal %w[13 13_1], esth.metadata["pages"]
  end

  # A label the book has already cited is never a quarantine: the repeat
  # cites under <chapter>_<k> (the split-page shape), upstream's own label
  # kept verbatim beside it.
  def test_a_repeated_verse_label_cites_under_a_suffixed_chapter
    ps = document("ps")
    first = verse(ps, "9.1")
    assert_equal "Ի կատարած, վասն գաղտնեացն որդւոյ``. Սաղմոս Դաւթի:", first.text
    assert_nil first.annotations["repeated_label"]
    second = verse(ps, "9_1.1")
    assert_equal "Ընդէ՞ր, Տէր, կացեր ի հեռաստանէ, անտես արարեր ի դէպ նեղութեան ժամանակի:", second.text
    assert_equal "9:1", second.annotations["repeated_label"]
    assert_equal "[10:1]", second.annotations["kjv_ref"], "the site maps the restart onto KJV Psalm 10"
    assert_equal(18, ps.count { |p| p.annotations["repeated_label"] })
    assert_equal ps.map(&:urn).uniq.size, ps.size
  end

  # The deuterocanonical chapter pages print the Armenian cell on blue,
  # not yellow: the page-shape test and the cell reader take both.
  def test_a_deuterocanonical_chapter_reads_from_its_blue_cells
    tob = document("tob")
    assert_equal 21, tob.size
    assert_equal "1.1", tob.first.urn.split(":").last
    assert tob.first.text.start_with?("Գիրք բանից Տովբիթայ որդւոյ Տովբեղ՛եայ")
    assert adapter.send(:page_shaped?, "tTob_1.htm", File.read(File.join(FIXTURES, "book", "tTob_1.htm")))
  end

  def test_a_label_printed_twice_mid_chapter_keeps_its_neighbours_citations
    exod = document("exod")
    assert_equal 43, exod.size
    assert_equal "39.36", exod.to_a[35].urn.split(":").last
    twin = exod.to_a[36]
    assert_equal "39_1.34", twin.urn.split(":").last
    assert_equal "39:34", twin.annotations["repeated_label"]
    assert_equal "39:37", twin.annotations["kjv_verse"], "the KJV column names the verse the label misprints"
    assert_equal "39.38", exod.to_a[37].urn.split(":").last
  end

  def test_a_book_carries_its_titles_and_the_editions_axes
    john = document("john")
    assert_equal "Յովհաննէս / John", john.title
    assert_equal 51, john.size
    meta = john.metadata
    assert_equal %w[Jn john nt], [meta["book"], meta["osis"], meta["testament"]]
    assert_equal({ "not_before" => 1895, "not_after" => 1895, "class" => "edition" },
                 meta["date"].slice("not_before", "not_after", "class"))
    assert_equal "Constantinople", meta["pub_place"]
    assert_equal "Armn", meta["script"]
    assert_equal "#{PAGES}/tJn_1.htm", meta["source_url"]
    assert_nil document("phlm").metadata["canon"]
  end

  def test_a_page_that_is_not_a_chapter_is_a_parse_error
    staged do |dir|
      File.write(File.join(dir, "book", "tPhilem_1.htm"), "<html><body>Page not found</body></html>")
      ref = adapter.discover(dir).find { |r| r.id == "#{URN}phlm" }
      error = assert_raises(Nabu::ParseError) { adapter.parse(ref) }
      assert_match(/tPhilem_1\.htm: no verse rows/, error.message)
    end
  end

  # --- fetch (WebMock, no network) ---------------------------------------------------

  def test_fetch_reads_the_index_then_takes_the_pages_and_ledgers_the_refusals
    Dir.mktmpdir do |dir|
      stub_index
      (HELD - ["tPhilem_1.htm"]).each { |name| stub_page(name) }
      stub_request(:get, "#{PAGES}/t3Kings_1.htm").to_return(status: 404, body: "Page not found")
      stub_request(:get, "#{PAGES}/tFootnotes_3Kings.htm").to_return(status: 200, body: "<html>maintenance</html>")
      stub_request(:get, %r{#{PAGES}/t(Tob_1|Footnotes_Tob)\.htm}).to_return(status: 404, body: "Page not found")
      stub_request(:get, "#{PAGES}/tPhilem_1.htm").to_return(status: 503, body: "busy")
      report = adapter(timeout_backoff: 0).fetch(dir)
      assert File.file?(File.join(dir, "book", "index.html"))
      assert File.file?(File.join(dir, "book", "tGen_1.htm"))
      ledger = JSON.parse(File.read(File.join(dir, ".arak29-bible-crawl.json")))
      assert_equal %w[t3Kings_1.htm tFootnotes_Tob.htm tTob_1.htm], ledger["denied"].sort
      assert_empty ledger["no-text"], "a 200 that is no note page is no verdict"
      assert_equal 200, ledger.dig(Nabu::PacedCrawl::UNSERVED, "tFootnotes_3Kings.htm", "http_status"),
                   "a 200 that is no note page: recorded not served, asked again at the next sync"
      assert_empty ledger["server-error"]
      assert_equal 503, ledger.dig(Nabu::PacedCrawl::UNSERVED, "tPhilem_1.htm", "http_status"),
                   "a persistent 5xx: recorded not served, asked again at the next sync"
      assert_match(/index: 8 books, 10 chapter pages \+ 7 note pages/, report.notes)
      assert_equal %w[gen exod esth ps john].map { |osis| "#{URN}#{osis}" }, adapter.discover(dir).map(&:id),
                   "a book no chapter page of which was served mints nothing"
      assert_match(/Philem: awaiting the crawl — 1 of 2 pages held/, adapter.discovery_skips(dir).notes.join("\n"),
                   "a page not served is asked again: its book waits, it is not refused")
    end
  end

  def test_a_second_fetch_asks_only_for_what_is_missing
    Dir.mktmpdir do |dir|
      stub_index
      HELD.each { |name| stub_page(name) }
      stub_request(:get, %r{#{PAGES}/(t3Kings_1|tFootnotes_3Kings|tTob_1|tFootnotes_Tob)\.htm})
        .to_return(status: 404, body: "")
      adapter(only: %w[tGen_1.htm]).fetch(dir)
      assert_requested :get, "#{PAGES}/tGen_1.htm", times: 1
      assert_not_requested :get, "#{PAGES}/tJn_1.htm"
      adapter.fetch(dir)
      assert_requested :get, "#{PAGES}/tGen_1.htm", times: 1
      assert_requested :get, "#{PAGES}/tJn_1.htm", times: 1
    end
  end

  # The page test once accepted only the yellow Armenian cell, so every
  # deuterocanonical chapter page (blue cells) was ledgered "no-text" and
  # never asked again. One named release hands those pages back, once.
  def test_the_yellow_cell_release_selects_the_deuterocanons_chapter_pages_only
    rule = ADAPTER::YELLOW_CELL_RELEASE
    assert_equal "blue-cells-2026-12", rule.name
    assert_equal "no-text", rule.ledger_class
    picks = %w[tTob_1.htm t1Mac_16.htm t1Esdras_9.htm tSir_51.htm tGen_1.htm tFootnotes_Tob.htm tEsther_13_1.htm
               tFootnotes_3Kings.htm].select { |id| rule.select.call(id) }
    assert_equal %w[tTob_1.htm t1Mac_16.htm t1Esdras_9.htm tSir_51.htm], picks,
                 "chapter pages of the nine div.arm-blue books; never a note page, never another book"
    assert_equal [rule], ADAPTER.new.paced_crawls(Dir.tmpdir).values.first.releases
  end

  def test_a_sync_re_asks_the_pages_ledgered_under_the_yellow_cell_rule_once
    yellow_cell_ledgered do |dir|
      stub_index
      stub_page("tTob_1.htm")
      lines = []
      adapter.fetch(dir, progress: ->(line) { lines << line })
      assert_equal ["pages: re-asking 1 pages ledgered no-text under the yellow-cell rule " \
                    "(release blue-cells-2026-12)\n"], lines.grep(/re-asking/)
      assert_requested :get, "#{PAGES}/tTob_1.htm", times: 1
      assert File.file?(File.join(dir, "book", "tTob_1.htm"))
      ledger = JSON.parse(File.read(File.join(dir, ".arak29-bible-crawl.json")))
      assert_equal ["tFootnotes_3Kings.htm"], ledger["no-text"], "a note page is never released"
      assert_equal %w[t3Kings_1.htm], ledger["denied"]
      assert_equal 1, ledger.dig("released", "blue-cells-2026-12", "released")
      assert_includes adapter.discover(dir).map(&:id), "#{URN}tob", "the book completes"

      lines.clear
      adapter.fetch(dir, progress: ->(line) { lines << line })
      assert_empty lines.grep(/re-asking/), "a second sync releases nothing and says nothing"
      assert_requested :get, "#{PAGES}/tTob_1.htm", times: 1
    end
  end

  # The crawl seam (bin/nabu runs start crawl) builds the same lane: the
  # release is pending on the ledger (building writes nothing) and runs
  # with the lane's first slice, exactly as a sync's.
  def test_the_crawl_seam_runs_the_same_release_with_its_first_slice
    yellow_cell_ledgered do |dir|
      ledger_path = File.join(dir, ".arak29-bible-crawl.json")
      before = File.read(ledger_path)
      engine = adapter.paced_crawls(dir).fetch("pages")
      assert_equal({ "blue-cells-2026-12" => %w[tTob_1.htm] }, engine.pending_releases)
      refute Nabu::PacedCrawl.cone_done?(engine.last_slice) && engine.pending_releases.values.all?(&:empty?)
      assert_equal before, File.read(ledger_path), "building the lane writes nothing"

      stub_page("tTob_1.htm")
      lines = []
      report = adapter.paced_crawls(dir, progress: ->(line) { lines << line }).fetch("pages").slice!
      assert_equal 1, lines.grep(/re-asking 1 pages ledgered no-text/).size
      assert_equal 1, report.ok
      assert_equal 0, report.remaining[:after]
      assert_requested :get, "#{PAGES}/tTob_1.htm", times: 1
    end
  end

  # The crawl-list hook the trickle runner calls before its first slice:
  # a never-synced tree gets its index (one GET); a held one is left alone.
  def test_the_crawl_list_hook_fetches_the_index_only_when_none_is_held
    require_fixtures!
    Dir.mktmpdir do |dir|
      assert Nabu::PacedCrawl.seeds_census?(adapter)
      assert adapter.paced_crawls(dir).values.all?(&:universe_empty?), "a never-synced tree holds no list"
      stub_index
      lines = []
      note = adapter.ensure_crawl_census!(dir, progress: ->(line) { lines << line })
      assert_match(/\Aindex: 8 books, 10 chapter pages/, note)
      assert_match(/index: #{PAGES}/, lines.join)
      refute adapter.paced_crawls(dir).values.any?(&:universe_empty?), "the crawl now has its list"
      assert_nil adapter.ensure_crawl_census!(dir), "a held index is not fetched again"
      assert_requested :get, "#{PAGES}/", times: 1
      assert_empty Dir.children(File.join(dir, "book")) - ["index.html"], "the hook fetches no page"
    end
  end

  def test_the_crawl_list_hook_raises_when_the_index_lists_nothing
    Dir.mktmpdir do |dir|
      stub_request(:get, "#{PAGES}/").to_return(status: 200, body: "<html><body>maintenance</body></html>")
      error = assert_raises(Nabu::FetchError) { adapter.ensure_crawl_census!(dir) }
      assert_match(/the index lists no chapter page/, error.message)
    end
  end

  def test_an_index_listing_no_chapter_aborts_before_anything_lands
    Dir.mktmpdir do |dir|
      stub_request(:get, "#{PAGES}/").to_return(status: 200, body: "<html><body>maintenance</body></html>")
      error = assert_raises(Nabu::FetchError) { adapter.fetch(dir) }
      assert_match(/the index lists no chapter page/, error.message)
      refute File.exist?(File.join(dir, "book"))
    end
  end

  def test_an_index_far_shorter_than_the_held_one_aborts
    staged do |dir|
      held = File.read(File.join(dir, "book", "index.html"))
      short = held.sub(%r{<div class="arm"><h4>Սաղմոս.*?</div>}m, "")
                  .sub(%r{<div class="arm"><h4>Յովհաննէս.*?</div>}m, "")
      stub_request(:get, "#{PAGES}/").to_return(status: 200, body: short)
      error = assert_raises(Nabu::FetchError) { adapter.fetch(dir) }
      assert_match(/lists 7 chapter pages against 10 held/, error.message)
      assert_equal held, File.read(File.join(dir, "book", "index.html")), "the held index stays"
    end
  end

  # --- idempotency + registry ------------------------------------------------------------

  def test_double_load_is_idempotent
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: SLUG, name: "Arak29 Bible", adapter_class: ADAPTER.name,
                                        license_class: "nc")
    first = Nabu::Store::Loader.new(db: catalog, source: source)
                               .load_from(adapter, workdir: conformance_workdir, full: true)
    assert_equal 7, first.added
    assert_equal 0, first.errored
    counts = [catalog[:documents].count, catalog[:passages].count]
    assert_equal [7, 31 + 43 + 19 + 39 + 6 + 51 + 25 + 21], counts
    revisions = catalog[:documents].select_hash(:urn, :revision)
    Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: conformance_workdir, full: true)
    assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
    assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
  end

  def test_registry_resolves_the_source_wired
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry[SLUG]
    refute_nil entry
    assert_equal ADAPTER, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-13"
  end

  private

  def require_fixtures!
    return if Nabu::TestSupport.local_fixtures?(SLUG)

    skip "#{SLUG} local fixtures absent (no licence stated upstream — bytes live in local/fixtures/, never in git)"
  end

  def page(name)
    require_fixtures!
    File.join(FIXTURES, "book", name)
  end

  # A scratch copy of the canonical fixture tree.
  def staged
    require_fixtures!
    Dir.mktmpdir("arak29-bible-test") do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "."), dir)
      yield dir
    end
  end

  # The fixture tree as the yellow-cell crawl left it: Tob 1 answered and
  # ledgered "no-text", 3Kings refused, every other page held — the cone
  # recorded exhausted.
  def yellow_cell_ledgered
    staged do |dir|
      FileUtils.rm(File.join(dir, "book", "tTob_1.htm"))
      slice = { "name" => "pages", "at" => "2026-12-13T00:02:45Z", "classification" => "cone_exhausted",
                "census" => 17, "held" => { "before" => 14, "after" => 14 },
                "remaining" => { "before" => 0, "after" => 0 } }
      File.write(File.join(dir, ".arak29-bible-crawl.json"),
                 JSON.generate("denied" => %w[t3Kings_1.htm], "no-text" => %w[tFootnotes_3Kings.htm tTob_1.htm],
                               "timeout-stuck" => [], "server-error" => [], "last_slice" => slice))
      yield dir
    end
  end

  def stub_index
    stub_request(:get, "#{PAGES}/").to_return(status: 200, body: File.read(page("index.html")))
  end

  def stub_page(name)
    stub_request(:get, "#{PAGES}/#{name}").to_return(status: 200, body: File.binread(page(name)))
  end
end
