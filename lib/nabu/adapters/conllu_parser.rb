# frozen_string_literal: true

module Nabu
  module Adapters
    # Streaming parser for one CoNLL-U treebank file — the second parser family
    # (architecture §3), sibling to EpidocParser: a standalone, individually
    # tested component that adapters (UniversalDependencies, and later PROIEL
    # exports) compose. Same call shape as EpidocParser#parse.
    #
    # == The format
    #
    # CoNLL-U is line-based TSV, 10 tab-separated columns per token:
    #
    #   ID FORM LEMMA UPOS XPOS FEATS HEAD DEPREL DEPS MISC
    #
    # A sentence is a block of `#`-comment lines followed by token lines,
    # terminated by a single blank line. One sentence = one Nabu::Passage.
    # Files are multi-MB in the wild (the trimmed fixtures stand in for
    # 1–3 MB test sets), so the read is strictly streaming (each_line — the
    # file is never slurped) and a block is materialized only long enough to
    # emit its Passage.
    #
    # == Passage minting
    #
    # - urn = "<document-urn>:<sent_id>", sent_id from the mandatory
    #   `# sent_id = …` comment. It is mandatory in UD; a block without one is
    #   a Nabu::ParseError (naming the file and the offending block) rather
    #   than a silently-skipped or auto-numbered sentence — a missing sent_id
    #   means the upstream file is malformed, not that we should paper over it.
    # - sequence = block order from 0.
    # - text = the `# text = …` comment (the authoritative surface string),
    #   NFC-normalized. Absent (not the case in any fixture, but legal), it is
    #   reconstructed from the FORM column honoring `SpaceAfter=No` in MISC.
    #   text_normalized is minted by Passage.new (P6-4 per-language search
    #   form, Normalize.search_form) — the parser passes only pristine text.
    #
    # == Annotations (the payload that makes treebanks worth ingesting)
    #
    # annotations = {
    #   "tokens" => [ {"id","form","lemma","upos","xpos","feats","head",
    #                  "deprel","misc"}, … ],   # `_` → dropped, keys stay lean
    #   "source" => <the `# source =` comment, when present>
    # }
    # DEPS (column 9) is intentionally not carried — enhanced dependencies are
    # not used downstream and would bloat every token; HEAD/DEPREL (the basic
    # tree) are kept. Column values are kept as strings, faithful to the TSV.
    #
    # == CoNLL-U quirks encountered in the UD ancient-language fixtures
    #
    # - Multiword tokens (MWT): a range line whose ID is "n-m" (e.g. the Latin
    #   enclitic `essetque` → "14-15") precedes its member tokens and, per
    #   spec, carries only FORM (+ optional MISC); its other 8 columns are `_`.
    #   It is emitted with just the columns it actually has ("id" as the range
    #   string, "form", and "misc" if any) — the generic `_`-drop handles this
    #   without a special case.
    # - Empty nodes: a decimal ID "n.m" (ellipsis in enhanced deps). None occur
    #   in these fixtures; tolerated and emitted verbatim if they do.
    # - PROIEL XPOS: the Gothic/Greek PROIEL treebanks use terse 2-char XPOS
    #   tags ("Pd", "V-", "Nb", "Df", …) — carried through untouched.
    # - MISC citations: PROIEL rows carry the source reference as `Ref=MATT_7.12`
    #   / `Ref=1.20.1` inside MISC (kept as-is inside the token's "misc"),
    #   alongside `LId=` lemma-disambiguators. Sanskrit-Vedic adds extra
    #   sentence-level comments (`# citation_text=…`, `# layer=…`). By
    #   default only sent_id/text/source are interpreted; +sentence_comments+
    #   arms the translation/reference/original-reading and METADATA_COMMENTS
    #   whitelists (the latter newdoc-scoped — see NEWDOC); the rest are
    #   ignored.
    # - License variance is per-treebank (see the UD adapter + fixture README);
    #   the parser is license-agnostic.
    class ConlluParser
      COLUMN_COUNT = 10

      # The nine token keys we keep, in TSV order, minus DEPS (index 8). Index
      # into the split line; nil marks a column deliberately skipped.
      TOKEN_KEYS = %w[id form lemma upos xpos feats head deprel deps misc].freeze
      private_constant :TOKEN_KEYS

      DROPPED_COLUMNS = %w[deps].freeze
      private_constant :DROPPED_COLUMNS

      MWT_ID = /\A\d+-\d+\z/
      private_constant :MWT_ID

      # P118-R4 S6 (the held-but-dark audit): the ONE sentence-comment
      # whitelist beyond sent_id/text/source. Translation comments, under
      # their upstream key names verbatim (live census of canonical/ud,
      # 2026-10-11: reference 39,512 · translated_text 4,781 [caval] ·
      # translation 3,601 [hittb, dipsgg] · sent_transl_en/ru ~3,170
      # [birchbark, many empty] · transl_en_1/2, transl_ru [birchbark] ·
      # text_en 1,072 [pisandub, bohairic, tonqq]) ride annotations
      # "translations" => {key => text}; the reference comment (ittb/llct/
      # dipwbg "reference", egyptian-pc "ref") rides "reference". Empty
      # values mint nothing.
      #
      # Widened from the live census of canonical/ud, 2026-11-27: the TuDeT
      # per-language keys (text_eng 613 [tupinamba, guarani] + 3 [pisandub]
      # · text_por 584 [tupinamba, many empty] · text_spa 59 · text_port 22
      # [guarani]), TUECL's English sentence rendering `gloss` (93), HittB's
      # one-off spelling `translated` (3), and by TRANSLATION_PATTERNS the
      # language-tagged `text[<tag>]` (Manchu GDUD text[eng], 81 — any tag
      # rides) and birchbark's two-sided-letter splits (transl_ru-1…4,
      # transl_en_2-1/2, ~70). Still dropped, as a different class: text_lzh
      # (MiCA's Chinese SOURCE line the Tangut renders, 503) and OGLauRo's
      # gk_text/arm_text — parallel witnesses, not translations.
      #
      # Widened from the census of canonical/ud, 2026-12-23 (the eighteen
      # Uralic treebanks of UD 2.19): Russian `text_ru` (447 — Erzya,
      # Komi-Zyrian Lattice and IKDP, Komi-Permyak, Tundra Nenets),
      # Finnish `text_fi` (442) and `text_fin` (2), and the renderings into
      # the sister languages that the parallel example sets carry
      # (`text_kpv` 72, `text_koi` 52, `text_olo` 70, `text_mdf` 93,
      # `text_sms` 93).
      TRANSLATION_COMMENTS = %w[text_en translation translated_text sent_transl_en sent_transl_ru
                                transl_en_1 transl_en_2 transl_ru
                                text_eng text_spa text_por text_port gloss translated
                                text_ru text_fi text_fin text_kpv text_koi text_olo text_mdf text_sms].freeze
      TRANSLATION_PATTERNS = [/\Atext\[[^\]=]+\]\z/, /\Atransl_(?:en|ru)(?:_\d+)?-\d+\z/].freeze
      REFERENCE_COMMENTS = %w[reference ref].freeze

      # The original readings: the same sentence in another FORM beside the
      # `# text` surface (census as above) — DIPI's Leiden-bracketed `orig`
      # (84; its per-token copy is MISC Orig=), the transliterations
      # `translit` (7,112: hebrew-ptnk, old-georgian-glc, middle-armenian-
      # armtdp, old-turkish-tonqq) and `transliterated_text` (4,781, caval),
      # and BOUN's Ottoman-script `text_arabic` (514; the passage text is the
      # Latin transcription). Each rides its verbatim key as a top-level
      # annotation on its OWN sentence — the reference precedent, never
      # newdoc-carried. Empty values mint nothing.
      # The Uralic treebanks' `text_orig` (167 — Erzya, Moksha, Komi-Zyrian
      # Lattice, Komi-Permyak; census 2026-12-23) is the source's own
      # spelling: pre-reform orthography in the older Erzya books, the
      # grammar's hyphenated or stress-marked print in the cited examples.
      # Tundra Nenets keeps its pause-marked transcription (`<p>` pauses,
      # `<n>` noises, the transcriber's own tags) beside `# text` under two
      # spellings, `p_text` (93, the map tasks) and `text_p` (77, the Pear
      # Story; census 2026-12-28) — mostly equal to the text, sometimes the
      # fuller reading (`яда<a>дмʼ` where the text has `ядадмʼ`).
      READING_COMMENTS = %w[orig translit transliterated_text text_arabic text_orig p_text text_p].freeze

      # Interlinear glosses — the sentence word by word, morphemes tagged
      # (Moksha JR `gloss_en` 28, Komi-Permyak UH `gloss_ru` 19; census
      # 2026-12-23). Neither a translation nor a reading: each rides its
      # verbatim key on its own sentence, the reading precedent. (TUECL's
      # bare `gloss` is a sentence translation and stays one.)
      GLOSS_COMMENTS = %w[gloss_en gloss_ru].freeze

      # The metadata comments (the aggressive-mining law; census of
      # canonical/ud 2026-10-19), upstream key → annotation key. Keys ride
      # VERBATIM except three folds: the three spellings of the document
      # opener (`newdoc id` 23,162 sentences incl. the perseus treebanks'
      # CTS-shaped ids, the bare `newdoc` [rnc, ruthenian], `newdoc_id`
      # [birchbark, rnc, ruthenian]) → "newdoc_id", and the GUM-style
      # `meta::` namespace (coptic-bohairic) sheds its prefix. The dates
      # stay under their own upstream keys — date_created (birchbark,
      # 1,203 letters, 25 bands "1430-1450"), created (rnc 56, ruthenian 4:
      # "1652", "1698-05-02", "1391.08.25;1500-1600"), date (ruthenian 79:
      # "1653"; egyptian-pc 3,089: "6th Dynasty"/"5th Dynasty") — the
      # timeline's UdSentenceDates lane reads them. egyptian-pc's
      # place/king/genre/title/spell/section/edition/lang ride with them,
      # and its TLA sentence ids (crosswalk material; "No" ×134 is
      # upstream's own absence mark). The ArmTDP-style `doc_title` (both
      # Middle Armenian newdoc runs; one rnc document) folds into "title"
      # beside the coptic `meta::title`. Empty values mint nothing.
      METADATA_COMMENTS = {
        "newdoc id" => "newdoc_id", "newdoc" => "newdoc_id", "newdoc_id" => "newdoc_id",
        "title" => "title", "meta::title" => "title", "doc_title" => "title",
        "meta::author" => "author",
        "meta::document_cts_urn" => "document_cts_urn",
        "date_created" => "date_created", "created" => "created", "date" => "date",
        "place" => "place", "king" => "king", "genre" => "genre", "spell" => "spell",
        "section" => "section", "edition" => "edition", "lang" => "lang", "TLA" => "TLA"
      }.freeze

      # A comment opening an upstream document (CoNLL-U `# newdoc`, with or
      # without an id, in the three spellings the treebanks use). The
      # metadata comments of an opener's block belong to the whole document:
      # they carry to every following sentence until the next opener; a
      # comment on any other block belongs to its sentence alone (and wins
      # there over the document's).
      NEWDOC = /\Anewdoc(?:\s+id|_id)?\s*(?:=|\z)/

      # Same signature family as EpidocParser#parse. +license_override+ (P10-4)
      # rides through to the Document unchanged (nil default); the parser stays
      # license-agnostic — the caller decides the per-document class.
      #
      # +citation+ (P23-1): an optional callable mapping the upstream sent_id to
      # the citation minted into the passage urn. Default nil keeps the sent_id
      # verbatim (every existing caller unchanged). Damaskini uses it to strip
      # the corpus-continuous "<newdoc-id>." prefix from its sent_ids — the doc
      # id already lives in the document urn. A hook returning a blank citation
      # is a caller bug surfaced as ParseError, never a silently bad urn.
      #
      # +metadata+ (P23-1): document-level metadata rides through to the
      # Document unchanged (default {}) — the caller extracted it (TSV headers,
      # catalogue rows); the parser neither reads nor invents any.
      #
      # +sentence_comments+ (P118-R4): true arms the TRANSLATION_COMMENTS /
      # REFERENCE_COMMENTS whitelist (the UD adapter); default off.
      def parse(source, urn:, language:, title: nil, canonical_path: nil, license_override: nil,
                citation: nil, metadata: {}, sentence_comments: false)
        document = Nabu::Document.new(
          urn: urn, language: language, title: title, metadata: metadata,
          canonical_path: canonical_path || source.to_s, license_override: license_override
        )

        document_scope = {}
        each_block(source) do |block, sequence|
          sentence_metadata = {}
          if sentence_comments
            own = metadata_comments(block)
            document_scope = own if newdoc?(block)
            sentence_metadata = document_scope.merge(own)
          end
          document << build_passage(block, document_urn: urn, language: language,
                                           sequence: sequence, citation: citation,
                                           sentence_comments: sentence_comments,
                                           sentence_metadata: sentence_metadata)
        end

        raise Nabu::ParseError, "#{source}: no sentence blocks found" if document.empty?

        document
      end

      private

      # One accumulating sentence block: raw comment strings (sans leading `#`)
      # and the token lines already split into columns, plus the line number of
      # the block's first line for error messages.
      Block = Struct.new(:comments, :tokens, :first_line)
      private_constant :Block

      # Stream +source+ line by line, yielding a completed Block (and its 0-based
      # sequence) at each blank-line terminator. Never slurps the file.
      def each_block(source)
        sequence = 0
        block = nil
        line_no = 0

        read_lines(source) do |raw|
          line_no += 1
          line = raw.chomp

          if line.empty?
            next if block.nil?

            yield block, sequence
            sequence += 1
            block = nil
          elsif line.start_with?("#")
            block ||= Block.new([], [], line_no)
            block.comments << line.sub(/\A#\s?/, "")
          else
            block ||= Block.new([], [], line_no)
            block.tokens << split_token_line(line, source: source, line_no: line_no)
          end
        end

        # A file that does not end in a blank line still yields its last block.
        yield block, sequence if block
      end

      # +source+ is a filesystem path (String) opened streaming, or an already
      # open IO-like (StringIO in tests) iterated directly. A String is always a
      # path — String#each_line would otherwise iterate the path text itself.
      def read_lines(source, &block)
        if source.is_a?(String)
          File.open(source, "r:UTF-8") { |io| io.each_line(&block) }
        else
          source.each_line(&block)
        end
      end

      def split_token_line(line, source:, line_no:)
        columns = line.split("\t", -1)
        unless columns.length == COLUMN_COUNT
          raise Nabu::ParseError,
                "#{source}:#{line_no}: expected #{COLUMN_COUNT} tab-separated columns, " \
                "got #{columns.length}: #{line.inspect}"
        end
        columns
      end

      def build_passage(block, document_urn:, language:, sequence:, citation: nil, sentence_comments: false,
                        sentence_metadata: {})
        sent_id = comment_value(block, "sent_id")
        if sent_id.nil? || sent_id.empty?
          raise Nabu::ParseError,
                "block starting at line #{block.first_line}: missing mandatory `# sent_id`"
        end

        cite = citation ? citation.call(sent_id) : sent_id
        if cite.nil? || cite.to_s.empty?
          raise Nabu::ParseError,
                "block starting at line #{block.first_line}: citation hook minted a blank " \
                "citation for sent_id #{sent_id.inspect}"
        end

        text = passage_text(block)
        Nabu::Passage.new(
          urn: "#{document_urn}:#{cite}",
          language: language,
          text: text,
          annotations: annotations(block, sentence_comments: sentence_comments).merge(sentence_metadata),
          sequence: sequence
        )
      end

      def newdoc?(block)
        block.comments.any? { |comment| comment.match?(NEWDOC) }
      end

      # The block's own METADATA_COMMENTS, {annotation key => NFC value}.
      def metadata_comments(block)
        METADATA_COMMENTS.each_with_object({}) do |(upstream, key), found|
          value = comment_value(block, upstream).to_s.strip
          found[key] ||= Nabu::Normalize.nfc(value) unless value.empty?
        end
      end

      # The `# text =` surface string (NFC), else a reconstruction from FORM.
      def passage_text(block)
        raw = comment_value(block, "text")
        raw = reconstruct_text(block) if raw.nil? || raw.empty?
        Nabu::Normalize.nfc(raw)
      end

      def annotations(block, sentence_comments: false)
        result = { "tokens" => block.tokens.map { |columns| token_hash(columns) } }
        source = comment_value(block, "source")
        result["source"] = source if source && !source.empty?
        sentence_comments ? result.merge(sentence_comment_annotations(block)) : result
      end

      # The whitelist's annotations (opt-in: callers whose translations
      # already ride a sibling document — old-tibetan's -en Dotson lane —
      # keep them out of the original's passages).
      def sentence_comment_annotations(block)
        result = {}
        translations = (TRANSLATION_COMMENTS + patterned_translation_keys(block)).filter_map do |key|
          value = comment_value(block, key).to_s.strip
          [key, Nabu::Normalize.nfc(value)] unless value.empty?
        end
        result["translations"] = translations.to_h unless translations.empty?
        reference = REFERENCE_COMMENTS.lazy.map { |key| comment_value(block, key).to_s.strip }
                                           .find { |value| !value.empty? }
        result["reference"] = reference if reference
        (READING_COMMENTS + GLOSS_COMMENTS).each do |key|
          value = comment_value(block, key).to_s.strip
          result[key] = Nabu::Normalize.nfc(value) unless value.empty?
        end
        result
      end

      # The block's comment keys matching TRANSLATION_PATTERNS, in comment
      # order, each once.
      def patterned_translation_keys(block)
        block.comments.filter_map do |comment|
          key = comment[/\A([^=]+?)\s*=/, 1]
          key if key && TRANSLATION_PATTERNS.any? { |pattern| pattern.match?(key) }
        end.uniq
      end

      # A token as a lean hash: `_` placeholders and the dropped DEPS column
      # become absent keys. MWT range lines (only FORM/MISC populated) and empty
      # nodes fall out of this naturally.
      def token_hash(columns)
        hash = {}
        TOKEN_KEYS.each_with_index do |key, index|
          next if DROPPED_COLUMNS.include?(key)

          value = columns[index]
          next if value.nil? || value == "_"

          hash[key] = value
        end
        hash
      end

      # First `# key = value` comment for +key+, or nil. Tolerant of the exact
      # UD spacing (`# key = value`) and the loose `# key=value` some treebanks
      # emit for their non-standard comments.
      def comment_value(block, key)
        prefix = /\A#{Regexp.escape(key)}\s*=\s*/
        line = block.comments.find { |comment| comment.match?(prefix) }
        line&.sub(prefix, "")
      end

      # Reconstruct surface text from FORM, honoring SpaceAfter=No. A MWT range
      # supplies the surface for its member tokens (which are then skipped);
      # empty nodes contribute nothing. Fallback only — no fixture needs it.
      def reconstruct_text(block)
        out = +""
        skip_through = nil
        block.tokens.each do |columns|
          id = columns[0]
          next if id.include?(".") # empty node

          if (range = id.match(/\A(\d+)-(\d+)\z/))
            skip_through = range[2].to_i
            append_form(out, columns)
          elsif skip_through && id.to_i <= skip_through
            skip_through = nil if id.to_i == skip_through
          else
            append_form(out, columns)
          end
        end
        out.strip
      end

      def append_form(out, columns)
        out << columns[1]
        out << " " unless columns[9].to_s.split("|").include?("SpaceAfter=No")
      end
    end
  end
end
