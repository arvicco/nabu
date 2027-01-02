# frozen_string_literal: true

require "nokogiri"

require_relative "../normalize"
require_relative "../model/dictionary_entry"
require_relative "source_read"
require_relative "dsal_pages"
require_relative "dsal_fetch"

module Nabu
  module Adapters
    # The family base of the Digital Dictionaries of South Asia shelves
    # (dsal.uchicago.edu, University of Chicago): one dictionary shelf per
    # DSAL dictionary, read from the site's print pages as DsalFetch holds
    # them (canonical/<slug>/pages/<nnnn>.html, one file per print page).
    # A subclass names the dictionary and reads its entries' own shapes
    # (#read_entry); the pages, the entry ids, the body, the keys, the
    # skips and the fetch are shared here.
    #
    # == The entry
    #
    # One entry per <div> of a page, exactly DSAL's entries (the printed
    # articles as DSAL keyed them): homographs stay separate entries, each
    # where the print sets it. Entry id = "<page>.<position on the page>"
    # ("392.3": the third entry of page 392), stable while DSAL's data is;
    # the page is the print page, so the id also cites the print. The body
    # is the entry's text (DsalPages.text: tags off, a line per printed
    # paragraph or definition, nothing else touched — the licences of the
    # non-commercial no-derivatives dictionaries are honoured by keeping
    # the text as served). Keys: the headword in the dictionary's own
    # script folded by the language's search form; the transliteration the
    # print (or DSAL) gives rides `annotations["romanization"]`, projected
    # by config/facet_map.yml as romanization keys, so a word typed in
    # Latin letters reaches the headword.
    #
    # == What madras-lexicon could share
    #
    # The Madras Tamil Lexicon (madras-lexicon) is the same site's Tamil
    # Lexicon read from a third person's copy that keeps one entry per
    # spelling; DSAL's own pages (/cgi-bin/app/tamil-lex_query.py?page=n,
    # pages 1–4351, read 2027-01-01) carry every homograph (ஆறு¹ 'river',
    # ஆறு³ 'six' and the supplement's ஆறு). A `tamil-lex` subclass of this
    # base — the MadrasLexiconParser's grammar and etymology readers over
    # DsalPages entries — would replace the copy without touching the
    # copy's adapter.
    class DsalDictionary < Nabu::Adapter
      PAGES = DsalFetch::PAGES_DIR

      # What a subclass's #read_entry returns: the headword (the
      # dictionary's own script), its romanizations (Latin letters, as the
      # print or DSAL gives them), the mined annotations, the sense texts
      # ([[label, text]]) and the reflexes.
      Reading = Data.define(:headword, :romanizations, :annotations, :senses, :reflexes) do
        def initialize(headword:, romanizations: [], annotations: {}, senses: [], reflexes: [])
          super
        end
      end

      # const: the longest gloss kept before it is cut at a word boundary,
      # not a corpus claim (the full text stays in the body).
      GLOSS_MAX = 160
      ROMAN = %w[I II III IV V VI VII VIII IX X].freeze

      def self.content_kind = :dictionary

      # The DSAL dictionary id (the <id>_query.py script), the last page
      # that carries entries, the shelf's slug, language and title: each
      # subclass's own constants.
      def self.dictionary = const_get(:DICTIONARY)
      def self.last_page = const_get(:LAST_PAGE)

      def self.remote_probe_strategy = :http_zip

      # Liveness only: the crawl keeps no state file — its state is the held
      # pages; the first page answers for the dictionary.
      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: "DSAL #{dictionary} page 1",
                                            zip_url: DsalFetch.page_url(dictionary, 1),
                                            metadata_url: nil, state_subdir: "", liveness_only: true)]
      end

      # The whole first read: every page to the last that carries entries,
      # and the one empty page after it that ends the crawl.
      def self.fetch_declaration = { requests: last_page + 1, delay: DsalFetch::DELAY }

      def initialize(delay: DsalFetch::DELAY)
        super()
        @delay = delay
      end

      def slug = self.class.const_get(:SLUG)
      def language = self.class.const_get(:LANGUAGE)

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        pages = File.join(workdir, PAGES)
        return unless File.directory?(pages)

        yield Nabu::DocumentRef.new(source_id: manifest.id, id: "#{slug}:#{PAGES}", path: File.expand_path(pages),
                                    metadata: { "dictionary" => slug })
      end

      def discovery_skips(workdir)
        notes = []
        page_files(File.join(workdir, PAGES)).each do |number, path|
          html = SourceRead.utf8_file(path, label: slug)
          if DsalPages.page(html, number: number).empty?
            notes << "#{PAGES}/#{File.basename(path)}: skipped by rule — page #{number} carries no entry " \
                     "(DSAL: \"#{DsalPages::NO_CONTENT}\")"
          end
          DsalPages.headless(html).each do |text|
            notes << "#{PAGES}/#{File.basename(path)}: skipped by rule — a div with no headword: #{text}"
          end
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: notes.size, unrecognized: 0, notes: notes)
      end

      def parse(document_ref)
        document = Nabu::DictionaryDocument.new(slug: slug, language: language, title: self.class.const_get(:TITLE),
                                                canonical_path: document_ref.path)
        page_files(document_ref.path).each do |number, path|
          DsalPages.page(SourceRead.utf8_file(path, label: slug), number: number).entries.each do |entry|
            document << build(number, entry)
          end
        end
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{slug}: #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        result = DsalFetch.sync!(dir: workdir, dictionary: self.class.dictionary, last_page: self.class.last_page,
                                 delay: @delay, progress: progress, force: force)
        notes = "#{result.pages} page(s) held; #{result.asked} asked (#{result.written} written, " \
                "#{result.empty} without entries)"
        notes += "; unreachable, retried next sync: pages #{result.failed.join(', ')}" unless result.failed.empty?
        progress&.call("#{notes}\n")
        Nabu::FetchReport.new(sha: result.sha, fetched_at: Time.now, notes: notes)
      rescue DsalFetch::Error => e
        raise Nabu::FetchError, "#{slug} fetch failed into #{workdir}: #{e.message}"
      end

      private

      # The subclass reading of one entry's HTML → a Reading.
      def read_entry(_html) = raise(NotImplementedError, "#{self.class} reads no entry")

      def build(number, entry)
        reading = read_entry(entry.html)
        senses = sense_paths(reading.senses).filter_map do |label, text, path|
          gloss = short(text)
          next unless gloss

          Nabu::DictionarySense.new(label: label, path: path, level: 1, gloss: gloss)
        end
        annotations = reading.annotations.compact.reject { |_, value| value.respond_to?(:empty?) && value.empty? }
        annotations = annotations.merge("page" => number)
        romanizations = reading.romanizations.filter_map { |roman| squish(roman) }.uniq
        annotations["romanization"] = romanizations unless romanizations.empty?
        headword = squish(reading.headword)
        Nabu::DictionaryEntry.new(
          entry_id: "#{number}.#{entry.index}", key_raw: nfc(hw_text(entry.html) || headword),
          language: language, headword: headword, headword_folded: fold(headword) || headword,
          gloss: senses.first&.gloss, body: nfc(DsalPages.text(entry.html)), senses: senses,
          reflexes: reading.reflexes, annotations: annotations
        )
      end

      # [[label, text, path]]: a sense's path is its numeral (Devanagari
      # numerals read as figures), or its position when it has none; a
      # numbering that starts again (the run-on compounds of an article,
      # each numbered from 1) opens a new block, path "II.1", "III.2" ….
      def sense_paths(senses)
        block = 1
        previous = nil
        senses.each_with_index.map do |(label, text), index|
          number = label && label.tr("०-९", "0-9").to_i
          block += 1 if number && previous && number <= previous
          previous = number if number
          base = number ? number.to_s : (index + 1).to_s
          [label, text, block == 1 ? base : "#{ROMAN.fetch(block - 1, block.to_s)}.#{base}"]
        end
      end

      # --- helpers for the subclasses -------------------------------------

      # [[label, text]] of an article whose senses are numbered in running
      # text by +pattern+ (its first group the figure): a figure opens a
      # sense only when it is the next in the sequence (the first 1 or 2 —
      # Molesworth leaves sense 1 unnumbered — then 3 after 2 …), so a
      # citation's figure ("Bhg. 1.") or a figure in a definition stays
      # text. The text before sense 2 is sense 1 ("1" when the
      # article prints it, nil when it does not); an article with no
      # sequence is one sense.
      def numbered_senses(text, pattern)
        cuts = []
        expected = text.match?(/\A\s*1\D/) ? 2 : nil
        text.to_enum(:scan, pattern).each do
          match = Regexp.last_match
          number = match[1].to_i
          next unless expected ? number == expected : [1, 2].include?(number)

          expected = number

          cuts << [match.begin(0), match.end(0), match[1]]
          expected += 1
        end
        return [[nil, text]] if cuts.empty?

        first_label = cuts.first[2] == "2" ? "1" : nil
        head = text[0...cuts.first[0]].sub(/\A\s*1\.?\s*/, "")
        senses = head.strip.empty? ? [] : [[first_label, head]]
        cuts.each_with_index do |(_, stop, number), index|
          senses << [number, text[stop...(cuts[index + 1]&.first || text.size)]]
        end
        senses
      end

      # The <hw> block's HTML, the HTML before it and the HTML after it.
      def split_hw(html)
        before, rest = html.split("<hw>", 2)
        hw, after = rest.to_s.split("</hw>", 2)
        [before.to_s, hw.to_s, after.to_s]
      end

      def hw_text(html) = squish(strip_tags(split_hw(html)[1]))

      # The texts of the +name+ elements of an HTML fragment, in order.
      def elements(html, name)
        Nokogiri::HTML::DocumentFragment.parse(html).css(name).map { |node| squish(node.text) }.compact
      end

      def strip_tags(html) = Nokogiri::HTML::DocumentFragment.parse(html.to_s).text

      # The leading bracketed group of +text+ ("[…]" or "(…)", nested
      # groups kept whole) and the rest, or [nil, text].
      def leading_group(text)
        open = text[0]
        close = { "[" => "]", "(" => ")" }[open] or return [nil, text]
        depth = 0
        text.each_char.with_index do |char, index|
          depth += 1 if char == open
          depth -= 1 if char == close
          return [text[1...index], text[(index + 1)..].to_s] if depth.zero?
        end
        [nil, text]
      end

      def reflex(label, code, word)
        word = nfc(word)
        folded = Normalize.search_form(word, language: code).strip
        Nabu::DictionaryReflex.new(lang_code: label, language: code, word: word,
                                   word_folded: folded.empty? ? nil : folded, borrowed: true, relation: "borrowed")
      end

      # A gloss: the sense's opening clause (to the first ";", ":" or " —"),
      # cut at a word boundary past GLOSS_MAX.
      def short(text)
        clause = squish(text.to_s.split(/;|:\s|\s—|\s–\s/, 2).first.to_s.sub(/[\s,.;:—]+\z/, ""))
        return nil if clause.nil? || !clause.match?(/\p{L}/)
        return clause if clause.length <= GLOSS_MAX

        "#{clause[0, GLOSS_MAX].sub(/\s+\S*\z/, '')}…"
      end

      def fold(text)
        return nil if text.nil?

        folded = Normalize.search_form(text, language: language).strip
        folded.empty? ? nil : folded
      end

      def nfc(text) = Normalize.nfc(text)

      def squish(value)
        return nil if value.nil?

        text = nfc(value.to_s).gsub(/\s+/, " ").strip
        text.empty? ? nil : text
      end

      # [[number, path]] of the held pages, in page order.
      def page_files(dir)
        return [] unless File.directory?(dir)

        Dir.children(dir).filter_map do |name|
          number = name[/\A(\d+)\.html\z/, 1] or next
          [number.to_i, File.join(dir, name)]
        end.sort
      end
    end
  end
end
