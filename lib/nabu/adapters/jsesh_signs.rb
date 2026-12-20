# frozen_string_literal: true

require "digest"
require_relative "../jsesh_signs"
require_relative "../fetch/file_fetch"

module Nabu
  module Adapters
    # JSesh sign descriptions — the sign-layer data file of Serge
    # Rosmorduc's JSesh hieroglyphic editor (github.com/rosmord/jsesh):
    # 6,800 signs keyed by their JSesh code (Gardiner's list extended),
    # with 2,954 variant-of relations, 5,017 contains (part) relations,
    # 2,630 Manuel-de-Codage transliteration values, 14,702 descriptive
    # tags (382 tag categories, en/fr labels) and 519 bibliographic sign
    # notes. Registered as a FEATURE MODULE (the unikemet shape): discover
    # mints NO documents, no migration, no catalog table. The data is the
    # Nabu::JseshSigns read seam over canonical/jsesh-signs/
    # signs_description.xml, joined onto the Egyptian `nabu char` card by
    # the code (Unikemet's kEH_JSesh spells the same codes: at Unicode 18.0
    # 3,786 of the 6,800 meet a codepoint; the other 3,014 serve the card's
    # code lane alone; measured 2026-12-20, per space-delimited token).
    #
    # == fetch: ONE file at a pinned commit, sha256-verified
    #
    # The repository is mostly code (CeCILL-C) and fonts under their own
    # restriction; only this one file is taken, as a raw download at the
    # commit that last changed it (f463cdd6, 2026-10-27; the file's bytes
    # are identical at master 969897c6, 2026-11-27), its sha256 verified
    # BEFORE the tree mutates (the baxter-sagart choreography). Never the
    # fonts, never a clone. The file still moves (three commits in 2026) —
    # sync_policy manual, a re-pin is an owner decision.
    #
    # == Delivery grains and reconciliation
    #
    # Upstream serves one grain for this data: the whole XML file (no
    # index, no per-sign pages). Inside it the <sign> records are taken
    # with every relation; the <tagCategory>/<tagLabel> taxonomy is read
    # for the tag labels. The DTD it names (sign_description.dtd, beside
    # it in the repository) is a validation grammar, not data, and is not
    # fetched. Reconciliation (whole-file dry parse 2026-11-29): 6,800
    # signs = the file's 6,800 <sign> elements; every relation counted
    # above is held on its sign.
    #
    # == License (https://github.com/rosmord/jsesh/blob/master/README.md)
    #
    # Verbatim: "the file `jsesh/src/main/resources/jsesh/glyphs/resources/
    # signs_description.xml` is licensed under [CC-BY](https://
    # creativecommons.org/licenses/by/4.0/)." → class attribution. The
    # code is CeCILL-C and the fonts carry Serge J.-P. Thomas's own terms;
    # neither is fetched.
    class JseshSigns < Nabu::Adapter
      REPO_URL = "https://github.com/rosmord/jsesh"
      COMMIT = "f463cdd61bc4066e2fe8960cda9a2ec1fa74ee5e"
      PATH = "jsesh/src/main/resources/jsesh/glyphs/resources/signs_description.xml"
      FILE_URL = "https://raw.githubusercontent.com/rosmord/jsesh/#{COMMIT}/#{PATH}".freeze
      FILE_SHA256 = "4701c34ee0012c50b0a291027c0ed48b4389404a4cb92a81808fcc4d4c85d8cd"
      FILENAME = Nabu::JseshSigns::FILE

      MANIFEST = Nabu::SourceManifest.new(
        id: "jsesh-signs",
        name: "JSesh sign descriptions — variants, parts, values and tags of 6,800 hieroglyphs",
        license: "CC BY 4.0 — the JSesh README (#{REPO_URL}/blob/master/README.md), verbatim: \"the " \
                 "file `jsesh/src/main/resources/jsesh/glyphs/resources/signs_description.xml` is " \
                 "licensed under [CC-BY](https://creativecommons.org/licenses/by/4.0/).\" Credit: " \
                 "Serge Rosmorduc, JSesh. Only this file is taken (the code is CeCILL-C, the fonts " \
                 "carry their own terms).",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "jsesh-signs-xml"
      )

      def self.manifest
        MANIFEST
      end

      # One HEAD against the pinned raw URL (reachability; the commit-pinned
      # body never drifts — drift means the PIN changed locally).
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: FILENAME, zip_url: FILE_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE
        )]
      end

      # +file_sha256+ exists for the WebMock'd fetch tests — real syncs keep
      # the frozen pin.
      def initialize(file_sha256: FILE_SHA256)
        super()
        @file_sha256 = file_sha256
      end

      # A feature module mints no documents (the unikemet shape).
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        nil
      end

      def parse(document_ref)
        raise ParseError, "#{document_ref.id}: jsesh-signs is a sign-layer instrument, not a text " \
                          "source — its data rides the Nabu::JseshSigns read seam over " \
                          "#{FILENAME}; parse is unreachable"
      end

      # FileFetch phases run separately so the sha pin verifies BEFORE the
      # tree mutates.
      def fetch(workdir, progress: nil, force: false)
        fetch = FileFetch.new(
          url: FILE_URL, dir: workdir, filename: FILENAME,
          attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress
        )
        fetch.prepare!
        verify_pin!(fetch)
        guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
        fetch.complete!
        FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: attic_notes(fetch.atticked))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "jsesh-signs fetch failed into #{workdir}: #{e.message}"
      end

      private

      def verify_pin!(fetch)
        return if fetch.sha == @file_sha256

        raise Nabu::FetchError,
              "jsesh-signs: #{FILENAME} drifted — fetched sha256 #{fetch.sha} != pinned " \
              "#{@file_sha256} (commit #{COMMIT[0, 12]}); review upstream and re-pin (owner decision)"
      end
    end
  end
end
