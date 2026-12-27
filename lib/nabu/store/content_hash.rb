# frozen_string_literal: true

require "digest"
require "json"

module Nabu
  module Store
    # Canonical content hashing — the backbone of loader idempotency
    # (architecture §3). Two loads of semantically identical content must
    # produce the same sha, and *only* identical content may: the encoding is
    # made unambiguous by netstring-style length prefixes (no separator that
    # could occur inside a field can forge a boundary) and an explicit nil
    # marker, and JSON is canonicalized by recursively sorting hash keys so
    # annotation key order never causes a spurious revision.
    #
    # Changing this encoding invalidates every stored content_sha256 (the next
    # full load would revise every row), so treat it as a persistent format:
    # never change it casually, and never without a migration story.
    module ContentHash
      module_function

      # sha256 over (urn, language, text, text_normalized, canonical
      # annotations JSON, sequence). Covers every content column of the
      # passages table except revision/withdrawn, which are bookkeeping.
      # +annotations_json+ lets a caller that also STORES the canonical
      # annotations (the loader) serialize them once and hand the same
      # string in; it must be canonical_json(passage.annotations).
      def passage(passage, annotations_json: canonical_json(passage.annotations))
        digest(
          passage.urn, passage.language, passage.text, passage.text_normalized,
          annotations_json, passage.sequence.to_s
        )
      end

      # sha256 over the document's own fields plus its passages' hashes in
      # sequence order — so any passage change, addition, removal or reorder
      # changes the document hash too.
      def document(document, passage_hashes)
        digest(document.urn, document.language, document.title, document.canonical_path, *passage_hashes)
      end

      # sha256 over a dictionary entry's content columns (P11-4) — everything
      # except revision/withdrawn bookkeeping. Citations are content: a
      # citation change is a real upstream revision. Reflexes (P14-1) are
      # content too, but are appended ONLY when present: this module is a
      # persistent format, and the guard keeps every reflex-less entry on
      # every pre-P14-1 shelf at its stored sha (pinned in the ContentHash
      # test) — no revision storm on the next full load.
      def dictionary_entry(entry)
        citations = entry.citations.map do |citation|
          { "urn_raw" => citation.urn_raw, "cts_work" => citation.cts_work,
            "citation" => citation.citation, "label" => citation.label }
            .merge({ "sense" => citation.sense }.compact)
        end
        digest(
          entry.entry_id, entry.key_raw, entry.language, entry.headword,
          entry.headword_folded, entry.gloss, entry.body, canonical_json(citations),
          *reflex_fields(entry), *crossref_fields(entry), *annotation_fields(entry), *sense_fields(entry)
        )
      end

      # The sense tree rides the annotations guard: appended ONLY when
      # present, wrapped under its own key — every sense-less entry keeps
      # its stored sha, while the sense-reading reparse re-mints exactly the
      # entries that carry senses (which is what lands their sense rows). A
      # citation's "sense" index likewise joins its encoding only when set.
      def sense_fields(entry)
        return [] if entry.senses.empty?

        senses = entry.senses.map do |sense|
          { "label" => sense.label, "path" => sense.path, "level" => sense.level, "gloss" => sense.gloss }
        end
        [canonical_json({ "senses" => senses })]
      end

      # Entry annotations (the entry-facet seam) ride the same guard:
      # appended ONLY when present, wrapped under their own key so they can
      # never collide with the crossref encoding — every annotation-less
      # entry keeps its stored sha, while a mining reparse re-mints exactly
      # the entries that gained labels (which is what lands their facets).
      def annotation_fields(entry)
        return [] if entry.annotations.empty?

        [canonical_json({ "annotations" => entry.annotations })]
      end

      # Cross-references (P123-1) ride the reflex guard exactly: appended
      # ONLY when present, so every crossref-less entry keeps its stored
      # sha (no revision storm), while an extracting reparse re-mints the
      # entries that gained pointers — the content they are.
      def crossref_fields(entry)
        return [] if entry.crossrefs.empty?

        crossrefs = entry.crossrefs.map do |crossref|
          { "kind" => crossref.kind, "label" => crossref.label,
            "target" => crossref.target, "target_folded" => crossref.target_folded }
            .merge(crossref_keys(crossref))
        end
        [canonical_json({ "crossrefs" => crossrefs })]
      end

      # P124-3: the id-keyed and cross-dictionary fields join the encoding
      # ONLY when set, so a P123-1 headword-keyed pointer hashes byte for
      # byte as before.
      def crossref_keys(crossref)
        { "target_id" => crossref.target_id, "to_dictionary" => crossref.to_dictionary }.compact
      end

      # The only-when-non-empty guard: an empty reflex list contributes NO
      # fields (the pre-P14-1 encoding, byte for byte). `lang_name` (P18-4)
      # is deliberately NOT part of the encoding: display metadata bound for
      # the language_names census, not content identity — keeping it out
      # pins every stored sha (no revision storm on the next full load).
      # `borrowed` (P17-3) is deliberately part of the encoding: flag-bearing reparses change
      # the sha of every reflex-carrying entry, so the next owner-fired
      # `sync <shelf> --parse-only` re-mints those revisions and backfills
      # migration 010's column — the P16-5 recovery pattern, on purpose.
      # `uncertain` (P76 U-6) rides the same rationale for migration 029.
      def reflex_fields(entry)
        return [] if entry.reflexes.empty?

        reflexes = entry.reflexes.map do |reflex|
          { "lang_code" => reflex.lang_code, "language" => reflex.language,
            "word" => reflex.word, "roman" => reflex.roman,
            "word_folded" => reflex.word_folded, "roman_folded" => reflex.roman_folded,
            "borrowed" => reflex.borrowed, "uncertain" => reflex.uncertain }
            .merge(reflex_mining_keys(reflex))
        end
        [canonical_json(reflexes)]
      end

      # Migration 046's relation / attested / attested_year join a reflex's
      # encoding ONLY when set (the crossref_keys rule): every row minted
      # before them hashes byte for byte as before, while the mining
      # reparse re-mints exactly the entries that gained them.
      def reflex_mining_keys(reflex)
        { "relation" => reflex.relation, "attested" => reflex.attested,
          "attested_year" => reflex.attested_year }.compact
      end

      # The STORED form of a passage hash (migration 056): the 32 raw bytes
      # behind +hex+, as a blob for passages.content_sha_raw. The table's
      # virtual content_sha256 serves lower(hex(...)) back, so only the
      # lower-case hex digest form is accepted — anything else could not
      # read back bit-identically and is refused rather than stored.
      def stored(hex)
        unless hex.to_s.match?(/\A[0-9a-f]{64}\z/)
          raise ArgumentError, "not a lower-case sha256 hex digest: #{hex.inspect}"
        end

        Sequel.blob([hex].pack("H*"))
      end

      # JSON with hash keys sorted recursively (by string form), so
      # semantically equal structures serialize — and therefore hash — equal.
      # Also used for the stored annotations_json, keeping rows byte-stable
      # across rebuilds.
      def canonical_json(value)
        JSON.generate(canonicalize(value))
      end

      def canonicalize(value)
        case value
        when Hash
          value.sort_by { |key, _| key.to_s }.to_h { |key, element| [key.to_s, canonicalize(element)] }
        when Array
          value.map { |element| canonicalize(element) }
        else
          value
        end
      end

      # Unambiguous serialization: each field is length-prefixed
      # ("<bytesize>:<bytes>"), nil is the bare marker "~" (distinct from the
      # empty string's "0:"), fields joined with "|" for debuggability only —
      # the length prefixes alone carry the structure.
      def digest(*fields)
        encoded = fields.map { |field| field.nil? ? "~" : "#{field.bytesize}:#{field}" }
        Digest::SHA256.hexdigest(encoded.join("|"))
      end
    end
  end
end
