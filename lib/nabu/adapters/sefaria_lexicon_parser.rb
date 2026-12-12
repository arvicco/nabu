# frozen_string_literal: true

require "nokogiri"

require_relative "../bson_reader"
require_relative "../normalize"
require_relative "../sefaria_links"

module Nabu
  module Adapters
    # The sefaria-lexicon parser family: Sefaria's lexicon entries — the
    # documents of the `lexicon_entry` collection of Sefaria's public MongoDB
    # dump, one BSON document per entry — into Nabu::DictionaryEntry values.
    # Shared by the BDB, BDB Aramaic, Jastrow, Klein and Sefer HaShorashim
    # shelves (one source each, Adapters::SefariaLexicon).
    #
    # == The entry document (censused 2026-12-13 over the 2026-12-12 dump)
    #
    #   headword        the display headword, NFC upstream; homographs carry
    #                   a roman numeral ("אַבָּא I") or BDB's separate ordinal
    #   rid             upstream's stable record id (BDB00201, A00017, B00612)
    #                   — unique per lexicon in every lexicon read: the
    #                   entry id
    #   content.senses  a tree: each sense has a "definition" (HTML) and/or
    #                   nested "senses", with labels num/number, pre_num,
    #                   form (BDB's stems), grammar, language_code (Klein's
    #                   period), plural_form, morphology, note(s), alternative
    #   content.morphology, notes, derivatives, alt_headwords, plural_form,
    #   language_code, ordinal, strong_numbers, GK, TWOT — entry-level fields
    #   by lexicon (rendered when present)
    #
    # == What the parser mints
    #
    # body: a head line (headword, ordinal, alternative headwords, plural,
    # morphology, language label), then one line per sense in tree order
    # (labels prefixed), then the notes/derivatives lines and the
    # concordance numbers; HTML is reduced to its text. gloss: the first
    # sense's text, capped.
    #
    # Links: every <a data-ref> is a Sefaria ref. A ref into the dictionary
    # itself or a sibling lexicon ("Jastrow, אָב II 1", "BDB, אבה") is a
    # DictionaryCrossref resolved by folded headword (to_dictionary names a
    # sibling shelf). A Tanakh ref ("Micah 7:1") is a DictionaryCitation
    # onto the held Masoretic witness (oshb — the SefariaLinks
    # TANAKH_DOCUMENTS map, document-urn work + chapter.verse citation,
    # resolved at query time; a range anchors at its start, a chapter ref
    # at document grain). Every other ref (Talmud, Mishnah, Targum, Midrash
    # …) is kept as a citation row with no work key: its text and ref stay
    # visible, an honest miss — those texts are held per VERSION on the
    # sefaria shelves, and choosing one version at parse time would freeze
    # a guess. BDB's Strong numbers become crossrefs onto the OSHB Strong's
    # shelf (hebrew-lexicon), whose ids are the same numbers.
    #
    # Text law: an entry's display text is NFC unless its language is on
    # Normalize::NFC_EXEMPT_LANGUAGES (hbo/arc), where it is kept
    # byte-verbatim (DictionaryEntry validates exactly that); search keys,
    # crossref targets and citation labels are NFC always.
    class SefariaLexiconParser
      # A cap for the gloss line (a render convenience, not a census).
      GLOSS_MAX = 160
      # A trailing homograph numeral on a headword, dropped for the fold.
      HOMOGRAPH = /\s+[IVX]+\.?\z/
      # The trailing sense segment of a dictionary ref ("…, אָב II 1").
      REF_SEGMENT = /\s+\d+\z/
      # chapter:verse, optionally a range ("12:20", "5:17-18", "1:1-2:3").
      VERSE = /\A(\d+):(\d+)(?:-[\d:]+)?\z/
      CHAPTER = /\A(\d+)(?:-\d+)?\z/

      # Sense label keys, rendered in this order before the definition.
      SENSE_LABELS = %w[pre_num num number form grammar language_code morphology plural_form alternative].freeze
      # Sense keys whose text follows the definition on the same line.
      SENSE_TAILS = %w[note notes].freeze

      # +lexicon+: Sefaria's lexicon name ("BDB Dictionary"); +language+:
      # the shelf language; +dictionaries+: Sefaria index title → shelf slug
      # for the crossref targets ({ "BDB" => "bdb-full", … }); +own_slug+:
      # this shelf's slug (its crossrefs carry no to_dictionary);
      # +entry_language+: a callable doc → language for shelves whose
      # entries differ (Jastrow), nil for single-language shelves;
      # +italic_gloss+: take the gloss from the first italic run (Jastrow
      # prints its English meanings in italics after the references) rather
      # than the first sense's whole text.
      def initialize(lexicon:, language:, dictionaries:, own_slug:, entry_language: nil, italic_gloss: false)
        @lexicon = lexicon
        @italic_gloss = italic_gloss
        @language = language
        @dictionaries = dictionaries
        @own_slug = own_slug
        @entry_language = entry_language
        @dictionary_titles = dictionaries.keys.sort_by { |title| -title.length }
      end

      # Entries for this lexicon from a lexicon_entry.bson stream, file
      # order; documents of any other lexicon are skipped (the fetch keeps
      # only this lexicon's; the rule holds for any tree). Returns
      # [entries, skipped_count].
      def entries(io)
        skipped = 0
        entries = []
        BsonReader.each_document(io) do |document|
          if document["parent_lexicon"] == @lexicon
            entries << entry(document)
          else
            skipped += 1
          end
        end
        [entries, skipped]
      rescue BsonReader::MalformedError => e
        raise Nabu::ParseError, "sefaria-lexicon: #{@lexicon}: #{e.message}"
      end

      def entry(document)
        rid = document["rid"].to_s
        headword = document["headword"].to_s
        raise Nabu::ParseError, "sefaria-lexicon: #{@lexicon}: entry without rid (#{headword})" if rid.empty?
        raise Nabu::ParseError, "sefaria-lexicon: #{@lexicon}: #{rid} has no headword" if headword.strip.empty?

        language = @entry_language&.call(document) || @language
        lines = body_lines(document)
        links = fragments(document).flat_map { |fragment| fragment.css("a[data-ref]").to_a }
        Nabu::DictionaryEntry.new(
          entry_id: rid, key_raw: headword, language: language,
          headword: display(headword, language),
          headword_folded: fold(headword, language),
          gloss: gloss(document, language),
          body: display(lines.join("\n"), language),
          citations: citations(links),
          crossrefs: crossrefs(links, language) + strong_crossrefs(document),
          annotations: annotations(document, language)
        )
      end

      private

      # --- body -----------------------------------------------------------------

      def body_lines(document)
        content = document["content"].is_a?(Hash) ? document["content"] : {}
        lines = [head_line(document, content)]
        sense_lines(content["senses"], lines)
        # Klein's etymology ("[Akka. …]") and derivatives ("Derivatives: …")
        # carry their own framing upstream — rendered as printed.
        lines << html_text(document["notes"])
        lines << html_text(document["derivatives"])
        lines << concordance_line(document)
        lines.compact.reject(&:empty?)
      end

      def head_line(document, content)
        parts = [document["ordinal"], document["headword"]]
        alternatives = Array(document["alt_headwords"]).map { |word| html_text(word.is_a?(Hash) ? word["word"] : word) }
        parts << "(#{alternatives.join(', ')})" unless alternatives.reject(&:empty?).empty?
        plurals = Array(document["plural_form"]).map { |form| html_text(form) }.reject(&:empty?)
        parts << labeled("pl.", plurals.join(", "))
        parts << html_text(content["morphology"])
        parts << html_text(document["language_code"])
        parts << html_text(document["language_reference"])
        collapse(parts.compact.map(&:to_s).reject(&:empty?).join(" "))
      end

      def sense_lines(senses, lines)
        Array(senses).each do |sense|
          next unless sense.is_a?(Hash)

          labels = SENSE_LABELS.filter_map { |key| html_text(sense[key]).then { |text| text.empty? ? nil : text } }
          text = [*labels, html_text(sense["definition"]),
                  *SENSE_TAILS.map { |key| html_text(sense[key]) }].reject(&:empty?)
          lines << collapse(text.join(" ")) unless text.empty?
          sense_lines(sense["senses"], lines)
        end
      end

      def concordance_line(document)
        parts = { "Strong" => document["strong_numbers"], "GK" => document["GK"], "TWOT" => document["TWOT"] }
                .filter_map do |label, values|
                  list = Array(values).map(&:to_s).reject(&:empty?)
                  "#{label} #{list.join(', ')}" unless list.empty?
                end
        parts.empty? ? nil : parts.join(" · ")
      end

      def labeled(label, text)
        text.to_s.empty? ? nil : "#{label} #{text}"
      end

      def gloss(document, language)
        italic = @italic_gloss && first_italic(document.dig("content", "senses"))
        first = italic || first_definition(document.dig("content", "senses"))
        return nil if first.nil?

        text = html_text(first).sub(/\A[\s.,;:—-]+/, "")
        return nil if text.empty?

        text = "#{text[0, GLOSS_MAX].sub(/\s+\S*\z/, '')}…" if text.length > GLOSS_MAX
        display(text, language)
      end

      # The first <i> run with a letter in it, tree order, as HTML-free text.
      def first_italic(senses)
        Array(senses).each do |sense|
          next unless sense.is_a?(Hash)

          if sense["definition"].is_a?(String) && sense["definition"].include?("<i>")
            run = Nokogiri::HTML.fragment(sense["definition"]).css("i").map(&:text).find { |text| text.match?(/\p{L}/) }
            return run if run
          end
          nested = first_italic(sense["senses"])
          return nested if nested
        end
        nil
      end

      def first_definition(senses)
        Array(senses).each do |sense|
          next unless sense.is_a?(Hash)
          return sense["definition"] unless html_text(sense["definition"]).empty?

          nested = first_definition(sense["senses"])
          return nested if nested
        end
        nil
      end

      # --- links ----------------------------------------------------------------

      # Every HTML-bearing field of the entry, parsed once per call.
      def fragments(document)
        html = []
        collect_html(document["content"], html)
        %w[language_code language_reference notes derivatives].each do |key|
          html << document[key] if document[key].is_a?(String)
        end
        html.map { |source| Nokogiri::HTML.fragment(source) }
      end

      def collect_html(node, html)
        case node
        when String then html << node if node.include?("data-ref")
        when Hash then node.each_value { |value| collect_html(value, html) }
        when Array then node.each { |value| collect_html(value, html) }
        end
      end

      def citations(links)
        seen = {}
        links.filter_map do |link|
          ref = Normalize.nfc(link["data-ref"].to_s.strip)
          next if ref.empty? || dictionary_ref(ref) || seen[ref]

          seen[ref] = true
          tanakh_citation(ref) || Nabu::DictionaryCitation.new(urn_raw: ref, cts_work: nil, citation: nil, label: ref)
        end
      end

      def tanakh_citation(ref)
        book, address = split_ref(ref)
        work = SefariaLinks::TANAKH_DOCUMENTS[book] or return nil
        citation = if (verse = address.to_s.match(VERSE))
                     "#{verse[1].to_i}.#{verse[2].to_i}"
                   elsif !address.to_s.match?(CHAPTER)
                     return nil
                   end
        Nabu::DictionaryCitation.new(urn_raw: ref, cts_work: work, citation: citation, label: ref)
      end

      # "I Samuel 2:16" → ["I Samuel", "2:16"]; "Genesis" → ["Genesis", nil].
      def split_ref(ref)
        match = ref.match(/\A(.+?)\s+(\d[\d:-]*)\z/)
        match ? [match[1], match[2]] : [ref, nil]
      end

      def crossrefs(links, language)
        seen = {}
        links.filter_map do |link|
          ref = Normalize.nfc(link["data-ref"].to_s.strip)
          title, target = dictionary_ref(ref)
          next if title.nil? || target.empty? || seen[ref]

          seen[ref] = true
          slug = @dictionaries.fetch(title)
          label = Normalize.nfc(collapse(link.text))
          Nabu::DictionaryCrossref.new(
            kind: "see", label: label.empty? ? target : label, target: target,
            target_folded: fold_or_nil(target.sub(HOMOGRAPH, ""), language),
            to_dictionary: slug == @own_slug ? nil : slug
          )
        end
      end

      # [index title, headword] for a ref into a known lexicon, else nil.
      def dictionary_ref(ref)
        title = @dictionary_titles.find { |name| ref.start_with?("#{name}, ") } or return nil

        [title, ref.delete_prefix("#{title}, ").sub(REF_SEGMENT, "").strip]
      end

      # BDB's Strong numbers point at the OSHB Strong's shelf, whose entry
      # ids are the augmented-Strong numbers verbatim.
      def strong_crossrefs(document)
        Array(document["strong_numbers"]).map(&:to_s).reject(&:empty?).uniq.map do |number|
          Nabu::DictionaryCrossref.new(kind: "strong", label: "Strong #{number}", target: number,
                                       target_id: number, to_dictionary: "hebrew-lexicon")
        end
      end

      # --- annotations ------------------------------------------------------------

      def annotations(document, language)
        notes = {}
        notes["language"] = language unless language == @language
        labels = language_labels(document)
        notes["labels"] = labels unless labels.empty?
        notes
      end

      # The language labels the entry prints, verbatim less punctuation,
      # first-seen order: Jastrow's entry label ("ch.", "b. h.", "ch. = h.")
      # and Klein's entry and per-sense period labels (NH, PBH, MH, FW …).
      def language_labels(document)
        found = []
        add = lambda do |value|
          label = html_text(value).gsub(/[^\p{L}\s.=]/, "").gsub(/\s+/, " ").strip
          found << Normalize.nfc(label) unless label.empty? || found.include?(Normalize.nfc(label))
        end
        add.call(document["language_code"])
        walk = lambda do |senses|
          Array(senses).each do |sense|
            next unless sense.is_a?(Hash)

            add.call(sense["language_code"])
            walk.call(sense["senses"])
          end
        end
        walk.call(document.dig("content", "senses"))
        found
      end

      # --- text -------------------------------------------------------------------

      def html_text(value)
        return "" unless value.is_a?(String)
        return collapse(value) unless value.include?("<") || value.include?("&")

        collapse(Nokogiri::HTML.fragment(value).text)
      end

      def display(text, language)
        Normalize.nfc_exempt?(language) ? text : Normalize.nfc(text)
      end

      def fold(headword, language)
        folded = fold_or_nil(headword.sub(HOMOGRAPH, ""), language) || fold_or_nil(headword, language)
        folded or raise Nabu::ParseError, "sefaria-lexicon: #{@lexicon}: headword #{headword.inspect} folds empty"
      end

      def fold_or_nil(text, language)
        folded = Normalize.search_form(text, language: language)
        folded.strip.empty? ? nil : folded
      end

      def collapse(text)
        text.to_s.gsub(/\s+/, " ").strip
      end
    end
  end
end
