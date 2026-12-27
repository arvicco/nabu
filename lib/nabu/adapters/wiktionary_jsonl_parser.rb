# frozen_string_literal: true

require "json"

require_relative "../normalize"
require_relative "../romanization_keys"

module Nabu
  module Adapters
    # The wiktionary-jsonl parser family (P13-10): kaikki.org's wiktextract
    # extraction of English Wiktionary — the third dictionary format after
    # TEI (lexica) and CSV (Bosworth-Toller). One JSON object per LINE, one
    # record per WORD x POS x etymology section; streamed line by line (the
    # OCS extract is 44 MB, the format scales to the GB-sized extracts).
    #
    # == What one record yields (Nabu::DictionaryEntry)
    #
    # - entry_id: "<word>:<pos>" + ":<etymology_number>" when present —
    #   kaikki records carry NO top-level id and `word` alone is not unique
    #   (homographs split by pos/etymology_number: и:character:1 / и:conj:2 /
    #   и:pron:3). Ten pairs in the full OCS file STILL collide (боль:noun
    #   x2, видимъ:verb:2 x2 …); those get a positional ":<n>" suffix in
    #   file order (the 2nd occurrence is ":2"), and since P104-2 the mint
    #   bumps past already-minted ids — the positional suffix and an
    #   etymology_number base share one shape, and the zh 夆/芘 quartets
    #   collide across the two paths (mint_entry_id below). Records with a
    #   whitespace-only `word` (wiktextract's "Unsupported titles/…" pages)
    #   are skipped, never minted (headwordless? below). Stable while
    #   upstream file order is stable; a reorder is a revision, handled by
    #   the loader's content-sha semantics.
    # - key_raw: the `word` field verbatim (the Wiktionary page title).
    # - headword: the same, NFC.
    # - headword_folded: Normalize.search_form with the entry language — the
    #   generic chu fold (downcase + combining-mark strip: the titlo U+0483
    #   in ан҃г is \p{Mn} and falls away; jers/yuses are letters and stay),
    #   the same both-sides contract as lemma search (conventions §9).
    # - gloss: the first gloss string of the first glossed sense — the
    #   parent-most gloss of wiktextract's nesting path ("word, speech,
    #   utterance", not the leaf "word"); a trailing colon is trimmed
    #   ("inflection of видѣти (viděti):"). nil is honest for the no-gloss
    #   records (suffix stubs, unglossed form-of entries).
    # - body: the etymology_text paragraph KEPT verbatim first — it carries
    #   the Proto-Slavic/PIE chains the reconstruction axis will join on
    #   (improvements register) — then one line per sense: raw_glosses
    #   preferred over glosses (raw keeps the "(anatomy)" context labels),
    #   nesting path joined with " — ", numbered "N. " only when the record
    #   has several senses. A gloss-less sense renders its upstream `tags`
    #   in parens ("(morpheme, no-gloss)") so the body is never empty. NFC.
    # - citations: always empty — Wiktionary's quotations are unanchored
    #   (no urns), the Bosworth-Toller precedent exactly.
    # - reflexes (P14-1, opt-in via reflexes: true): the worded nodes of the
    #   `descendants` tree, flattened depth-first into DictionaryReflex
    #   values — the reconstruction crosswalk's edges (architecture §12).
    #   Off by default (a caller must opt in); both wiktionary sources now
    #   pass it — the recon shelves since P14-1, wiktionary-cu since the
    #   P16-5 descendants backfill (census 2026-07-13: 589 of 4,615 OCS
    #   entries carry worded descendants, 2,210 crosswalk edges).
    class WiktionaryJsonlParser
      # Upstream Wiktionary lang_codes → the catalog's language tags, for
      # the codes that differ among languages the catalog holds gold lemmas
      # for (Wiktionary uses ISO 639-1 where one exists). Everything else
      # passes through as itself when it is a shape-valid tag, else nil
      # (display-only, never a crosswalk join candidate). P59-1: the three
      # dotted Latin-stage sigla ("ML."/"VL."/"LL.", ten rows corpus-wide)
      # now resolve to the etymology-stage tags their SIBLINGS already
      # speak — the same extracts mint la-med (611 rows), la-vul (206) and
      # la-lat (101) from Wiktionary's own etymology-only codes, so the
      # sigla were stragglers of the identical claim. lang_code itself
      # stays upstream-verbatim, per this parser's design.
      LANG_CODE_MAP = { "cu" => "chu", "la" => "lat", "sa" => "san", "bo" => "bod",
                        "ML." => "la-med", "VL." => "la-vul", "LL." => "la-lat" }.freeze

      # The historical-phonology sound tags (P32-3, opt-in below): the
      # kaikki Chinese extract carries per-entry `sounds` rows tagged
      # Middle-Chinese ("khwenX") and Old-Chinese with the reconstruction's
      # author school (Baxter-Sagart / Zhengzhang). Everything else in
      # `sounds` (modern lect romanizations, IPA) stays out of bodies.
      HISTORICAL_SOUND_TAGS = %w[Middle-Chinese Old-Chinese].freeze

      # P123-1: kaikki relation lists => crossref kind (opt-in below).
      CROSSREF_LISTS = { "synonyms" => "synonym", "antonyms" => "antonym", "related" => "related" }.freeze

      # The etymon edges (opt-in via etymons: true): the record's typed
      # `etymology_templates` name the ENTRY'S OWN ancestor or donor —
      # template kind => DictionaryReflex relation (the "+" forms are the
      # same templates with their "Inherited from …" prose prefix). Census
      # 2026-10-19 over every non-Chinese extract held (24 files), after the
      # per-entry dedup below: inherited 14,386 · derived 8,604 · borrowed
      # 1,583 · learned-borrowing 215 = 24,788 rows (~2.5k of them read the
      # arg-4/alt= display form; ~900 wordless templates mint nothing). The
      # borrowings set borrowed: true (the WOLD donor-edge precedent).
      # Leading targets: ine-pro 10,060, gem-pro 3,452, cel-pro 1,835,
      # sla-pro 1,807, ine-bsl-pro 1,332, trk-pro 759, la 689 — targets
      # with no held shelf (cel-pro, trk-pro, tuw-pro 339 …) ride with the
      # bare code all the same: a dangling edge is honest data. Out of
      # scope: obor (411, Akkadian orthographic borrowings of Sumerograms
      # — a spelling, not a lexical donor), the cog/af/root templates
      # (cognates and morphology, not the entry's own etymon), the
      # language name (expansion text interleaves it with the displayed
      # form unreliably — lang_name stays nil; the code is kept verbatim
      # beside its mapped catalog tag), and the per-sense `topics` (sparse,
      # ~200 records — no edge to mint).
      ETYMON_TEMPLATES = {
        "inh" => "inherited", "inh+" => "inherited",
        "der" => "derived", "der+" => "derived",
        "bor" => "borrowed", "bor+" => "borrowed",
        "lbor" => "learned-borrowing"
      }.freeze
      BORROWING_RELATIONS = %w[borrowed learned-borrowing].freeze

      # The tag set of a headword romanization in `forms` (census
      # 2026-12-26 over the held splits: about 600,000 records carry one —
      # Arabic 232,692 lines, Ancient Greek 69,005, Korean 59,024 …).
      ROMANIZATION_TAGS = ["romanization"].freeze

      # Parse +path+ and return DictionaryEntry values in file order.
      # +language+ is the ISO 639-3 code the entries carry and fold by;
      # kaikki's own lang_code is 639-1 ("cu") and stays in the raw record.
      # +reflexes+ turns on descendants-tree extraction (reconstruction
      # shelves only). +historical_sounds+ (P32-3) turns on the
      # Middle/Old-Chinese sound lines (the wiktionary-zh extract only —
      # off elsewhere so existing shelf bodies never shift). +crossrefs+
      # (P123-1) turns on the synonyms/antonyms/related pointers (the
      # recon extracts, zh excepted — census on WiktionaryRecon#parse).
      # +etymons+ turns on the etymology_templates edges (ETYMON_TEMPLATES;
      # appended after the descendants rows).
      # +skip_form_of+ (off by default) leaves the form-of-only records
      # unminted (form_of_only? below) — the shelf counts them through
      # .count_form_of_only as skipped by rule. Their entry ids are still
      # reserved in file order, so every kept entry carries exactly the id
      # it carries with the rule off.
      # +keep_pos+ (nil = every record) mints only the records whose `pos`
      # is listed; the others are not this shelf's grain (their ids are
      # never reserved — an id's base carries its pos, so no kept id moves).
      # +annotate+ (nil = the romanization keys) is a callable from the raw
      # record to the entry's annotations, in place of the romanization
      # keys.
      def initialize(language: "chu", reflexes: false, historical_sounds: false, crossrefs: false,
                     etymons: false, skip_form_of: false, keep_pos: nil, annotate: nil)
        @language = language
        @keep_pos = keep_pos
        @annotate = annotate
        @reflexes = reflexes
        @crossrefs = crossrefs
        @historical_sounds = historical_sounds
        @etymons = etymons
        @skip_form_of = skip_form_of
      end

      def entries(path)
        minted = { occurrences: Hash.new(0), taken: {} }
        each_record(path).filter_map do |record, line_number|
          next if headwordless?(record)
          next if @keep_pos && !@keep_pos.include?(record["pos"])

          if @skip_form_of && self.class.form_of_only?(record)
            mint_entry_id(record, minted) # reserved, never minted
            next
          end

          build_entry(record, minted, path: path, line_number: line_number)
        end
      end

      # A record whose senses are ALL inflected-form pointers (each sense
      # carries form_of, or the form-of tag). A sense-less record, and a
      # record mixing lemma and form-of senses, is not form-of-only.
      def self.form_of_only?(record)
        senses = Array(record["senses"])
        !senses.empty? && senses.all? do |sense|
          sense.is_a?(Hash) && (sense.key?("form_of") || Array(sense["tags"]).include?("form-of"))
        end
      end

      # The form-of-only records of +path+ (headworded ones — the records
      # #entries would otherwise mint). Only lines naming form-of are
      # parsed.
      def self.count_form_of_only(path)
        SourceRead.utf8_lines(path, label: "wiktionary-jsonl").count do |line|
          next false unless line.include?("form_of") || line.include?("form-of")

          record = JSON.parse(line)
          !record["word"].to_s.strip.empty? && form_of_only?(record)
        rescue JSON::ParserError
          false
        end
      end

      private

      def each_record(path)
        return enum_for(:each_record, path) unless block_given?

        File.foreach(path, encoding: Encoding::UTF_8).with_index(1) do |line, line_number|
          next if line.strip.empty?

          begin
            yield JSON.parse(line), line_number
          rescue JSON::ParserError => e
            raise Nabu::ParseError, "wiktionary-jsonl: malformed JSON at line #{line_number} " \
                                    "of #{path}: #{e.message}"
          end
        end
      end

      # P104-2: Wiktionary titles MediaWiki cannot represent live
      # under "Unsupported titles/…" and wiktextract emits them with the
      # RAW character as `word` — the zh extract's "Unsupported
      # titles/Space" record (line 53403 of 323,840; the only one in the
      # 1.1 GB file) carries word=" ". A whitespace-only headword is
      # unrepresentable in a headword-keyed dictionary (key_raw AND
      # headword_folded both come out empty), and one such record
      # quarantined the whole zh shelf on every sync. Skipped, never
      # minted; DictionaryEntry's non-empty key_raw validation stands.
      def headwordless?(record)
        record["word"].to_s.strip.empty?
      end

      def build_entry(record, minted, path:, line_number:)
        word = record["word"]
        entry_id = mint_entry_id(record, minted)
        headword = Nabu::Normalize.nfc(word.to_s)
        # Wiktionary has entries FOR bare combining marks (the oui
        # extract's "𐾂", U+10F82) — the mark strip folds those to
        # empty, and a mark IS its own search key: fall back to the
        # headword (the e84000 glossary lane's rule).
        folded = Nabu::Normalize.search_form(word.to_s, language: @language)
        folded = headword if folded.empty?

        Nabu::DictionaryEntry.new(
          entry_id: entry_id, key_raw: word, language: @language,
          headword: headword,
          headword_folded: folded,
          gloss: gloss(record),
          body: body_text(record),
          citations: [],
          reflexes: (@reflexes ? reflexes(record) : []) + (@etymons ? etymons(record) : []),
          crossrefs: @crossrefs ? crossrefs(record) : [],
          annotations: @annotate ? @annotate.call(record) : romanization_annotations(record, headword)
        )
      rescue Nabu::ValidationError, Nabu::Normalize::EncodingError => e
        raise Nabu::ParseError, "wiktionary-jsonl: record at line #{line_number} " \
                                "of #{path} (word=#{word.inspect}): #{e.message}"
      end

      # The headword's own romanization (ROMANIZATION_TAGS): every `forms`
      # item tagged exactly ["romanization"] — Wiktionary's transliteration
      # of the page title, as the head template prints it ("ματαρ (matar)",
      # "𐦳𐦣𐦫𐦡 (qore /qurə/)"). Inflected forms carry their romanization
      # under a `roman` key beside other tags and are not read. Values NFC,
      # upstream order, repeats once; a value that folds to the headword's
      # own key (a Latin-letter headword) adds nothing. Stored as the
      # entry's "romanization" annotation, the field config/facet_map.yml
      # keys for `define` (RomanizationKeys) — a reader in Latin letters
      # reaches the headword in its own script.
      def romanization_annotations(record, headword)
        own = Nabu::RomanizationKeys.strict(headword)
        values = Array(record["forms"]).filter_map do |form|
          next unless form.is_a?(Hash) && form["tags"] == ROMANIZATION_TAGS

          value = Nabu::Normalize.nfc(form["form"].to_s.gsub(/\s+/, " ").strip)
          value unless value.empty? || Nabu::RomanizationKeys.strict(value) == own
        end.uniq
        result = values.empty? ? {} : { "romanization" => values }
        result.merge(letter_names_annotation(headword, [own, *values.map { |v| Nabu::RomanizationKeys.strict(v) }]))
      end

      # The second key of a headword written in a script whose Unicode
      # letter names state the letters' values (Lydian, Lycian —
      # RomanizationKeys::LETTER_VALUES): 𐤡𐤦𐤭𐤠 → bira beside Wiktionary's
      # pira. Stored as the "letter_names" annotation, only where it spells
      # something the romanization does not.
      def letter_names_annotation(headword, known)
        value = Nabu::RomanizationKeys.letter_names(headword)
        return {} if value.nil? || known.include?(Nabu::RomanizationKeys.strict(value))

        { "letter_names" => [value] }
      end

      def entry_id_base(record)
        id = "#{record['word']}:#{record['pos']}"
        ety = record["etymology_number"]
        ety ? "#{id}:#{ety}" : id
      end

      # P104-2 (poison shape 2): the positional homograph suffix and
      # the etymology_number suffix share one id shape (word:pos:<n>), so
      # the two paths can collide — the zh extract's 夆 quartet ships
      # THREE etymology-less character records (positionally 夆:character,
      # :2, :3) and then an etymology_number-"3" record whose bare base is
      # the same "夆:character:3" (2 quartets in 323,840 lines: 夆, 芘 —
      # each raised the duplicate-id ValidationError in
      # DictionaryDocument#<< and quarantined the whole 1.1 GB file).
      # The mint therefore bumps past ALREADY-MINTED ids, whichever path
      # arrives second: the candidate (bare base, or base:<occurrence>)
      # walks to the next free positional slot. Any id that never
      # collided mints exactly as before — the frozen-minting contract —
      # and file order stays the only stability assumption (docstring
      # above).
      def mint_entry_id(record, minted)
        base = entry_id_base(record)
        n = minted[:occurrences][base] += 1
        candidate = n == 1 ? base : "#{base}:#{n}"
        while minted[:taken].key?(candidate)
          n += 1
          candidate = "#{base}:#{n}"
        end
        minted[:occurrences][base] = n
        minted[:taken][candidate] = true
        candidate
      end

      def gloss(record)
        first = Array(record["senses"]).find { |sense| Array(sense["glosses"]).any? }
        return nil unless first

        # Kaikki nests gloss paths parent-first. An informative parent is
        # the right headline — "word, speech, utterance" over its
        # subsenses, "inflection of видѣти:" over its morphological tags
        # (both pinned below) — but an EDITORIAL-SENTENCE introducer
        # ("The meaning of this term is uncertain. Possibilities
        # include:") is hedging, not a gloss: descend to the leaf ("a
        # mask" — owner report 2026-07-19, the 𐌘𐌄𐌓𐌔𐌖 pin). The
        # distinguisher: a colon-terminated parent containing sentence
        # punctuation or the "… include:" phrase.
        glosses = first["glosses"].map { |g| g.to_s.gsub(/\s+/, " ").strip }
        while glosses.size > 1 && glosses.first.end_with?(":") &&
              (glosses.first.include?(". ") || glosses.first.match?(/\binclude:\z/i))
          glosses.shift
        end
        text = glosses.first.to_s.sub(/:\z/, "")
        text.empty? ? nil : Nabu::Normalize.nfc(text)
      end

      def body_text(record)
        senses = Array(record["senses"])
        numbered = senses.size > 1
        lines = senses.each_with_index.map do |sense, index|
          line = sense_line(sense)
          numbered ? "#{index + 1}. #{line}" : line
        end
        etymology = record["etymology_text"].to_s.strip
        text = [etymology, *historical_sound_lines(record), *lines].reject(&:empty?).join("\n")
        Nabu::Normalize.nfc(text)
      end

      # "Middle Chinese: khwenX" / "Old Chinese (Baxter-Sagart): /*[k]ʷʰˤ[e][n]ʔ/"
      # — one line per historical sound row, upstream order, zh_pron
      # verbatim. Modern records simply have none (no lines invented).
      def historical_sound_lines(record)
        return [] unless @historical_sounds

        Array(record["sounds"]).filter_map do |sound|
          tags = Array(sound["tags"])
          stage = (tags & HISTORICAL_SOUND_TAGS).first
          pron = sound["zh_pron"].to_s.strip
          next if stage.nil? || pron.empty?

          school = (tags - HISTORICAL_SOUND_TAGS).first
          label = stage.tr("-", " ")
          school ? "#{label} (#{school}): #{pron}" : "#{label}: #{pron}"
        end
      end

      def sense_line(sense)
        path = Array(sense["raw_glosses"])
        path = Array(sense["glosses"]) if path.empty?
        if path.empty?
          tags = Array(sense["tags"])
          tags.empty? ? "(no gloss)" : "(#{tags.join(', ')})"
        else
          path.map { |gloss| gloss.to_s.gsub(/\s+/, " ").strip }.join(" — ")
        end
      end

      # -- cross-references (P123-1) ------------------------------------------------

      # The word-level relation lists (CROSSREF_LISTS) come first, then
      # each sense's own, in record order; a (kind, word) pair repeated
      # across levels mints once.
      def crossrefs(record)
        seen = {}
        [record, *Array(record["senses"])].flat_map do |level|
          CROSSREF_LISTS.flat_map do |list, kind|
            Array(level[list]).filter_map { |item| crossref_for(item, kind, seen) }
          end
        end
      end

      # One worded relation item; tag-only items ({"tags": ["dative"]})
      # and repeats mint nothing. The leading reconstruction asterisk stays
      # in the displayed target but is stripped before folding — the recon
      # shelves key headword_folded bare (the reflex_fold convention).
      def crossref_for(item, kind, seen)
        return nil unless item.is_a?(Hash)

        word = Nabu::Normalize.nfc(item["word"].to_s.strip)
        return nil if word.empty? || seen.key?([kind, word])

        seen[[kind, word]] = true
        Nabu::DictionaryCrossref.new(kind: kind, label: "#{kind} #{word}", target: word,
                                     target_folded: reflex_fold(word, @language))
      end

      # -- etymons (the etymology_templates edges) ----------------------------------

      # One row per typed template, record order; a (relation, code, word)
      # repeated (inh beside its inh+ twin) mints once.
      def etymons(record)
        rows = Array(record["etymology_templates"]).filter_map do |template|
          relation = ETYMON_TEMPLATES[template["name"]] if template.is_a?(Hash)
          relation && etymon_reflex(template["args"] || {}, relation)
        end
        rows.uniq { |reflex| [reflex.relation, reflex.lang_code, reflex.word] }
      end

      # Arg 2 = the etymon's language code, arg 3 = the etymon with its
      # inline modifiers (<t:…>, <alt:…>) cut; an empty or "-" arg 3 falls
      # back to the displayed arg 4, then the named alt=. nil when the
      # template names a language only.
      def etymon_reflex(args, relation)
        code = args["2"].to_s.strip
        word = etymon_word(args)
        return nil if code.empty? || word.nil?

        language = reflex_language(code)
        roman = args["tr"].to_s.strip
        roman = nil if roman.empty? || roman.include?("<")
        Nabu::DictionaryReflex.new(
          lang_code: code, language: language, word: word, roman: roman && Nabu::Normalize.nfc(roman),
          word_folded: reflex_fold(word, language), roman_folded: roman && reflex_fold(roman, language),
          borrowed: BORROWING_RELATIONS.include?(relation), relation: relation
        )
      end

      def etymon_word(args)
        [args["3"].to_s.sub(/<.*\z/m, ""), args["4"].to_s, args["alt"].to_s].each do |candidate|
          word = candidate.gsub(/\s+/, " ").strip
          return Nabu::Normalize.nfc(word) unless word.empty? || word == "-"
        end
        nil
      end

      # -- reflexes (P14-1) ---------------------------------------------------------

      # Depth-first over the descendants tree; only worded nodes mint
      # reflexes (branch-grouping nodes — "East Slavic" — carry none).
      def reflexes(record)
        collect_reflexes(Array(record["descendants"]), [])
      end

      def collect_reflexes(nodes, out)
        nodes.each do |node|
          next unless node.is_a?(Hash)

          out << build_reflex(node) unless node["word"].to_s.strip.empty?
          collect_reflexes(Array(node["descendants"]), out)
        end
        out
      end

      def build_reflex(node)
        language = reflex_language(node["lang_code"].to_s)
        word = Nabu::Normalize.nfc(node["word"].to_s)
        roman = node["roman"].to_s.strip.empty? ? nil : Nabu::Normalize.nfc(node["roman"])
        name = node["lang"].to_s.strip
        Nabu::DictionaryReflex.new(
          lang_code: node["lang_code"].to_s, language: language,
          word: word, roman: roman,
          word_folded: reflex_fold(word, language),
          roman_folded: roman && reflex_fold(roman, language),
          borrowed: borrowed?(node),
          uncertain: uncertain?(node),
          # P18-4: the node's human language name, verbatim (the census raw
          # material — "Cyrillic script" wrapper noise included; the read
          # side filters). Feeds the language_names census, never the hash.
          lang_name: name.empty? ? nil : Nabu::Normalize.nfc(name)
        )
      end

      # The loan marker (P17-3): descendant nodes flag borrowings in
      # raw_tags/tags — "borrowed" (92,120 across the eight live extracts,
      # census 2026-07-13), "learned borrowing" (405), plus a long free-text
      # hedge tail ("possibly borrowed from …"), all matched /borrow/i per
      # the P17-3 survey. The frequent non-loan raw_tag "reshaped by analogy
      # or addition of morphemes" carries no "borrow" substring and stays
      # false. The parser mints true/false only; NULL in the stored column
      # means "predates this parser" (migration 010).
      def borrowed?(node)
        (Array(node["tags"]) + Array(node["raw_tags"])).any? do |tag|
          tag.to_s.match?(/borrow/i)
        end
      end

      # The doubt marker (P76 U-6, survey E1): the bare `uncertain` tag in
      # tags/raw_tags — exact word, not a substring hunt (free-text hedges
      # like "possibly …" stay false; the doctrine maps only genuine doubt
      # words). true/false only, like borrowed?; NULL in the stored column
      # means "predates this parser" (migration 029).
      def uncertain?(node)
        (Array(node["tags"]) + Array(node["raw_tags"])).any? do |tag|
          tag.to_s.strip.casecmp?("uncertain")
        end
      end

      # The map first; unmapped codes pass through as themselves when they
      # are shape-valid tags, else nil (display-only).
      def reflex_language(lang_code)
        mapped = LANG_CODE_MAP.fetch(lang_code, lang_code)
        mapped.match?(Nabu::Model::Validation::LANGUAGE_SHAPE) ? mapped : nil
      end

      # The conventions-§9 search form, with the leading asterisk of
      # reconstructed reflexes stripped FIRST (upstream writes "*bogъ" under
      # a PIE entry; the sla-pro shelf keys headword_folded without it —
      # the same convention `define *bogъ` strips at query time). nil when
      # the fold comes out empty.
      def reflex_fold(text, language)
        folded = Nabu::Normalize.search_form(text.sub(/\A\*/, ""), language: language)
        folded.strip.empty? ? nil : folded
      end
    end
  end
end
