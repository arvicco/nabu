# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# The render-conformance suite (P35-6, dev-loop §6b rule 2 — the durable
# residue of the recalibration pass): every truncating surface announces
# what it hid, and every empty result under active filters explains itself.
# Silence that looks like completeness is a defect, not a default.
#
# Data-driven: one seeded corpus, one CASES table — a future surface joins
# by adding a row (argv + the announcement its render must carry). The rows
# pin TODAY's honesty vocabulary: plain search's filtered-walk note (and the
# lemma walk's completed page), the inner-window hint (the other search
# surfaces), the fuzzy scope line, the script-miss hint, define's P34-r2
# render-cap tail, list's shared enumeration tail, the H9 unreadable-
# annotations notes, and show --tokens' honest absences.
class RenderConformanceTest < Minitest::Test
  CASES = {
    # (--license, not --lang: P42-3 moved plain-search --lang into the MATCH,
    # where it cannot starve; license stays catalog-side and still must announce.)
    # Plain search no longer stops at an exhausted inner window: a page the
    # filters thinned is read from a window that held every match, or past
    # it completed by a corpus-order walk of the term's matches, so an
    # empty page is the truth and the render says how it was reached (a
    # walk cut by its ceiling names --scan: test/query/search_test).
    "search: a filter-emptied page explains how every match was read" =>
      [%w[search arma --license nc --limit 1],
       /filters thinned the ranked window — it held every match of the term/],
    # Every other lane follows the completed-walk rule (CatalogJoin#walked_page):
    # the window the filters thinned is read on, so the row beyond it is
    # found; a short page says these are all (or where the read stopped).
    "search --near: a filter-thinned window is completed, never a false empty" =>
      [%w[search arma --near cano --lang grc --limit 1], /urn:w:grc:1 \[grc\]/],
    # The lemma path walks the lemma's attestations the same way: the nc row
    # behind the exhausted window is reached, never hidden behind a hint (a
    # ceiling-cut walk names --scan: test/query/lemma_search_test).
    "search --lemma: a filter-thinned window is completed, never a false empty" =>
      [%w[search --lemma λέγω --license nc --limit 1], /urn:w:nc:1 \[grc\]  λέγω → εἶπας/],
    "search --fuzzy: a filter-thinned window is completed, never a false empty" =>
      [%w[search --fuzzy arma --lang grc --limit 1], /urn:w:grc:1 \[grc\]/],
    "search --fuzzy: every render names its documentary scope" =>
      [%w[search --fuzzy zzzz], /fuzzy index covers:/],
    "search --translations: a filter-thinned window is completed, never a false empty" =>
      [%w[search --translations arma --license nc --limit 1], /urn:w:sga:1 \[sga\]/],
    "search --translations: every render names the lane's scope" =>
      [%w[search --translations zzzz], /translations index covers: coptic-scriptorium 10 · corph 1/],
    "search --annotations: a filter-thinned window is completed, never a false empty" =>
      [%w[search --annotations arma --license nc --limit 1], /urn:w:k16:1 \[sl\]/],
    "search --annotations: every render names the lane's scope" =>
      # the rig's coptic-scriptorium/corph rows (seeded for the translations
      # lane) are declared annotation sources too: covered, zero layers
      [%w[search --annotations zzzz],
       /annotations index covers: cantus 10 · coptic-scriptorium 0 · corph 0 · korpus16 1/],
    "search --gloss-lines: a filter-thinned window is completed, never a false empty" =>
      [%w[search --gloss-lines arma --license nc --limit 1], /urn:w:hit:1 \[hit\]/],
    "search --translations: a short filtered page says these are all" =>
      [%w[search --translations arma --license nc --limit 5],
       /note: these are all: every match was read under the filters/],
    "search --gloss-lines: every render names the lane's scope" =>
      [%w[search --gloss-lines zzzz],
       Regexp.new("gloss-lines index covers: achemenet 0 · aes 0 · bhsa 10 · bialek-annals 0 · " \
                  "ceipom 0 · macula-greek 0 · rea 0 · tlhdig 1")],
    "search: a cross-script zero hit hints instead of missing silently" =>
      [%w[search ⰲⱏⱄⱅⰰ], /Glagolitic/],
    "define: the render cap announces its tail (P34-r2)" =>
      [%w[define μῆνις --limit 2], /… \d+ more entr(y|ies) match.*--long shows all/],
    "list SLUG --documents: the shared enumeration tail" =>
      [%w[list open --documents --limit 1], /… \d+ more — raise --limit \(0 = all\)/],
    "show: unreadable stored annotations say so (H9)" =>
      [%w[show urn:w:bad:1], /unreadable \(invalid JSON\) — skipped/],
    "show --tokens: an unannotated passage says so" =>
      [%w[show urn:w:grc:1 --tokens], /no token annotations stored for this passage/],
    "export: a dropped annotation lane is announced on its line (H9)" =>
      [%w[export --format jsonl], /annotations_error/]
  }.freeze

  def test_every_surface_announces_its_truncations_and_explains_its_empties
    with_conformance_corpus do |config|
      CASES.each do |name, (argv, announcement)|
        out = run_cli(config, argv)
        assert_match announcement, out,
                     "#{name}: expected the render of `nabu #{argv.join(' ')}` to announce itself"
      end
    end
  end

  private

  # In-process CLI run (the cli_test house pattern), returning stdout.
  def run_cli(config, argv)
    original = Nabu::Config.method(:load)
    Nabu::Config.define_singleton_method(:load) { |*, **| config }
    out, = capture_io do
      Nabu::CLI.start(argv)
    rescue SystemExit
      nil
    end
    out
  ensure
    Nabu::Config.define_singleton_method(:load, original)
  end

  # One corpus serving every row: the window-exhaustion shape (ten short lat
  # rows outrank one long grc row; an nc λέγω attestation beyond the lemma
  # window), a corrupt-annotations passage (H9), and four same-headword
  # dictionaries (the define render-cap tail). Fuzzy scope covers everything.
  def with_conformance_corpus
    Dir.mktmpdir("nabu-conformance") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources, config_path: "(test)"
      )
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      seed(catalog)
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext, fuzzy_slugs: %w[open nc])
      fulltext.disconnect
      catalog.disconnect
      yield config
    end
  end

  def seed(catalog)
    open_id = catalog[:sources].insert(slug: "open", name: "Open", adapter_class: "TestAdapter",
                                       license_class: "open", enabled: true)
    nc_id = catalog[:sources].insert(slug: "nc", name: "NC", adapter_class: "TestAdapter",
                                     license_class: "nc", enabled: true)
    lat = document(catalog, open_id, "urn:w:lat", "lat")
    10.times do |i|
      passage(catalog, lat, "urn:w:lat:#{i}", "arma virumque cano", i, "lat",
              tokens: [{ "lemma" => "λέγω", "form" => "λέγειν" }])
    end
    grc = document(catalog, open_id, "urn:w:grc", "grc")
    passage(catalog, grc, "urn:w:grc:1",
            "arma sits before cano yet far down the rank because this passage carries many more words",
            0, "grc")
    nc_doc = document(catalog, nc_id, "urn:w:nc", "grc")
    passage(catalog, nc_doc, "urn:w:nc:1", "εἶπας", 0, "grc",
            tokens: [{ "lemma" => "λέγω", "form" => "εἶπας" }])
    bad = document(catalog, open_id, "urn:w:bad", "grc")
    passage(catalog, bad, "urn:w:bad:1", "σῆμα κακόν", 0, "grc", raw_annotations: "{broken")
    seed_shelves(catalog, open_id)
    seed_translations(catalog)
    seed_annotations(catalog)
    seed_gloss_lines(catalog)
  end

  # The gloss-lines lane (Query::TokenGlosses slugs): ten short open
  # gloss lines outrank one long nc one — the same window-exhaustion
  # shape for search --gloss-lines; the passage text never carries the
  # query word, the token glosses do.
  def seed_gloss_lines(catalog)
    bhsa = catalog[:sources].insert(slug: "bhsa", name: "BHSA", adapter_class: "TestAdapter",
                                    license_class: "open", enabled: true)
    tlhdig = catalog[:sources].insert(slug: "tlhdig", name: "TLHdig", adapter_class: "TestAdapter",
                                      license_class: "nc", enabled: true)
    verses = document(catalog, bhsa, "urn:w:hbo", "hbo")
    10.times do |i|
      passage(catalog, verses, "urn:w:hbo:#{i}", "מלך", i, "hbo",
              tokens: [{ "form" => "מלך", "gloss" => "arma" }, { "form" => "שיר", "gloss" => "cano" }])
    end
    tablet = document(catalog, tlhdig, "urn:w:hit", "hit")
    long = "arma comes first and the long rest follows for many words ranking it below the short ones"
    passage(catalog, tablet, "urn:w:hit:1", "LUGAL", 0, "hit",
            tokens: long.split.map { |word| { "form" => "x", "gloss" => word } })
  end

  # The declared annotation layers lane (AnnotationKeys slugs): the same
  # window-exhaustion shape for search --annotations — the layer text
  # carries the query word, the passage text never does.
  def seed_annotations(catalog)
    cantus = catalog[:sources].insert(slug: "cantus", name: "Cantus", adapter_class: "TestAdapter",
                                      license_class: "open", enabled: true)
    korpus = catalog[:sources].insert(slug: "korpus16", name: "Korpus 16", adapter_class: "TestAdapter",
                                      license_class: "nc", enabled: true)
    chants = document(catalog, cantus, "urn:w:chant", "lat")
    10.times do |i|
      passage(catalog, chants, "urn:w:chant:#{i}", "presul", i, "lat", raw_annotations: '{"standardized":"arma cano"}')
    end
    page = document(catalog, korpus, "urn:w:k16", "sl")
    passage(catalog, page, "urn:w:k16:1", "beſeda", 0, "sl",
            raw_annotations: JSON.generate("notes" => ["arma comes first and the long rest follows " \
                                                       "for many words, ranking it below the short ones"]))
  end

  # The annotation-held translations lane (registry slugs, so the lane
  # indexes them): ten short open renderings outrank one long nc one —
  # the --license window-exhaustion shape for search --translations.
  def seed_translations(catalog)
    coptic = catalog[:sources].insert(slug: "coptic-scriptorium", name: "Coptic", adapter_class: "TestAdapter",
                                      license_class: "open", enabled: true)
    corph = catalog[:sources].insert(slug: "corph", name: "CorPH", adapter_class: "TestAdapter",
                                     license_class: "nc", enabled: true)
    cop = document(catalog, coptic, "urn:w:cop", "cop")
    10.times do |i|
      passage(catalog, cop, "urn:w:cop:#{i}", "ⲡⲛⲟⲩⲧⲉ", i, "cop", raw_annotations: '{"translation":"arma cano"}')
    end
    sga = document(catalog, corph, "urn:w:sga", "sga")
    passage(catalog, sga, "urn:w:sga:1", "dia", 0, "sga",
            raw_annotations: JSON.generate("translation" => "arma comes first and the long rest follows " \
                                                            "for many words, ranking it below the short ones"))
  end

  # Four dictionaries all defining the same headword — `define --limit 2`
  # must announce the two hidden entries (the P34-r2 lesson).
  def seed_shelves(catalog, source_id)
    4.times do |i|
      dict_id = catalog[:dictionaries].insert(source_id: source_id, slug: "dict#{i}",
                                              title: "Dictionary #{i}", language: "grc")
      catalog[:dictionary_entries].insert(
        dictionary_id: dict_id, urn: "urn:nabu:dict:dict#{i}:n1", entry_id: "n1",
        key_raw: "μῆνις", headword: "μῆνις",
        headword_folded: Nabu::Normalize.search_form("μῆνις", language: "grc"),
        gloss: "wrath", body: "μῆνις body #{i}", content_sha256: "x", revision: 1, withdrawn: false
      )
    end
  end

  def document(catalog, source_id, urn, language)
    catalog[:documents].insert(
      source_id: source_id, urn: urn, title: urn, language: language,
      content_sha256: "x", revision: 1, withdrawn: false
    )
  end

  def passage(catalog, doc_id, urn, text, sequence, language, tokens: nil, raw_annotations: nil)
    annotations = raw_annotations || JSON.generate({ "tokens" => tokens || [] })
    catalog[:passages].insert(
      document_id: doc_id, urn: urn, sequence: sequence, language: language,
      text: text, text_normalized: Nabu::Normalize.search_form(text, language: language),
      content_sha_raw: "x", revision: 1, withdrawn: false, annotations_json: annotations
    )
  end
end
