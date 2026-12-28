# frozen_string_literal: true

require_relative "../normalize"
require_relative "../sign_list"
require_relative "../cdli_sign_readings"
require_relative "../hieroglyphs"
require_relative "../catalog_write_lock"
require_relative "indexer"
require_relative "sign_lists"
require_relative "sign_search_descent"

module Nabu
  module Store
    # The sign search index (migration 076): every sign the library holds,
    # filed under what it is made of, what it means and how it is read, so
    # the sign lookup finds "every Han character containing 氵 and 青",
    # "every cuneiform compound with AN", "signs meaning water" or "the
    # characters read seoi in Cantonese" with one indexed read.
    #
    # What is filed, by script:
    #
    #   han         components — the BabelStone ideographic description
    #               sequences (babelstone-ids shelf), followed through
    #               component-of-a-component (depth 2), with KRADFILE's
    #               component lists beside them; senses — Unihan's
    #               definition, KANJIDIC2's meanings, Baxter–Sagart's gloss
    #               and the TLS concepts; readings — Unihan's Cantonese,
    #               Korean (romanized and in hangul) and Vietnamese, and
    #               Baxter–Sagart's Middle and Old Chinese.
    #   cuneiform   components — the atoms of every compound sign name of
    #               the Oracc Sign List (|ŠEŠ.AB| holds ŠEŠ and AB; a sign
    #               inside parentheses is depth 2); senses — the CDLI
    #               meaning of each reading (the logograms' glosses) and the
    #               Sumerian Wiktionary shelf's senses for the sign's glyph.
    #   hieroglyph  senses — Unikemet's function (a logogram's or
    #               classifier's sense, depth 0) and the head of its
    #               description, what the sign depicts (depth 1);
    #               components — the signs a description names by code
    #               ("A ripple of water (N35), written within an oval").
    #   letter      descent-up / descent-down — a letter's parent and child
    #               letters across scripts as the Translingual Wiktionary
    #               entries state them (Store::SignSearchDescent).
    #
    # The build counts first and replaces in one step: every row is staged
    # in a temporary table, and only a non-empty stage replaces the index —
    # in one transaction, inside the catalogue write window, waiting on a
    # locked catalogue (WRITE_WAIT_S) rather than dying. A build that finds
    # nothing to file is an error (Summary#problem) and leaves the index as
    # it was.
    module SignSearch
      TABLE = :sign_search
      STAMPS = :sign_search_stamps
      STAGE = :sign_search_next

      # The readings filed, by the qualifier word that asks for them.
      READING_LANGUAGES = {
        "cantonese" => "Cantonese", "korean" => "Korean", "vietnamese" => "Vietnamese",
        "middle-chinese" => "Middle Chinese", "old-chinese" => "Old Chinese"
      }.freeze

      # The dictionary shelves read, by slug.
      SHELVES = %w[babelstone-ids kradfile unihan kanjidic2 baxter-sagart-oc baxter-sagart-mc tls-words
                   wiktionary-sux].freeze

      # const: how long the replacing write waits on a locked catalogue
      # (seconds) before the build gives up, leaving the index as it was
      WRITE_WAIT_S = 600
      # const: pause between retries of a write that met a locked catalogue (seconds)
      WRITE_RETRY_S = 1
      # const: rows per staged insert batch
      BATCH = 5_000

      # Words a gloss carries that say nothing about its sense — never
      # filed, never asked for.
      STOP_WORDS = %w[
        a an and are as at be by for from in into is it its of on or the to with
        adj adv cf dn gn n v vp pn prep conj pron num interj sg pl obj esp etc
      ].to_set.freeze

      # The role words of a Unikemet function ("Logogram (water)",
      # "Classifier night"): the role is not the sense.
      HIERO_ROLES = %w[logogram classifier phonemogram phonogram determinative ideogram repeater
                       abbreviation upside down].to_set.freeze

      # A gloss line that only points at another entry ("alternative form
      # of …", "locative of 𒀀 …") or tells the word's history ("From 𒀀
      # (a, “water”) + …"): neither is a sense of the sign.
      POINTER_GLOSS = /\A(?:(?:(?:alternative|obsolete|archaic)\s)?(?:form|spelling|abbreviation)\sof\b|
                         [\p{L}\s-]+\sof\s[\u{12000}-\u{1254F}]|From\s)/xi

      # The ideographic description characters (⿰ ⿱ … and U+31EF).
      IDC = [0x2FF0..0x2FFF, 0x31EF..0x31EF].freeze

      # A hieroglyph code a description names: "(N35)", "(W017A)".
      HIERO_CODE_REF = /\(([A-Z][a-z]?\d+[A-Za-z]*)\)/

      Summary = Data.define(:rows, :parts, :seconds, :problem) do
        def initialize(rows:, parts:, seconds:, problem: nil)
          super
        end
      end

      class WriteTimeout < Nabu::Error; end

      module_function

      def available?(catalog) = catalog.table_exists?(TABLE) && catalog.table_exists?(STAMPS)

      def built?(catalog) = available?(catalog) && !catalog[TABLE].empty?

      # -- the folds (the builder and the question share them) -------------

      # The words of a gloss, folded (case, accents, a plural's -s), the
      # stop words left out, in order, once each.
      def words(text)
        Nabu::Normalize.nfc(text.to_s).unicode_normalize(:nfd).gsub(/\p{Mn}/, "").downcase
                       .scan(/\p{Latin}+/)
                       .reject { |word| word.size < 2 || STOP_WORDS.include?(word) }
                       .map { |word| stem(word) }.uniq
      end

      def stem(word)
        return word if word.size <= 3
        return "#{word[0..-4]}y" if word.end_with?("ies")
        return word if word.end_with?("ss", "us", "is")

        word.end_with?("s") ? word[0..-2] : word
      end

      # A reading folded for lookup in its language: case and tone marks
      # (diacritics, a Cantonese tone digit, Baxter's X/H tone letters)
      # away, Old Chinese notation (*, brackets, superscripts) plain.
      def reading_key(language, reading)
        text = Nabu::Normalize.nfc(reading.to_s.strip)
        case language
        when "cantonese" then text.downcase.sub(/[1-6]\z/, "")
        when "middle-chinese" then text.sub(/[XH]\z/, "").downcase
        when "old-chinese"
          text.delete("*[]()<>.-").tr("ʰʷ", "hw").delete("ˤ").unicode_normalize(:nfd).gsub(/\p{Mn}/, "").downcase
        else text.unicode_normalize(:nfd).gsub(/\p{Mn}/, "").tr("đĐ", "dD").downcase.unicode_normalize(:nfc)
        end
      end

      # -- the build ----------------------------------------------------------

      COLUMNS = %i[script kind key sign glyph field text depth weight].freeze

      # Re-derive the whole index from the catalogue's shelves and the held
      # sign lists under +canonical_dir+ (nil: shelves only). +fulltext_path+:
      # the search index whose character postings weigh each glyph (the
      # order a long list is read in); absent, every weight is 0.
      def rebuild!(catalog:, canonical_dir:, fulltext_path: nil, wait: WRITE_WAIT_S)
        started = clock
        unless available?(catalog)
          return Summary.new(rows: 0, parts: {}, seconds: 0.0,
                             problem: "the catalogue predates the sign search tables (migration 076)")
        end

        weights = glyph_weights(fulltext_path)
        catalog.synchronize do
          parts = stage!(catalog, canonical_dir, weights)
          staged = catalog[STAGE].count
          if staged.zero?
            catalog.drop_table?(STAGE)
            return Summary.new(rows: 0, parts: parts, seconds: clock - started,
                               problem: "no sign data is held to file (the Han shelves, the Oracc Sign List, " \
                                        "Unikemet)")
          end

          replace!(catalog, parts, wait)
          problem = sign_lists!(catalog, canonical_dir, parts)
          Summary.new(rows: staged, parts: parts, seconds: clock - started, problem: problem)
        end
      end

      # The per-system sign lists ride the same build (Store::SignLists):
      # their row count joins the parts; a list build that came out empty
      # where rows were held is the summary's problem (its rows are kept).
      def sign_lists!(catalog, canonical_dir, parts)
        return nil unless SignLists.available?(catalog)

        parts["sign lists"] = SignLists.rebuild!(catalog: catalog, canonical_dir: canonical_dir)
        nil
      rescue BuilderWrite::EmptyBuild => e
        e.message
      end

      def report_line(summary)
        return "sign search NOT BUILT — #{summary.problem}; the index is left as it was" if summary.problem

        parts = summary.parts.map { |part, rows| "#{part} #{rows}" }.join(" · ")
        "sign search #{summary.rows} rows — #{parts} (#{summary.seconds.round(1)}s)"
      end

      # {glyph => passages} from the character postings, {} without them.
      def glyph_weights(fulltext_path)
        return {} unless fulltext_path && File.file?(fulltext_path.to_s)

        fulltext = Store.connect(fulltext_path.to_s, readonly: true)
        table = Indexer::CHAR_POSTINGS_TABLE
        return {} unless fulltext.table_exists?(table)

        fulltext[table].exclude(source_id: Indexer::POSTINGS_CLASS_SOURCE).group(:char)
                       .select_map([:char, Sequel.function(:sum, :docs).as(:docs)]).to_h
      ensure
        fulltext&.disconnect
      end

      # Fill the temporary stage; {part => rows} counted on the way. A
      # (script, key, sign) filed twice is filed once (Han components are
      # unique by construction).
      def stage!(catalog, canonical_dir, weights)
        catalog.drop_table?(STAGE)
        catalog.create_table(STAGE, temp: true) do
          String :script, null: false
          String :kind, null: false
          String :key, null: false
          String :sign, null: false
          String :glyph
          String :field
          String :text
          Integer :depth, null: false
          Integer :weight, null: false
        end
        parts = Hash.new(0)
        buffer = []
        seen = Set.new
        flush = lambda do
          catalog[STAGE].import(COLUMNS, buffer) unless buffer.empty?
          buffer.clear
        end
        each_row(catalog, canonical_dir) do |row|
          next if row[1] == "component" && row[0] != "han" && !seen.add?(row.first(4))

          parts["#{row[0]} #{row[1]}"] += 1
          buffer << (row << weights.fetch(row[4], 0))
          flush.call if buffer.size >= BATCH
        end
        flush.call
        parts.sort.to_h
      end

      # One transaction: the old index out, the stage in, the stamps.
      def replace!(catalog, parts, wait)
        write_window(catalog, wait) do
          catalog.transaction do
            catalog[TABLE].delete
            catalog[TABLE].insert(COLUMNS, catalog[STAGE])
            catalog[STAMPS].delete
            stamps = parts.transform_keys { |part| "rows:#{part}" }
            stamps["built"] = Time.now.utc.strftime("%Y-%m-%d")
            catalog[STAMPS].import(%i[key value], stamps.map { |key, value| [key, value.to_s] })
          end
        end
        catalog.drop_table?(STAGE)
        parts
      end

      def write_window(catalog, wait, &)
        deadline = clock + wait
        begin
          file = catalog_file(catalog)
          if file
            CatalogWriteLock.hold(db_dir: File.dirname(file), slug: "sign search",
                                  timeout: [deadline - clock, 0].max, &)
          else
            yield
          end
        rescue CatalogWriteLock::Timeout
          raise WriteTimeout, "sign search: the catalogue stayed locked for #{wait.round}s; the index is left as it was"
        rescue Sequel::DatabaseError => e
          raise unless Store.busy_error?(e)
          if clock >= deadline
            raise WriteTimeout, "sign search: the catalogue stayed locked for #{wait.round}s; " \
                                "the index is left as it was"
          end

          sleep(WRITE_RETRY_S)
          retry
        end
      end

      def catalog_file(catalog)
        file = catalog.opts[:database].to_s
        file.empty? || file.include?(":memory:") || !File.file?(file) ? nil : file
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      # Every row, as [script, kind, key, sign, glyph, field, text, depth].
      def each_row(catalog, canonical_dir, &)
        shelves = held_shelves(catalog)
        han_components(catalog, shelves, &)
        han_senses(catalog, shelves, &)
        han_readings(catalog, shelves, &)
        return unless canonical_dir

        cantonese(canonical_dir, &)
        list = SignList.load_default(config: Config.new(canonical_dir))
        cuneiform(catalog, list, CdliSignReadings.load_default(config: Config.new(canonical_dir)), shelves, &) if list
        signs = Hieroglyphs.load_default(config: Config.new(canonical_dir))
        hieroglyphs(signs, &) if signs
        SignSearchDescent.each_row(catalog, canonical_dir, &)
      end

      # The config shape the sign lists' load_default reads.
      Config = Struct.new(:canonical_dir)

      def held_shelves(catalog)
        return {} unless catalog.table_exists?(:dictionaries)

        catalog[:dictionaries].where(slug: SHELVES).to_hash(:slug, :id)
      end

      # [headword, gloss, body] of one held shelf, withdrawn entries left out.
      def shelf_rows(catalog, shelves, slug)
        id = shelves[slug] or return []
        catalog[:dictionary_entries].where(dictionary_id: id, withdrawn: false)
                                    .order(:id).select_map(%i[headword gloss body])
      end

      # -- Han ------------------------------------------------------------------

      def han_components(catalog, shelves)
        direct = Hash.new { |hash, key| hash[key] = Set.new }
        ids = {}
        shelf_rows(catalog, shelves, "babelstone-ids").each do |headword, _gloss, body|
          body.to_s.each_line do |field|
            sequence = ids_sequence(field)
            ids[headword] ||= sequence unless sequence.empty?
            ids_components(sequence, headword).each { |part| direct[headword] << part }
          end
        end
        krad = {}
        shelf_rows(catalog, shelves, "kradfile").each do |headword, _gloss, body|
          line = body.to_s.lines.map(&:chomp).find { |l| l.start_with?("components:") } or next
          krad[headword] = line.delete_prefix("components:").split.reject { |part| part == headword }
        end
        direct.each_key do |glyph|
          contained(glyph, direct).each do |part, depth|
            yield ["han", "component", part, glyph, glyph, "ids", ids[glyph], depth]
          end
        end
        krad.each do |glyph, parts|
          known = direct.key?(glyph) ? contained(glyph, direct) : {}
          parts.each do |part|
            next if known.key?(part)

            yield ["han", "component", part, glyph, glyph, "kradfile", ids[glyph], 1]
          end
        end
      end

      def ids_sequence(field)
        field = field.chomp
        (field[/\A\^(.*?)\$/m, 1] || field.sub(/\([^)]*\)\s*\z/, "")).gsub(/\{\d+\}/, "")
      end

      def ids_components(sequence, headword)
        sequence.each_char.reject do |char|
          ord = char.ord
          char == headword || char == "？" || ord < 0x2E80 || char.match?(/\p{M}/) ||
            IDC.any? { |range| range.cover?(ord) }
        end
      end

      # Every component inside +glyph+, with its shallowest depth (1 =
      # direct, 2 = deeper); cycle-safe.
      def contained(glyph, direct)
        found = {}
        queue = direct[glyph].map { |part| [part, 1] }
        until queue.empty?
          part, depth = queue.shift
          next if part == glyph || found.key?(part)

          found[part] = depth
          next unless direct.key?(part)

          direct[part].each { |inner| queue << [inner, 2] unless found.key?(inner) }
        end
        found
      end

      def han_senses(catalog, shelves, &block)
        shelf_rows(catalog, shelves, "unihan").each do |headword, _gloss, body|
          text = body_field(body, "kDefinition") or next
          sense_rows("han", headword, headword, "Unihan", text, &block)
        end
        shelf_rows(catalog, shelves, "kanjidic2").each do |headword, _gloss, body|
          text = body_field(body, "meaning") or next
          sense_rows("han", headword, headword, "KANJIDIC2", text.split("、").join("; "), &block)
        end
        shelf_rows(catalog, shelves, "baxter-sagart-oc").each do |headword, gloss, _body|
          sense_rows("han", headword, headword, "Baxter–Sagart", gloss, &block) if gloss
        end
        shelf_rows(catalog, shelves, "tls-words").each do |headword, _gloss, body|
          concepts = body.to_s.scan(/— concept: ([^→\n]+?) →/).flatten.map(&:strip).uniq
          next if concepts.empty?

          sense_rows("han", headword, headword, "TLS concept", concepts.join("; "), &block)
        end
      end

      def han_readings(catalog, shelves, &)
        shelf_rows(catalog, shelves, "unihan").each do |headword, _gloss, body|
          { "kCantonese" => "cantonese", "kKorean" => "korean", "kHangul" => "korean",
            "kVietnamese" => "vietnamese" }.each do |field, language|
            value = body_field(body, field) or next
            value.split.each do |reading|
              reading = reading.sub(/:.*\z/, "")
              reading_row(language, headword, reading, &)
            end
          end
        end
        %w[baxter-sagart-oc baxter-sagart-mc].each do |slug|
          shelf_rows(catalog, shelves, slug).each do |headword, _gloss, body|
            { "MC" => "middle-chinese", "OC" => "old-chinese" }.each do |label, language|
              reading = body.to_s[/^#{label}: (\S+)/, 1] or next
              reading_row(language, headword, reading, &)
            end
          end
        end
      end

      UNIHAN_READINGS = "Unihan_Readings.txt"

      # Unihan's Cantonese readings: the shelf does not carry them, the held
      # Readings file does (canonical/unihan).
      def cantonese(canonical_dir, &)
        path = Dir.glob(File.join(canonical_dir, "unihan", "**", UNIHAN_READINGS)).min or return
        File.foreach(path, encoding: Encoding::UTF_8) do |line|
          code, field, value = line.chomp.split("\t", 3)
          next unless field == "kCantonese" && value

          glyph = code[/\AU\+(\h+)\z/, 1]&.to_i(16)&.chr(Encoding::UTF_8) or next
          value.split.each { |reading| reading_row("cantonese", Nabu::Normalize.nfc(glyph), reading, &) }
        end
      end

      def reading_row(language, glyph, reading)
        key = reading_key(language, reading)
        return if key.empty?

        yield ["han", "reading", key, glyph, glyph, language, reading, 1]
      end

      # -- cuneiform -------------------------------------------------------------

      def cuneiform(catalog, list, readings, shelves, &)
        records = list.signs.flat_map { |record| [record] + record.forms }
        records.each do |record|
          name_rows(record, &)
          compound_rows(list, record, &) if record.name.start_with?("|")
          next unless readings

          readings.readings_for(record.name).each do |reading|
            next unless reading.meaning

            sense_rows("cuneiform", record.name, glyph_of(record), "CDLI",
                       "#{reading.reading}: #{reading.meaning}", words_of: reading.meaning, &)
          end
        end
        shelf_rows(catalog, shelves, "wiktionary-sux").each do |headword, _gloss, body|
          record = list.sign_for_glyph(headword) or next
          body.to_s.each_line do |line|
            sense = line.chomp.sub(/\A\d+\.\s*/, "").strip
            next if sense.empty? || sense.match?(POINTER_GLOSS)

            sense_rows("cuneiform", record.name, headword, "Wiktionary", sense, &)
          end
        end
      end

      # What a reader may type for a sign — its glyph, an @aka name, a
      # value as OSL spells it — filed under kind "name" with the sign it
      # names, so a component search resolves the input without loading the
      # sign list.
      def name_rows(record)
        glyph = glyph_of(record)
        yield ["cuneiform", "name", glyph, record.name, glyph, "glyph", nil, 1] if glyph
        record.aka.each { |name| yield ["cuneiform", "name", name, record.name, glyph, "aka", nil, 1] }
        readings = record.values # the sign's list of values (a field, not a Hash)
        readings.each { |value| yield ["cuneiform", "name", value.value, record.name, glyph, "value", nil, 1] }
      end

      # The atoms of a compound name: "|LAGAB×(GUD&GUD)|" holds LAGAB at
      # depth 1, GUD at depth 2 and the inner compound |GUD&GUD| when the
      # list names it; a modified atom (LAGAR@g, NE~v) files its base too.
      def compound_rows(list, record)
        glyph = glyph_of(record)
        parts = {}
        add = lambda do |part, depth|
          parts[part] = [parts.fetch(part, depth), depth].min unless part.empty? || part.match?(/\A\d+\z/)
        end
        inner = record.name.delete_prefix("|").delete_suffix("|")
        inner.scan(/\(([^()]*)\)/).flatten.each do |group|
          sub = "|#{group}|"
          add.call(sub, 1) if list.sign(sub)
        end
        level = 0
        inner.split(/([()])|[.×&%+:]/).each do |token|
          next if token.nil?

          if token == "(" then level += 1
          elsif token == ")" then level -= 1
          else
            atom = token.strip
            add.call(atom, level.zero? ? 1 : 2)
            base = atom.sub(/[@~].*\z/, "")
            add.call(base, level.zero? ? 1 : 2) unless base == atom
          end
        end
        parts.each do |part, depth|
          next if part == record.name

          form = record.parent_name && "form of #{record.parent_name}"
          yield ["cuneiform", "component", part, record.name, glyph, "osl", form, depth]
        end
      end

      def glyph_of(record)
        return record.ucun if record.ucun

        codepoints = record.codepoints or return nil
        chars = codepoints.filter_map { |code| code[/\AU\+(\h+)\z/, 1]&.to_i(16)&.chr(Encoding::UTF_8) }
        chars.empty? ? nil : chars.join
      end

      # -- Egyptian hieroglyphs ----------------------------------------------------

      # The Egyptian Hieroglyphs blocks Unikemet covers (base, Format
      # Controls, Extended-A).
      HIERO_RANGE = 0x13000..0x143FF

      def hieroglyphs(signs, &)
        HIERO_RANGE.each do |ord|
          sign = signs.sign_for_codepoint(format("U+%04X", ord))
          next unless sign&.glyph

          sign.jsesh_codes.each { |code| yield ["hieroglyph", "name", code, sign.glyph, sign.glyph, "code", nil, 1] }

          if sign.func
            role_free = words(sign.func).reject { |word| HIERO_ROLES.include?(word) }
            sense_rows("hieroglyph", sign.glyph, sign.glyph, "function", sign.func, words: role_free, depth: 0, &)
          end
          next unless sign.desc

          head = sign.desc.split(/[,;(]/).first.to_s.strip.delete_suffix(".")
          sense_rows("hieroglyph", sign.glyph, sign.glyph, "description", head, depth: 1, &) unless head.empty?
          sign.desc.scan(HIERO_CODE_REF).flatten.uniq.each do |code|
            part = signs.sign_for_code(code) or next
            next if part.glyph.nil? || part.glyph == sign.glyph

            yield ["hieroglyph", "component", part.glyph, sign.glyph, sign.glyph, "unikemet", code, 1]
          end
        end
      end

      # -- shared -------------------------------------------------------------------

      def sense_rows(script, sign, glyph, field, text, words_of: text, words: nil, depth: 0)
        (words || self.words(words_of)).each do |word|
          yield [script, "sense", word, sign, glyph, field, text, depth]
        end
      end

      def body_field(body, field)
        line = body.to_s.lines.map(&:chomp).find { |l| l.start_with?("#{field}: ") } or return nil
        value = line.delete_prefix("#{field}: ").strip
        value.empty? ? nil : value
      end
    end
  end
end
