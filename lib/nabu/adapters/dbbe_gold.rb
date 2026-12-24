# frozen_string_literal: true

require "digest"

require_relative "dbbe_gold_layer"

module Nabu
  module Adapters
    # The DBBE linguistic gold standard registered as a FEATURE MODULE: a
    # 10,000-token sample of the Database of Byzantine Book Epigrams'
    # occurrence texts, annotated by hand for part of speech, morphology and
    # lemma (Colin Swaelens, Ilse De Vos and Els Lefever, Ghent University;
    # "Linguistic annotation of Byzantine book epigrams", Language Resources
    # and Evaluation 59 (2025) 109–134, doi:10.1007/s10579-023-09703-x).
    # It adds annotation, never text: discover mints NO documents. The held
    # dbbe source reads this module's file at parse time and lays the tokens
    # on the occurrence verses they annotate (DbbeGoldLayer: the join, its
    # census and its rules) — the parse-time cross-source canonical read.
    #
    # == Upstream (read first-hand, 2026-12-24, at COMMIT)
    #
    # github.com/coswaele/ByzantineGreekDatasets serves four files: LICENSE,
    # README.md, lingAnn_GS_medievalGreek.tsv (the gold standard, TAKEN:
    # 10,044 lines, 8,326 word tokens, 321,697 bytes) and
    # STS_benchmark_medievalGreek.tsv (300 verse pairs scored for semantic
    # similarity — NOT taken: pair judgements, no tokens and no lemmas).
    #
    # == License
    #
    # The repository's LICENSE file is "CC0 1.0 Universal" (GitHub reads it
    # as CC0-1.0); the README says "Unless stated otherwise, the datasets are
    # released under the CC BY 4.0 License. You are free to share and adapt
    # the data as long as appropriate credit is given." The two statements
    # differ; the stricter is recorded → attribution, and the authors are
    # credited on every token-bearing passage either way.
    #
    # == fetch
    #
    # One FileFetch of the TSV at the pinned COMMIT, sha256-verified before
    # the tree mutates. A re-pin edits COMMIT and SHA256 — code — so the
    # dbbe source's derivation stamp moves with it (the corpus-coranicum
    # re-pin precedent).
    class DbbeGold < Nabu::Adapter
      SLUG = "dbbe-gold"
      REPO_URL = "https://github.com/coswaele/ByzantineGreekDatasets"
      COMMIT = "0b0133a97f8dd39190ffcc5ceeb3a6597ba5958d" # main @ 2025-09-17
      FILENAME = DbbeGoldLayer::FILENAME
      URL = "https://raw.githubusercontent.com/coswaele/ByzantineGreekDatasets/#{COMMIT}/#{FILENAME}".freeze
      SHA256 = "7f8d103faf3c44d7cfab10edd5df2453cbc3bba92b03c556470d2332c204441d"
      CREDIT = "Colin Swaelens, Ilse De Vos and Els Lefever, linguistic gold standard of Byzantine book " \
               "epigrams (Ghent University; Language Resources and Evaluation 59, 2025, " \
               "doi:10.1007/s10579-023-09703-x)"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "DBBE linguistic gold standard — part of speech, morphology and lemma on Byzantine book " \
              "epigrams (module)",
        license: "CC0 1.0 Universal (the repository's LICENSE file) and CC BY 4.0 (its README: \"Unless " \
                 "stated otherwise, the datasets are released under the CC BY 4.0 License\") — the stricter " \
                 "recorded",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "dbbe-gold-layer",
        credit: CREDIT
      )

      def self.manifest = MANIFEST

      # One pinned raw file (FileFetch), not a git clone: the probe reads it
      # over HTTP against the FileFetch state file.
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: FILENAME, zip_url: URL, metadata_url: nil,
                                            state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE)]
      end

      # The module's file beside a dbbe workdir (canonical/dbbe → canonical/dbbe-gold).
      def self.path_beside(dbbe_workdir) = File.expand_path(File.join(dbbe_workdir, "..", SLUG, FILENAME))

      # +sha256+ exists for the WebMock'd fetch tests; real syncs keep the pin.
      def initialize(sha256: SHA256)
        super()
        @sha256 = sha256
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        nil
      end

      def parse(document_ref)
        raise ParseError, "#{document_ref.id}: dbbe-gold is an annotation layer over the held dbbe occurrence " \
                          "verses, not a text source — the dbbe source reads it at parse time"
      end

      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::FileFetch.new(url: URL, dir: workdir, filename: FILENAME,
                                    attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        fetch.prepare!
        verify_pin!(fetch) unless fetch.not_modified?
        guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
        fetch.complete!
        notes = ["#{FILENAME} at #{COMMIT[0, 12]}", attic_notes(fetch.atticked)].compact.join("; ")
        Nabu::FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: notes)
      rescue Nabu::FileFetch::Error => e
        raise Nabu::FetchError, "dbbe-gold fetch failed into #{workdir}: #{e.message}"
      end

      private

      def verify_pin!(fetch)
        return if fetch.sha == @sha256

        raise Nabu::FetchError, "dbbe-gold: #{FILENAME} drifted — fetched sha256 #{fetch.sha} != pinned " \
                                "#{@sha256}; review the commit and re-pin"
      end
    end
  end
end
