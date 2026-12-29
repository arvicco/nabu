# frozen_string_literal: true

require "nokogiri"

require_relative "../bson_reader"
require_relative "../normalize"
require_relative "../sefaria_links"
require_relative "../query/gloss_mend"

module Nabu
  module Adapters
    # The sefaria-lexicon parser family: Sefaria's lexicon entries — the
    # documents of the `lexicon_entry` collection of Sefaria's public MongoDB
    # dump, one BSON document per entry — into Nabu::DictionaryEntry values.
    # Shared by the BDB, BDB Aramaic, Jastrow, Klein, Sefer HaShorashim, Ben
    # Yehuda, Krupnik and Levita shelves (one source each,
    # Adapters::SefariaLexicon).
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
    #   content.definition  Ben Yehuda's shape: a list of HTML paragraphs
    #                   (no sense tree), footnotes inline as
    #                   <sup class="footnote-marker">n</sup><i class="footnote">
    #   content.binyans Krupnik's verbs: a list of stems, each a list of
    #                   one-key hashes (binyan-form, binyan-name, pos, senses)
    #   content         a bare HTML string on some Krupnik entries (no tree)
    #   pos_list, equals, emendation, used_in — Krupnik's grammar labels,
    #                   equivalent headwords, emended reading, phrase of use
    #   refs            the refs Sefaria lists for the entry — Levita's name
    #                   the Radak root each gloss annotates
    #
    # == What the parser mints
    #
    # body: a head line (headword, ordinal, alternative headwords, plural,
    # morphology, language label), then one line per sense in tree order
    # (labels prefixed), then the notes/derivatives lines and the
    # concordance numbers; HTML is reduced to its text. gloss: the first
    # sense's text, capped.
    #
    # Footnotes (Ben Yehuda) leave "[n]" in the paragraph and follow it as
    # their own "[n] text" lines.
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
    # shelf (hebrew-lexicon), whose ids are the same numbers. A dictionary
    # ref in the entry's refs list that no link carries (Levita's pointer
    # to the Radak root he glosses, Klein's unlinked derivatives, Jastrow's
    # gershayim headwords whose link attribute the inner quote cuts short;
    # opt-in, listed_refs) is a crossref too;
    # Krupnik's "equals"
    # headwords are equals crossrefs inside the shelf.
    #
    # Text law: an entry's display text is NFC unless its language is on
    # Normalize::NFC_EXEMPT_LANGUAGES (hbo/arc), where it is kept
    # byte-verbatim (DictionaryEntry validates exactly that); search keys,
    # crossref targets and citation labels are NFC always.
    class SefariaLexiconParser
      # A cap for the gloss line (a render convenience, not a census).
      GLOSS_MAX = 160
      # A trailing homograph numeral on a headword, dropped for the fold:
      # Roman ("אַבָּא I", Jastrow) or superscript ("אָב²", Brown-Driver-Briggs,
      # Jastrow, Krupnik — 3,270 keys that carried the numeral and missed
      # define).
      HOMOGRAPH = /(?:\s+[IVX]+\.?|[⁰¹²³⁴⁵⁶⁷⁸⁹]+)\z/
      # The trailing sense segment of a dictionary ref ("…, אָב II 1").
      REF_SEGMENT = /\s+\d+\z/
      # chapter:verse, optionally a range ("12:20", "5:17-18", "1:1-2:3").
      VERSE = /\A(\d+):(\d+)(?:-[\d:]+)?\z/
      CHAPTER = /\A(\d+)(?:-\d+)?\z/

      # Sense label keys, rendered in this order before the definition.
      SENSE_LABELS = %w[pre_num num number form pos grammar language_code morphology plural_form alternative].freeze
      # A Krupnik stem's label keys, in print order.
      BINYAN_LABELS = %w[binyan-form binyan-name pos].freeze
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
      # than the first sense's whole text; +listed_refs+: mint crossrefs from
      # the dictionary refs of the entry's refs list too (Levita's pointer to
      # the Radak root — the shelves whose links already carry their
      # crossrefs leave it off); +flags+: the entry document's boolean
      # fields recorded by name in the "flags" annotation when true
      # (Krupnik's "biblical"); +mend_cut_notes+: a gloss cut inside the
      # entry's leading note is read again from the body by the reader's
      # own mend (Query::GlossMend) — a meaning or nil, never the cut note
      # (Brown-Driver-Briggs' root entries).
      def initialize(lexicon:, language:, dictionaries:, own_slug:, entry_language: nil, italic_gloss: false,
                     listed_refs: false, flags: [], mend_cut_notes: false)
        @lexicon = lexicon
        @mend_cut_notes = mend_cut_notes
        @italic_gloss = italic_gloss
        @listed_refs = listed_refs
        @flags = flags
        @language = language
        @dictionaries = dictionaries
        @own_slug = own_slug
        @entry_language = entry_language
        @dictionary_titles = dictionaries.keys.sort_by { |title| -title.length }
      end

      # Entries for this lexicon from a lexicon_entry.bson stream, file
      # order; documents of any other lexicon are skipped (the module's file
      # holds every lexicon of the dump). Returns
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
        body = display(lines.join("\n"), language)
        gloss = gloss(document, language)
        gloss = Nabu::Query::GlossMend.mend(gloss, body) if @mend_cut_notes
        Nabu::DictionaryEntry.new(
          entry_id: rid, key_raw: headword, language: language,
          headword: display(headword, language),
          headword_folded: fold(headword, language),
          gloss: gloss, body: body,
          citations: citations(links),
          crossrefs: crossrefs(links, language, listed_refs(document)) + listed_crossrefs(document, links, language) +
                     equals_crossrefs(document, language) + strong_crossrefs(document),
          annotations: annotations(document, language)
        )
      end

      private

      # --- body -----------------------------------------------------------------

      def body_lines(document)
        content = document["content"].is_a?(Hash) ? document["content"] : {}
        lines = [head_line(document, content)]
        lines << html_text(document["content"]) if document["content"].is_a?(String)
        Array(content["definition"]).each { |paragraph| lines.concat(paragraph_lines(paragraph)) }
        sense_lines(content["senses"], lines)
        binyan_lines(content["binyans"], lines)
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
        parts.concat(Array(document["pos_list"]).map { |label| html_text(label) })
        parts << labeled("=", Array(document["equals"]).map { |word| html_text(word) }.reject(&:empty?).join(", "))
        parts << labeled("emend.", html_text(document["emendation"]))
        parts << labeled("used in:", html_text(document["used_in"]))
        collapse(parts.compact.map(&:to_s).reject(&:empty?).join(" "))
      end

      # One HTML paragraph: its text with "[n]" where a footnote stood, then
      # one "[n] text" line per footnote. +markers+ false drops the "[n]"
      # (the gloss line).
      def paragraph_lines(html, markers: true)
        return [html_text(html)] unless html.is_a?(String) && html.include?("footnote")

        fragment = Nokogiri::HTML.fragment(html)
        notes = fragment.css("i.footnote").map do |note|
          marker = note.previous_element
          number = marker&.matches?("sup.footnote-marker") ? marker.text.strip : nil
          marker.content = markers ? "[#{number}]" : "" if number
          text = collapse(note.text)
          note.remove
          number ? "[#{number}] #{text}" : text
        end
        [collapse(fragment.text), *notes]
      end

      # Krupnik's stems: a label line per stem (form, name, pos), then its
      # senses.
      def binyan_lines(binyans, lines)
        Array(binyans).each do |binyan|
          parts = Array(binyan).grep(Hash).reduce({}, :merge)
          label = BINYAN_LABELS.map { |key| html_text(parts[key]) }.reject(&:empty?).join(" ")
          lines << label unless label.empty?
          sense_lines(parts["senses"], lines)
        end
      end

      def sense_lines(senses, lines)
        Array(senses).each do |sense|
          next unless sense.is_a?(Hash)

          labels = SENSE_LABELS.filter_map { |key| label_text(sense[key]).then { |text| text.empty? ? nil : text } }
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
        content = document["content"]
        senses = content.is_a?(Hash) ? content["senses"] : nil
        italic = @italic_gloss && first_italic(senses)
        first = italic || first_definition(senses) || first_definition(binyan_senses(content)) ||
                (content.is_a?(String) ? content : nil) ||
                (content.is_a?(Hash) ? Array(content["definition"]).first : nil)
        return nil if first.nil?

        text = paragraph_lines(first, markers: false).first.sub(/\A[\s.,;:—-]+/, "")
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

      def binyan_senses(content)
        return nil unless content.is_a?(Hash)

        Array(content["binyans"]).flat_map do |binyan|
          Array(binyan).grep(Hash).flat_map { |part| Array(part["senses"]) }
        end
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

      # +listed+: the entry's refs list (listed_refs shelves) — a link whose
      # ref is the head of a listed ref cut at a gershayim (the HTML
      # attribute data-ref="Jastrow, בי"ת 1" ends at the inner quote) mints
      # nothing: the whole ref comes from the list (listed_crossrefs).
      def crossrefs(links, language, listed = [])
        seen = {}
        links.filter_map do |link|
          ref = Normalize.nfc(link["data-ref"].to_s.strip)
          next if listed.any? { |whole| whole.start_with?("#{ref}\"") }

          crossref = dictionary_crossref(ref, collapse(link.text), language)
          next if crossref.nil? || seen[ref]

          seen[ref] = true
          crossref
        end
      end

      # The dictionary refs of the entry's refs list that no link carries.
      def listed_crossrefs(document, links, language)
        return [] unless @listed_refs

        linked = links.to_h { |link| [Normalize.nfc(link["data-ref"].to_s.strip), true] }
        listed_refs(document).filter_map do |ref|
          dictionary_crossref(ref, "", language) unless linked[ref]
        end
      end

      # The entry's refs list, NFC, de-duplicated ([] on shelves that leave
      # the list unread).
      def listed_refs(document)
        return [] unless @listed_refs

        Array(document["refs"]).grep(String).map { |ref| Normalize.nfc(ref.strip) }.uniq
      end

      def dictionary_crossref(ref, text, language)
        title, target = dictionary_ref(ref)
        return nil if title.nil? || target.empty?

        slug = @dictionaries.fetch(title)
        label = Normalize.nfc(text)
        Nabu::DictionaryCrossref.new(
          kind: "see", label: label.empty? ? target : label, target: target,
          target_folded: fold_or_nil(target.sub(HOMOGRAPH, ""), language),
          to_dictionary: slug == @own_slug ? nil : slug
        )
      end

      # Krupnik's equivalent headwords, inside the shelf.
      def equals_crossrefs(document, language)
        Array(document["equals"]).map { |word| Normalize.nfc(html_text(word)) }.reject(&:empty?).uniq.map do |word|
          Nabu::DictionaryCrossref.new(kind: "equals", label: word, target: word,
                                       target_folded: fold_or_nil(word, language))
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
        flags = @flags.select { |flag| document[flag] == true }
        notes["flags"] = flags unless flags.empty?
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
        walk.call(document["content"]["senses"]) if document["content"].is_a?(Hash)
        found
      end

      # --- text -------------------------------------------------------------------

      # A sense label: text, or a bare number (Krupnik numbers its senses
      # with integers).
      def label_text(value)
        value.is_a?(Integer) ? value.to_s : html_text(value)
      end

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
