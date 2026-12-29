# frozen_string_literal: true

require "json"
require "nokogiri"

require_relative "../normalize"
require_relative "../sefaria_links"

module Nabu
  module Adapters
    # The safran-json parser family: the dictionary files Igor Mendel Itkin
    # prepares for the Safran desktop library and deposits on Zenodo (Levy's
    # two dictionaries, Krauss's loanword dictionary). One file per work:
    #
    #   {"title": …, "entries": [{"heads": [...], "html": "…", "text": "…"}]}
    #
    # +heads+ are upstream's unpointed lookup forms (every spelling variant
    # its own head); +html+ is the article as printed — one
    # <div class="dl"> per paragraph, the pointed headword in the first
    # <b>, abbreviations as <abbr class="gab" data-t="expansion">,
    # references to Bible, Mishnah, Talmud, Targum and Midrash as
    # <a class="dsrc" data-sref="Sefaria-style ref">, Krauss's pointers to
    # another headword as <a class="dref" data-q="headword">, the
    # supplements ("Nachtrag (Fleischer), S. 12ᵇ:") as their own paragraphs
    # at the end. +text+ is the same flattened and is not read.
    #
    # == What the parser mints, per entry
    #
    # - entry_id: the entry's ordinal in the file, zero-padded ("00008") —
    #   upstream carries no id; a Zenodo version is immutable, so the ordinal
    #   is stable for the pinned version (a new version is a re-pin).
    # - key_raw: the first bold run verbatim ("אָב", "אֶדְרְעָא, אֶדְרַע",
    #   "*אבטא"); headword: its first form, Krauss's "*" (an unattested
    #   form) and "?" marks dropped; folded as the entry's language.
    # - body: one line per paragraph, abbreviations as printed (their
    #   expansions are not copied in), the supplements as their own lines.
    # - citations: every distinct data-sref, entry order. A Tanakh ref
    #   ("Isaiah 63:16") cites the held Masoretic text (oshb) by verse, as
    #   the Sefaria lexicons do; every other ref (Bavli "Zevachim 94a",
    #   "Jerusalem Talmud Sanhedrin 3:9:21", "Onkelos Genesis 43:29",
    #   Midrash, Tosefta, Yalkut) is kept as upstream resolved it, with no
    #   work key — those texts are held per version on the sefaria shelves.
    #   Unlinked loci in the print ("Das. 4, 5") stay text only: nothing is
    #   guessed.
    # - senses: the numbered senses "1)", "2)" … when the entry has at
    #   least two in sequence (a lone "1)" or a numeral out of sequence is
    #   text); a citation records the sense it stands in.
    # - gloss: the first sense's opening words, else the opening words after
    #   the headword with the grammar labels, abbreviations and bracketed
    #   etymologies set aside, cut at the first full stop.
    # - crossrefs: Levy's "s. …" pointers — the bare see-entries ("s.
    #   אָכְלוּשָׁא.") and those inside an article ("… angewandt, s. גֵּר.")
    #   — and Krauss's dref links, kind "see", resolved by folded headword
    #   in the shelf.
    # - annotations: "homograph" (the numeral after the headword: "II"),
    #   "heads" (upstream's spellings when there are several), "language" +
    #   "labels" on a +chaldaic_labels+ shelf (below), "etymon" (the Greek
    #   of a Krauss lead).
    #
    # == Language per entry (+chaldaic_labels+)
    #
    # Levy's Neuhebräisches und chaldäisches Wörterbuch marks its Aramaic
    # entries "ch." (chaldäisch; "chald." in places, "b. ch." for the
    # Aramaic of the Bible) after the headword and its variant spellings,
    # before the first bracket, sense numeral or reference. Such an entry is
    # arc; the label rides "labels" verbatim. A "ch." after a see-pointer
    # ("s. דדי ch.") names the target, not the entry, and does not count.
    #
    # Text law: an arc entry's display text stays byte-verbatim (the hbo/arc
    # exemption — pointing NFC would reorder); every other entry is NFC;
    # search keys, crossref targets and citation refs are NFC always.
    class SafranDictionaryParser
      GLOSS_MAX = 160
      SENSE_GLOSS_MAX = 80
      LRM = /[‎‏]/
      SENSE = /(?<![\p{L}\p{N})])(\d{1,2})\)/
      HOMOGRAPH = /\A\s*([IVX]+)\b\.?/
      # A label region ends at the first bracket, sense numeral, semicolon or
      # sentence start.
      REGION_END = /\(|\b1\)|;|\.\s+[A-ZÄÖÜ]/
      CHALDAIC = /(?:\A|\s)(b\.\s+ch\.|ch\.|chald\.)(?=[\s,]|\z)/
      SEE_POINTER = /(?:\A|\s)s\.\s/
      SEE_ENTRY = /\A(?:[IVX]+\.?\s+)?(?:crmp\.,?\s+)?s\.\s+(?<target>\p{Hebrew}+)(?:\s+(?<hom>[IVX]+))?\s*\.?\z/
      # A see-pointer anywhere in an article: "s." then one Hebrew word and
      # an optional homograph numeral.
      INNER_SEE = /(?<![\p{L}\p{M}])s\.\s+(\p{Hebrew}+)(?:\s+([IVX]+)\b)?/
      # Leading tokens of a lead that are not its meaning.
      LEAD_NOISE = /\A(?:[\s,;:.=]+|[IVX]+\b\.?|\p{Hebrew}+|oder\b|und\b|N\.\s?pr\.|[A-D]\)|1[,)]|
                    \p{L}{1,6}\.(?=\s|,|\z))+/x
      # A gloss ends at a semicolon, a dash, a "see" pointer or a full stop
      # after a word of four letters or more.
      GLOSS_END = /;|\s—\s|,?\s+s\.(?=\s|\z)|(?:(?<=[\p{L}\p{M}]{4})|(?<=\)))\.(?=\s|\z)/
      GREEK = /(?:\p{Greek}\p{M}*){2,}[\p{Greek}\p{M}’'ʼ]*(?:\s+\p{Greek}[\p{Greek}\p{M}’'ʼ]*)*/

      # A Tanakh ref's address: chapter:verse (a range anchors at its start)
      # or a bare chapter.
      VERSE = /\A(\d+):(\d+)(?:-[\d:]+)?\z/
      CHAPTER = /\A(\d+)(?:-\d+)?\z/

      # An italic run that is Greek through and through (an etymon, not
      # Krauss's transliteration, which borrows a Greek letter or two).
      GREEK_ONLY = /\A[\p{Greek}\p{M}\s’'ʼ.,]+\z/

      # One citation link and where it stands in the body.
      Link = Struct.new(:ref, :offset)
      private_constant :Link

      # +language+: the shelf language; +chaldaic_labels+: read Levy's "ch."
      # entry labels (above); +etymon+: record the Greek of the lead (a
      # loanword dictionary's donor word); +label+: the parse-error prefix.
      def initialize(language:, label:, chaldaic_labels: false, etymon: false)
        @language = language
        @label = label
        @chaldaic_labels = chaldaic_labels
        @etymon = etymon
      end

      # The entries of one file's JSON text, file order.
      def entries(json)
        data = JSON.parse(json)
        list = data.is_a?(Hash) ? data["entries"] : nil
        raise Nabu::ParseError, "#{@label}: no entries list" unless list.is_a?(Array)

        list.each_with_index.map { |record, index| entry(record, index + 1) }
      rescue JSON::ParserError => e
        raise Nabu::ParseError, "#{@label}: #{e.message}"
      end

      def entry(record, ordinal)
        heads = Array(record["heads"]).map { |head| Normalize.nfc(head.to_s.strip) }.reject(&:empty?)
        html = record["html"].to_s
        id = format("%05d", ordinal)
        raise Nabu::ParseError, "#{@label}: entry #{id} has no head or no article" if heads.empty? || html.empty?

        paragraphs = paragraphs(html)
        lead = paragraphs.first
        bold = lead.at_css("b")
        key_raw = bold ? clean(bold.text) : heads.first
        key_raw = heads.first if key_raw.empty?
        after = after_bold(lead)
        label = (@chaldaic_labels && chaldaic_label(after)) || nil
        language = label ? "arc" : @language
        headword = headword(key_raw, heads, language)

        body, links = body_and_links(paragraphs)
        senses = senses(paragraphs, body)
        build(id: id, key_raw: key_raw, headword: headword, heads: heads, language: language, label: label,
              lead: lead, after: after, body: body, links: links, senses: senses)
      end

      private

      def build(id:, key_raw:, headword:, heads:, language:, label:, lead:, after:, body:, links:, senses:)
        Nabu::DictionaryEntry.new(
          entry_id: id, key_raw: display(key_raw, language), language: language,
          headword: display(headword, language),
          headword_folded: fold(headword, language) || fold(heads.first, language) ||
                           raise(Nabu::ParseError, "#{@label}: entry #{id} folds empty"),
          gloss: gloss(senses, lead, language),
          body: display(body, language),
          citations: citations(links, senses),
          crossrefs: (dref_crossrefs(lead, language) + see_crossrefs(after, language) +
                      inner_see_crossrefs(body, language)).uniq(&:target_folded),
          senses: senses.map(&:first),
          annotations: annotations(language, label, after, heads, lead)
        )
      end

      def paragraphs(html)
        fragment = Nokogiri::HTML::DocumentFragment.parse(html)
        divs = fragment.css("div.dl").to_a
        divs.empty? ? [fragment] : divs
      end

      def supplement?(paragraph)
        bold = paragraph.at_css("b")
        bold ? clean(bold.text).start_with?("Nachtrag") : false
      end

      # --- body and links ---------------------------------------------------

      def body_and_links(paragraphs)
        lines = []
        links = []
        base = 0
        paragraphs.each do |paragraph|
          buffer = +""
          local = []
          walk(paragraph, buffer) { |ref, offset| local << [ref, offset] }
          line = buffer.strip
          next if line.empty?

          local.each { |ref, offset| links << Link.new(ref, base + [offset, line.length].min) }
          lines << line
          base += line.length + 1
        end
        [lines.join("\n"), links]
      end

      # Appends the paragraph's text to +buffer+, whitespace collapsed (a
      # paragraph never starts with a space, so a local offset is a line
      # offset); yields each data-sref with the offset its link starts at.
      def walk(node, buffer, &block)
        node.children.each do |child|
          if child.text?
            append(buffer, child.text)
          elsif child.element?
            if child.name == "a" && child["data-sref"]
              ref = Normalize.nfc(child["data-sref"].to_s.strip)
              yield ref, buffer.length unless ref.empty?
            end
            walk(child, buffer, &block)
          end
        end
      end

      def append(buffer, text)
        text = text.gsub(LRM, "").gsub(/\s+/, " ")
        text = text.lstrip if buffer.empty? || buffer.end_with?(" ")
        buffer << text
      end

      # --- senses -----------------------------------------------------------

      # [[DictionarySense, offset in body], …] — only when two or more
      # numerals run in sequence outside the supplements.
      def senses(paragraphs, body)
        stop = supplement_start(paragraphs, body)
        found = []
        expected = 1
        body.to_enum(:scan, SENSE).each do
          match = Regexp.last_match
          break if match.begin(0) >= stop
          next unless match[1].to_i == expected

          found << [match, expected]
          expected += 1
        end
        return [] if found.size < 2

        found.map do |match, number|
          text = body[match.end(0)..].to_s.split("\n").first.to_s
          gloss = meaning(text, SENSE_GLOSS_MAX)
          [Nabu::DictionarySense.new(label: number.to_s, path: number.to_s, level: 1,
                                     gloss: gloss && Normalize.nfc(gloss)), match.begin(0)]
        end
      end

      # The body offset where the supplements begin (they number nothing).
      def supplement_start(paragraphs, body)
        index = paragraphs.index { |paragraph| supplement?(paragraph) }
        return body.length if index.nil? || index.zero?

        body.split("\n").first(index).sum { |line| line.length + 1 }
      end

      # --- citations --------------------------------------------------------

      def citations(links, senses)
        seen = {}
        links.filter_map do |link|
          next if seen[link.ref]

          seen[link.ref] = true
          sense = senses.rindex { |(_, offset)| offset <= link.offset }
          tanakh_citation(link.ref, sense) ||
            Nabu::DictionaryCitation.new(urn_raw: link.ref, cts_work: nil, citation: nil, label: link.ref,
                                         sense: sense)
        end
      end

      def tanakh_citation(ref, sense)
        match = ref.match(/\A(.+?)\s+(\d[\d:-]*)\z/)
        book, address = match ? [match[1], match[2]] : [ref, nil]
        work = SefariaLinks::TANAKH_DOCUMENTS[book] or return nil
        citation = if (verse = address.to_s.match(VERSE))
                     "#{verse[1].to_i}.#{verse[2].to_i}"
                   elsif !address.to_s.match?(CHAPTER)
                     return nil
                   end
        Nabu::DictionaryCitation.new(urn_raw: ref, cts_work: work, citation: citation, label: ref, sense: sense)
      end

      # --- crossrefs --------------------------------------------------------

      def see_crossrefs(after, language)
        match = after.match(SEE_ENTRY) or return []
        target = match[:target]
        folded = fold(target, language) or return []
        label = ["s.", target, match[:hom]].compact.join(" ")
        [Nabu::DictionaryCrossref.new(kind: "see", label: Normalize.nfc(label), target: Normalize.nfc(target),
                                      target_folded: folded)]
      end

      # Every "s. <Hebrew word>" pointer inside the article (Levy's "…
      # angewandt, s. גֵּר.", "…, 23ᵃ, s. דדי ch."), in body order. "s." before a
      # number or a German word ("s. 16", "s. d. W.") points at nothing.
      def inner_see_crossrefs(body, language)
        body.scan(INNER_SEE).filter_map do |target, hom|
          folded = fold(target, language) or next
          label = ["s.", target, hom].compact.join(" ")
          Nabu::DictionaryCrossref.new(kind: "see", label: Normalize.nfc(label), target: Normalize.nfc(target),
                                       target_folded: folded)
        end
      end

      def dref_crossrefs(lead, language)
        seen = {}
        lead.css("a[data-q]").filter_map do |link|
          target = Normalize.nfc(link["data-q"].to_s.strip)
          next if target.empty? || seen[target]

          seen[target] = true
          folded = fold(target, language) or next
          Nabu::DictionaryCrossref.new(kind: "see", label: Normalize.nfc("s. #{clean(link.text)}"), target: target,
                                       target_folded: folded)
        end
      end

      # --- language, gloss, annotations --------------------------------------

      # The lead paragraph's text after the first bold run, up to its first
      # reference link (plain text, abbreviations as printed).
      def after_bold(lead)
        buffer = +""
        started = lead.at_css("b").nil?
        collect = lambda do |node|
          node.children.each do |child|
            return :stop if child.element? && child.name == "a" && child["data-sref"]

            if child.element? && child.name == "b" && !started
              started = true
              next
            end
            if child.text?
              append(buffer, child.text) if started
            elsif child.element? && collect.call(child) == :stop
              return :stop
            end
          end
          nil
        end
        collect.call(lead)
        clean(buffer)
      end

      def chaldaic_label(after)
        region = after.split(REGION_END).first.to_s
        return nil if region.match?(/\A(?:crmp\.,?\s+)?s\.\s/)

        hit = region.match(CHALDAIC) or return nil
        return nil if region[0, hit.begin(0) + 1].match?(SEE_POINTER)

        hit[1].gsub(/\s+/, " ")
      end

      def headword(key_raw, heads, language)
        first = key_raw.split(/,\s*/).first.to_s.delete_prefix("*").delete_suffix("?").strip
        first.empty? || fold(first, language).nil? ? heads.first : first
      end

      # The first sense's gloss, else the lead's meaning, else — an entry
      # that is all labels and pointers ("s. אָכְלוּשָׁא.") — its words after
      # the headword as printed, capped.
      def gloss(senses, lead, language)
        text = senses.first&.first&.gloss || lead_gloss(lead) || capped(after_bold(lead), GLOSS_MAX)
        text.nil? || text.empty? ? nil : display(text, language)
      end

      # The lead with abbreviations, Latin-script italics (transliterations)
      # and brackets set aside, its leading labels stripped, cut at the first
      # full stop.
      def lead_gloss(lead)
        text = meaning_text(lead)
        text = text.gsub(/\([^()]*\)/, " ") while text.match?(/\([^()]*\)/)
        text = text.gsub(/\s+/, " ")
        text = text.sub(/\A.*?\b1\)\s*/, "") if text.match?(/\b1\)/)
        meaning(text, GLOSS_MAX)
      end

      # +text+ without its leading labels, cut; nil when no word of two
      # letters is left.
      def meaning(text, max)
        found = cut(text.sub(LEAD_NOISE, ""), max)
        found&.match?(/\p{L}{2}/) ? found : nil
      end

      def capped(text, max)
        text = text.to_s.strip
        text = "#{text[0, max].sub(/\s+\S*\z/, '')}…" if text.length > max
        text.empty? ? nil : text
      end

      def meaning_text(lead)
        buffer = +""
        started = lead.at_css("b").nil?
        collect = lambda do |node|
          node.children.each do |child|
            return :stop if child.element? && child.name == "a" && child["data-sref"]

            if child.text?
              append(buffer, child.text) if started
            elsif child.element?
              case child.name
              when "b" then started = true
              when "abbr" then next
              when "i" then append(buffer, child.text) if started && child.text.match?(GREEK_ONLY)
              else return :stop if collect.call(child) == :stop
              end
            end
          end
          nil
        end
        collect.call(lead)
        buffer
      end

      def cut(text, max)
        text = text.to_s.strip
        stop = text.index(GLOSS_END)
        text = text[0, stop] if stop
        text = text.strip.sub(/[\s,;:—-]+\z/, "")
        text = "#{text[0, max].sub(/\s+\S*\z/, '')}…" if text.length > max
        text.empty? ? nil : text
      end

      def annotations(language, label, after, heads, lead)
        notes = {}
        notes["language"] = language unless language == @language
        notes["labels"] = [label] if label
        homograph = after.match(HOMOGRAPH)
        notes["homograph"] = homograph[1] if homograph
        notes["heads"] = heads if heads.size > 1
        etymon = @etymon && etymon(lead)
        notes["etymon"] = etymon if etymon
        notes
      end

      # The first Greek run of the lead before its first sense numeral.
      def etymon(lead)
        text = after_bold(lead).split(/\b1\)/).first.to_s
        match = text.match(GREEK) or return nil
        Normalize.nfc(match[0].strip)
      end

      def display(text, language)
        Normalize.nfc_exempt?(language) ? text : Normalize.nfc(text)
      end

      def fold(text, language)
        return nil if text.nil?

        folded = Normalize.search_form(text.delete_prefix("*").delete_suffix("?"), language: language).strip
        folded.empty? ? nil : folded
      end

      def clean(text)
        text.to_s.gsub(LRM, "").gsub(/\s+/, " ").strip
      end
    end
  end
end
