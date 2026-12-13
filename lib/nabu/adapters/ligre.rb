# frozen_string_literal: true

module Nabu
  module Adapters
    # LiGre Lemma Bank — the Ancient Greek lemma bank on the LiLa model
    # (Ghent University; Swaelens, Mambrini and Passarotti, "From Lemmas to
    # Links: A Lemma Bank for Ancient Greek", LT4HALA 2026): 100,200
    # lemmas at v0.8.1, registered as a FEATURE MODULE (kind: module), not
    # a text source, the Greek twin of the held LiLa module. It mints NO
    # catalog rows and needs NO migration: it is a pure READ seam
    # (Nabu::Ligre) — a Greek lemma → its LiGre record {IRI, citation form,
    # POS, gender, spellings, related lemmas}. Discover yields NOTHING and
    # parse is unreachable (the lila/bridging shape).
    #
    # == fetch: the tag-pinned sparse clone
    #
    # The dump lives in the repository as ttl/ligre_lemmabank.ttl (26.7
    # MB); the sparse cone is exactly that file + the grants and README.
    # The source tables (data/ligre_lemmas.tsv, the WR/LV clusters, the id
    # ledger), the corrections, the loader, the Ontop mapping and the
    # dataset descriptions never land — the resolver reads the RDF. Pinned
    # to the release tag (a published release is never changed; the README:
    # "Corrections are published in a new release"); the Zenodo concept DOI
    # 10.5281/zenodo.24085996 is the citable anchor.
    #
    # == Upstream count reconciliation (v0.8.1, 2026-12-13)
    #
    # The VoID description (ttl/lemmabank_void.ttl) advertises 100,200
    # lila:Lemma entities and 100,203 entities in all; Nabu::Ligre reads
    # 100,203 records from the full dump, 100,200 live + 3 retired IRIs
    # (owl:deprecated, dcterms:isReplacedBy). The source list
    # data/ligre_lemmas.tsv has 100,323 rows: its WR clusters (spellings of
    # one lemma) collapse into one lemma's extra writtenReps (100,271
    # writtenReps over 100,200 lemmas).
    #
    # == License (provenance facts, read 2026-12-13)
    #
    # LICENSE-DATA.md: "The LiGre Lemma Bank data is licensed under the
    # Creative Commons Attribution-ShareAlike 4.0 International licence (CC
    # BY-SA 4.0)", covering "ttl/ligre_lemmabank.ttl, the lemma bank in RDF
    # (Turtle)"; the code is MIT (LICENSE) → class attribution, the house
    # BY-SA posture.
    class Ligre < Nabu::Adapter
      REPO_URL = "https://github.com/ligre-lod/ligre_lemmabank"
      RELEASE_TAG = "v0.8.1"

      # The sparse cone: the RDF dump + the grants and README.
      SPARSE_PATHS = ["ttl/ligre_lemmabank.ttl", "README.md", "LICENSE", "LICENSE-DATA.md"].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "ligre",
        name: "LiGre Lemma Bank — Ancient Greek lemmas (lemma-spine instrument)",
        license: "CC BY-SA 4.0 (LICENSE-DATA.md, verbatim: \"The LiGre Lemma Bank data is licensed under the " \
                 "Creative Commons Attribution-ShareAlike 4.0 International licence (CC BY-SA 4.0)\"; code MIT) — " \
                 "the house BY-SA class",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "ligre-turtle"
      )

      def self.manifest
        MANIFEST
      end

      # A feature module mints no documents — its data is a read seam
      # (Nabu::Ligre), not passages.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        nil
      end

      def parse(document_ref)
        raise ParseError, "#{document_ref.id}: ligre is a lemma-spine instrument, not a text source — " \
                          "its Lemma Bank rides Nabu::Ligre; parse is unreachable"
      end

      # Sparse-clone the Turtle dump + grants at the release tag via the
      # sanctioned GitFetch gateway. No network in tests.
      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force,
                   ref: RELEASE_TAG, sparse: SPARSE_PATHS)
      end

      private

      # Seam for tests (the house local-git pattern).
      def repo_url
        REPO_URL
      end
    end
  end
end
