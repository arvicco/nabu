# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require "zlib"

# The shared fixture library of the plan census (test/plan_budgets_test.rb):
# a real `Nabu::Rebuild` over a handful of sources' own checked-in
# fixtures — real adapters, real loader, real index and builder stages —
# at a SCALE. At scale k every document (and every dictionary entry) is
# loaded k times, the copies under derived urns, so the library is the
# same library k-fold: the same sources, the same languages, k times the
# rows. A reader command whose statement count grows with k reads row by
# row.
#
# Built once per process per scale (a rebuild of these fixtures takes a
# few seconds) and removed at exit.
module PlanLibrary
  # slug => [adapter class, fixture path under test/fixtures, adapter flags]
  SOURCES = {
    "perseus-greek" => ["Nabu::Adapters::Perseus", "perseus/greekLit", { "translations" => true }],
    "perseus-latin" => ["Nabu::Adapters::PerseusLatin", "perseus/latinLit", { "translations" => true }],
    "proiel" => ["Nabu::Adapters::Proiel", "proiel", {}],
    # One source stands in the print tier, so the search lanes' tier
    # reads (default core, --tier print, --tier all) are planned as on
    # the live library, whose 21 print sources sit between core runs.
    "glaux" => ["Nabu::Adapters::Glaux", "glaux",
                { "tier" => "print", "tier_reason" => "early-modern print: the plan library's print stand-in" }],
    "sblgnt" => ["Nabu::Adapters::Sblgnt", "sblgnt", {}],
    "wulfila" => ["Nabu::Adapters::Wulfila", "wulfila/release", {}],
    "suttacentral" => ["Nabu::Adapters::Suttacentral", "suttacentral", { "translations" => true }],
    "lexica" => ["Nabu::Adapters::Lexica", "lexica", {}],
    "pleiades" => ["Nabu::Adapters::Pleiades", "pleiades", {}],
    "dprr" => ["Nabu::Adapters::Dprr", "dprr", {}],
    # Old Korean songs inside a Literary Chinese book: the one language
    # the library holds only inside documents of another language, so the
    # language card's listing of such documents is planned as on the live
    # library (`language oko`).
    "cbeta" => ["PlanLibrary::HyangchalStandIn", "hyangchal", {}]
  }.freeze

  # The CBETA Samguk yusa trim (test/fixtures/hyangchal) read under the
  # real document's urn, its two songs restaged as Old Korean by the
  # hyangchal posture — the CBETA reader's parse, minus the canon layout
  # its discovery walks.
  class HyangchalStandIn < Nabu::Adapter
    URN = "urn:nabu:cbeta:T49n2039"
    FILE = "T49n2039-xu.xml"
    MANIFEST = Nabu::SourceManifest.new(id: "cbeta", name: "CBETA (plan library stand-in)", license: "CC BY-NC-SA 4.0",
                                        license_class: "nc", upstream_url: "https://github.com/cbeta-org/xml-p5",
                                        parser_family: "cbeta-tei")

    def self.manifest = MANIFEST

    def discover(workdir, &block)
      return enum_for(:discover, workdir) unless block

      block.call(Nabu::DocumentRef.new(source_id: "cbeta", id: URN, path: File.join(workdir, FILE),
                                       metadata: { "canon" => "T" }))
    end

    def parse(ref)
      songs = Nabu::Adapters::Hyangchal.songs_for(URN).select { |song| %w[處容歌 薯童謠].include?(song.name) }
      document = Nabu::Adapters::CbetaTeiParser.new.parse(ref.path, urn: ref.id, canon: "T")
      Nabu::Adapters::Hyangchal.restage(document, songs: songs)
    end
  end

  # The Pleiades gazetteer is read from the synced gzip dump; the fixture
  # holds its JSON, gzipped into the library's own canonical folder.
  PLEIADES_DUMP = "pleiades-places.json.gz"

  # The derived urn of copy +copy+ (copy 1 is the original).
  def self.copy_urn(urn, copy) = copy == 1 ? urn : "#{urn}x#{copy}"

  # A scaled subclass of +base+: discover yields every ref +copies+
  # times; parse re-mints the copies under derived urns.
  def self.scaled(base, copies)
    Class.new(base) do
      # The base's own discover with a block (its enum_for would re-enter
      # this override); an adapter that returns a list instead of yielding
      # is read from the return value.
      define_method(:discover) do |workdir, &block|
        refs = []
        returned = super(workdir) { |ref| refs << ref }
        refs = returned.to_a if refs.empty? && returned.is_a?(Array)
        all = refs + (2..copies).flat_map do |copy|
          refs.map do |ref|
            ref.with(id: PlanLibrary.copy_urn(ref.id, copy),
                     metadata: ref.metadata.merge("plan_copy" => copy, "plan_original" => ref.id))
          end
        end
        block ? all.each(&block) : all
      end

      define_method(:parse) do |ref|
        copy = ref.metadata["plan_copy"]
        return super(ref) unless copy

        original = ref.with(id: ref.metadata["plan_original"],
                            metadata: ref.metadata.except("plan_copy", "plan_original"))
        PlanLibrary.recopy(super(original), copy)
      end
    end
  end

  def self.recopy(parsed, copy)
    case parsed
    when Nabu::Document then recopy_document(parsed, copy)
    when Nabu::DictionaryDocument then recopy_dictionary(parsed, copy)
    else parsed
    end
  end

  def self.recopy_document(document, copy)
    urn = copy_urn(document.urn, copy)
    fresh = Nabu::Document.new(urn: urn, language: document.language, title: document.title,
                               canonical_path: document.canonical_path, metadata: document.metadata,
                               license_override: document.license_override)
    document.passages.each do |passage|
      passage_urn = if passage.urn.start_with?(document.urn)
                      urn + passage.urn.delete_prefix(document.urn)
                    else
                      copy_urn(passage.urn, copy)
                    end
      fresh << passage.with(urn: passage_urn)
    end
    fresh
  end

  def self.recopy_dictionary(dictionary, copy)
    fresh = Nabu::DictionaryDocument.new(slug: dictionary.slug, language: dictionary.language,
                                         title: dictionary.title,
                                         canonical_path: "#{dictionary.canonical_path}#copy#{copy}")
    dictionary.each { |entry| fresh << entry.with(entry_id: copy_urn(entry.entry_id, copy)) }
    fresh
  end

  @libraries = {}

  # The Nabu::Config of the library at +scale+, built on first use.
  def self.config(scale:)
    @libraries[scale] ||= build(scale)
  end

  def self.build(scale)
    root = Dir.mktmpdir("nabu-plan-library-#{scale}x")
    at_exit { FileUtils.remove_entry(root) if File.directory?(root) && !ENV["NABU_PLAN_KEEP"] }
    canonical = File.join(root, "canonical")
    FileUtils.mkdir_p(canonical)
    yaml = SOURCES.each_with_object({}) do |(slug, (klass, path, flags)), sources|
      FileUtils.ln_s(Nabu::TestSupport.fixtures(path), File.join(canonical, slug)) unless slug == "pleiades"
      const = "Scaled#{scale}#{slug.split('-').map(&:capitalize).join}"
      PlanLibrary.const_set(const, scaled(Object.const_get(klass), scale)) unless PlanLibrary.const_defined?(const,
                                                                                                             false)
      sources[slug] = { "adapter" => "PlanLibrary::#{const}", "wired" => true }.merge(flags)
    end
    pleiades = File.join(canonical, "pleiades")
    FileUtils.mkdir_p(pleiades)
    Zlib::GzipWriter.open(File.join(pleiades, PLEIADES_DUMP)) do |gz|
      gz.write(File.read(File.join(Nabu::TestSupport.fixtures("pleiades"), "dump.json")))
    end
    sources_path = File.join(root, "sources.yml")
    File.write(sources_path, YAML.dump(yaml))
    FileUtils.ln_s(Nabu::TestSupport.fixtures("nabu-lects"), File.join(canonical, "nabu-lects"))
    # The sign list, laid out as the module holds it, so the cuneiform
    # sign card is read too.
    osl = File.join(canonical, Nabu::SignList::SLUG)
    FileUtils.mkdir_p(File.join(osl, File.dirname(Nabu::SignList::ASL_FILE)))
    FileUtils.ln_s(File.join(Nabu::TestSupport.fixtures("osl"), "osl.asl"), File.join(osl, Nabu::SignList::ASL_FILE))
    FileUtils.ln_s(File.join(Nabu::TestSupport.fixtures("osl"), "00etc"), File.join(osl, "00etc"))
    # The project definition is the repository's own (read, never
    # written): alignments, axes, postures, lect rules.
    project = File.join(Nabu::Config::PROJECT_ROOT, "config")
    config = Nabu::Config.new(canonical_dir: canonical, db_dir: File.join(root, "db"),
                              local_dir: File.join(root, "local"), sources_path: sources_path,
                              config_path: File.join(project, "nabu.yml"),
                              alignments_path: File.join(project, "alignments.yml"),
                              display_path: File.join(project, "display.yml"))
    Nabu::Rebuild.new(config: config, registry: Nabu::SourceRegistry.load(sources_path), parse_workers: 1).run
    forget_statistics(config.db_dir)
    save_result_set(config)
    config
  end

  # One saved result set in the library's own save area, so `rerun` runs
  # a saved search on the library and reads its library state, as a
  # reader's rerun does (the record is the reader's own, never derived).
  def self.save_result_set(config)
    record = Nabu::Query::SavedSet::Record.new(
      name: "logos", command: "search", arguments: ["λόγος"], options: { "limit" => 2 },
      command_line: "nabu search λόγος --limit 2", saved_on: "2026-12-27", nabu_version: Nabu::VERSION,
      state_id: nil, state_since: nil, total: 0, addresses: []
    )
    Nabu::SavedSetShelf.new(dir: Nabu::SavedSetShelf.dir(config)).write(record)
  end

  # The rebuild's ANALYZE measures a few dozen documents, and SQLite plans
  # a table of forty rows by reading it whole — a plan the live library
  # (millions of rows) never gets. Without statistics the planner assumes
  # large tables and plans from the schema alone, the same way at every
  # scale; the live library's own plans are read by `rake plans:live`.
  def self.forget_statistics(db_dir)
    Dir[File.join(db_dir, "*.sqlite3")].each do |path|
      db = SQLite3::Database.new(path)
      db.execute("DROP TABLE IF EXISTS sqlite_stat1")
      db.execute("DROP TABLE IF EXISTS sqlite_stat4")
    ensure
      db&.close
    end
  end
end
