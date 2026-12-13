# frozen_string_literal: true

require_relative "../fetch/sefaria_lexicon_fetch"

module Nabu
  module Adapters
    # The Sefaria lexicon shelves' ONE shared download (a feature module —
    # zero catalog rows, the wiktextract shape): Sefaria's public MongoDB
    # dump, of which the two lexicon members are kept verbatim under
    # canonical/sefaria-lexicons/ — the entries of ALL lexicons Sefaria
    # serves, in dump order (Nabu::SefariaLexiconFetch holds the route and
    # the mechanics). Every lexicon shelf (bdb-full, bdb-aramaic, jastrow,
    # klein, sefer-hashorashim, levita-animadversions, krupnik,
    # ben-yehuda-dictionary; SefariaLexicon) declares
    # `requires: [sefaria-lexicons]` and reads its own lexicon's documents
    # out of this tree; no shelf fetches anything itself.
    #
    # == Why one download
    #
    # The lexicons travel in bulk only inside the dump (2.72 GB); the API
    # serves one entry per request (~77,600 requests for the first five
    # shelves, about 108 hours at one request per 5 s; ~120,500 for all
    # eight). One module fetch serves every
    # shelf; the kept members are 196.7 MB on disk (2026-12-12).
    #
    # == The keep-half breaker
    #
    # A refetch in which any held lexicon keeps fewer than half its held
    # entries (or vanishes) aborts before the tree moves — Nabu::SyncAborted
    # naming the worst lexicon; `--force` accepts it.
    #
    # == Licence
    #
    # Per lexicon, on Sefaria's version records (each shelf's class note;
    # Ben Yehuda's record leaves the field empty and Project Ben-Yehuda,
    # its source, marks it public domain); the module itself serves no text. The class here is the strictest of
    # the shelves that read it (Klein, CC BY-NC → nc).
    class SefariaLexicons < Nabu::Adapter
      SLUG = "sefaria-lexicons"
      SHRINK_THRESHOLD = 0.5

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Sefaria lexicons — the lexicon members of Sefaria's public MongoDB dump (the shared download " \
              "of the Sefaria lexicon shelves)",
        license: "per lexicon on Sefaria's version records: BDB, BDB Aramaic, Jastrow, Sefer HaShorashim " \
                 "(with Levita's Animadversions), Krupnik \"Public Domain\"; Klein \"CC-BY-NC\"; Ben Yehuda " \
                 "public domain per Project Ben-Yehuda (credit Sefaria, sefaria.org)",
        license_class: "nc",
        upstream_url: SefariaLexiconFetch::DUMP_URL,
        parser_family: "sefaria-lexicon"
      )

      class << self
        def manifest = MANIFEST

        # The fetch materializes the whole tree (no upstream tree beside it).
        def materialized_paths
          [SefariaLexiconFetch::ENTRIES_FILE, SefariaLexiconFetch::LEXICON_FILE, SefariaLexiconFetch::STATE_FILE]
        end

        # The probe HEADs the dump: reachability + Last-Modified drift vs the
        # pin (the dump is re-cut daily, so drift is the normal state; the
        # content sha decides whether a refetch changes anything).
        def remote_probe_strategy = :http_zip

        def http_probe_targets
          [Nabu::Adapter::HttpProbeTarget.new(
            label: SefariaLexiconFetch::ARCHIVE, zip_url: SefariaLexiconFetch::DUMP_URL, metadata_url: nil,
            state_subdir: "", state_file: SefariaLexiconFetch::STATE_FILE
          )]
        end

        # The module's tree beside a shelf's +workdir+
        # (canonical/jastrow → canonical/sefaria-lexicons).
        def dir_for(workdir) = File.expand_path(File.join(workdir, "..", SLUG))

        # The entries file in +dir+, or a Nabu::FetchError naming the one
        # command that provides it.
        def entries_path!(dir)
          path = File.join(dir, SefariaLexiconFetch::ENTRIES_FILE)
          return path if File.file?(path)

          raise Nabu::FetchError, "no Sefaria lexicon dump at #{dir} — run `bin/nabu sync #{SLUG}` first " \
                                  "(the Sefaria lexicon shelves read it; requires: [#{SLUG}])"
        end
      end

      # A feature module: no documents of its own.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        nil
      end

      def parse(document_ref)
        raise Nabu::ParseError, "#{document_ref.id}: #{SLUG} is a feature module — its entries are read by " \
                                "the Sefaria lexicon shelves; parse is unreachable"
      end

      def fetch(workdir, progress: nil, force: false)
        result = SefariaLexiconFetch.sync!(
          dir: workdir, progress: progress,
          guard: ->(held, fetched) { guard_shrink!(held, fetched, force: force) }
        )
        FetchReport.new(sha: result.sha, fetched_at: Time.now, notes: fetch_notes(result))
      rescue SefariaLexiconFetch::Error => e
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      private

      def fetch_notes(result)
        return "dump not modified" if result.not_modified

        "#{result.lexicons.size} lexicons, #{result.lexicons.values.sum} entries" \
          "#{' (unchanged)' unless result.changed}"
      end

      # Any held lexicon shrinking below half (or vanishing) aborts.
      def guard_shrink!(held, fetched, force:)
        return if force

        worst = held.map { |name, count| [name, count, fetched.fetch(name, 0)] }
                    .select { |_, count, now| now < SHRINK_THRESHOLD * count }
                    .max_by { |_, count, now| count - now }
        return if worst.nil?

        _name, count, now = worst
        raise Nabu::SyncAborted.new(existing_count: count, would_withdraw_count: count - now,
                                    threshold: SHRINK_THRESHOLD)
      end
    end
  end
end
