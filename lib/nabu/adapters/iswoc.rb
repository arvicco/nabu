# frozen_string_literal: true

require_relative "proiel"

module Nabu
  module Adapters
    # The ISWOC adapter (packet P12-1): the ISWOC Treebank (Information
    # Structure and Word Order Change in Germanic and Romance; Bech & Eide,
    # University of Oslo) ships the *identical* PROIEL 2.1 XML as
    # proiel/torot — one flat directory of per-source *.xml files — so this is
    # the TOROT pattern over again (manifest override, everything else
    # inherited) plus exactly ONE new behavior: the Old English language
    # filter. The repo carries five OE texts (wscp, æls, apt, chrona, or —
    # the corpus's first Old English, ~29,406 gold tokens) alongside one Old
    # French and nine medieval Spanish/Portuguese chronicles that are outside
    # this corpus's scope; #document_refs keeps only <source language="ang">,
    # judged from the header the inherited discover already peeks — never
    # from filenames (.docs/surveys/oe-survey.md; owner-approved plan in backlog
    # P12-1).
    #
    # == Shared urn:nabu:proiel: namespace (TOROT precedent)
    #
    # ISWOC documents mint under the inherited urn:nabu:proiel:<source-id>
    # namespace: same treebank family, same PROIEL id-space by upstream
    # convention (ids wscp/æls/apt/chrona/or are disjoint from proiel's and
    # torot's), and the P11-3 alignment hub's prepared OE Mark line keys on
    # urn:nabu:proiel:wscp. See Torot's header for the full argument; the
    # loader's (source_id, urn) keying contains any convention break. Two
    # id-shape firsts land here: æls is the corpus's first non-ASCII source
    # id (urn:nabu:proiel:æls, NFC — æ is a single codepoint) and or is two
    # letters; both are used verbatim, never transliterated.
    #
    # == License
    #
    # CC BY-NC-SA 4.0 — the release README ("freely available under a
    # Creative Commons Attribution-NonCommercial-ShareAlike 4.0 License")
    # and every per-source <source>/<license> header agree. license_class
    # "nc", exactly like its proiel/torot siblings. (The per-project
    # repository carried 3.0 US.) Cite as: Bech, Kristin and Kristine
    # Eide. 2014. The ISWOC corpus. Department of Literature, Area Studies
    # and European Languages, University of Oslo.
    #
    # == fetch / sync policy
    #
    # The iswoc/ subtree of the Syntacticus release tag 20230428 (commit
    # 525cee4f), inherited from Proiel (see its fetch note: the sibling
    # subtrees are never materialized, so nothing double-loads);
    # sync_policy: manual — a new release is a re-pin. The held clone came
    # from the per-project iswoc/iswoc-treebank (GitHub-archived at its
    # final commit 574c81c of 2023-05-02 — a week AFTER the release
    # commit), so the first sync after the re-point relocates
    # canonical/iswoc; the release keeps all fifteen held files, so no
    # document is removed and none is declared.
    #
    # == The release against the held clone
    #
    # Dry parse of both trees (2026-12-13): the same fifteen files, the same
    # five Old English texts (the release README lists the same fifteen),
    # and exactly the held 2,536 sentences — every urn and every sentence
    # text identical. Not byte-identical data, though: 85 sentences carry
    # corrected token annotation (113 antecedent links, 2 lemmas), so a
    # sync revises those 85 passages in place and withdraws or adds none.
    # The rest of the byte difference is the export timestamp, the
    # per-source <license> (now CC BY-NC-SA 4.0) and div ids, which the
    # parser does not read.
    class Iswoc < Proiel
      # CC BY-NC-SA 4.0 → license_class "nc".
      MANIFEST = Nabu::SourceManifest.new(
        id: "iswoc",
        name: "ISWOC Treebank — Old English texts",
        license: "CC BY-NC-SA 4.0 (release README and every per-source header)",
        license_class: "nc",
        upstream_url: "https://github.com/syntacticus/syntacticus-treebank-data",
        parser_family: "proiel"
      )

      SUBTREE = "iswoc"
      RELOCATED_FROM = "https://github.com/iswoc/iswoc-treebank"

      # The corpus-scope filter: keep only Old English sources.
      LANGUAGE = "ang"

      def self.manifest
        MANIFEST
      end

      private

      # The ang filter — the one behavior added over the TOROT pattern. The
      # inherited document_refs already peeked each file's <source> header, so
      # scoping to Old English is a metadata select, never a filename match
      # (the Romance texts carry the same PROIEL shape and would parse fine;
      # they are excluded because they are out of corpus scope, not broken).
      def document_refs(workdir)
        super.select { |ref| ref.metadata["language"] == LANGUAGE }
      end
    end
  end
end
