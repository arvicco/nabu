# frozen_string_literal: true

require "tmpdir"
require "fileutils"

# The shared checks for a dictionary shelf on the ProofreadIndexDictionary
# base (fr-wikisource-catholicon, en-wikisource-macbain): one Wikisource
# scan Index whose Page: namespace transcriptions are read page by page
# at every proofreading level that holds text (1–4; level 0, "without
# text", is skipped), an entry from a page below "proofread" marked with
# its text quality. A dictionary shelf serves
# entries, not passages, so — the GutenbergDictionaryChecks stance — this
# mirrors AdapterConformance for the dictionary shape: manifest and
# licence, the page refs (nothing before a fetch), every rejected page
# counted with its note, discover→parse round-trip, entry-id uniqueness
# and stability across two independent passes, NFC output, the api.php
# fetch (WebMock), and the DictionaryLoader contract.
#
# Hooks:
#
#   proofread_adapter_class -> the ProofreadIndexDictionary subclass
#   proofread_slug          -> the shelf slug (= manifest id)
#   proofread_language      -> the stored language tag
#   proofread_api           -> the wiki's api.php URL
#   proofread_ref_pages     -> the scan pages the fixture admits, in order
#   proofread_skips         -> the expected skipped_by_rule count
#   proofread_entry_count   -> the fixture's entry count
#   proofread_unproofread_page -> a held not-proofread (level 1) page that
#                              starts entries
module ProofreadDictionaryChecks
  def proofread_fixtures = Nabu::TestSupport.fixtures(proofread_slug)

  def proofread_adapter = proofread_adapter_class.new(delay: 0)

  def proofread_documents(dir = proofread_fixtures)
    adapter = proofread_adapter
    adapter.discover(dir).map { |ref| adapter.parse(ref) }
  end

  def proofread_entries(dir = proofread_fixtures) = proofread_documents(dir).flat_map(&:entries)

  def proofread_entry(id, dir = proofread_fixtures)
    proofread_entries(dir).find { |entry| entry.entry_id == id } or flunk("no entry #{id.inspect}")
  end

  def test_manifest_identifies_the_shelf
    manifest = proofread_adapter_class.manifest
    assert_kind_of Nabu::SourceManifest, manifest
    assert_equal proofread_slug, manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(/Creative Commons Attribution-ShareAlike/, manifest.license, "the footer, verbatim")
    assert_equal "wikisource-proofread", manifest.parser_family
    assert_equal :dictionary, proofread_adapter_class.content_kind
  end

  def test_discover_yields_one_ref_per_admitted_page_and_nothing_before_a_fetch
    refs = proofread_adapter.discover(proofread_fixtures).to_a
    assert_equal(proofread_ref_pages.map { |n| "#{proofread_slug}:p#{n}" }, refs.map(&:id))
    assert(refs.all? { |ref| ref.source_id == proofread_slug })
    Dir.mktmpdir { |empty| assert_empty proofread_adapter.discover(empty).to_a }
  end

  def test_every_rejected_page_is_counted_with_its_note
    skips = proofread_adapter.discovery_skips(proofread_fixtures)
    assert_equal proofread_skips, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |note| note.match?(/outside the dictionary body/) })
    refute(skips.notes.any? { |note| note.match?(/not proofread/) }, "a not-proofread page is read, not skipped")
  end

  def test_parse_yields_dictionary_documents_in_the_shelf_language
    documents = proofread_documents
    assert(documents.all?(Nabu::DictionaryDocument))
    assert(documents.all? { |document| document.slug == proofread_slug && document.language == proofread_language })
    assert_equal proofread_entry_count, documents.sum(&:size)
  end

  def test_entry_ids_are_unique_and_stable_across_independent_passes
    first = proofread_entries.map(&:entry_id)
    assert_equal first.uniq, first
    assert_equal first, proofread_entries.map(&:entry_id)
  end

  def test_entry_output_is_nfc_non_empty_and_free_of_wiki_markup
    proofread_entries.each do |entry|
      [entry.headword, entry.body, entry.gloss].compact.each do |text|
        assert text.unicode_normalized?(:nfc)
        refute_match(/\{\{|\}\}|''|\[\[|<\w/, text, "markup left in #{entry.entry_id}: #{text}")
      end
      refute_empty entry.body
      refute_empty entry.headword_folded
      assert_includes ["not proofread", "proofread", "validated"], entry.annotations["quality"]
      assert_kind_of Integer, entry.annotations["page"]
    end
  end

  # The text quality a reader sees on the define card: an entry read
  # from a page below "proofread" carries text_nature (projected as an
  # entry facet, config/facet_map.yml); a proofread or validated entry
  # carries none.
  def test_an_entry_from_a_not_proofread_page_is_marked_with_its_text_quality
    entries = proofread_entries
    unproofread = entries.select { |entry| entry.annotations["page"] == proofread_unproofread_page }
    refute_empty unproofread
    unproofread.each do |entry|
      assert_equal "not proofread", entry.annotations["quality"]
      assert_equal "not-proofread", entry.annotations["text_nature"]
    end
    proofread = entries.select { |entry| %w[proofread validated].include?(entry.annotations["quality"]) }
    refute_empty proofread
    proofread.each { |entry| refute entry.annotations.key?("text_nature"), entry.entry_id }
  end

  def test_the_text_quality_mark_rides_the_define_card_as_an_entry_facet
    map = Nabu::FacetMap.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "facet_map.yml"))
    assert_equal({ "text_nature" => "text_nature" }, map.entry_fields_for(proofread_slug))
  end

  # A page without text (level 0) never reaches parse, even when its
  # envelope is held; it is counted with its note.
  def test_a_held_page_without_text_is_not_parsed
    Dir.mktmpdir do |dir|
      fixture_copy_with_quality(dir, proofread_unproofread_page, 0)
      refute(proofread_entries(dir).any? { |entry| entry.annotations["page"] == proofread_unproofread_page })
      skips = proofread_adapter.discovery_skips(dir)
      assert_equal proofread_skips + 1, skips.skipped_by_rule
      assert(skips.notes.any? { |note| note.match?(/\A1 body page\(s\) without text \(level 0\)/) })
    end
  end

  def test_fetch_lists_the_index_then_reads_body_pages_by_pageid_and_skips_unchanged_ones
    index = JSON.parse(File.read(File.join(proofread_fixtures, "index.json")))
    held = Dir.glob(File.join(proofread_fixtures, "pages", "*.json")).to_h do |path|
      envelope = JSON.parse(File.read(path))
      [envelope.fetch("pageid"), envelope]
    end
    listing = index.fetch("pages").map do |row|
      { "pageid" => row["pageid"], "ns" => 104, "title" => row["title"], "lastrevid" => row["revid"],
        "proofread" => { "quality" => row["quality"] } }
    end
    stub_request(:get, /#{Regexp.escape(proofread_api)}.*generator=proofreadpagesinindex/)
      .to_return(body: JSON.generate("batchcomplete" => true, "query" => { "pages" => listing }))
    asked = []
    stub_request(:get, /#{Regexp.escape(proofread_api)}.*pageids=/).to_return do |request|
      ids = URI.decode_www_form(URI(request.uri.to_s).query).to_h.fetch("pageids").split("|").map(&:to_i)
      asked << ids
      pages = ids.filter_map do |id|
        envelope = held[id] or next
        { "pageid" => id, "ns" => 104, "title" => envelope["title"],
          "revisions" => [{ "revid" => envelope["revid"], "timestamp" => envelope["timestamp"],
                            "slots" => { "main" => { "content" => envelope["wikitext"] } } }] }
      end
      { body: JSON.generate("batchcomplete" => true, "query" => { "pages" => pages }) }
    end

    Dir.mktmpdir do |workdir|
      report = proofread_adapter.fetch(workdir)
      assert_match(/\A\h{64}\z/, report.sha)
      body = proofread_adapter_class::BODY
      body_ids = index.fetch("pages").select { |row| body.cover?(row["n"]) }.map { |row| row["pageid"] }
      assert_equal body_ids.sort, asked.flatten.sort, "every body page and only body pages are read"
      assert(asked.all? { |batch| batch.size <= Nabu::WikiFetch::CONTENT_BATCH })
      assert_equal(proofread_ref_pages, proofread_adapter.discover(workdir).map { |ref| ref.id[/\d+\z/].to_i })
      assert_equal proofread_entry_count, proofread_entries(workdir).size

      asked.clear
      assert_equal report.sha, proofread_adapter.fetch(workdir).sha
      missing = body_ids - held.keys
      assert_equal missing.sort, asked.flatten.sort, "unchanged revids are never re-read"
    end
  end

  def test_fetch_wraps_http_failure_in_fetch_error
    stub_request(:get, /#{Regexp.escape(proofread_api)}/).to_return(status: 503)
    Dir.mktmpdir { |workdir| assert_raises(Nabu::FetchError) { proofread_adapter.fetch(workdir) } }
  end

  def test_loading_the_fixture_twice_is_idempotent_with_stable_urns
    db = store_test_db
    source = Nabu::Store::Source.create(
      slug: proofread_slug, name: proofread_slug, adapter_class: proofread_adapter_class.name,
      license: proofread_adapter_class.manifest.license, license_class: "attribution"
    )
    load = lambda do
      Nabu::Store::DictionaryLoader.new(db: db, source: source)
                                   .load_from(proofread_adapter, workdir: proofread_fixtures)
    end
    assert_equal 0, load.call.errored
    urns = db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
    load.call
    assert_equal urns, db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
    assert_equal proofread_entry_count, urns.size
  end

  def test_registry_row_is_wired_with_manual_sync_policy
    entry = Nabu::SourceRegistry.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "sources"))[proofread_slug]
    refute_nil entry, "config/sources/ registers #{proofread_slug}"
    assert_equal proofread_adapter_class, entry.adapter_class
    assert_equal "manual", entry.sync_policy
    assert entry.wired, "wired after the verified first sync"
  end

  # A copy of the fixture tree with +n+'s envelope (and its index row)
  # set to proofreading level +quality+ — real pages, a changed verdict.
  def fixture_copy_with_quality(dir, page, quality)
    FileUtils.cp_r(File.join(proofread_fixtures, "."), dir)
    path = File.join(dir, "pages", "#{page}.json")
    envelope = JSON.parse(File.read(path))
    envelope["quality"] = quality
    envelope["wikitext"] = envelope["wikitext"].sub(/level="\d"/, %(level="#{quality}"))
    File.write(path, JSON.generate(envelope))
    dir
  end
end
