# frozen_string_literal: true

require_relative "pali_lemma_layer"

module Nabu
  module Adapters
    # The lemmatized Pāli canon (Dan Zigmond, github.com/dangerzig/pali-canon)
    # registered as a FEATURE MODULE (the osl/edubba-overlay shape): the
    # SuttaCentral Mahāsaṅgīti root text — already held as the suttacentral
    # source — lemmatized token by token against the Digital Pāli
    # Dictionary (DPD, Bodhirasa Bhikkhu), plus the 66,449 gold judgments
    # its evaluation takes from DPD's own example sentences. It adds
    # annotation, never text: discover mints NO documents; the data is the
    # Nabu::Adapters::PaliLemmaLayer read seam, keyed by SuttaCentral segment id.
    #
    # == Upstream (read first-hand, 2026-12-24, at CENSUS_COMMIT)
    #
    # data/lemmatized/: 287 book files, 576.5 MB; _stats.json: "total_words":
    # 2847446, "unique_words": 153715, "dpd_version": "v0.4.20261026",
    # "lemmatizer_version": "2.5". evaluation/heldout-dpd/gold_items.jsonl.gz
    # (15.7 MB): 66,449 lines, 45,176 located at a segment id and token index
    # with no "reason" (KN 11,727 · MN 9,115 · AN 7,748 · SN 7,407 · DN 4,739
    # · Vinaya 4,362 · Abhidhamma 78), 21,273 carrying a reason — skipped by
    # rule. Stated accuracy (evaluation/heldout-dpd/scores_v21.md, gold =
    # DPD's example sentences): whole-token lemma 95.1%; on DPD-ambiguous
    # forms 67.0%; on unambiguous forms 98.6%.
    #
    # Join census against the held suttacentral tree (bilara-data
    # 700417e0), on nine sampled books (dn1, dn20, an1, sn1, sn35, kp, dhp,
    # dhātukathā, parivāra): 27,701 upstream segments, 27,699 joined by
    # exact id with word-for-word token parity (144,522 tokens); the two
    # others (sn35.24:1.5, sn35.25:1.5) are SuttaCentral's blank layout
    # segments, which hold no passage. Every located gold item in dn1,
    # dn20, an1 and kp (807) names a token whose word is the item's word.
    #
    # == License (LICENSE-DATA.md, verbatim)
    #
    # "Lemma and part-of-speech annotations | `data/lemmatized/`,
    # `data/lemmatizer/` | CC BY-NC-SA 4.0 | Derived from the Digital Pāli
    # Dictionary (DPD), licensed CC BY-NC-SA 4.0"; "Evaluation data |
    # `evaluation/` | Per folder: CC BY-NC-SA 4.0 (`heldout-dpd/`,
    # `random-sample/`) …". → class "nc", like the held dpd. The same file
    # notes: "SuttaCentral asks that its texts not be used to build
    # datasets for generative AI" — a request about SuttaCentral's text,
    # which the library already holds; this module carries annotation only.
    #
    # == fetch
    #
    # A sparse cone of the repository (1.4 GB whole) on its default branch:
    # data/lemmatized, the gold file and LICENSE-DATA.md — about 593 MB.
    # The FetchReport notes the lemmatizer and DPD versions and whether
    # upstream has moved past CENSUS_COMMIT (the commit the census above
    # was read at): a move is reported, never refused — the join asserts
    # token parity itself.
    class PaliCanonLemmas < Nabu::Adapter
      REPO_URL = "https://github.com/dangerzig/pali-canon"
      CENSUS_COMMIT = "c85ba36fa51a3b3c584978f4b47fedbc77b0426c" # main @ 2026-12-14
      SPARSE_PATHS = [PaliLemmaLayer::LEMMATIZED_DIR, PaliLemmaLayer::GOLD_FILE, "LICENSE-DATA.md"].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "pali-canon-lemmas",
        name: "Pāli canon lemmatized — DPD lemmas on the SuttaCentral Mahāsaṅgīti (module)",
        license: "CC BY-NC-SA 4.0 (LICENSE-DATA.md: \"Lemma and part-of-speech annotations | " \
                 "`data/lemmatized/`, `data/lemmatizer/` | CC BY-NC-SA 4.0 | Derived from the Digital " \
                 "Pāli Dictionary (DPD), licensed CC BY-NC-SA 4.0\"; evaluation/heldout-dpd/ likewise)",
        license_class: "nc",
        upstream_url: REPO_URL,
        parser_family: "pali-lemma-layer",
        credit: "Dan Zigmond (lemmatization); Bodhirasa Bhikkhu, Digital Pāli Dictionary"
      )

      def self.manifest
        MANIFEST
      end

      # A feature module mints no documents (the osl/edubba-overlay shape).
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        nil
      end

      def parse(document_ref)
        raise ParseError, "#{document_ref.id}: pali-canon-lemmas is an annotation layer over the held " \
                          "suttacentral passages, not a text source — its data rides the " \
                          "Nabu::Adapters::PaliLemmaLayer read seam; parse is unreachable"
      end

      def fetch(workdir, progress: nil, force: false)
        report = git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force,
                            sparse: SPARSE_PATHS)
        report.with(notes: [report.notes, layer_note(workdir, report.sha)].compact.join("; "))
      end

      private

      def layer_note(workdir, sha)
        provenance = PaliLemmaLayer.new(workdir).provenance
        pin = sha == CENSUS_COMMIT ? "at the census commit" : "upstream moved past census #{CENSUS_COMMIT[0, 8]}"
        "lemmatizer #{provenance.lemmatizer_version}, DPD #{provenance.dpd_version}, " \
          "#{provenance.total_words} words; #{pin}"
      rescue PaliLemmaLayer::FormatError => e
        "layer provenance unreadable: #{e.message}"
      end

      # Seam for tests (the house local-git pattern).
      def repo_url
        REPO_URL
      end
    end
  end
end
