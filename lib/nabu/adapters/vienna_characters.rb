# frozen_string_literal: true

require_relative "tir"
require_relative "lexlep"

module Nabu
  module Adapters
    # The Character pages of the two Vienna epigraphic wikis as sign-list
    # MODULES (the osl/unikemet shape: zero document rows): the Thesaurus
    # Inscriptionum Raeticarum's 37 and the Lexicon Leponticum's 34 pages
    # of Category:Character (api.php categoryinfo, 2026-12-28) — each
    # letter, numeral and mark of the North Italic alphabets Raetic and
    # Lepontic are written in, with its name, the sound it writes and its
    # place in the editors' alphabet order. Siblings of `tir`/`lexlep` (the
    # inscriptions) and `tir-words`/`lexlep-words` (the dictionaries): the
    # same wiki, the same WikiFetch path (one member request and one
    # revisions batch of up to 50 pages per category), the same licence
    # (Adapters::Tir and Adapters::Lexlep quote every layer verbatim; class
    # nc, confirmed by the maintainer's reply by email, C. Salomon,
    # 2026-07-20).
    #
    # The pages land as WikiFetch envelopes under pages/Character/; the
    # read seam is Nabu::SignLists::WikiCharacters (filed for the sign card
    # by the sign search build), never this adapter: discover yields
    # nothing and parse is unreachable.
    #
    # Grains: the wiki serves Inscription, Object, Site, Word, Morpheme,
    # Character and Reference pages; this module takes Character only. A
    # Character page with no {{character}} block (TIR's "$", the recurring
    # sign of unknown meaning, which carries only a semantic property and a
    # query) gives no sign-list entry. Reconciliation (the live categories,
    # 2026-12-28): TIR 37 pages = 35 with a {{character}} block + "$" and "§";
    # LexLep 34 pages = 34 with a block.
    class ViennaCharacters < Nabu::Adapter
      CATEGORIES = ["Character"].freeze

      class << self
        def wiki = const_get(:WIKI)

        def manifest = const_get(:MANIFEST)

        # The wiki's api.php: reachability and drift against the revid-pinned
        # state file, as the inscription sources probe it.
        def remote_probe_strategy = :http_zip

        def http_probe_targets
          [Nabu::Adapter::HttpProbeTarget.new(
            label: "api.php", zip_url: "#{wiki::API_URL}?action=query&meta=siteinfo&format=json",
            metadata_url: nil, state_subdir: ".", state_file: Nabu::WikiFetch::STATE_FILE
          )]
        end
      end

      # +delay+ exists for the WebMock'd tests (0); real syncs keep the
      # polite default.
      def initialize(delay: Nabu::WikiFetch::DELAY)
        super()
        @delay = delay
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        nil
      end

      def parse(document_ref)
        raise ParseError, "#{document_ref.id}: #{self.class.manifest.id} is a sign-list instrument, not a " \
                          "text source — its Character pages ride the Nabu::SignLists read seam; parse " \
                          "is unreachable"
      end

      def fetch(workdir, progress: nil, force: false)
        result = Nabu::WikiFetch.sync!(
          api_url: self.class.wiki::API_URL, categories: CATEGORIES,
          dir: workdir, attic_dir: File.join(workdir, ATTIC_DIRNAME),
          delay: @delay, progress: progress,
          guard: ->(doomed) { guard_mass_deletion!(workdir, doomed, force: force) }
        )
        Nabu::FetchReport.new(
          sha: result.sha, fetched_at: Time.now,
          notes: "pages: #{result.fetched} fetched, #{result.cached} cached (#{result.member_count} characters)",
          repos: { self.class.wiki::API_URL => result.sha }
        )
      rescue Nabu::WikiFetch::Error => e
        raise Nabu::FetchError, "#{self.class.manifest.id} fetch failed into #{workdir}: #{e.message}"
      end
    end

    # The Raetic alphabets' characters (tir.univie.ac.at).
    class TirCharacters < ViennaCharacters
      WIKI = Tir
      MANIFEST = Nabu::SourceManifest.new(
        id: "tir-characters",
        name: "Thesaurus Inscriptionum Raeticarum — Character pages: the letters of the Raetic alphabets " \
              "(Univ. Vienna)",
        license: Tir::MANIFEST.license,
        license_class: "nc",
        upstream_url: "https://tir.univie.ac.at",
        parser_family: "wiki-template"
      )
    end

    # The Lepontic alphabet's characters (lexlep.univie.ac.at).
    class LexlepCharacters < ViennaCharacters
      WIKI = Lexlep
      MANIFEST = Nabu::SourceManifest.new(
        id: "lexlep-characters",
        name: "Lexicon Leponticum — Character pages: the letters of the Lepontic alphabet (Univ. Vienna)",
        license: Lexlep::MANIFEST.license,
        license_class: "nc",
        upstream_url: "https://lexlep.univie.ac.at",
        parser_family: "wiki-template"
      )
    end
  end
end
