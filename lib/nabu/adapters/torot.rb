# frozen_string_literal: true

require_relative "proiel"

module Nabu
  module Adapters
    # The TOROT adapter (architecture §3, packet P3-5): the Tromsø Old Russian and
    # OCS Treebank ships the *identical* PROIEL 2.1 XML — one flat directory of
    # per-source *.xml files at the repo root, each a <proiel> → <annotation> +
    # <source> → <div> → <sentence> → <token> tree — so this is the thinnest
    # subclass of the phase (the First1KGreek<Perseus pattern, but for PROIEL). It
    # inherits discover, the <source>-header peek, parse (delegating to
    # ProielParser), and the release-subtree git fetch WHOLESALE, overriding
    # only the manifest and the fetch declarations (its subtree, the
    # repository it was first cloned from).
    #
    # == Shared urn:nabu:proiel: namespace (a deliberate decision)
    #
    # TOROT documents mint under the inherited urn:nabu:proiel:<source-id>
    # namespace rather than a urn:nabu:torot: of their own. TOROT is a sibling
    # corpus in the same treebank family: its source ids (peter, zogr, …) come
    # from the shared PROIEL id-space and the on-disk format is byte-identical, so
    # a per-source urn keyed on that id is the natural identity. urn:nabu:torot:
    # was considered and rejected — it would split one id-space across two
    # namespaces for no gain. Cross-adapter urn collision with the PROIEL adapter
    # is acceptable-impossible: upstream id-spaces are disjoint by project
    # convention, and cross-source uniqueness is preserved by distinct source ids.
    # If that convention ever broke, the loader's source-scoped upsert (P1-4)
    # contains the blast radius (documents are keyed by (source_id, urn), and
    # peter's source_id is "torot", not "proiel").
    #
    # == License
    #
    # CC BY-NC-SA 4.0 — the release README ("freely available under a
    # Creative Commons Attribution-NonCommercial-ShareAlike 4.0 License")
    # and all 53 per-source <source>/<license> headers agree. license_class
    # "nc" so query/export filters never over-share. (The earlier
    # per-project releases carried 3.0 US.)
    #
    # == fetch / sync policy
    #
    # The torot/ subtree of the Syntacticus release tag, inherited from
    # Proiel (see its fetch note); registered sync_policy: manual — a new
    # release is a re-pin. The held clone came from the per-project
    # torottreebank/treebank-releases repository (its 2020 release), so the
    # first sync after the re-point relocates canonical/torot: the release
    # keeps every one of the 40 held texts, so no document is removed and
    # none is declared; what goes to the attic is the per-project
    # repository's syntagrus_conversion/ directory (619 files of a modern
    # Russian conversion this adapter never ingested).
    #
    # == The 20230428 release against the held 2020 release
    #
    # Dry parse of both trees (2026-12-13): 40 → 53 texts (the release
    # README's contents table lists the same 53), 33,085 → 45,175
    # sentences. Thirteen texts are new (bur-alph, chrabr, euch, gol-gol,
    # golitsyn, klem, kur, mikh, nevsky-treaty, paz, shch, stefan, turch);
    # several held ones grew many times over (psal-sin 38 → 5,000, zogr
    # 135 → 1,322, vit-const 72 → 905, vit-meth 31 → 226, peter 11 → 83,
    # nov-sin 1,966 → 2,988, supr 8,051 → 9,918).
    #
    # EVERY sentence id was renumbered (and every token id), so a sync
    # withdraws all 33,085 held passage urns and mints 45,175 new ones;
    # 32,416 of the held sentence texts (98%) recur in the same text under
    # a new id. No stable key rides beside the new numbering: <sentence>
    # carries only id, status and presentation-after; the token attributes
    # are annotation (citation-part is a verse/section label shared by many
    # sentences, foreign-ids a manuscript folio/line locator), the old id
    # appears nowhere in the release, and the new ids are not a constant
    # offset of the old ones (hundreds of distinct offsets per text). The
    # renumbering is upstream's change and is taken as it is: the held
    # passages are withdrawn and journaled, never deleted.
    #
    # == Sentence status (annotated vs reviewed)
    #
    # 9,660 of the release's 45,175 sentences carry status "annotated", the
    # rest "reviewed" (psal-sin 4,927, stefan 931, zogr 1,043, nov-sin 885,
    # vit-const 829 lead). The whole release loads as gold, as upstream
    # publishes it (ruled 2026-12-13): "annotated" sentences are annotated
    # by hand — the PROIEL workflow's first human pass — and "reviewed"
    # records a second human check on top of it, so neither is machine
    # output. Each passage keeps its sentence's status in the "status"
    # annotation (ProielParser), so the distinction stays visible and
    # filterable.
    class Torot < Proiel
      # CC BY-NC-SA 4.0 → license_class "nc".
      MANIFEST = Nabu::SourceManifest.new(
        id: "torot",
        name: "TOROT — Tromsø Old Russian and OCS Treebank",
        license: "CC BY-NC-SA 4.0 (release README and every per-source header)",
        license_class: "nc",
        upstream_url: "https://github.com/syntacticus/syntacticus-treebank-data",
        parser_family: "proiel"
      )

      SUBTREE = "torot"
      RELOCATED_FROM = "https://github.com/torottreebank/treebank-releases"

      def self.manifest
        MANIFEST
      end
    end
  end
end
