# frozen_string_literal: true

require_relative "wiktionary_jsonl_parser"
require_relative "wiktextract_shelf"

module Nabu
  module Adapters
    # The shared per-language kaikki.org shelf base (P99-7): the
    # wiktionary-cu/bo/sux mold — one kaikki per-language JSONL extraction
    # of English Wiktionary as one dictionary shelf (parser family
    # wiktionary-jsonl, descendants minted as reflexes) —
    # extracted into ONE class now that the mold has its fourth and fifth
    # occupants. A subclass declares only the facts that differ:
    #
    #   MANIFEST         - the Nabu::SourceManifest (id, kaikki URL, the
    #                      verbatim dual-license statement)
    #   LANG_CODE        - the Wiktionary lang_code the shelf's records carry
    #                      (the wiktextract split key)
    #   FILENAME         - the file name discover globs for (the kaikki
    #                      per-language artifact name, kept)
    #   DICTIONARY_SLUG  - the shelf slug (= manifest id, by convention)
    #   LANGUAGE         - the stored language tag (639-3 where one exists)
    #   TITLE            - the DictionaryDocument display title
    #
    # The registry constructs one adapter CLASS per source
    # (SourceRegistry#build_adapter → arg-less .new), so per-source config
    # lives in these class constants rather than initializer arguments.
    # The three elder occupants (wiktionary-cu, wiktionary-bo,
    # wiktionary-sux) predate the base and keep their own copies of the
    # mold — folding them in is a separate refactor, not a rider.
    #
    # THE ROUTE: kaikki labels its per-language JSONL files "DEPRECATED,
    # will be removed in the near future" (wiktextract issue #1178), so
    # the family reads the raw extraction instead: the wiktextract module
    # downloads it once and splits it by lang_code, and a shelf's fetch
    # places its language's split under FILENAME (WiktextractShelf; the
    # Wiktextract class note has kaikki's wording and the sizes). The
    # file name, the document id and the entry URNs are what the
    # per-language GET produced. A subclass's MANIFEST still names the
    # language's kaikki listing (the per-language file of the retired
    # route on the elder shelves); the fetch never reads it.
    #
    # LICENSE, verbatim kaikki.org/dictionary/ "Copyright and license":
    # "This data is made available under the same licenses as Wiktionary -
    # both CC-BY-SA and GFDL." → license_class "attribution"; wiktextract
    # asks for an academic citation (Ylönen, LREC 2022) — in 02-sources.
    class WiktionaryKaikki < Nabu::Adapter
      # The verbatim kaikki dual-license statement every subclass manifest
      # carries.
      LICENSE = "CC-BY-SA + GFDL (verbatim kaikki.org/dictionary/: \"This data is made available " \
                "under the same licenses as Wiktionary - both CC-BY-SA and GFDL.\")"

      class << self
        def manifest
          self::MANIFEST
        end

        # Entries, not passages — SyncRunner/Rebuild load through
        # Store::DictionaryLoader (architecture §11).
        def content_kind = :dictionary

        # The parser runs with `reflexes: true`: worded descendants become
        # dictionary_reflexes rows (the P14-1 crosswalk). Health checks
        # this promise (P18-7).
        def reflex_bearing? = true

        # The probe HEADs the shared dump: reachability + Last-Modified
        # drift vs the shelf's placement pin (a newer dump reads behind).
        def remote_probe_strategy = :http_zip

        def http_probe_targets
          [WiktextractShelf.probe_target(label: self::FILENAME)]
        end

        # The Wiktionary lang_codes this shelf reads from the split.
        def wiktextract_codes = [self::LANG_CODE]

        # The form-of opt-in (default off: every held shelf mints its
        # form-of records as entries, ids unchanged). A shelf that declares
        # it true leaves the records whose senses are ALL form-of pointers
        # unminted and counts them as skipped by rule (discovery_skips) —
        # its inflected forms are answered by the lemma layer. A record
        # mixing lemma and form-of senses is kept whole.
        def skip_form_of_only? = false
      end

      FORM_OF_NOTE = "form-of-only records skipped by rule: inflected forms are answered by the lemma layer"

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        Dir.glob(File.join(workdir, "**", self.class::FILENAME)).first(1).each do |path|
          yield Nabu::DocumentRef.new(
            source_id: manifest.id,
            id: "#{self.class::DICTIONARY_SLUG}:#{self.class::FILENAME}",
            path: File.expand_path(path),
            metadata: { "dictionary" => self.class::DICTIONARY_SLUG }
          )
        end
      end

      # The form-of opt-in's census: one aggregated note naming the count
      # (a pass over the placed file that parses only the lines naming
      # form-of). Off: nothing skipped.
      def discovery_skips(workdir)
        return Nabu::Adapter::DiscoverySkips.new unless self.class.skip_form_of_only?

        ref = discover(workdir).first or return Nabu::Adapter::DiscoverySkips.new
        count = WiktionaryJsonlParser.count_form_of_only(ref.path)
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: count, unrecognized: 0,
                                          notes: count.zero? ? [] : ["#{count} #{FORM_OF_NOTE}"])
      end

      def parse(document_ref)
        document = Nabu::DictionaryDocument.new(
          slug: self.class::DICTIONARY_SLUG, language: self.class::LANGUAGE,
          title: self.class::TITLE, canonical_path: document_ref.path
        )
        WiktionaryJsonlParser.new(language: self.class::LANGUAGE, reflexes: true, etymons: true,
                                  skip_form_of: self.class.skip_form_of_only?)
                             .entries(document_ref.path).each { |entry| document << entry }
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{manifest.id}: #{document_ref.id}: #{e.message}"
      end

      # No network: the language's split of the wiktextract dump, placed
      # under FILENAME (nothing is ever deleted, so no breaker runs).
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        WiktextractShelf.fetch!(
          source_id: manifest.id, workdir: workdir, progress: progress,
          placements: [WiktextractShelf::Placement.new(code: self.class::LANG_CODE, subdir: "",
                                                       filename: self.class::FILENAME)]
        )
      end
    end
  end
end
