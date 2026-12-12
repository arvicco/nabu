# frozen_string_literal: true

require_relative "sefaria_lexicon_parser"
require_relative "../fetch/sefaria_lexicon_fetch"

module Nabu
  module Adapters
    # The shared base for a Sefaria lexicon shelf: one lexicon per source,
    # fetched out of Sefaria's public MongoDB dump by Nabu::SefariaLexiconFetch
    # and parsed by the sefaria-lexicon family (SefariaLexiconParser). A
    # subclass declares only what differs:
    #
    #   MANIFEST        - the Nabu::SourceManifest (upstream_url = the dump)
    #   LEXICON         - Sefaria's lexicon name ("BDB Dictionary") — the
    #                     parent_lexicon every entry document carries
    #   DICTIONARY_SLUG - the shelf slug
    #   TITLE           - the display title (names the gloss language)
    #   LANGUAGE        - the shelf language
    #
    # and may override #entry_language (a shelf whose entries differ in
    # language, Jastrow).
    #
    # == The route (read first-hand 2026-12-13)
    #
    # Sefaria's API serves lexicon entries one per request (/api/words/<w>,
    # /api/lexicon-entry/<lexicon>/<headword>; headword lists through
    # /api/words/completion/<prefix>/<lexicon>). For the five shelves that is
    # ~77,600 requests — at one request per 5 s, about 108 hours. The
    # Sefaria-Export bucket carries the lexicons' index schemas
    # (schemas/BDB.json, Jastrow.json …) but no entries. The only bulk route
    # is the public MongoDB dump (dump_small.tar.gz, 2.72 GB, refreshed
    # daily, world-readable by Sefaria's own upload job), of which a fetch
    # keeps just this lexicon (SefariaLexiconFetch). robots.txt
    # (www.sefaria.org, read 2026-12-13) disallows only /activity/ and the
    # login/register redirects.
    #
    # == Delivery grains (the fixture README names each)
    #
    # TAKEN: the lexicon's entry documents (lexicon_entry collection), one
    # DictionaryDocument per shelf. REJECTED: every other lexicon's entries
    # in the same collection (dropped by the fetch; a specimen rides each
    # fixture and is skipped by rule at parse, counted in discovery_skips);
    # the lexicon's front matter (Preface, Abbreviations …) — JaggedArray
    # text nodes of the Sefaria index, not lexicon entries, never in the
    # collection; the rest of the dump.
    class SefariaLexicon < Nabu::Adapter
      # Sefaria index title → shelf slug, for refs between the lexicons (a
      # ref names the index title: "BDB, אבה", "Jastrow, אָב II 1").
      DICTIONARIES = {
        "BDB" => "bdb-full",
        "BDB Aramaic" => "bdb-aramaic",
        "Jastrow" => "jastrow",
        "Klein Dictionary" => "klein",
        "Sefer HaShorashim" => "sefer-hashorashim"
      }.freeze

      # The shrink breaker: a refetch keeping fewer than this fraction of the
      # held entry count aborts (re-run with --force when intended).
      SHRINK_THRESHOLD = 0.5

      # SefariaLexiconParser keywords beyond the shared ones (a subclass
      # overrides: Jastrow's italic gloss).
      PARSER_OPTIONS = {}.freeze

      class << self
        def manifest
          self::MANIFEST
        end

        # Entries, not passages — SyncRunner/Rebuild load through
        # Store::DictionaryLoader (architecture §11).
        def content_kind = :dictionary

        # The probe HEADs the dump: reachability + Last-Modified drift vs the
        # pin (the dump is re-cut daily, so drift is the normal state; the
        # content sha decides whether a refetch changes anything).
        def remote_probe_strategy = :http_zip

        def http_probe_targets
          [Nabu::Adapter::HttpProbeTarget.new(
            label: SefariaLexiconFetch::ARCHIVE, zip_url: manifest.upstream_url, metadata_url: nil,
            state_subdir: "", state_file: SefariaLexiconFetch::STATE_FILE
          )]
        end
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = Dir.glob(File.join(workdir, "**", SefariaLexiconFetch::ENTRIES_FILE))
                  .reject { |candidate| candidate.include?("/#{ATTIC_DIRNAME}/") }.min
        return if path.nil?

        slug = self.class::DICTIONARY_SLUG
        yield Nabu::DocumentRef.new(
          source_id: manifest.id, id: "#{slug}:#{SefariaLexiconFetch::ENTRIES_FILE}",
          path: File.expand_path(path), metadata: { "dictionary" => slug }
        )
      end

      # Entry documents of another lexicon in the tree, counted (the fetch
      # keeps none; a fixture pins one specimen).
      def discovery_skips(workdir)
        ref = discover(workdir).first
        return Nabu::Adapter::DiscoverySkips.new if ref.nil?

        foreign = Hash.new(0)
        File.open(ref.path, "rb") do |io|
          BsonReader.each_document(io) do |document|
            name = document["parent_lexicon"]
            foreign[name] += 1 unless name == self.class::LEXICON
          end
        end
        notes = foreign.map do |name, count|
          "#{count} #{name} entr#{count == 1 ? 'y' : 'ies'}: skipped by rule — another lexicon"
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: foreign.values.sum, notes: notes)
      end

      def parse(document_ref)
        document = Nabu::DictionaryDocument.new(
          slug: self.class::DICTIONARY_SLUG, language: self.class::LANGUAGE,
          title: self.class::TITLE, canonical_path: document_ref.path
        )
        entries, = File.open(document_ref.path, "rb") { |io| parser.entries(io) }
        entries.each { |entry| document << entry }
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{manifest.id}: #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        result = SefariaLexiconFetch.sync!(
          lexicon: self.class::LEXICON, dir: workdir, url: manifest.upstream_url, progress: progress,
          guard: ->(held, fetched) { guard_shrink!(held, fetched, force: force) }
        )
        FetchReport.new(sha: result.sha, fetched_at: Time.now, notes: fetch_notes(result))
      rescue SefariaLexiconFetch::Error => e
        raise Nabu::FetchError, "#{manifest.id} fetch failed into #{workdir}: #{e.message}"
      end

      # The language of one entry document; the shelf language unless a
      # subclass knows better.
      def entry_language(_document) = nil

      private

      def parser
        SefariaLexiconParser.new(
          lexicon: self.class::LEXICON, language: self.class::LANGUAGE, dictionaries: DICTIONARIES,
          own_slug: self.class::DICTIONARY_SLUG, entry_language: method(:entry_language),
          **self.class::PARSER_OPTIONS
        )
      end

      def fetch_notes(result)
        return "dump not modified" if result.not_modified

        "#{result.entries} entries#{' (unchanged)' unless result.changed}"
      end

      def guard_shrink!(held, fetched, force:)
        return if force || held.zero? || fetched >= SHRINK_THRESHOLD * held

        raise Nabu::SyncAborted.new(existing_count: held, would_withdraw_count: held - fetched,
                                    threshold: SHRINK_THRESHOLD)
      end
    end
  end
end
