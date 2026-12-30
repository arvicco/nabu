# frozen_string_literal: true

require_relative "../lemma_keys"
require_relative "../normalize"
require_relative "morph_facets"

module Nabu
  module Query
    # One reader over a stored token's annotation keys: what the token
    # query (Query::TokenPattern, Query::TokenSearch) asks of a token —
    # its word form, its lemma, its part of speech, the treebank's own tag
    # and its morphological readings — read the same way whatever family
    # wrote it. The keys each family stores are tabled in
    # docs/token-query.md (the census).
    #
    # - word: the token's "form", as stored (the adapters store NFC).
    # - lemma: the source's lemma keys (LemmaKeys — "lemma" for the
    #   treebanks; bhsa, dss and the other registered sources their own),
    #   exactly as the lemma index reads them.
    # - pos: a Universal Dependencies part of speech (UPOS). UD treebanks
    #   store it ("upos"); PROIEL and TOROT store their own tag
    #   ("part_of_speech"), the AGDT family (GLAUx, the Perseus treebanks)
    #   the first slot of "postag" — both mapped below onto UPOS, as a list
    #   of alternatives where the tag does not decide between two UPOS
    #   values (PROIEL "Pd" is PRON standing alone and DET beside a noun;
    #   PROIEL and AGDT do not set auxiliaries apart from verbs). A token
    #   matches when any alternative does. Every other family carries no
    #   part of speech the reader can name in UPOS, so pos never matches
    #   it — an honest absence, the morphology façade's rule.
    # - tag: the family's own part-of-speech tag, verbatim: "xpos" (UD),
    #   "part_of_speech" (PROIEL), "postag" (AGDT, all nine slots), else
    #   "pos" (the sources that store one under that name).
    # - readings: MorphFacets.readings — the one façade over every
    #   tagset's morphology, in UD feature names.
    #
    # Not every stored token is a word of the sentence: #word? sets aside
    # the CoNLL-U multiword-token range line (its members carry the
    # analyses) and empty nodes, PROIEL's empty tokens (no form) and the
    # artificial nodes GLAUx inserts for elided words.
    class TokenView
      # PROIEL part-of-speech tags (the treebank's own <parts-of-speech>
      # list, test/fixtures/proiel) → UPOS alternatives, following the UD
      # conversion of the PROIEL treebanks (UD_Gothic-PROIEL writes Pd as
      # PRON and as DET; Mo as ADJ).
      # const: the PROIEL tagset (a closed published list), not a corpus census
      PROIEL_POS = {
        "A-" => %w[ADJ], "C-" => %w[CCONJ], "Df" => %w[ADV], "Dq" => %w[ADV], "Du" => %w[ADV],
        "F-" => %w[X], "G-" => %w[SCONJ], "I-" => %w[INTJ], "Ma" => %w[NUM], "Mo" => %w[ADJ NUM],
        "N-" => %w[PART], "Nb" => %w[NOUN], "Ne" => %w[PROPN], "Pc" => %w[PRON], "Pd" => %w[PRON DET],
        "Pi" => %w[PRON DET], "Pk" => %w[PRON], "Pp" => %w[PRON], "Pr" => %w[PRON], "Ps" => %w[PRON DET],
        "Pt" => %w[PRON DET], "Px" => %w[PRON DET], "Py" => %w[DET PRON], "R-" => %w[ADP], "S-" => %w[DET],
        "V-" => %w[VERB AUX], "X-" => %w[X]
      }.freeze

      # AGDT postag slot 1 (the Perseus/AGDT guidelines' part-of-speech
      # letters) → UPOS alternatives. AGDT does not set proper nouns apart
      # from nouns, nor auxiliaries from verbs, nor the two conjunctions.
      # const: the AGDT tagset (a closed published list), not a corpus census
      AGDT_POS = {
        "n" => %w[NOUN PROPN], "v" => %w[VERB AUX], "t" => %w[VERB], "a" => %w[ADJ], "d" => %w[ADV],
        "l" => %w[DET], "g" => %w[PART ADV], "c" => %w[CCONJ SCONJ], "r" => %w[ADP], "p" => %w[PRON DET],
        "m" => %w[NUM], "i" => %w[INTJ], "e" => %w[INTJ], "u" => %w[PUNCT], "x" => %w[X]
      }.freeze

      # The keys that hold a family's own part-of-speech tag, in the order
      # #tag reads them.
      # const: the token-record keys the parser families write — code, not a corpus census
      TAG_KEYS = %w[xpos part_of_speech postag pos].freeze

      # PROIEL's homograph number at a lemma's end (volo#1).
      HOMOGRAPH = /#\d+\z/

      # A CoNLL-U range line ("14-15") or empty node ("8.1").
      NON_WORD_ID = /\A\d+[-.]\d+\z/

      attr_reader :token, :source, :language

      # +token+: the stored token hash; +source+: its source's slug (the
      # façade's scoped decoders and the lemma keys key on it);
      # +language+: its passage's language (the folds key on it).
      def initialize(token, source:, language:, spec: nil)
        @token = token
        @source = source
        @language = language
        @spec = spec || LemmaKeys.spec_for(source)
      end

      # Is this stored token a word of the sentence (class note)?
      def self.word?(token)
        return false unless token.is_a?(Hash)

        form = token["form"]
        return false unless form.is_a?(String) && !form.strip.empty?
        return false if token.key?("artificial") || token.key?("empty_token_sort")

        !token["id"].to_s.match?(NON_WORD_ID)
      end

      def word = @token["form"].to_s

      # The word's search form in its passage's language (Normalize — the
      # fold every text lane reads with).
      def folded_word
        @folded_word ||= Normalize.search_form(word, language: @language)
      end

      def lemmas
        @lemmas ||= LemmaKeys.lemmas(@token, @spec)
      end

      # Each lemma's index key (LemmaKeys.fold), as the lemma index stores
      # it — and, for a lemma written with a homograph number (PROIEL's
      # volo#1, εἰμί#1), the key without it, so the bare lemma asks it too.
      def folded_lemmas
        @folded_lemmas ||= lemmas.flat_map do |lemma|
          [lemma, lemma.sub(HOMOGRAPH, "")].uniq.map { |form| LemmaKeys.fold(form, language: @language) }
        end.uniq
      end

      # The word's reference as its treebank stores it: PROIEL/TOROT's
      # citation_part ("MATT 6.5", "1.1"), else a CoNLL-U MISC Ref=
      # ("MATT_7.13"); nil when the token carries none.
      def ref
        part = @token["citation_part"]
        return part if part.is_a?(String) && !part.strip.empty?

        @token["misc"].to_s.split("|").each do |pair|
          key, value = pair.split("=", 2)
          return value if key == "Ref" && value && !value.empty?
        end
        nil
      end

      # The UPOS alternatives (class note); [] when the family carries none.
      def pos
        @pos ||= if (upos = @token["upos"]).is_a?(String) && !upos.empty?
                   [upos.upcase]
                 elsif (proiel = @token["part_of_speech"])
                   PROIEL_POS.fetch(proiel, [])
                 elsif (postag = @token["postag"]).is_a?(String)
                   AGDT_POS.fetch(postag[0], [])
                 else
                   []
                 end
      end

      def tag
        key = TAG_KEYS.find { |name| @token[name].is_a?(String) }
        key ? @token[key] : nil
      end

      # The morphological readings (MorphFacets.readings): [{feature =>
      # [value, …]}, …], [] when nothing decodes.
      def readings
        @readings ||= MorphFacets.readings(@token, source: @source)
      end

      # The decoded morphology as evidence (MorphFacets.describe), "" when
      # none decodes.
      def morph = MorphFacets.describe(@token, source: @source)
    end
  end
end
