# frozen_string_literal: true

require_relative "../normalize"
require_relative "../romaji"
require_relative "../store/indexer"
require_relative "../jpn"
require_relative "../kangxi_radicals"
require_relative "../adapters/ids_txt_parser"
require_relative "define"
require_relative "han_keys"

module Nabu
  module Query
    # The character card (P37-4): `nabu char 棄` — the join no single upstream
    # offers. One Han character's held shelves composed into a structure +
    # reading + diachronic card, matching Jisho's SYNCHRONIC completeness
    # field-for-field where a shelf backs it and EXCEEDING it diachronically
    # (the Old Chinese / Middle Chinese / early-Japan / TLS column). The
    # binding honesty rule (survey): a field whose shelf can't back this
    # character is ABSENT, never rendered "—".
    #
    # Every section reads the same `headword_folded` join `nabu define` runs
    # (reused verbatim), then partitions the rows by dictionary slug and peels
    # each shelf's free-text `body` to its structured pieces. The new
    # decomposition sources (babelstone-ids, kradfile) plus the held
    # unihan/kanjidic2/baxter-sagart/shuowen/tshet-uinh/hdic/tls shelves and a corpus
    # attestation count over the passages table make the card; a shelf the
    # catalog does not hold simply yields an empty section.
    class Char
      # KangXi radical of a codepoint: number + its glyph + English name.
      Radical = Data.define(:number, :glyph, :name)
      # One IDS decomposition: the description sequence, its region sources
      # (the "(GHTP)" tag) and the direct component glyphs.
      Ids = Data.define(:sequence, :sources, :components)
      # One character-variant edge (trad/simp/semantic/z-variant…).
      Variant = Data.define(:relation, :glyph, :codepoint)
      # A held-shelf entry surfaced with its slug/title/gloss/body lines and
      # its resolved attestation count (dictionary_citations — TLS).
      ShelfEntry = Data.define(:slug, :title, :urn, :gloss, :lines, :attestations)

      # The whole card. Any section may be nil/empty — the renderer omits it
      # (never a placeholder). `radical`/`total_strokes`/readings/variants ride
      # Unihan; `ids` BabelStone; `components` KRADFILE; the diachronic buckets
      # their named shelves; `corpus` the passages table; `unihan_keys` the
      # dictionary positions and structure keys (Query::HanKeys);
      # `definition` Unihan's kDefinition.
      Card = Data.define(
        :glyph, :codepoint, :radical, :total_strokes,
        :ids, :components, :variants,
        :readings_ja, :readings_sinoxenic, :pedagogy, :desk_reference,
        :old_chinese, :shuowen, :middle_chinese, :early_japan, :tls, :corpus,
        :corpus_by_source, :held_shelves, :phonetic_series,
        :unihan_keys, :definition
      )

      # One 諧聲 phonetic series the glyph belongs to (P146): the Karlgren
      # GSR series number (the four-digit head of B-S's GSR column — GSR is
      # ordered by phonetic element) and the OTHER held characters in it.
      PhoneticSeries = Data.define(:series, :neighbours)
      # A series neighbour: the glyph, its GSR member codes and its B-S OC
      # reading(s), file order — a polyphone appears once, readings joined.
      SeriesMember = Data.define(:glyph, :gsr, :old_chinese)

      # The Baxter-Sagart OC shelf whose `refs: GSR …` line backs the series.
      SERIES_SLUG = "baxter-sagart-oc"
      # "refs: GSR 0550h · …" → member code "0550h", series "0550". The
      # file's 12 "--" rows carry no series and never match.
      GSR_REF = /^refs: GSR (?<code>(?<series>\d{4})\S*)/

      # const: the five HDIC databases as their own diachronic buckets — a
      # fixed shelf-slug list (the P32-4 census), not a corpus count.
      HDIC_SLUGS = %w[yyp ktb tsj syp krm].freeze

      # The reduced non-Han card (P84-5): glyph identity only — codepoint
      # and a best-effort script name. The Han card's shelf lanes (the
      # define join, TLS, Unihan…) never run for a non-Han glyph: the
      # define pipeline's Sanskrit stem expansion turned "a" into "as" and
      # matched the TLS concept headword "AS" (the 2026-08-26 defect).
      # Any richer non-Han design awaits an owner ruling.
      Reduced = Data.define(:glyph, :codepoint, :script)

      # The best-effort script probe for the reduced card, in order; a glyph
      # matching none stays an honest nil ("non-Han" at render). This is the
      # DEGRADED path only — with `nabu sync ucd` held, the universal card
      # names every script from Scripts.txt and never consults this list.
      SCRIPT_PROBES = [
        ["Hangul", /\p{Hangul}/], ["Latin", /\p{Latin}/], ["Greek", /\p{Greek}/],
        ["Cyrillic", /\p{Cyrillic}/], ["Arabic", /\p{Arabic}/], ["Hebrew", /\p{Hebrew}/],
        ["Devanagari", /\p{Devanagari}/], ["Thai", /\p{Thai}/],
        ["Tibetan", /\p{Tibetan}/], ["Ethiopic", /\p{Ethiopic}/],
        ["Avestan", /\p{Avestan}/], ["Ugaritic", /\p{Ugaritic}/],
        ["Old Persian", /\p{Old_Persian}/]
      ].freeze

      def self.reduced(glyph)
        glyph = Nabu::Normalize.nfc(glyph.to_s)
        Reduced.new(
          glyph: glyph, codepoint: format("U+%04X", glyph.each_char.first.ord),
          script: SCRIPT_PROBES.find { |_, probe| glyph.match?(probe) }&.first
        )
      end

      # The reduced card's machine shape: the Han payload stays stable
      # ({glyph, card}); non-Han is additive — card is null (no Han card
      # exists for the glyph) and the reduced identity rides its own key.
      def self.reduced_json_payload(glyph, reduced)
        { "glyph" => glyph, "card" => nil, "reduced" => serialize(reduced) }
      end

      # The UNIVERSAL card (P85-B2, owner-ruled Shape C): the reduced card lifted
      # by the UCD identity layer — the character's NAME, general category,
      # numeric value and decomposition, for any writing system, not just Han.
      # Composed only when `nabu sync ucd` has landed the identity floor; when
      # absent the caller renders the reduced card, byte-identical (the
      # feature-module law). Corpus attestation and the curated overlay layer
      # onto this next; this is the canonical-reference layer alone.
      # P86-1 widens the identity layer with the member-context tier:
      # +block+ ("Runic (U+16A0–U+16FF)"), +script_code+ (ISO 15924 "Runr" —
      # +script+ upgrades from the probe list to the Scripts.txt name when the
      # member is held), +age+ ("3.0"), +aliases+ (formal NameAliases rows),
      # +chart_aliases+/+chart_notes+/+see_also+ (the NamesList charts
      # annotation layer, labeled as informative). Absent member → nil/[] and
      # the card stays the P85 floor, line for line.
      # +numerals+ (P86-4b): the letter-numeral convention values from the
      # config fact tables (isopsephy/gematria/abjad/titlo/gothic) — the
      # numbers Unicode's own numeric property deliberately lacks.
      Universal = Data.define(
        :glyph, :codepoint, :name, :category, :script, :numeric,
        :combining_class, :decomposition,
        :block, :script_code, :age, :aliases, :chart_aliases, :chart_notes, :see_also,
        :numerals, :script_context, :script_desk, :reading,
        :variants, :named_sequences, :discouraged, :char_sources
      )

      # A "see also" chart cross-reference, resolved against the seam when the
      # target is held (glyph may be nil — the hex + chart text still serve).
      SeeAlso = Data.define(:codepoint, :glyph, :text)

      # const: render caps for the charts annotation layer and the P86-5
      # ambiguity panels — display choices, not census claims; truncation is
      # announced at render (`--as reading` lifts the reading cap).
      CHART_NOTE_CAP = 3
      CHART_SEE_ALSO_CAP = 4
      READING_PANEL_CAP = 6
      LOOKS_LIKE_CAP = 5

      # One target of a decomposition: the piece's own code point, glyph and
      # UCD name (À → A + COMBINING GRAVE ACCENT), so the card can spell it out.
      DecompPart = Data.define(:codepoint, :glyph, :name)
      UniversalDecomp = Data.define(:kind, :parts)

      # Compose the universal identity card from the UCD seam, or nil when the
      # seam does not carry the glyph (an unassigned code point stays honest).
      def self.universal(glyph, ucd)
        glyph = Nabu::Normalize.nfc(glyph.to_s)
        char = ucd.lookup(glyph) or return nil

        cp = char.codepoint
        script = ucd.script(cp)
        block = ucd.block(cp)
        annotations = ucd.annotations(cp)
        dossier = script&.code && Nabu::ScriptDossiers.lookup(script.code)
        Universal.new(
          glyph: glyph, codepoint: char.hex, name: char.display_name,
          category: char.category_label,
          script: script&.name || SCRIPT_PROBES.find { |_, probe| glyph.match?(probe) }&.first,
          numeric: char.numeric, combining_class: char.combining_class,
          decomposition: decomposition_of(char, ucd),
          block: block && format("%<name>s (U+%<first>04X–U+%<last>04X)",
                                 name: block.name, first: block.range.first,
                                 last: block.range.last),
          script_code: script&.code, age: ucd.age(cp), aliases: ucd.name_aliases(cp),
          chart_aliases: annotations&.aliases || [],
          chart_notes: annotations&.notes || [],
          see_also: (annotations&.crossrefs || []).map do |ref|
            SeeAlso.new(codepoint: format("U+%04X", ref.codepoint),
                        glyph: ucd.lookup(ref.codepoint)&.glyph, text: ref.text)
          end,
          numerals: Nabu::CharNumerals.lookup(glyph),
          script_context: dossier&.context, script_desk: dossier&.desk,
          reading: hangul_reading_of(cp, ucd),
          variants: ucd.variants(cp), named_sequences: ucd.named_sequences(cp),
          discouraged: ucd.do_not_emit(cp), char_sources: char_sources_of(cp, ucd)
        )
      end

      def self.decomposition_of(char, ucd)
        decomp = char.decomposition
        return hangul_decomposition_of(char, ucd) if decomp.nil?

        parts = decomp.codepoints.map do |code|
          target = ucd.lookup(code)
          DecompPart.new(codepoint: format("U+%04X", code),
                         glyph: target&.glyph, name: target&.display_name)
        end
        UniversalDecomp.new(kind: decomp.kind, parts: parts)
      end

      # A Hangul syllable's decomposition is ALGORITHMIC (UnicodeData lists
      # none): the §3.12 jamo arithmetic + Jamo.txt short names — the P86-4
      # hangul fix (`char 입` spells ᄋ + ᅵ (I) + ᆸ (B)).
      def self.hangul_decomposition_of(char, ucd)
        jamo = ucd.hangul_jamo(char.codepoint) or return nil

        parts = jamo.map do |code|
          short = ucd.jamo_short_name(code)
          ipa = Nabu::HangulReadings.lookup(code)&.ipa
          label = [short.to_s.empty? ? nil : short, ipa && "/#{ipa}/"].compact.join(" ")
          DecompPart.new(codepoint: format("U+%04X", code), glyph: code.chr(Encoding::UTF_8),
                         name: label.empty? ? nil : label)
        end
        UniversalDecomp.new(kind: "jamo", parts: parts)
      end

      # 88-B2: the Tangut/Nushu per-character source fields, labeled by
      # register ("Tangut sources: kTGT_MergedSrc … · kTGT_RSUnicode …").
      def self.char_sources_of(codepoint, ucd)
        if (fields = ucd.tangut_source(codepoint))
          ["Tangut", fields]
        elsif (fields = ucd.nushu_source(codepoint))
          ["Nüshu", fields]
        end
      end

      # The hangul reading line (P86, owner request 2026-08-28): a syllable
      # composes its letter-wise RR from the jamo; a jamo (or compat letter)
      # states its own RR + IPA + position. nil for every other script.
      def self.hangul_reading_of(codepoint, ucd)
        if (jamo = ucd.hangul_jamo(codepoint))
          rr = Nabu::HangulReadings.syllable_rr(jamo)
          rr && "#{rr} — Revised Romanization, letter-wise"
        else
          Nabu::HangulReadings.describe(codepoint, ucd: ucd)
        end
      end

      def self.universal_json_payload(glyph, universal)
        { "glyph" => glyph, "card" => nil, "universal" => serialize(universal) }
      end

      # The CJK shelf family the Han card composes: sync source → the
      # dictionary slugs it shelves. The empty-card hint (P84-5) reads this
      # to tell held-but-silent shelves apart from never-synced ones.
      CJK_SHELF_SOURCES = {
        "unihan" => %w[unihan],
        "edrdg" => %w[kanjidic2 jmdict],
        "babelstone-ids" => %w[babelstone-ids],
        "kradfile" => %w[kradfile],
        "baxter-sagart" => %w[baxter-sagart-oc baxter-sagart-mc],
        "shuowen" => %w[shuowen],
        "tshet-uinh" => %w[guangyun],
        "hdic" => HDIC_SLUGS,
        "tls" => %w[tls-words tls-concepts]
      }.freeze

      # The sinoxenic reading strata Unihan carries (Jisho shows Mandarin +
      # kun'yomi; nabu adds Korean/Vietnamese and the historical kJapanese
      # unified layer). Only present strata appear. kHangul (P78-6, the
      # korean-desk census revisit) is the same Korean stratum in its own
      # script, riding right beside the romanized layer.
      SINOXENIC = {
        "kMandarin" => "Mandarin", "kCantonese" => "Cantonese",
        "kKorean" => "Korean", "kHangul" => "Korean (hangul)",
        "kVietnamese" => "Vietnamese",
        "kJapanese" => "Japanese (Unihan)"
      }.freeze

      VARIANT_RELATIONS = {
        "kTraditionalVariant" => "traditional", "kSimplifiedVariant" => "simplified",
        "kSemanticVariant" => "semantic", "kSpecializedSemanticVariant" => "specialized-semantic",
        "kZVariant" => "z-variant", "kSpoofingVariant" => "spoofing"
      }.freeze

      # The FROZEN machine contract for the Han card (P72-2, Edubba FR-2 —
      # the sign cards' P65 pattern extended). The payload mirrors the Card
      # shape one-to-one via a deep Data serialization: freezing this
      # contract = freezing the Card's own fields, so the two can never
      # drift. nil card (no shelf) serializes honestly as {"glyph", "card": null}.
      def self.json_payload(glyph, card)
        { "glyph" => glyph, "card" => card && serialize(card) }
      end

      # The reading lane's frozen contract (P77-r15 — the last char lane
      # to freeze): the queried reading echoed, each match a flat
      # {glyph, reading, kind} map (kind: pinyin | on | kun).
      def self.reading_json_payload(input, matches)
        { "input" => input, "matches" => matches.map { |match| serialize(match) } }
      end

      def self.serialize(value)
        case value
        when Data then value.to_h.to_h { |key, inner| [key.to_s, serialize(inner)] }
        when Hash then value.to_h { |key, inner| [key.to_s, serialize(inner)] }
        when Array then value.map { |inner| serialize(inner) }
        else value
        end
      end

      def initialize(catalog:, fulltext: nil)
        @catalog = catalog
        @fulltext = fulltext
        @define = Define.new(catalog: catalog, fulltext: fulltext)
      end

      def shelf? = @catalog.table_exists?(:dictionary_entries)

      # The CJK sync sources present in this catalog's dictionaries table
      # (any of a source's shelves counts), in CJK_SHELF_SOURCES order.
      def held_cjk_sources
        return [] unless @catalog.table_exists?(:dictionaries)

        held = @catalog[:dictionaries].select_map(:slug).to_set
        CJK_SHELF_SOURCES.select { |_, slugs| slugs.any? { |slug| held.include?(slug) } }.keys
      end

      # -- the reading→character reverse lane (P65 gate: `nabu char wen`) ----

      # One reading hit: the character, the reading AS THE SHELF SPELLS IT
      # (tone marks, okurigana dots), and which layer answered
      # ("pinyin" | "on" | "kun").
      ReadingMatch = Data.define(:glyph, :reading, :kind)

      # Latin input (toned or toneless pinyin, optional tone digit) and kana
      # input — the two reading shapes the lane accepts.
      PINYIN_INPUT = /\A\p{Latin}+[1-5]?\z/
      KANA_INPUT = /\A[\p{Hiragana}\p{Katakana}ー]+\z/

      # The pinyin vowels with their tone marks (ü under u and v as well).
      TONED_VOWELS = { "a" => %w[ā á ǎ à], "e" => %w[ē é ě è], "i" => %w[ī í ǐ ì], "o" => %w[ō ó ǒ ò],
                       "u" => %w[ū ú ǔ ù ü ǖ ǘ ǚ ǜ], "v" => %w[ü ǖ ǘ ǚ ǜ] }.freeze

      # A reading → every Han character carrying it: pinyin against unihan
      # kMandarin (toned input matches exactly; toneless/tone-digit input
      # matches with tones folded), kana against kanjidic2 on/kun (katakana
      # and hiragana fold together; kun okurigana dots and the -affix marks
      # are notation — ひと reaches both 人 ひと and 一 ひと.つ). Romaji
      # works without a kana keyboard, on the dictionary-caps convention
      # (P65 gate): ALL-CAPS input is an on'yomi (TAI → タイ), lowercase
      # romaji answers as kun'yomi AND pinyin together (each hit labeled).
      # Sorted by codepoint; [] when no shelf or no match.
      def characters_for_reading(input)
        return [] unless shelf?

        input = Nabu::Normalize.nfc(input.to_s.strip)
        return kana_matches(input, on: true, kun: true) if input.match?(KANA_INPUT)
        return [] unless input.match?(PINYIN_INPUT)

        if input.match?(/[A-Z]/) && input == input.upcase
          kana = Nabu::Romaji.to_hiragana(input)
          kana ? kana_matches(kana, on: true, kun: false) : []
        else
          kana = input == input.downcase ? Nabu::Romaji.to_hiragana(input) : nil
          kun = kana ? kana_matches(kana, on: false, kun: true) : []
          (pinyin_matches(input) + kun).sort_by { |match| match.glyph.each_char.first.ord }
        end
      end

      # Build the Card for one single Han character, or nil when the shelf is
      # absent. The caller has already validated single-character grain.
      def run(glyph)
        return nil unless shelf?

        glyph = Nabu::Normalize.nfc(glyph.to_s)
        results = @define.run(glyph, limit: nil)
        by_slug = results.group_by(&:dictionary_slug)
        unihan = by_slug["unihan"]&.first

        Card.new(
          glyph: glyph, codepoint: codepoint(glyph),
          radical: radical(unihan), total_strokes: total_strokes(unihan),
          ids: ids_of(by_slug["babelstone-ids"]&.first),
          components: components_of(by_slug["kradfile"]&.first),
          variants: variants_of(unihan) + jpn_reform_variants(glyph),
          readings_ja: ja_readings(by_slug["kanjidic2"]&.first),
          readings_sinoxenic: sinoxenic_readings(unihan),
          pedagogy: pedagogy(by_slug["kanjidic2"]&.first),
          desk_reference: desk_reference(glyph, by_slug["kanjidic2"]&.first),
          old_chinese: shelf_entries(by_slug, %w[baxter-sagart-oc]),
          shuowen: shelf_entries(by_slug, %w[shuowen]),
          middle_chinese: shelf_entries(by_slug, %w[baxter-sagart-mc guangyun]),
          early_japan: shelf_entries(by_slug, HDIC_SLUGS),
          tls: shelf_entries(by_slug, %w[tls-words tls-concepts]),
          corpus: corpus_attestation(glyph),
          corpus_by_source: corpus_attestation_by_source(glyph),
          held_shelves: by_slug.keys.sort,
          phonetic_series: phonetic_series(glyph, by_slug[SERIES_SLUG] || []),
          unihan_keys: HanKeys.card_keys(@catalog, glyph),
          # Unihan's own English definition (kDefinition), whole; nil when
          # the character carries none upstream.
          definition: body_field(unihan, "kDefinition")
        )
      end

      # The universal card's corpus panel (P86-3, B3): the per-language
      # postings for a glyph + the index's class stamp, so the renderer can
      # tell an honest ZERO (current-class index, char truly unattested)
      # from an index built before the non-ASCII widening. nil when no
      # postings index is held (the not-indexed hint renders instead).
      PostingsPanel = Data.define(:counts, :class_stamp)

      def universal_corpus(glyph)
        table = Nabu::Store::Indexer::CHAR_POSTINGS_TABLE
        return nil unless @fulltext&.table_exists?(table)

        stamp = @fulltext[table]
                .where(source_id: Nabu::Store::Indexer::POSTINGS_CLASS_SOURCE)
                .get(:language)
        PostingsPanel.new(counts: corpus_attestation(glyph) || {}, class_stamp: stamp)
      end

      private

      # unihan kMandarin values ("wén", space-separated when several) vs the
      # input: toned input (any non-ASCII Latin) matches exactly; toneless
      # or tone-digit input matches with the tones folded away.
      def pinyin_matches(input)
        toned = input.match?(/[^\x00-\x7F]/)
        target = fold_pinyin(input)
        rows = dictionary_rows_any("unihan", pinyin_spellings(toned ? input : target).map { |form| "%#{form}%" })
        matches = rows.flat_map do |headword, body|
          line = body[/^kMandarin: (.+)$/, 1] or next []
          line.split(/\s+/).filter_map do |value|
            hit = toned ? value == input : fold_pinyin(value) == target
            ReadingMatch.new(glyph: headword, reading: value, kind: "pinyin") if hit
          end
        end
        matches.uniq.sort_by { |match| match.glyph.each_char.first.ord }
      end

      # The spellings a pinyin syllable can take on the shelf: as given
      # when toned, else bare and with each tone mark on each vowel (ü for u
      # too) — the SQL narrows the Unihan rows to those carrying one of
      # them before each kMandarin value is compared, so a reading lookup
      # parses a few hundred rows, not every row with a Mandarin reading.
      def pinyin_spellings(syllable)
        return [syllable] if syllable.match?(/[^\x00-\x7F]/) || !syllable.match?(/\A[a-z]+\z/)

        forms = [syllable]
        syllable.each_char.with_index do |char, index|
          TONED_VOWELS.fetch(char, []).each do |marked|
            forms << Nabu::Normalize.nfc(syllable[0, index] + marked + syllable[(index + 1)..])
          end
        end
        forms.uniq
      end

      def fold_pinyin(value)
        value.unicode_normalize(:nfd).gsub(/\p{Mn}/, "").downcase.sub(/[1-5]\z/, "")
      end

      # kanjidic2 on (katakana) / kun (hiragana, okurigana dots and -affix
      # marks as notation; the pre-dot stem answers too) vs kana input,
      # katakana and hiragana folded together. The on/kun flags carry the
      # romaji caps convention (CAPS asks on only, lowercase kun only).
      def kana_matches(input, on:, kun:)
        target = to_hiragana(input)
        matches = dictionary_rows("kanjidic2", nil).flat_map do |headword, body|
          on_hits = if on
                      body_list(body, "on").filter_map do |reading|
                        ReadingMatch.new(glyph: headword, reading: reading, kind: "on") if
                          to_hiragana(reading) == target
                      end
                    else
                      []
                    end
          kun_hits = if kun
                       body_list(body, "kun").filter_map do |reading|
                         base = reading.delete("-")
                         # The okurigana-STEM alternative (一 ひと.つ answers
                         # ひと) applies to multi-kana queries ONLY: for a
                         # single kana the stem would claim every kun reading
                         # that merely starts with it (the 2026-08-28 owner
                         # defect — `char a` listed 153 okurigana stems as
                         # "readings a"). One kana = full readings only.
                         forms = [base.delete(".")]
                         forms << base.split(".").first if target.each_char.count > 1
                         ReadingMatch.new(glyph: headword, reading: reading, kind: "kun") if
                           forms.map { |form| to_hiragana(form) }.include?(target)
                       end
                     else
                       []
                     end
          on_hits + kun_hits
        end
        matches.uniq.sort_by { |match| match.glyph.each_char.first.ord }
      end

      def to_hiragana(text) = text.tr("ァ-ヶ", "ぁ-ゖ")

      def body_list(body, label)
        line = body.lines.map(&:chomp).find { |l| l.start_with?("#{label}: ") }
        line ? line.delete_prefix("#{label}: ").split("、") : []
      end

      # [headword, body] rows of one dictionary shelf (an optional SQL LIKE
      # prefilter narrows the scan).
      def dictionary_rows(slug, like)
        rows = @catalog[:dictionary_entries]
               .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
               .where(Sequel[:dictionaries][:slug] => slug)
               .where(Sequel[:dictionary_entries][:withdrawn] => false)
        rows = rows.where(Sequel.like(Sequel[:dictionary_entries][:body], like)) if like
        rows.order(Sequel[:dictionary_entries][:id])
            .select_map([Sequel[:dictionary_entries][:headword], Sequel[:dictionary_entries][:body]])
      end

      # dictionary_rows narrowed to bodies matching ANY of the LIKE patterns.
      def dictionary_rows_any(slug, patterns)
        column = Sequel[:dictionary_entries][:body]
        condition = patterns.map { |pattern| Sequel.like(column, pattern) }.reduce { |acc, like| acc | like }
        @catalog[:dictionary_entries]
          .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
          .where(Sequel[:dictionaries][:slug] => slug)
          .where(Sequel[:dictionary_entries][:withdrawn] => false)
          .where(Sequel.like(column, "%kMandarin: %"))
          .where(condition)
          .order(Sequel[:dictionary_entries][:id])
          .select_map([Sequel[:dictionary_entries][:headword], column])
      end

      def codepoint(glyph) = format("U+%04X", glyph.each_char.first.ord)

      # -- Unihan-backed sections -------------------------------------------------

      # kRSUnicode "75.8" (or "75.8 76.4" for polyradical chars — first wins,
      # the primary KangXi classification) → radical 75 = 木 tree.
      def radical(unihan)
        value = body_field(unihan, "kRSUnicode") or return nil
        number = value.split(/\s+/).first.to_s.split(".").first
        glyph, name = Nabu::KangxiRadicals.lookup(number) || return
        Radical.new(number: number.to_i, glyph: glyph, name: name)
      end

      def total_strokes(unihan)
        value = body_field(unihan, "kTotalStrokes") or return nil
        value.split(/\s+/).first.to_i
      end

      def sinoxenic_readings(unihan)
        SINOXENIC.filter_map do |field, label|
          value = body_field(unihan, field)
          [label, value] if value
        end
      end

      def variants_of(unihan)
        VARIANT_RELATIONS.flat_map do |field, relation|
          value = body_field(unihan, field) or next []
          value.split(/\s+/).filter_map do |token|
            code = token[/\AU\+\h{4,6}/] or next
            Variant.new(relation: relation, glyph: codepoint_to_glyph(code), codepoint: code)
          end
        end
      end

      # The Japanese kyūjitai↔shinjitai reform cross-reference (P38-4): a
      # shinjitai names its old form, a kyūjitai its new form — the hani-fold
      # display precedent, from the held-Unihan-derived Nabu::Jpn table (not a
      # dictionary shelf, so surfaced here even when no CJK shelf backs the
      # card). Empty for characters that are not one of the 173 reform pairs.
      def jpn_reform_variants(glyph)
        [["kyūjitai (Japanese old form)", Nabu::Jpn.old_form(glyph)],
         ["shinjitai (Japanese new form)", Nabu::Jpn.new_form(glyph)]].filter_map do |relation, other|
          next unless other

          Variant.new(relation: relation, glyph: other, codepoint: format("U+%04X", other.ord))
        end
      end

      # -- BabelStone IDS + KRADFILE ----------------------------------------------

      def ids_of(entry)
        return [] unless entry

        entry.body.lines.map(&:chomp).reject(&:empty?).map do |field|
          Ids.new(
            sequence: Nabu::Adapters::IdsTxtParser.sequence(field),
            sources: field[/\(([^)]*)\)\s*\z/, 1],
            components: Nabu::Adapters::IdsTxtParser.components(field)
          )
        end
      end

      def components_of(entry)
        return [] unless entry

        line = entry.body.lines.map(&:chomp).find { |l| l.start_with?("components:") }
        line ? line.delete_prefix("components:").strip.split(/\s+/) : []
      end

      # -- kanjidic2 (ja readings, pedagogy, desk reference) ----------------------

      def ja_readings(entry)
        return nil unless entry

        readings = {
          on: kd_list(entry, "on"), kun: kd_list(entry, "kun"),
          nanori: kd_list(entry, "nanori"), meanings: kd_list(entry, "meaning")
        }
        readings.any? { |_, v| v.any? } ? readings : nil
      end

      def pedagogy(entry)
        misc = kd_misc(entry) or return nil
        pedagogy = misc.slice("grade", "jlpt", "freq")
        pedagogy.empty? ? nil : pedagogy
      end

      # Desk reference: the Unicode codepoint always (computed), plus every
      # kanjidic2 desk code the shelf carries (four-corner/SKIP/JIS/dic
      # numbers — zero suppressed; absent until the edrdg query-code
      # expansion populates them, then they ride here).
      def desk_reference(glyph, entry)
        block = { "Unicode" => codepoint(glyph) }
        if entry
          %w[four_corner skip jis208 jis212 jis213 kuten].each do |field|
            value = body_field(entry, field)
            block[field] = value if value
          end
          dic = kd_list(entry, "dic")
          block["dic"] = dic.join(", ") unless dic.empty?
        end
        block
      end

      def kd_list(entry, label)
        line = entry.body.lines.map(&:chomp).find { |l| l.start_with?("#{label}: ") }
        line ? line.delete_prefix("#{label}: ").split("、") : []
      end

      # The kanjidic2 misc line: "grade 8 · stroke_count 7 · freq 1509 · jlpt 1"
      # → { "grade" => "8", ... } (space-separated key value, · joined).
      def kd_misc(entry)
        return nil unless entry

        line = entry.body.lines.map(&:chomp).find { |l| l.match?(/\A(grade|stroke_count|freq|jlpt) /) }
        return nil unless line

        line.split(" · ").to_h { |token| token.split(" ", 2) }
      end

      # -- diachronic + corpus ----------------------------------------------------

      def shelf_entries(by_slug, slugs)
        slugs.flat_map { |slug| by_slug[slug] || [] }.map do |result|
          ShelfEntry.new(
            slug: result.dictionary_slug, title: result.dictionary_title, urn: result.urn,
            gloss: result.gloss, lines: result.body.to_s.lines.map(&:chomp).reject(&:empty?),
            attestations: result.citations.size
          )
        end
      end

      # The 諧聲 neighbours: every series the glyph's B-S rows name, each
      # with the other characters of the SAME shelf carrying that series
      # number. Precompiled data only — one LIKE-prefiltered read of the
      # ~5k-row baxter-sagart-oc shelf per series (the dictionary_rows
      # lane the reading reverse-lookups already use). A series holding
      # only this glyph is omitted (absent, never an empty row).
      def phonetic_series(glyph, rows)
        series = rows.filter_map { |row| row.body.to_s[GSR_REF, :series] }.uniq
        series.filter_map do |number|
          members = series_members(number, glyph)
          PhoneticSeries.new(series: number, neighbours: members) if members.any?
        end
      end

      def series_members(number, glyph)
        by_glyph = {}
        dictionary_rows(SERIES_SLUG, "%refs: GSR #{number}%").each do |headword, body|
          match = body.to_s.match(GSR_REF)
          next unless match && match[:series] == number && headword != glyph

          member = (by_glyph[headword] ||= { gsr: [], oc: [] })
          member[:gsr] << match[:code]
          oc = body[/^OC: (.+)$/, 1]
          member[:oc] << oc if oc && !member[:oc].include?(oc)
        end
        by_glyph.map { |g, m| SeriesMember.new(glyph: g, gsr: m[:gsr], old_chinese: m[:oc]) }
      end

      # Corpus attestation: passages carrying the glyph, per passage
      # language — read from the PRECOMPILED char-postings index in the
      # fulltext file (Store::Indexer, P65). The pre-P65 desk-time LIKE scan
      # took 180 s at the 68M-row census (2026-08-10) — the owner's ruling
      # is that the card touches only precompiled data, so an absent index
      # answers nil (the renderer prints the honest not-indexed hint) and
      # NEVER falls back to scanning. A postings table that EXISTS but holds
      # no row is the born-empty shape (the indexer creates it before filling
      # it, so a run killed in the index stage leaves it bare): unbuilt, the
      # same honest nil — never an empty attestation that renders as silence.
      def corpus_attestation(glyph)
        table = Nabu::Store::Indexer::CHAR_POSTINGS_TABLE
        return nil unless char_postings_built?

        # Fold-both-sides (P6-4): the postings are over text_normalized,
        # where the per-language Han folds ran (lzh 纹→紋, jpn 国→國) — so
        # the card queries the SAME union of folded forms search does. A
        # passage posts each distinct folded char once, so summing across
        # the forms never double-counts.
        @fulltext[table]
          .where(char: Nabu::Normalize.query_forms(glyph))
          .group(:language)
          .select_map([:language, Sequel.function(:sum, :docs).as(:docs)])
          .to_h
      end

      # P72-5 (Edubba FR-5): the per-source split of the same postings —
      # [slug, language, docs] rows, largest first, so the card's corpus
      # panel matches the provenance discipline of Edubba's committed
      # frequency tables (kanripo vs the Japanese corpora, named apart).
      def corpus_attestation_by_source(glyph)
        table = Nabu::Store::Indexer::CHAR_POSTINGS_TABLE
        return nil unless char_postings_built?

        slugs = @catalog[:sources].select_hash(:id, :slug)
        @fulltext[table]
          .where(char: Nabu::Normalize.query_forms(glyph))
          .group(:source_id, :language)
          .select_map([:source_id, :language, Sequel.function(:sum, :docs).as(:docs)])
          .map { |source_id, language, docs| [slugs.fetch(source_id, source_id.to_s), language, docs] }
          .sort_by { |row| -row[2] }
      end

      # The postings index answers only when it is present AND populated
      # (one indexed passage posts every char it carries).
      def char_postings_built?
        table = Nabu::Store::Indexer::CHAR_POSTINGS_TABLE
        @fulltext&.table_exists?(table) && !@fulltext[table].empty?
      end

      # -- body helpers -----------------------------------------------------------

      # The value of a "field: value" line in an entry body (multi-value lines
      # keep their upstream separator). nil when the field or entry is absent.
      def body_field(entry, field)
        return nil unless entry

        line = entry.body.lines.map(&:chomp).find { |l| l.start_with?("#{field}: ") } or return nil
        value = line.delete_prefix("#{field}: ").strip
        value.empty? ? nil : value
      end

      def codepoint_to_glyph(code)
        hex = code[/\AU\+(\h{4,6})/, 1] or return code
        Nabu::Normalize.nfc([hex.to_i(16)].pack("U"))
      end
    end
  end
end
