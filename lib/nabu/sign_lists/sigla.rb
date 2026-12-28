# frozen_string_literal: true

require_relative "../normalize"
require_relative "entry"

module Nabu
  module SignLists
    # The SigLA sign list (Salgarella & Castellan, sigla.phis.me; CC BY-NC-SA
    # 4.0): the 376 signs of Linear A as the database's own reference table —
    # the `signs` payload of the held canonical/sigla/database.js, which the
    # sigla adapter leaves unread (it takes the `data` payload, the
    # inscriptions). Per sign: its GORILA number in the list's two series (AB
    # for the signs Linear A shares with Linear B, A for the rest; N800 the
    # abstract number sign), its phonetic value with the homophone subscript,
    # its Latin logogram name, its variants, the composition of a composite
    # sign, the list's own note and the attestation its representative
    # drawing is taken from. The attestation count is read from the same
    # file's inscriptions: how many sign attestations SigLA reads as the sign.
    #
    # The code point: the Unicode Linear A sign named with the same number
    # (LINEAR A SIGN AB001 for AB01; A701 A for the fraction A701). GORILA
    # numbers a sign once, so a number the list files under the other
    # series (SigLA's AB302 is Unicode's A302, "olive oil") meets its sign
    # under the other prefix; a vessel sign meets Unicode's "-VAS" name
    # (A400 is LINEAR A SIGN A400-VAS). A sign Unicode splits into lettered
    # forms (AB131A, AB131B; A309A–C) is left without a code point rather
    # than given one of them; A1000 and A1001 (numbers the database gave
    # composite signs), N800 and the fractions Unicode does not encode
    # have none either. Census on the live tree (2026-12-28): 376 signs,
    # 312 with a code point.
    #
    # The Linear B counterpart: the list's AB series is the grid Linear A
    # shares with Linear B under Bennett's numbers, so an AB sign names its
    # Linear B sign by the same number (B001); the card resolves its glyph.
    module SiglaSigns
      SLUG = "sigla"
      FILENAME = "database.js"
      # The two JS variables (each a quoted OCaml string of \\DDD bytes):
      # the sigla adapter's own reading of the file.
      JS_VARIABLE = /^var (\w+) = '"(.*)"';$/
      SUBSCRIPT = "₀₁₂₃₄₅₆₇₈₉"

      module_function

      # The OCaml Marshal decoder, loaded when a sign list is first read:
      # the sign-list registry boots with every reader command, and the
      # decoder belongs to the adapter tree a reader command leaves unloaded.
      def marshal
        require_relative "../adapters/ocaml_marshal_parser"
        Nabu::Adapters::OcamlMarshalParser
      end

      def list = SLUG
      def script = "Linear A"
      def label = "SigLA — the Linear A sign list (Salgarella & Castellan; CC BY-NC-SA 4.0)"

      def entries(canonical_dir, ucd: nil)
        path = File.join(canonical_dir.to_s, SLUG, FILENAME)
        return [] unless File.file?(path)

        payloads = js_payloads(path)
        signs = marshal.decode(payloads.fetch("signs"))
        counts = payloads.key?("data") ? attestation_counts(marshal.decode(payloads.fetch("data"))) : {}
        marshal.map_entries(signs[0]).each_with_index.map do |(_, record), index|
          entry(record, index + 1, counts, ucd)
        end
      end

      def js_payloads(path)
        File.read(path, encoding: Encoding::UTF_8).scan(JS_VARIABLE).to_h do |name, body|
          [name, body.scan(/\d{3}/).map(&:to_i).pack("C*")]
        end
      end

      # {"AB08" => n}: every read attestation of the corpus, by its sign.
      def attestation_counts(data)
        counts = Hash.new(0)
        marshal.map_entries(data[0]).map(&:last).each do |wrapper|
          wrapper[0][4].fields.each do |att|
            reading = att[1]
            next unless reading.is_a?(marshal::Block)

            counts[number(reading[0][0])] += 1
          end
        end
        counts
      end

      def number(record) = format("%<series>s%<number>02d", series: record[0], number: record[1])

      def entry(record, position, counts, ucd)
        num = number(record)
        latin = text(marshal.option(record[4]))
        latin = nil if latin == "num" # the abstract number sign's marker, not a name
        Entry.new(list: SLUG, script: script, number: num, codepoint: codepoint(record, ucd),
                  name: latin, value: value(record), fields: fields(record, latin),
                  attestations: counts.fetch(num, 0), position: position)
      end

      def value(record)
        pair = marshal.option(record[2]) or return nil
        base, homophone = pair.fields
        homophone = marshal.option(homophone)
        text(homophone ? base + homophone.to_s.tr("0-9", SUBSCRIPT) : base)
      end

      def fields(record, latin)
        rows = []
        rows << ["logogram", latin] if latin
        rows << ["Linear B counterpart", format("B%03d", record[1])] if record[0] == "AB"
        variants = marshal.list_items(record[5]).map { |pair| text(pair[0]) }.compact
        rows << ["variants", variants.join(" · ")] if variants.any?
        composition = text(marshal.option(record[8]))
        rows << ["composed of", composition] if composition
        note = marshal.option(record[7])
        rows << ["note", text(note[0])] if note && text(note[0])
        drawing = text(marshal.option(record[3]))
        rows << ["drawing from", drawing] if drawing
        rows
      end

      # The Unicode Linear A sign carrying the number: "LINEAR A SIGN A301",
      # or the name with the fraction's letter after it ("… A701 A").
      def codepoint(record, ucd)
        return nil unless ucd && %w[AB A].include?(record[0])

        series = [record[0], record[0] == "AB" ? "A" : "AB"]
        series.each do |prefix|
          token = format("%<prefix>s%<number>03d", prefix: prefix, number: record[1])
          found = ucd.name_index.matching(token).select do |code|
            name = ucd.lookup(code)&.name.to_s
            ["LINEAR A SIGN #{token}", "LINEAR A SIGN #{token}-VAS"].include?(name) ||
              name.start_with?("LINEAR A SIGN #{token} ")
          end
          return found.first if found.one?
        end
        nil
      end

      def text(value)
        return nil unless value.is_a?(String)

        clean = value.gsub(/[[:space:]]+/, " ").strip
        clean.empty? ? nil : Nabu::Normalize.nfc(clean)
      end
    end
  end
end
