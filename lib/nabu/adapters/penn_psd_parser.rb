# frozen_string_literal: true

require "strscan"

module Nabu
  module Adapters
    # Parser family for Penn Treebank labeled bracketing (.psd) — the
    # historical-corpus lingua franca of the Penn parsed-corpora school
    # (HeliPaD, PPCHY, PCMEP and the native IcePaHC; YCOE planned). A
    # standalone, individually tested component adapters compose, with the
    # house parser call shape: #parse(source, urn:, language:, title:,
    # canonical_path:) plus the one family knob, +id_prefix:+ (below).
    #
    # == The format (censused against test/fixtures/helipad/)
    #
    # A .psd file is a stream of balanced-parenthesis tree blocks separated
    # by blank lines, one block per sentence/token-unit:
    #
    #   ( (IP-MAT (CODE <P_7>)
    #             (NP-SBJ *exp*)
    #             (NP-PRD (Q^N^PL Manega-manag) …)
    #             (BEDI^3^PL uuaron-wesan) …
    #             (. .-.))
    #     (ID OSHeliandC.1.1-5))
    #
    # - The top-level block is UNLABELED: its children are the content tree
    #   (IP-MAT/IP-SUB/…) and exactly one (ID <token>) leaf — the stable
    #   upstream citation id, minted verbatim into the passage urn.
    # - Preterminal leaves are (TAG text). Three leaf kinds:
    #   - (CODE <…>)   editorial/metrical markers (see below), not text;
    #   - empty categories — text starting with "*" (*exp*, *ICH*-1, *T*-1,
    #     *con*, …) or exactly "0" (zero complementizer/relativizer) — the
    #     standard Penn null elements: no surface text, kept in the tokens
    #     lane (the tree is incomplete without them);
    #   - real tokens. HeliPaD fuses surface form and lemma into one atom,
    #     "form-lemma" (Manega-manag, uuaron-wesan, ",-,"), split on the
    #     LAST hyphen (fixture README; a form containing hyphens keeps
    #     them). An unhyphenated leaf is a form-only token with NO lemma
    #     key — never an invented lemma (YCOE ships exactly that shape).
    # - Tags carry morphology inline, "^"-separated after the POS head
    #   (Q^N^PL, BEDI^3^PL, GE+VBDI^3^SG, PRO$^N^3^SG): split on the FIRST
    #   caret into "pos" + "morph" (morph absent when the tag has none —
    #   VB, P, CONJ). Nonterminal labels (NP-SBJ, CP-REL-1, IPX-SUB=0) are
    #   never interpreted; they survive verbatim in the "tree" annotation
    #   and as the "tag" of empty categories.
    # - Parens can NEVER appear inside leaf text (the format's own escape
    #   for that is -LRB-/-RRB-; none censused in HeliPaD), so the reader
    #   tokenizes on parens/whitespace — a real lexer over balanced trees,
    #   not a regex hack. Unbalanced input, stray top-level atoms, a block
    #   without its (ID …), or a preterminal with several atoms are all
    #   Nabu::ParseError (quarantine), never papered over.
    #
    # == Metrical / editorial markers: the (CODE …) lane
    #
    # HeliPaD's metre and codicology ride (CODE <…>) leaves interleaved
    # with the tokens: <R_n> verse-line n begins, <C> caesura (the
    # half-line boundary of Germanic alliterative verse), <F_n> fitt n
    # begins, <MS_5a> folio, <P_7> edition page, <COM:HELIAND_C> comment.
    # The parser does NOT interpret them — it strips the angle brackets and
    # keeps each marker AT ITS POSITION in the tokens lane ({"code" => "C"}
    # between the two half-lines' tokens), so lineation, caesurae and fitt
    # boundaries stay reconstructible downstream without baking HeliPaD
    # semantics into the family.
    #
    # == Passage minting (tree block = passage)
    #
    # - urn = "<document-urn>:<id tail>", where the tail is the block's ID
    #   with "<id_prefix>." stripped when the caller passes +id_prefix:+ and
    #   the ID starts with it ("OSHeliandC.1.1-5" → "1.1-5"); otherwise the
    #   full ID verbatim. The verbatim ID always rides annotations["id"].
    # - sequence = block ordinal from 0 (a block whose tree carries no
    #   surface text mints no passage but keeps its ordinal — the PROIEL
    #   convention).
    # - text = token forms in tree order, single-spaced, with closing
    #   punctuation forms (only [,.;:!?] censused) attached to the
    #   preceding token; NFC at this boundary (whole file, once).
    #
    # == Annotations
    #
    #   "tokens" => the in-order lane: {"form","lemma","pos","morph"} for
    #               real tokens (absent fields mint no key — the lean-hash
    #               convention the lemma indexer reads), {"tag","empty"}
    #               for null elements, {"code"} for CODE markers.
    #   "id"     => the (ID …) token verbatim.
    #   "tree"   => the whole block re-serialized as a single-line
    #               S-expression (atoms verbatim, one space between
    #               elements) — the retained syntax lane, round-trippable
    #               to the constituency structure.
    #
    # == The family seam (what varies across Penn corpora)
    #
    # - ID conventions: HeliPaD "OSHeliandC.<tree-ordinal>.<line-range>";
    #   YCOE "cocathom1,ÆCHom_I,_1:10.1" (file,text:citation); IcePaHC
    #   "2008.OFSI.NAR-SAG,.3". The parser treats the ID as an OPAQUE
    #   required token; +id_prefix:+ is the one minting convenience, and an
    #   adapter with a different grain does its own tail derivation from
    #   annotations["id"].
    # - Lemmatization: fused form-lemma leaves (HeliPaD, IcePaHC ≥0.9) vs
    #   none in the .psd (YCOE — its lemmas live in sibling .pos files an
    #   adapter would join OUTSIDE this parser). Both shapes parse here.
    # - Tag vocabularies differ per corpus (Old Saxon vs OE vs Icelandic
    #   tag sets); the parser never interprets tags beyond the "^" morph
    #   separator (absent in YCOE: "pos" is then the whole tag).
    # - Document grain: adapters decide file-vs-corpus grain; the parser
    #   parses ONE file into ONE document.
    #
    # == The conventions profiles (+conventions:+)
    #
    # The leaf atoms differ across the school, so the family carries named
    # profiles instead of guessing per file:
    #
    # - :helipad (the default — byte-frozen for HeliPaD): fused form-lemma
    #   atoms, every block carries an (ID …), the "<id_prefix>." tail.
    # - :ppche (P152 — the Penn Parsed Corpora of Historical English and
    #   their Yiddish sibling PPCHY, per the PPCHE annotation guidelines):
    #   - atoms are forms only — hyphens are part of the word
    #     (dovid-noyekhn), never a lemma split;
    #   - a split orthographic word carries "@" at the split site ("oyf@"
    #     + "@n" → surface "oyfn"); tokens keep the forms verbatim;
    #   - word^gloss (the Hebrew-component glosses: h^the, yomem^UNKNOWN)
    #     → token form + "gloss", the surface renders the word alone;
    #   - "%EXCL%" is upstream's Unix-safe "!" — decoded on the surface;
    #   - IDs are "FILE,PAGE.N": the urn tail is the part after the first
    #     comma, a page-less ID's leading "." dropped ("…,.2" → "2");
    #   - ID-less blocks whose content is CODE leaves only (<P_156>,
    #     <BEGIN_…>) are page/file markers — they mint no passage and keep
    #     their ordinal; an ID-less block with real content still raises.
    # - :icepahc (the Icelandic Parsed Historical Corpus, release 2024.03 —
    #   censused over all 61 files, test/fixtures/icepahc/README.md):
    #   - every file opens with a CorpusSearch "/* … */" comment (the
    #     release README, verbatim): skipped; a comment anywhere else is
    #     not censused and stays a stray-atom ParseError;
    #   - atoms are fused form-lemma, split on the LAST hyphen (the
    #     :helipad rule); tags are "<word class>-<case>" (N-A, PRO-N,
    #     ADJS-D): a final -N/-A/-D/-G segment is the case → "morph", the
    #     rest "pos" (VBDI, NPR, CONJ-1 keep the whole tag as pos);
    #   - a split word is marked with "$" at the split site ("bíl$" +
    #     "$inn" → surface "bílinn"); tokens keep the forms verbatim;
    #   - the forms' entity markup decodes in the token form and the
    #     surface: <dash/>, <dash>, </dash> → "-", <apostrophe> → "'",
    #     <slash> → "/" (the release's own tagged view decodes exactly
    #     these in its form column); the lemma stays verbatim;
    #   - (LB |-|) is a verse-line break inside quoted poetry: the code
    #     lane ({"code" => "LB"}), never the surface;
    #   - IDs are "FILE,PAGE.N" | "FILE,.N" — the :ppche tail rule;
    #   - an ID-less block (17 in the release: stray punctuation trees and
    #     four sentences whose ID was lost) mints no passage and keeps its
    #     ordinal; each is RECORDED on the document metadata as
    #     "unidentified_trees" ([{sequence, after: <the preceding ID>,
    #     text}]), never dropped silently and never given an invented ID.
    # - :farpahc (the Faroese Parsed Historical Corpus 0.1, IcePaHC's
    #   sister treebank — censused over all three files,
    #   test/fixtures/farpahc/README.md): everything :icepahc does (the
    #   header comment, the case suffix, "$" splits, <dash/> markup, the
    #   "FILE,.N" tail), with two real differences in the bytes:
    #   - word atoms carry NO lemma (no word atom in the release holds a
    #     hyphen); only punctuation keeps the fused ".-." shape, split as
    #     :icepahc splits it;
    #   - LB is a word-class tag — the verb blíva "become" (LB, LBDI, LBPI
    #     …; the release's own tagged view lists "blíva LB") — so (LB …)
    #     is a real token on the surface, never a verse-line break;
    #   - no ID-less block is censused: one raises (the :helipad rule).
    # - :ipchg (the Indiana Parsed Corpus of Historical High German —
    #   censused over all 146 current files, test/fixtures/ipchg/README.md):
    #   - atoms are "form=lemma", split on the LAST "=" that has text on
    #     both sides (a form may carry "=" itself — "mánig=ſláhtigen=
    #     manig-slahtig"; the formula sign "===" is form "=", lemma "=");
    #     an atom without such a split is form-only (the ENHG texts are
    #     largely unlemmatized: "(. ?)", "(D^A^SG Dise)"), a trailing "="
    #     with nothing after it is dropped ("auff@=" → form "auff@"), and
    #     the lemma "_" — upstream's placeholder for "no lemma" — mints no
    #     lemma key; tags keep the family's pos^morph split;
    #   - "@" joins orthographic words: at a token edge it is the clitic
    #     split of the tagset page ("in@" + "@s" → surface "ins"), inside a
    #     form the MHG diplomatic transcriptions' word-internal line break
    #     ("ter@ra", "her@re"); either way the surface drops it and glues,
    #     the token keeps the form verbatim; an "=" left inside a form is
    #     the same transcriptions' word-division sign ("ge=uuáhſan",
    #     "uuérlt=uínſtre") and leaves the surface too (a form that is only
    #     "=" — the formula sign — renders as itself); the punctuation
    #     names PARENL / PARENR (the parser-safe spelling of a parenthesis,
    #     ~3,000 leaves) render "(" and ")", gluing inward;
    #   - (META <,>) leaves — the pre-0.7a spelling of (CODE <,>) that
    #     some files still carry — ride the code lane like CODE;
    #   - ID-less CODE/META-only blocks (the four-to-five header blocks
    #     every file opens with: tagger and parser versions, annotator,
    #     annotation version) mint no passage and keep their ordinal; an
    #     ID-less block with real content mints no passage either and is
    #     recorded as "unidentified_trees" (the :icepahc rule);
    #   - IDs are "TEXT-ID,.N" — the :ppche tail rule ("…,.10a" → "10a").
    # - :pceec (the Parsed Corpus of Early English Correspondence 2 — the
    #   PPCHE scheme with lemmas and per-tree letter metadata; censused
    #   over all 84 lemmatized files, test/fixtures/pceec2/README.md):
    #   - everything :ppche does (forms only before the lemma, "@" split
    #     sites rejoined, the "FILE,PAGE.N" tail, ID-less CODE marker
    #     blocks skipped, an ID-less content block raises);
    #   - atoms are "form#lemma", split on the LAST "#" (never inside a
    #     form in the release); the lemma "NA" — the lemmatizer's "not
    #     applicable" for names and foreign words — mints no lemma key;
    #   - every tree carries a top-level (METADATA (AUTHOR …) (RECIPIENT …)
    #     (LETTER …)) node beside its content: never text, never walked
    #     (the adapter reads the letter record; the tree keeps it verbatim);
    #   - the Helsinki character codes of docs/coding_conventions.html
    #     decode in the token form and the surface: +t þ, +T Þ, +g ȝ,
    #     +G Ȝ, +L £; the punctuation entities <paren> "(", <$$paren> ")",
    #     <bracket> "[", <$$bracket> "]", <slash> "/" likewise (opening
    #     marks glue to the next word, closing to the previous); any other
    #     <…> punctuation is markup and leaves the surface;
    #   - superscript brackets ("M=r=" for Mʳ, "w=ch=") and the word-
    #     initial "$" of an emended word stay in the token form and leave
    #     the surface ("M=r=" → "Mr").
    # - :pomic (the Parsed Old and Middle Irish Corpus, version 0.1 —
    #   censused over all 14 files, test/fixtures/pomic/README.md):
    #   - the (ID …) leaf sits INSIDE the content root, its first child
    #     ("( (IP-MAT (ID cam.4) …))"), never beside it; exactly one per
    #     tree, as everywhere;
    #   - every tree carries the editor's English translation as a
    #     (TRANS: "…") leaf, words joined by "_": never text, never a
    #     token — the "translation" annotation, underscores read as spaces
    #     and the enclosing quote marks dropped (the tree keeps it verbatim);
    #   - atoms are forms only: the hyphen is the corpus's own compound /
    #     preverb boundary (as-ber, dag-imratib), never a lemma split;
    #     tags are "<word class>-<case>" (N-N, NS-A, P+D-D): a final
    #     -N/-A/-G/-D/-V segment is the case → "morph" (the manual's dash
    #     tags), the rest "pos";
    #   - word division is the corpus's ("all mutations count as separate
    #     words"): a written mutation — (NAS n), (GEM h) — is its own token
    #     and renders as its own word; (LEN LEN), the unwritten lenition,
    #     is a null element ({"tag" => "LEN", "empty" => "LEN"}, also its
    #     "lEN"/"len" spellings), no surface;
    #   - (CODE …) leaves (page and verse numbers, "[" "]" brackets,
    #     "hymn_omitted", "poetry_omitted") ride the code lane; a tree of
    #     CODE leaves only (an omitted poem) mints no passage;
    #   - a tree whose every word sits inside a LATIN constituent (the
    #     Latin lemmata the Irish homilies and commentaries quote, FW
    #     words and their CONJ) is a Latin passage: language "lat", the
    #     document keeps its Irish code; a tree mixing the two stays Irish;
    #   - IDs are "FILE.N" — the +id_prefix:+ tail; an ID repeated within a
    #     file (upstream numbering slips: mass.37 twice) keeps its bare
    #     tail on its first minted passage and takes "~2", "~3" … after,
    #     in document order (never merged, never dropped).
    # - :ppchf (MCVF 2.0 and the Penn-BFM Parsed Corpus of Historical
    #   French, Santorini's French guidelines — doc/annotation-french/pos/
    #   pos-splitting.html, censused over twelve files,
    #   test/fixtures/mcvf-ppchf/README.md):
    #   - atoms are forms only (hyphens belong to the word: va-t); tags
    #     carry no morphology (NCS, VJ, PONFP); IDs are "FILE,PAGE.N" — the
    #     :ppche tail; ID-less CODE-only blocks (<BEGIN_…>, <P_n>, [...])
    #     are markers; an ID-less content block is recorded as
    #     "unidentified_trees" (the :icepahc rule), never raised;
    #   - "@" marks a split site twice ("a@" + "@u" → "au", "d@ @u@ @dict"
    #     → "dudict"); a one-letter form split in two takes an added zero
    #     ("o@" + "@0" → "o"), which never renders;
    #   - "#" stands where modern spelling has an apostrophe the original
    #     lacks ("j#" + "ajoute" → "jajoute"): dropped, glued to the next
    #     word; an elided form written with its apostrophe ("d'", "qu'")
    #     glues the same way ("d' ist" → "d'ist");
    #   - "=" unifies words written apart ("puis=que", "a=fin"): the
    #     surface reads them apart again, except after an apostrophe
    #     ("d'=ore=en=avant" → "d'ore en avant"). The rare combination
    #     with a split ("qu# i=l a" for "qui la") renders approximately;
    #     the tokens keep every form verbatim;
    #   - a hyphen split off its word ("est-ce" → "est - ce", the
    #     guidelines' first splitting case) closes up again on both sides,
    #     except as a passage's first leaf (a speech dash: "- J'ay");
    #   - (PON <paren>) / (PON <$$paren>) are parentheses; (PONFP EOS) is a
    #     silent end-of-sentence leaf; << and >> render as written.
    #
    # +metadata:+ / +license_override:+ pass through to the Document;
    # +annotate:+ (a callable, verbatim ID → Hash) merges adapter-derived
    # passage annotations (PPCHY's per-item court-testimony dates).
    class PennPsdParser
      # Penn null elements: *…* (optionally trace-indexed), bare *, or 0.
      EMPTY_CATEGORY = /\A(?:\*[^\s()]*|0)\z/
      # Closing punctuation that attaches to the preceding token (the only
      # punctuation forms censused in HeliPaD; opening quotes would need a
      # family extension, noted rather than guessed).
      NO_SPACE_BEFORE = /\A[,.;:!?]+\z/
      CONVENTIONS = %i[helipad ppche icepahc farpahc ipchg pceec pomic ppchf].freeze
      # :pomic — the language of a tree whose every word sits in a LATIN
      # constituent.
      LATIN = "lat"
      # Profiles that skip ID-less CODE-only marker blocks.
      MARKER_PROFILES = %i[ppche ipchg pceec ppchf].freeze
      # Profiles that record an ID-less content block instead of raising.
      RECORDING_PROFILES = %i[icepahc ipchg ppchf].freeze
      # Profiles whose urn tail is the ID after its first comma.
      COMMA_TAIL_PROFILES = %i[ppche icepahc farpahc ipchg pceec ppchf].freeze
      # The CorpusSearch header comment opening every IcePaHC/FarPaHC file.
      HEADER_COMMENT = %r{\A\s*/\*.*?\*/}m
      HEADER_PROFILES = %i[icepahc farpahc].freeze
      private_constant :EMPTY_CATEGORY, :NO_SPACE_BEFORE, :HEADER_COMMENT, :MARKER_PROFILES, :RECORDING_PROFILES,
                       :COMMA_TAIL_PROFILES,
                       :HEADER_PROFILES

      # Same signature family as EpidocParser/ConlluParser/ProielParser#parse.
      def parse(source, urn:, language:, title: nil, canonical_path: nil, id_prefix: nil,
                conventions: :helipad, metadata: {}, license_override: nil, annotate: nil)
        raise ArgumentError, "unknown conventions #{conventions.inspect}" unless CONVENTIONS.include?(conventions)

        @conventions = conventions
        path = resolve_canonical_path(source, canonical_path)
        blocks = read_blocks(source, path)
        raise ParseError, "#{path}: no tree blocks found" if blocks.empty?

        metadata = metadata.merge(unidentified_trees(blocks, path)) if RECORDING_PROFILES.include?(conventions)
        @annotate = annotate
        document = Document.new(urn: urn, language: language, title: title, canonical_path: path,
                                metadata: metadata, license_override: license_override)
        build_document(blocks, document: document, path: path, id_prefix: id_prefix)
      end

      private

      def resolve_canonical_path(source, canonical_path)
        return canonical_path if canonical_path
        return source if source.is_a?(String)
        return source.path if source.respond_to?(:path) && source.path

        raise ArgumentError, "canonical_path: is required when parsing from an IO without a #path"
      end

      # Whole-file read: .psd is line-oriented plain text, and the largest
      # real member of the family (heliand.psd) is 3.4 MB — far under the
      # only-stream-above-~5MB line, and the balanced reader needs no DOM.
      # NFC once, here, at the adapter boundary.
      def read_blocks(source, path)
        content = source.is_a?(String) ? File.read(source, encoding: Encoding::UTF_8) : source.read
        content = content.sub(HEADER_COMMENT, "") if HEADER_PROFILES.include?(@conventions)
        PsdReader.new(Normalize.nfc(content), path).blocks
      end

      # :icepahc — the ID-less blocks, recorded (class notes); {} when none.
      def unidentified_trees(blocks, path)
        after = nil
        trees = []
        blocks.each_with_index do |block, sequence|
          next after = block_id(block) if block_id(block)
          next if %i[ipchg ppchf].include?(@conventions) && marker_block?(block)

          sentence = PsdExtraction.new(block, path: path, ordinal: sequence + 1, conventions: @conventions,
                                              require_id: false).call
          trees << { "sequence" => sequence, "after" => after, "text" => sentence.text }.compact
        end
        trees.empty? ? {} : { "unidentified_trees" => trees }
      end

      def block_id(block)
        block.find { |node| node.is_a?(Array) && node.size == 2 && node[0] == "ID" && node[1].is_a?(String) }&.last
      end

      def build_document(blocks, document:, path:, id_prefix:)
        @seen_tails = Hash.new(0)
        blocks.each_with_index do |block, sequence|
          next if MARKER_PROFILES.include?(@conventions) && marker_block?(block)
          next if RECORDING_PROFILES.include?(@conventions) && block_id(block).nil?

          sentence = PsdExtraction.new(block, path: path, ordinal: sequence + 1, conventions: @conventions).call
          next if sentence.text.empty? # a tree of only CODE markers/empties has no surface

          document << passage(sentence, document: document, sequence: sequence, id_prefix: id_prefix,
                                        block: block)
        end
        raise ParseError, "#{path}: every tree block was surface-empty" if document.empty?

        document
      rescue ValidationError => e
        raise ParseError, "#{path}: #{e.message}"
      end

      # :ppche page/file markers: no (ID …) and nothing but CODE leaves
      # (:ipchg also META, its older spelling of CODE).
      def marker_block?(block)
        labels = @conventions == :ipchg ? %w[CODE META] : %w[CODE]
        block.all? { |node| node.is_a?(Array) && node.size == 2 && labels.include?(node[0]) && node[1].is_a?(String) }
      end

      def passage(sentence, document:, sequence:, id_prefix:, block:)
        annotations = { "tokens" => sentence.tokens, "id" => sentence.id, "tree" => serialize(block) }
        annotations["translation"] = sentence.translation if sentence.translation
        annotations = annotations.merge(@annotate.call(sentence.id).compact) if @annotate
        Passage.new(
          urn: "#{document.urn}:#{unique_tail(urn_tail(sentence.id, id_prefix))}",
          language: sentence.latin ? LATIN : document.language,
          text: sentence.text,
          annotations: annotations,
          sequence: sequence
        )
      end

      # The HeliPaD-shaped convenience: "OSHeliandC.1.1-5" minus its text
      # prefix is the citation tail scholars use. Anything else stays the
      # verbatim ID (uniqueness is the conformance suite's check). :ppche
      # IDs are "FILE,PAGE.N" — the tail after the first comma.
      def urn_tail(id, id_prefix)
        if COMMA_TAIL_PROFILES.include?(@conventions) && id.include?(",")
          return id.split(",", 2).last.delete_prefix(".")
        end

        prefix = id_prefix && "#{id_prefix}."
        prefix && id.start_with?(prefix) ? id.delete_prefix(prefix) : id
      end

      # :pomic — a tail repeated within the file takes "~n" from its second
      # minted passage on (class notes); every other profile keeps the
      # tail as is (a repeat stays the duplicate-urn error it always was).
      def unique_tail(tail)
        return tail unless @conventions == :pomic

        @seen_tails[tail] += 1
        @seen_tails[tail] == 1 ? tail : "#{tail}~#{@seen_tails[tail]}"
      end

      # One-line canonical S-expression of a parsed node — atoms verbatim,
      # single spaces — the round-trippable "tree" annotation.
      def serialize(node)
        return node if node.is_a?(String)

        "(#{node.map { |child| serialize(child) }.join(' ')})"
      end

      # The balanced-parenthesis lexer/reader. Tokens: "(", ")", atoms
      # ([^\s()]+ — leaf text can never contain parens, see class notes).
      # Yields the top-level blocks as nested arrays (atom = String,
      # subtree = Array); any imbalance or stray top-level atom raises.
      class PsdReader
        def initialize(content, path)
          @scanner = StringScanner.new(content)
          @path = path
        end

        def blocks
          result = []
          loop do
            skip_whitespace
            break if @scanner.eos?

            raise ParseError, "#{@path}: stray atom #{@scanner.peek(20).inspect} outside any tree block" \
              unless @scanner.skip("(")

            result << subtree
          end
          result
        end

        private

        def subtree
          children = []
          loop do
            skip_whitespace
            raise ParseError, "#{@path}: unbalanced parentheses (unexpected end of file)" if @scanner.eos?

            if @scanner.skip("(") then children << subtree
            elsif @scanner.skip(")") then return children
            else children << @scanner.scan(/[^\s()]+/)
            end
          end
        end

        def skip_whitespace
          @scanner.skip(/\s+/)
        end
      end
      private_constant :PsdReader

      # A finished sentence: the upstream ID, the reconstructed surface
      # text, and the ordered tokens lane.
      PsdSentence = Data.define(:id, :text, :tokens, :translation, :latin)
      private_constant :PsdSentence

      # Walks one top-level block: peels the (ID …) leaf off the top level,
      # then a depth-first walk of the content collecting the tokens lane
      # and surface text.
      class PsdExtraction
        EXCL = "%EXCL%"
        # :icepahc — the split-word marker and the forms' entity markup.
        SPLIT = "$"
        ENTITIES = { "<dash/>" => "-", "<dash>" => "-", "</dash>" => "-", "<apostrophe>" => "'",
                     "<slash>" => "/" }.freeze
        ENTITY = Regexp.union(ENTITIES.keys)
        CASE_SUFFIX = /\A(.+)-([NADG])\z/
        # :ipchg — the form=lemma separator and the no-lemma placeholder.
        IPCHG_LEMMA = "="
        IPCHG_NO_LEMMA = "_"
        JOIN = "@"
        IPCHG_PARENS = { "PARENL" => "(", "PARENR" => ")" }.freeze
        # :pceec — the lemma separator, the not-applicable lemma, and the
        # Helsinki codes and punctuation entities (class notes).
        PCEEC_LEMMA = "#"
        PCEEC_NO_LEMMA = "NA"
        PCEEC_CODES = { "+t" => "þ", "+T" => "Þ", "+g" => "ȝ", "+G" => "Ȝ", "+L" => "£" }.freeze
        PCEEC_CODE = Regexp.union(PCEEC_CODES.keys)
        PCEEC_ENTITIES = { "<paren>" => "(", "<$$paren>" => ")", "<bracket>" => "[", "<$$bracket>" => "]",
                           "<slash>" => "/" }.freeze
        PCEEC_OPENING = ["(", "["].freeze
        PCEEC_CLOSING = /\A[)\]]\z/
        PCEEC_MARKUP = /\A<[^>]*>\z/
        # :pomic — the translation leaf's label and the case dash tag.
        POMIC_TRANSLATION = "TRANS:"
        POMIC_CASE = /\A(.+)-([NAGDV])\z/
        POMIC_LATIN = "LATIN"
        # :ppchf — the zero added to a one-letter split, the elision mark,
        # the parenthesis entities and the silent end-of-sentence leaf.
        PPCHF_ADDED_ZERO = "0"
        PPCHF_ELISION = "#"
        PPCHF_PARENS = { "<paren>" => "(", "<$$paren>" => ")" }.freeze
        PPCHF_SILENT = ["EOS"].freeze
        PPCHF_HYPHEN = "-"

        def initialize(block, path:, ordinal:, conventions: :helipad, require_id: true)
          @block = block
          @path = path
          @ordinal = ordinal
          @ppche = conventions == :ppche
          # :farpahc reads its leaves by the :icepahc rules; only the LB
          # line-break reading is IcePaHC's alone (class notes).
          @icepahc = %i[icepahc farpahc].include?(conventions)
          @line_breaks = conventions == :icepahc
          @ipchg = conventions == :ipchg
          @pceec = conventions == :pceec
          @ppchf = conventions == :ppchf
          @pomic = conventions == :pomic
          @require_id = require_id
          @tokens = []
          @text = +""
          @join_next = false
          @translations = []
          @latin_depth = 0
          @words = { latin: 0, other: 0 }
        end

        def call
          id = extract_id!
          content_nodes.each { |node| walk(node) }
          translation = @translations.empty? ? nil : @translations.join(" ")
          latin = @words[:latin].positive? && @words[:other].zero?
          PsdSentence.new(id: id, text: @text.freeze, tokens: @tokens, translation: translation, latin: latin)
        end

        private

        # :pomic nests the (ID …) leaf one level down, inside the content
        # root (class notes); every other profile keeps it at the top.
        def id_carriers
          return @block unless @pomic

          @block + @block.select { |node| node.is_a?(Array) && !leaf?(node) }.flat_map { |node| node.drop(1) }
        end

        def extract_id!
          ids = id_carriers.filter_map { |node| leaf_text(node) if leaf?(node) && node.first == "ID" }
          return ids.first if ids.size == 1
          return nil if ids.empty? && !@require_id

          raise ParseError, "#{@path}: tree block ##{@ordinal} (document order) has #{ids.size} " \
                            "(ID …) nodes; exactly one is required"
        end

        # :pceec — the per-tree (METADATA …) letter record is never text.
        def content_nodes
          @block.reject do |node|
            (leaf?(node) && node.first == "ID") || (@pceec && node.is_a?(Array) && node.first == "METADATA")
          end
        end

        # A preterminal: [label, atom]. Anything with subtree children
        # recurses; a node mixing several atoms is malformed.
        def leaf?(node)
          node.is_a?(Array) && node.size == 2 && node.all?(String)
        end

        def leaf_text(node)
          node.fetch(1)
        end

        def walk(node)
          raise ParseError, "#{@path}: tree block ##{@ordinal}: malformed node #{node.inspect}" \
            unless node.is_a?(Array) && node.first.is_a?(String)

          return add_leaf(node.first, leaf_text(node)) if leaf?(node)

          children = node.drop(1)
          if children.any?(String)
            raise ParseError, "#{@path}: tree block ##{@ordinal}: node #{node.first.inspect} mixes " \
                              "atoms and subtrees"
          end

          latin = @pomic && node.first.start_with?(POMIC_LATIN)
          @latin_depth += 1 if latin
          children.each { |child| walk(child) }
          @latin_depth -= 1 if latin
        end

        def add_leaf(label, atom)
          return pomic_leaf(label, atom) if @pomic

          if label == "CODE" || (@ipchg && label == "META")
            @tokens << { "code" => atom[/\A<(.*)>\z/, 1] || atom }
          elsif @line_breaks && label == "LB"
            @tokens << { "code" => "LB" }
          elsif atom.match?(EMPTY_CATEGORY)
            @tokens << { "tag" => label, "empty" => atom }
          elsif @ipchg
            token = ipchg_token(label, atom)
            append_joined_surface(token.fetch("form"))
            @tokens << token
          elsif @ppchf
            token = tag_fields({ "form" => atom }, label)
            append_ppchf_surface(atom)
            @tokens << token
          elsif @pceec
            token, surface = pceec_token(label, atom)
            append_pceec_surface(token.fetch("form"), surface)
            @tokens << token
          elsif @icepahc
            token = icepahc_token(label, atom)
            append_split_surface(token.fetch("form"))
            @tokens << token
          elsif @ppche
            token = ppche_token(label, atom)
            append_ppche_surface(token.fetch("form"))
            @tokens << token
          else
            token = token_hash(label, atom)
            append_surface(token.fetch("form"))
            @tokens << token
          end
        end

        # :pomic — the nested ID is skipped (already read), the translation
        # collected, LEN a null element, CODE the code lane, everything else
        # a form-only token on the surface (class notes).
        def pomic_leaf(label, atom)
          case label
          when "ID" then nil
          when POMIC_TRANSLATION then @translations << pomic_translation(atom)
          when "CODE" then @tokens << { "code" => atom }
          else
            silent = atom.match?(EMPTY_CATEGORY) || lenition?(label, atom)
            return @tokens << { "tag" => label, "empty" => atom } if silent

            case_match = POMIC_CASE.match(label)
            token = { "form" => atom, "pos" => case_match ? case_match[1] : label }
            token["morph"] = case_match[2] if case_match
            append_surface(atom)
            @words[@latin_depth.positive? ? :latin : :other] += 1 if atom.match?(/\p{L}/)
            @tokens << token
          end
        end

        def lenition?(label, atom) = label == "LEN" && atom.casecmp?("LEN")

        # '"In_the_name_of_the_most_high_God."' → "In the name of the most
        # high God." (the enclosing quote marks dropped, "_" read as space).
        def pomic_translation(atom)
          atom.sub(/\A["']/, "").sub(/"\z/, "").tr("_", " ").squeeze(" ").strip
        end

        # :ppche atoms are forms (no lemma); word^gloss splits on the first
        # caret; the tag keeps the family's pos^morph split.
        def ppche_token(label, atom)
          form, gloss = atom.split("^", 2)
          caret = label.index("^")
          token = { "form" => form, "pos" => caret ? label[0...caret] : label }
          token["morph"] = label[(caret + 1)..] if caret
          token["gloss"] = gloss if gloss
          token
        end

        # The "@" split sites rejoin; %EXCL% decodes (class notes).
        def append_ppche_surface(form)
          glue = @join_next || form.start_with?("@")
          @join_next = form.length > 1 && form.end_with?("@")
          surface = form == EXCL ? "!" : form.delete_prefix("@").delete_suffix("@")
          return if surface.empty?

          @text << " " unless @text.empty? || glue || surface.match?(NO_SPACE_BEFORE)
          @text << surface
        end

        # :icepahc — form-lemma on the LAST hyphen (the family split), the
        # form's entity markup decoded, the tag's final case segment as
        # morph (class notes).
        def icepahc_token(label, atom)
          base = token_hash("", atom)
          token = { "form" => base.fetch("form").gsub(ENTITY, ENTITIES) }
          token["lemma"] = base["lemma"] if base.key?("lemma")
          case_match = CASE_SUFFIX.match(label)
          token["pos"] = case_match ? case_match[1] : label
          token["morph"] = case_match[2] if case_match
          token
        end

        # "$" split sites rejoin (the :ppche "@" rule with IcePaHC's
        # marker); a form that is all "$" renders nothing.
        def append_split_surface(form)
          glue = @join_next || form.start_with?(SPLIT)
          @join_next = form.length > 1 && form.end_with?(SPLIT)
          surface = form.delete_prefix(SPLIT).sub(/\$+\z/, "")
          return if surface.empty?

          @text << " " unless @text.empty? || glue || surface.match?(NO_SPACE_BEFORE)
          @text << surface
        end

        # :ipchg — form=lemma on the last "=" with text on both sides; a
        # dangling "=" dropped; the "_" lemma mints no key (class notes).
        def ipchg_token(label, atom)
          split = (atom.length - 2).downto(1).find { |index| atom[index] == IPCHG_LEMMA }
          form = if split then atom[0...split]
                 elsif atom.length > 1 then atom.delete_suffix(IPCHG_LEMMA)
                 else atom
                 end
          lemma = split && atom[(split + 1)..]
          token = { "form" => form }
          token["lemma"] = lemma if lemma && lemma != IPCHG_NO_LEMMA
          tag_fields(token, label)
        end

        # "@" anywhere in an :ipchg form is an orthographic join: dropped
        # from the surface, glued across a token edge.
        def append_joined_surface(form)
          glue = @join_next || form.start_with?(JOIN)
          @join_next = form.length > 1 && form.end_with?(JOIN)
          surface = form.delete(JOIN)
          surface = surface.delete(IPCHG_LEMMA) if surface.match?(/[^=]/)
          surface = IPCHG_PARENS.fetch(surface, surface)
          return if surface.empty?

          @join_next ||= surface == "("
          @text << " " unless @text.empty? || glue || surface.match?(NO_SPACE_BEFORE) || surface == ")"
          @text << surface
        end

        # :pceec — form#lemma on the last "#"; Helsinki codes and entities
        # decoded in the form; the surface additionally loses superscript
        # brackets, the emendation "$" and any other <…> markup. Returns
        # [token, surface].
        def pceec_token(label, atom)
          split = atom.rindex(PCEEC_LEMMA)
          split = nil if split&.zero? || split == atom.length - 1
          raw = split ? atom[0...split] : atom
          lemma = split && atom[(split + 1)..]
          form = raw.gsub(PCEEC_CODE, PCEEC_CODES)
          form = PCEEC_ENTITIES.fetch(form, form)
          token = { "form" => form }
          token["lemma"] = lemma if lemma && lemma != PCEEC_NO_LEMMA
          surface = form.match?(PCEEC_MARKUP) ? "" : form.delete("=")
          surface = surface.delete_prefix("$") if surface.length > 1
          [tag_fields(token, label), surface]
        end

        # The :ppche "@" rejoin, plus opening marks gluing forward and
        # closing marks attaching back.
        def append_pceec_surface(form, surface)
          glue = @join_next || form.start_with?(JOIN)
          surface = surface.delete_prefix(JOIN).delete_suffix(JOIN)
          return if surface.empty?

          @join_next = (form.length > 1 && form.end_with?(JOIN)) || PCEEC_OPENING.include?(surface)
          @text << " " unless @text.empty? || glue || surface.match?(NO_SPACE_BEFORE) || surface.match?(PCEEC_CLOSING)
          @text << surface
        end

        # :ppchf — the French splitting and unification marks (class notes):
        # "@" split sites rejoin (the added "@0" renders nothing), a final
        # "#" or an elided form's final apostrophe glues the next word, "="
        # joins two written words with a space ("d'=ore" closes up),
        # <paren>/<$$paren> are parentheses, EOS is silent.
        def append_ppchf_surface(form)
          glue = @join_next || form.start_with?(JOIN)
          surface = form.delete_prefix(JOIN).delete_suffix(JOIN)
          surface = "" if form.start_with?(JOIN) && surface == PPCHF_ADDED_ZERO
          surface = PPCHF_SILENT.include?(surface) ? "" : PPCHF_PARENS.fetch(surface, surface)
          surface = surface.delete_suffix(PPCHF_ELISION).gsub("'=", "'").tr("=", " ")
          hyphen = surface == PPCHF_HYPHEN && !@text.empty?
          @join_next = (form.length > 1 && form.end_with?(JOIN, PPCHF_ELISION, "'")) || surface == "(" || hyphen
          return if surface.empty?

          @text << " " unless @text.empty? || glue || hyphen || surface.match?(NO_SPACE_BEFORE) || surface == ")"
          @text << surface
        end

        def tag_fields(token, label)
          caret = label.index("^")
          token["pos"] = caret ? label[0...caret] : label
          token["morph"] = label[(caret + 1)..] if caret
          token
        end

        # form-lemma on the LAST hyphen; tag = pos^morph on the FIRST caret
        # (class notes). Absent fields mint no key.
        def token_hash(label, atom)
          split = atom.rindex("-")
          split = nil if split&.zero? || split == atom.length - 1
          form = split ? atom[0...split] : atom
          caret = label.index("^")
          token = { "form" => form }
          token["lemma"] = atom[(split + 1)..] if split
          token["pos"] = caret ? label[0...caret] : label
          token["morph"] = label[(caret + 1)..] if caret
          token
        end

        def append_surface(form)
          @text << " " unless @text.empty? || form.match?(NO_SPACE_BEFORE)
          @text << form
        end
      end
      private_constant :PsdExtraction
    end
  end
end
