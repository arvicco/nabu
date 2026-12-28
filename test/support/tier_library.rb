# frozen_string_literal: true

require "json"
require "tmpdir"

# The tier-lane test rig: a small library in two tiers whose passage ids
# interleave the way the live library's do — a core run, a print run, a
# second core run — so a lane that reads one tier by rowid ranges is
# checked across a stretch of the other tier. Every passage carries the
# word "arma" and its lemma, so each lane has a match in both tiers.
#
#   poems  (core)  ids 1-2  "arma virumque cano", "arma gravi numero"
#   books  (print) ids 3-5  "arma virumque cano reprinted", "arma and the man",
#                           "of mans first disobedience arma"
#   hymns  (core)  ids 6    "arma dei"
#
# tier_library_tail! adds one more print passage after the tier table was
# built — the live tail a lane must read through the catalogue.
module TierLibrary
  TIER_SOURCES_YAML = <<~YAML
    books:
      adapter: TestAdapter
      tier: print
      tier_reason: "early-modern print: the books themselves"
    poems:
      adapter: TestAdapter
      tier: core
      tier_reason: "date line: all before 1500"
    hymns:
      adapter: TestAdapter
      tier: core
      tier_reason: "date line: all before 1500"
  YAML

  TIER_TEXTS = [
    ["poems", "arma virumque cano"], ["poems", "arma gravi numero"],
    ["books", "arma virumque cano reprinted"], ["books", "arma and the man"],
    ["books", "of mans first disobedience arma"],
    ["hymns", "arma dei"]
  ].freeze

  def tier_registry
    Dir.mktmpdir do |dir|
      path = File.join(dir, "sources.yml")
      File.write(path, TIER_SOURCES_YAML)
      return Nabu::SourceRegistry.load(path)
    end
  end

  # Seeds +catalog+ (sources, one document each, the passages in the
  # order above). Returns the catalog.
  def tier_library_seed(catalog)
    TIER_TEXTS.each { |slug, text| tier_library_passage(catalog, slug, text) }
    catalog
  end

  # One more passage of +slug+ (a later sync): its id lands past the tier
  # table's mark.
  def tier_library_passage(catalog, slug, text)
    source = catalog[:sources].where(slug: slug).get(:id) ||
             catalog[:sources].insert(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
    document = catalog[:documents].where(urn: "urn:nabu:#{slug}:d").get(:id) ||
               catalog[:documents].insert(source_id: source, urn: "urn:nabu:#{slug}:d", title: slug,
                                          language: "lat", content_sha256: slug, revision: 1, withdrawn: false)
    sequence = catalog[:passages].where(document_id: document).max(:sequence).to_i + 1
    tokens = text.split.map { |word| { "lemma" => word, "form" => word } }
    catalog[:passages].insert(document_id: document, urn: "urn:nabu:#{slug}:d:#{sequence}", sequence: sequence,
                              language: "lat", text: text, text_normalized: text, content_sha_raw: "#{slug}#{sequence}",
                              revision: 1, withdrawn: false, annotations_json: JSON.generate("tokens" => tokens))
  end

  def tier_scope(tier, catalog, registry = tier_registry)
    print = registry.tier_slugs("print")
    scope = Nabu::Query::TierScope.resolve(tier: tier, print_slugs: print)
    Nabu::Query::TierScope.bounded(scope, Nabu::Store::TierRuns.snapshot(catalog), print)
  end
end
