# frozen_string_literal: true

require "nokogiri"
require "uri"

require_relative "../normalize"

module Nabu
  module Adapters
    # One poem page of the Bardic Poetry Database (bardic.celt.dias.ie/
    # poem/<id>) — the `bardic-html` family. Read 2026-12-26 on 31 pages
    # (every 65th of the index) and the four fixture poems:
    #
    #   <h1>Poem N: first line</h1>   the first line as the catalogue
    #                                 standardized it, with its own marks
    #                                 ("(aceph)", "$" = text held, a print
    #                                 siglum)
    #   two <dl class="row">          dt label → dd; a multi-valued field is
    #                                 a run of <a> links (or bare text) joined
    #                                 by <br>. Each link's query names the
    #                                 field's code (period_min=12, areas=2,
    #                                 classes=11, metervar=14) or the name's
    #                                 standard form (christian_name=Cearbhall,
    #                                 surname=Ó Dálaigh); the link text is
    #                                 the value as entered ("15th ult.",
    #                                 "eulogy mp", "Cearbhall Adv.72/1/30")
    #   div.poemtext                  "Poem text", then <p> paragraphs: the
    #                                 first line, the text's source in
    #                                 brackets (an edition, or the manuscript
    #                                 and page the TCD project transcribed),
    #                                 often the attribution and a metre note,
    #                                 then the numbered stanzas ("1 …", "1.
    #                                 …"), one <p> per line. Word-export HTML:
    #                                 newlines inside a <p> are soft wraps;
    #                                 underlined spans mark expanded
    #                                 abbreviations (their letters are kept,
    #                                 the mark is not); editorial brackets
    #                                 ("[leg. …]", "fhua(i)r") are the text.
    #                                 A record with no text holds only "N".
    #
    # == Passage minting
    #
    # One passage per numbered stanza, urn "<document-urn>:<number>" ("#2"
    # on a number given twice — a variant stanza), text its lines joined
    # " / " (the CELT stanza convention), NFC. A paragraph that opens with
    # a number of one to three digits (optionally a letter, optionally a
    # full stop) opens a stanza; later paragraphs, until the next number,
    # are its lines — the prose of a crosántacht and an editor's closing
    # remark ride the stanza they follow, as printed. Paragraphs before
    # the first stanza are the preamble (metadata "text_preamble").
    # Annotations: "stanza" (the number as printed) and "lines".
    #
    # Nineteen of the 1,965 held pages (2026-12-26) print no plain stanza
    # number. One (173) numbers its stanzas in brackets ("[1] …"): those
    # are the stanzas, annotated "[1]" (text_division "bracketed"). The
    # rest — a lone quatrain or rann (20, 118, 181 …), a continuous
    # edition (353, 935), a damaged transcript (902) — are divided by
    # their empty paragraphs (text_division "unnumbered"): the preamble is
    # the first block when it holds several rows, else the run of
    # single-row blocks opening the page; each later block is a passage
    # numbered 1, 2 … in sequence, with no "stanza" annotation (the number
    # is the order, not upstream's). A text with no empty paragraph at all
    # (902) closes its preamble at its last wholly bracketed row among the
    # four after the first line.
    #
    # == Document metadata (the catalogue, mined whole)
    #
    # poem, first_line; period (the form's labels by code) and the date —
    # each period code a third of a century (period_years), the envelope
    # min..max over the codes, class composition, raw the labels as
    # entered with the certainty; areas (as entered) and place (the
    # provinces by code; Unknown and Elsewhere name no place); class (the
    # form's labels by code, "; "-joined: the kind fold reads it) and
    # classes (as entered); metre (the form's labels by code) and
    # metre_strict; poet and patron (compose_names: each Christian name
    # with the surname, both in the standard form the link searches by;
    # lists that cannot be paired kept apart as *_unpaired) with the names
    # as entered; manuscripts, prints, tracts, motifs, apologues,
    # comment, length, certainty. A page whose text block holds no
    # paragraph is a catalogue record: text_layer "none", no passages —
    # the block holds "N", or (1708) only a pointer to an edition ("See
    # M. Hoyne, …"), kept as text_note. Any other loose text quarantines.
    class BardicPageParser
      # The search form's option lists (bardic.celt.dias.ie/, read
      # 2026-12-26): link code → the catalogue's own label. The test holds
      # them equal to the held form page.
      CLASSES = {
        "1" => "(0) Unknown=poem not yet read and catalogued", "2" => "(1) Miscellaneous",
        "3" => "(2) Religious", "4" => "(3) Historical", "5" => "(4) Genealogical",
        "6" => "(5) On customary rights (Dánta sochar)", "7" => "(6) Topographical (Dinnshenchus etc.)",
        "8" => "(7) Other educational or memnonic e.g. (Bliain so solas a dath.)", "9" => "(8) Prophetic",
        "10" => "(9) Satires", "11" => "(10) Eulogy to lay patron", "12" => "(11) Elegy",
        "13" => "(12) Petition", "14" => "(13) Warning (of impending satire)", "15" => "(14) Apology",
        "16" => "(15) Thanks", "17" => "(16) Inauguration Ode", "18" => "(17) In praise of house",
        "19" => "(18) Praise of other possessions (harp, dog, cup etc.)", "20" => "(19) Other poems to lay patron",
        "21" => "(20) Eulogy to woman patron", "22" => "(21) Elegy", "23" => "(22) Petition",
        "24" => "(23) Warning (of impending satire)", "25" => "(24) Apology", "26" => "(25) Thanks",
        "27" => "(26) Condolence", "28" => "(27) Poem to celebrate marriage",
        "29" => "(28) Other poems to woman patron", "30" => "(30) Eulogy to clerical patron",
        "31" => "(31) Elegy", "32" => "(32) Petition", "33" => "(33) Warning (of impending satire)",
        "34" => "(34) Apology", "35" => "(35) Thanks", "36" => "(37) In praise of house or church",
        "37" => "(38) Other poems to clerical patron", "38" => "(40) Poems addressed to another poet",
        "39" => "(41) Poem about another poet (elegy, satire etc.)", "40" => "(42) Bardic Contention",
        "41" => "(43) Personal Poetry (on family, friends etc.)", "42" => "(44) Political",
        "43" => "(45) Didactic", "44" => "(46) Love Poetry", "45" => "(47) Riddles, Acrostics",
        "46" => "(48) Poems from Saga or Romance cycle",
        "47" => "(49) On the decay of poetry / in defence of poetry", "48" => "(50) Epigram",
        "49" => "(51) Aisling", "50" => "(52) Dán Leath-aoire"
      }.freeze
      METRES = {
        "1" => "(1) Unidentifiable", "2" => "(2) Deibhidhe", "3" => "(3) Rann(aigheacht) Mhór",
        "4" => "(4) Rann(aigheacht) Bheag", "5" => "(5) Leathrann(aigheacht) Mhór",
        "7" => "(7) Dian Midsheng, Séadhna Mór", "8" => "(8) Dechnadh Mór", "9" => "(9) Dechnadh Mrechtfelesach",
        "11" => "(11) Droighneach", "12" => "(12) Rionnaird", "13" => "(13) Ollbhairde",
        "14" => "(14) Casbhairdne", "15" => "(15) Snéadhbhairdne", "16" => "(16) Crosántacht",
        "17" => "(17) Amhrán", "18" => "(18) Ochtfhoclach", "19" => "(19) Rannaigheacht ghairid",
        "20" => "(20) Trian Rannaigheachta", "21" => "(21) Ollchasbhairdne", "22" => "(22) Alliterative unrimed",
        "23" => "(23) Dian airseng (MViii 21)", "24" => "(24) Seadhna ghairid (MViii 108)",
        "25" => "(25) Mixture", "10" => "(10) Aoi fhreislighe", "6" => "(6) Séadnadh"
      }.freeze
      PERIODS = {
        "1" => "(21) 12th C and earlier", "2" => "(22) Mid 12th C", "3" => "(23) Late 12th C",
        "4" => "(31) Early 13th C", "5" => "(32) Mid 13th C", "6" => "(33) Late 13th C",
        "7" => "(41) Early 14th C", "8" => "(42) Mid 14th C", "9" => "(43) Late 14th C",
        "10" => "(51) Early 15th C", "11" => "(52) Mid 15th C", "12" => "(53) Late 15th C",
        "13" => "(61) Early 16th C", "14" => "(62) Mid 16th C", "15" => "(63) Late 16th C",
        "16" => "(71) Early 17th C", "17" => "(72) Mid 17th C", "18" => "(73) Late 17th C",
        "19" => "(81) Early 18th C"
      }.freeze
      AREAS = {
        "1" => "(1) Unknown", "2" => "(2) Ulster", "3" => "(3) Connacht", "4" => "(4) Leinster",
        "5" => "(5) Munster", "6" => "(6) Meath (ie midlands)", "7" => "(7) Scotland", "8" => "(8) Elsewhere"
      }.freeze
      # Areas that name no place: the form's Unknown and its "general
      # category of Elsewhere for poems addressed outside Ireland" (about).
      NO_PLACE_AREAS = %w[1 8].freeze
      # One period code = one third of a century: code 1 is the 12th
      # century's first third (the form's "12th C and earlier", so open
      # below), code 19 the 18th's.
      THIRDS = [[0, 33], [33, 66], [66, 100]].freeze
      STANZA = /\A(\d{1,3}[a-z]?)\.?\s+(\S.*)\z/
      # An edition's numbers in brackets ("[1] …", poem 173); digits only,
      # so a folio mark ("[22v]") is never a stanza.
      BRACKETED = /\A\[(\d{1,3})\]\s+(\S.*)\z/
      # A text block whose only words send the reader to an edition
      # ("See M. Hoyne, Poems on the Meic Dhiarmada …", poem 1708).
      POINTER = /\ASee\s/
      # Rows after the first line within which an unbroken unnumbered text
      # closes its preamble (the source, an attribution, the metre).
      PREAMBLE_REACH = 4
      WHOLE_BRACKET = /\A\[.*\]\z/
      BREAK = "\u2028"
      NO_TEXT = ["", "N"].freeze

      # The form's surname placeholders: "Identified by Christian name
      # only" (134 links in the held pages) names no family; "Saint
      # (identified by Christian name only)" (165) names a saint.
      NAME_ONLY = /identified by Christian name only/i
      SAINT = /\ASaint\b/

      # The poem's title. The catalogue heading is the first line
      # standardized without accents and carries the catalogue's marks
      # ("Togaibh eadrad is Eire $"; "$" is not explained on the about
      # page — 1,552 headings carry it, 44 of them on pages with no text);
      # the text block prints the first line in its edition's spelling
      # ("Tógaibh eadrad is Éire"), and that is the title. It is taken
      # when the text's first row is a first line: not wholly bracketed (a
      # manuscript), and sharing a word with the heading (not an edition
      # citation or a rubric, poems 2001, 1627). Otherwise the heading,
      # its "$" marks dropped. The heading stays whole as first_line.
      def self.title(heading, preamble)
        # Two pages open the row with the poem's own number ("1387 Mo
        # mhallacht ort").
        printed = Array(preamble).first.to_s.sub(/\A\d+\s+/, "")
        return printed if !printed.empty? && !printed.match?(WHOLE_BRACKET) &&
                          title_words(printed).intersect?(title_words(heading))

        heading.to_s.delete("$").gsub(/[[:space:]]+/, " ").strip
      end

      # The words' first three letters, folded: the heading's standard
      # spelling and the edition's differ ("Aonta deisi" / "Aonta deise",
      # "Bennacht … dhaingen" / "Beannacht … dhaingean").
      def self.title_words(text)
        text.unicode_normalize(:nfd).gsub(/\p{M}/, "").downcase.scan(/[a-z]{3,}/).to_set { |word| word[0, 3] }
      end

      # [not_before, not_after] for a period code, or nil.
      def self.period_years(code)
        return nil unless PERIODS.key?(code.to_s)

        index = Integer(code.to_s, 10) - 1
        base = (12 + (index / 3) - 1) * 100
        low, high = THIRDS[index % 3]
        [index.zero? ? nil : base + low, base + high]
      end

      # Poets or patrons from the standard Christian names and surnames.
      # The form's "Identified only by Surname" is no Christian name. One
      # surname serves every Christian name (two MacBruaideadha poets, two
      # O Raghallaigh patrons); no surname leaves the Christian names
      # alone, no Christian name the surnames. Two or more different
      # surnames beside Christian names are NOT paired — the lists are not
      # aligned upstream (poem 1424 lists Muiris, Fearfeasa beside Ó'n
      # Cháinte, FitzGerald, and Muiris mac Dáibhí Dhuibh is the
      # FitzGerald): nil.
      def self.compose_names(christian, surnames)
        christian = christian.grep_v(/\AIdentified only by/i)
        surnames = surnames.uniq
        if surnames.any? { |name| name.match?(NAME_ONLY) }
          saint = surnames.any? { |name| name.match?(SAINT) }
          surnames = surnames.grep_v(NAME_ONLY)
          return nil if saint && surnames.any?

          christian = christian.map { |name| "Saint #{name}" } if saint
        end
        return surnames if christian.empty?
        return christian if surnames.empty?
        return nil if surnames.size > 1

        christian.map { |name| "#{name} #{surnames.first}" }
      end

      Entry = Data.define(:text, :query)
      # The text block read: preamble rows, stanzas ([number, lines,
      # printed number or nil]) or nil for a record, how the stanzas were
      # divided, and a record's note.
      Text = Data.define(:preamble, :stanzas, :division, :note)
      private_constant :Entry, :Text

      def parse(html, urn:, language:, canonical_path:)
        doc = Nokogiri::HTML(html)
        heading = clean(doc.at_css("h1")&.text)
        match = heading.match(/\APoem (\d+):\s*(.*)\z/) or
          raise Nabu::ParseError, "#{canonical_path}: no \"Poem N:\" heading"
        fields = fields(doc)
        text = text(doc, canonical_path)
        metadata = metadata(match, fields, text)
        document = Nabu::Document.new(urn: urn, language: language, title: self.class.title(match[2], text.preamble),
                                      canonical_path: canonical_path, metadata: metadata)
        add_passages(document, text.stanzas || [], language)
        document
      end

      private

      # dt label → its entries (each <br>-separated value: text + the
      # link's query, when it is a link).
      def fields(doc)
        doc.css("dl dt").to_h do |dt|
          dd = dt.next_element
          [clean(dt.text), dd&.name == "dd" ? entries(dd) : []]
        end
      end

      def entries(field)
        field.inner_html.split(%r{<br\s*/?>}i).filter_map do |chunk|
          fragment = Nokogiri::HTML.fragment(chunk)
          text = clean(fragment.text)
          next if text.empty?

          link = fragment.at_css("a[href]")
          query = link && URI.decode_www_form(link["href"].split("?", 2)[1].to_s).to_h
          Entry.new(text: text, query: query)
        end
      end

      # The text block: numbered stanzas, else bracketed numbers, else the
      # blank-paragraph blocks of an unnumbered text; stanzas nil when the
      # page holds no text ("N", or a pointer to an edition).
      def text(doc, canonical_path)
        block = doc.at_css("div.poemtext") or raise Nabu::ParseError, "#{canonical_path}: no div.poemtext"
        paragraphs = block.css("p").map { |para| rows_of(para).reject(&:empty?) }
        rows = paragraphs.flatten
        return record(block, canonical_path) if rows.empty?

        numbered(rows, STANZA, "numbered") || numbered(rows, BRACKETED, "bracketed") ||
          unnumbered(blocks(paragraphs))
      end

      def record(block, canonical_path)
        rest = clean(block.text.sub(/\A\s*Poem text/, ""))
        return Text.new(preamble: [], stanzas: nil, division: nil, note: nil) if NO_TEXT.include?(rest)
        return Text.new(preamble: [], stanzas: nil, division: nil, note: rest) if rest.match?(POINTER)

        raise Nabu::ParseError, "#{canonical_path}: text outside paragraphs (#{rest[0, 40].inspect})"
      end

      def rows_of(para)
        para.css("br").each { |br| br.replace(Nokogiri::XML::Text.new(BREAK, para.document)) }
        para.text.split(BREAK).map { |row| clean(row) }
      end

      # Stanzas opened by +pattern+, or nil when no row opens one.
      def numbered(rows, pattern, division)
        preamble = []
        stanzas = []
        rows.each do |row|
          if (found = pattern.match(row))
            printed = division == "bracketed" ? "[#{found[1]}]" : found[1]
            stanzas << [found[1], [found[2]], printed]
          elsif stanzas.empty?
            preamble << row
          else
            stanzas.last[1] << row
          end
        end
        stanzas.empty? ? nil : Text.new(preamble: preamble, stanzas: stanzas, division: division, note: nil)
      end

      # The rows grouped by the empty paragraphs between them.
      def blocks(paragraphs)
        paragraphs.slice_when { |before, after| before.empty? || after.empty? }
                  .map(&:flatten).reject(&:empty?)
      end

      # An unnumbered text (a lone quatrain, a continuous edition, a
      # damaged transcript): the preamble is the first block when it holds
      # several rows, else the run of single-row blocks that opens the page;
      # every later block is a passage numbered in sequence. One unbroken
      # block closes its preamble at its last bracketed row near the top.
      def unnumbered(blocks)
        if blocks.size == 1
          rows = blocks.first
          last = (1..PREAMBLE_REACH).select { |index| rows[index]&.match?(WHOLE_BRACKET) }.max || 0
          preamble = rows.first(last + 1)
          blocks = [rows.drop(last + 1)].reject(&:empty?)
        else
          lead = blocks.first.size > 1 ? 1 : blocks.take_while { |block| block.size == 1 }.size
          lead = [lead, blocks.size - 1].min
          preamble = blocks.first(lead).flatten
          blocks = blocks.drop(lead)
        end
        stanzas = blocks.each_with_index.map { |lines, index| [(index + 1).to_s, lines, nil] }
        Text.new(preamble: preamble, stanzas: stanzas, division: "unnumbered", note: nil)
      end

      def add_passages(document, stanzas, language)
        seen = Hash.new(0)
        stanzas.each_with_index do |(number, lines, printed), sequence|
          occurrence = (seen[number] += 1)
          tail = occurrence > 1 ? "#{number}##{occurrence}" : number
          annotations = { "stanza" => printed, "lines" => lines.size }.compact
          document << Nabu::Passage.new(urn: "#{document.urn}:#{tail}", language: language,
                                        text: Nabu::Normalize.nfc(lines.join(" / ")), sequence: sequence,
                                        annotations: annotations)
        end
      end

      def metadata(heading, fields, text)
        periods = coded(fields["Period"], "period_min", PERIODS)
        {
          "poem" => heading[1],
          "first_line" => present(heading[2]),
          "length" => single(fields["Length"]),
          "certainty" => certainty(fields),
          "period" => list(periods.map { |_code, label, _entered| label }),
          "date" => date(fields, periods),
          "areas" => texts(fields["Areas"]),
          "place" => places(fields["Areas"]),
          "class" => labels(fields["Classes"], "classes", CLASSES)&.join("; "),
          "classes" => texts(fields["Classes"]),
          "metre" => labels(fields["Meter var"], "metervar", METRES),
          "metre_strict" => single(fields["Meter strict"]),
          "poet" => names(fields, "Poet"),
          "poet_as_entered" => as_entered(fields, "Poet"),
          "poet_unpaired" => unpaired_names(fields, "Poet"),
          "patron" => names(fields, "Patron"),
          "patron_as_entered" => as_entered(fields, "Patron"),
          "patron_unpaired" => unpaired_names(fields, "Patron"),
          "manuscripts" => texts(fields["Manuscripts"]),
          "prints" => texts(fields["Prints"]),
          "tracts" => single(fields["Tracts"]),
          "motifs" => texts(fields["Motifs"]),
          "apologues" => texts(fields["Apologue subclasses"]),
          "comment" => single(fields["Comment"]),
          "text_preamble" => list(text.preamble),
          "text_division" => text.division == "numbered" ? nil : text.division,
          "text_note" => text.note,
          "text_layer" => text.stanzas.nil? ? "none" : nil
        }.compact
      end

      # [[code, label, entered]] for a coded field; a code the form does
      # not list keeps the value as entered.
      def coded(entries, key, table)
        Array(entries).filter_map do |entry|
          code = entry.query&.fetch(key, nil)
          next if code.nil?

          [code, table.fetch(code, entry.text), entry.text]
        end
      end

      def labels(entries, key, table) = list(coded(entries, key, table).map { |_code, label, _entered| label })

      def date(fields, periods)
        spans = periods.filter_map { |code, _label, _entered| self.class.period_years(code) }
        return nil if spans.empty?

        lows = spans.map(&:first)
        raw = periods.map(&:last).join("; ")
        certainty = certainty(fields)
        raw = "#{raw} (certainty #{certainty})" if certainty
        { "not_before" => lows.include?(nil) ? nil : lows.min, "not_after" => spans.map(&:last).max,
          "class" => "composition", "raw" => raw }.compact
      end

      def certainty(fields)
        value = single(fields["Certainty"])
        value unless value.nil? || value == "None"
      end

      def places(entries)
        names = Array(entries).filter_map do |entry|
          code = entry.query&.fetch("areas", nil)
          next if code.nil? || NO_PLACE_AREAS.include?(code) || !AREAS.key?(code)

          AREAS.fetch(code).sub(/\A\(\d+\)\s*/, "")
        end
        list(names.uniq)
      end

      def names(fields, role) = list(self.class.compose_names(*standard_names(fields, role)))

      # The standard lists, kept apart when compose_names cannot pair them.
      def unpaired_names(fields, role)
        christian, surnames = standard_names(fields, role)
        return nil unless self.class.compose_names(christian, surnames).nil?

        { "christian" => christian, "surname" => surnames.uniq }
      end

      def standard_names(fields, role)
        [standard(fields["#{role} Christian names"], "christian_name"),
         standard(fields["#{role} Surnames"], "surname")]
      end

      # The standard form the link searches by: the first of a variant
      # list ("Pilib, Pilpín, Philip", "Mág Uidhir / MágUidhir",
      # "Maoilsheachlainn/Maoileachlainn").
      def standard(entries, key)
        Array(entries).filter_map do |entry|
          value = entry.query&.fetch(key, nil).to_s.split(%r{[,/]}).first.to_s.strip
          value.empty? ? nil : value
        end
      end

      def as_entered(fields, role)
        entered = { "christian" => texts(fields["#{role} Christian names"]),
                    "surname" => texts(fields["#{role} Surnames"]) }.compact
        entered.empty? ? nil : entered
      end

      def texts(entries) = list(Array(entries).map(&:text))

      def single(entries)
        values = Array(entries).map(&:text)
        values.empty? ? nil : values.join("; ")
      end

      def list(values) = values.nil? || values.empty? ? nil : values

      def present(text) = text.nil? || text.empty? ? nil : text

      def clean(text) = text.to_s.gsub(/[[:space:]]+/, " ").strip
    end
  end
end
