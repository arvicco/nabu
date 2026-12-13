# frozen_string_literal: true

require "fileutils"
require "json"

require_relative "sefaria_lexicon_parser"
require_relative "sefaria_lexicons"

module Nabu
  module Adapters
    # The shared base for a Sefaria lexicon shelf: one lexicon per source,
    # read out of the sefaria-lexicons module's tree (the one shared download
    # of Sefaria's public MongoDB dump; Adapters::SefariaLexicons) and parsed
    # by the sefaria-lexicon family (SefariaLexiconParser). A subclass
    # declares only what differs:
    #
    #   MANIFEST        - the Nabu::SourceManifest (upstream_url = the dump)
    #   LEXICON         - Sefaria's lexicon name ("BDB Dictionary") — the
    #                     parent_lexicon every entry document carries
    #   DICTIONARY_SLUG - the shelf slug (= the source slug)
    #   TITLE           - the display title (names the gloss language)
    #   LANGUAGE        - the shelf language
    #
    # and may override #entry_language (a shelf whose entries differ in
    # language, Jastrow) and PARSER_OPTIONS.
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
    # daily, world-readable by Sefaria's own upload job), downloaded ONCE by
    # the sefaria-lexicons module for every shelf. robots.txt
    # (www.sefaria.org, read 2026-12-13) disallows only /activity/ and the
    # login/register redirects.
    #
    # == The shelf's tree
    #
    # discover yields the module's lexicon_entry.bson (canonical/
    # sefaria-lexicons/, beside the shelf's own dir); parse streams it and
    # keeps this lexicon's documents. The shelf's fetch is offline: it
    # refuses when the module is not fetched (the one command named) and
    # otherwise writes PIN_FILE into the shelf's own dir — the module's
    # content sha, the dump's Last-Modified and this lexicon's entry count —
    # so the shelf's canonical identity moves exactly when the module's
    # content does (re-pinned at the shelf's next sync).
    #
    # == Delivery grains (the module fixture README names each)
    #
    # TAKEN: the lexicon's entry documents (lexicon_entry collection), one
    # DictionaryDocument per shelf. REJECTED: every other lexicon's entries
    # in the same collection (skipped by rule at parse, counted in
    # discovery_skips per lexicon); the lexicon's front matter (Preface,
    # Abbreviations …) — JaggedArray text nodes of the Sefaria index, not
    # lexicon entries, never in the collection; the rest of the dump.
    class SefariaLexicon < Nabu::Adapter
      # Sefaria index title → shelf slug, for refs between the lexicons (a
      # ref names the index title: "BDB, אבה", "Jastrow, אָב II 1").
      DICTIONARIES = {
        "BDB" => "bdb-full",
        "BDB Aramaic" => "bdb-aramaic",
        "Jastrow" => "jastrow",
        "Klein Dictionary" => "klein",
        "Sefer HaShorashim" => "sefer-hashorashim",
        "Ben Yehuda Dictionary" => "ben-yehuda-dictionary",
        "A Dictionary of the Talmud" => "krupnik"
      }.freeze

      PIN_FILE = ".sefaria-lexicons.json"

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

        # The shelf's fetch writes only its pin.
        def materialized_paths = [PIN_FILE]

        # The probe HEADs the dump; drift is read from the shelf's pin.
        def remote_probe_strategy = :http_zip

        def http_probe_targets
          [Nabu::Adapter::HttpProbeTarget.new(
            label: SefariaLexiconFetch::ARCHIVE, zip_url: SefariaLexiconFetch::DUMP_URL, metadata_url: nil,
            state_subdir: "", state_file: PIN_FILE
          )]
        end
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(SefariaLexicons.dir_for(workdir), SefariaLexiconFetch::ENTRIES_FILE)
        return unless File.file?(path)

        slug = self.class::DICTIONARY_SLUG
        yield Nabu::DocumentRef.new(
          source_id: manifest.id, id: "#{slug}:#{SefariaLexiconFetch::ENTRIES_FILE}",
          path: path, metadata: { "dictionary" => slug }
        )
      end

      # The other lexicons' documents in the module's file, per lexicon —
      # from the module's pin when it carries the census, else counted.
      def discovery_skips(workdir)
        ref = discover(workdir).first
        return Nabu::Adapter::DiscoverySkips.new if ref.nil?

        foreign = lexicon_census(ref.path).reject { |name, _| name == self.class::LEXICON }
        notes = foreign.sort.map do |name, count|
          "#{count} #{name} entr#{count == 1 ? 'y' : 'ies'}: skipped by rule — another lexicon"
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: foreign.values.sum, notes: notes)
      end

      def parse(document_ref)
        document = Nabu::DictionaryDocument.new(
          slug: self.class::DICTIONARY_SLUG, language: self.class::LANGUAGE,
          title: self.class::TITLE, canonical_path: document_ref.path
        )
        entries, = SourceRead.binary_file(document_ref.path) { |io| parser.entries(io) }
        entries.each { |entry| document << entry }
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{manifest.id}: #{document_ref.id}: #{e.message}"
      end

      # Offline: the module must be fetched; the shelf pins what it holds.
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        module_dir = SefariaLexicons.dir_for(workdir)
        held = SefariaLexiconFetch.state(module_dir)
        entries = held.fetch("lexicons", {}).fetch(self.class::LEXICON, 0)
        unless File.file?(File.join(module_dir, SefariaLexiconFetch::ENTRIES_FILE)) && entries.positive?
          raise Nabu::FetchError, "#{manifest.id}: no #{self.class::LEXICON} entries held at #{module_dir} — " \
                                  "run `bin/nabu sync #{SefariaLexicons::SLUG}` first"
        end

        changed = pin_moved?(workdir, held, entries)
        write_pin!(workdir, held, entries) if changed
        FetchReport.new(sha: held.fetch("sha256"), fetched_at: Time.now,
                        notes: "#{entries} #{self.class::LEXICON} entries#{' (unchanged)' unless changed}")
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

      def lexicon_census(path)
        pinned = SefariaLexiconFetch.state(File.dirname(path))["lexicons"]
        return pinned if pinned.is_a?(Hash) && !pinned.empty?

        counts = Hash.new(0)
        SourceRead.binary_file(path) do |io|
          BsonReader.each_document(io) { |document| counts[document["parent_lexicon"].to_s] += 1 }
        end
        counts
      end

      # Rewritten only when the module's content moved: a daily re-cut of an
      # unchanged dump keeps the pin (and so the shelf's identity) as it was.
      def pin_moved?(workdir, held, entries)
        old = read_pin(File.join(workdir, PIN_FILE))
        !(old["sha256"] == held["sha256"] && old["entries"] == entries)
      end

      def write_pin!(workdir, held, entries)
        path = File.join(workdir, PIN_FILE)
        pin = { "url" => held["url"], "last_modified" => held["last_modified"], "sha256" => held["sha256"],
                "lexicon" => self.class::LEXICON, "entries" => entries }
        FileUtils.mkdir_p(workdir)
        File.write(path, "#{JSON.pretty_generate(pin)}\n")
      end

      def read_pin(path)
        File.file?(path) ? JSON.parse(SourceRead.utf8_file(path, label: "sefaria-lexicon pin")) : {}
      rescue JSON::ParserError, Nabu::ParseError
        {}
      end
    end
  end
end
