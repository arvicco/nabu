# frozen_string_literal: true

require_relative "source_read"
require_relative "middle_turkic_pages"
require_relative "middle_turkic_fetch"

module Nabu
  module Adapters
    # middle-turkic — "A database of Middle Turkic documents", László Károly
    # and Michał Németh (eds), Department of Linguistics and Philology,
    # Uppsala University (https://middleturkic.lingfil.uu.se/). Digital
    # editions of Middle Turkic manuscripts in one description model,
    # encoded in EpiDoc: two Khwarezmian Turkic manuscripts (the K1057
    # fortune-telling book, copied around 1362, and the lost Uzunköprü
    # Oguzname, ONUk) and twelve Middle Karaim manuscripts, the KaraimBIBLE
    # project's Bible translations in Hebrew script (the oldest, JSul.III.02,
    # Crimea 1648–1687; the rest 18th to early 20th century, from Crimea,
    # Halych, Lutsk and Lithuania).
    #
    # == What the text is (the site read first-hand 2027-01-01)
    #
    # The editors' transcription into Latin letters, line by line as in the
    # manuscript, folio by folio: Khwarezmian Turkic in a Turkological
    # transcription (ḥāǰat, tapïlur), Karaim in the KaraimBIBLE
    # transcription (Maḥtavludur, qajjamlyqta), each Karaim verse opened by
    # its number [n] and, where the scribe wrote it, the Hebrew cue word of
    # the verse in Hebrew letters. Headings, incipits and colophons the
    # scribes wrote in Hebrew are kept in Hebrew script. The editorial signs
    # ride as rendered: ⸢ ⸣ and { } (additions), [ ] (supplied), < >
    # (deleted). A Hebrew run the rendering butts against the
    # transcription ("ושם.</span>Da") is read as its own word, a space
    # between (MiddleTurkicPages::FragmentWalker#embedded); nothing else is
    # touched. No translation is published for any manuscript (the
    # Translation tab is disabled, and its fragment answers "Translation Is
    # Not Available!").
    #
    # == Delivery grains (censused 2027-01-01)
    #
    # The site serves: the two set lists (/manuscripts/khwarezmian-turkic,
    # /manuscripts/middle-karaim: 2 + 12 manuscripts); one manuscript page
    # each (the Description tab — language with its ISO 639-3 code, date and
    # place of copying, copyist, script, repository, citation, licence —
    # and the book selector with each book's chapter count); the
    # transcription as HTML fragments, /mstranscript?msNav=…&msName=…
    # &msBook=…[&msChapter=…], one per chapter (one per book for the
    # unchaptered books: the incipits, tables of contents and the two
    # Khwarezmian texts); translation and parallel fragments of the same
    # shape (type=translation / type=parallel — none carries text); the
    # EpiDoc files behind them (a description XML per manuscript and one XML
    # per chapter, linked from each page and fragment under /fileadmin/);
    # facsimile images; a lexicon, a comparison view and a search form.
    # ACCEPTED: the manuscript pages (metadata) and the transcription
    # fragments (text). Rejected: a fragment that answers "Transcription Is
    # Not Available!" (skipped by rule, pinned in the fixture); the
    # translation and parallel fragments, images, lexicon, comparison and
    # search (never fetched). The EpiDoc files are not fetched: the rendered
    # fragments carry the same transcription, line for line.
    #
    # == Identity
    #
    # Document = manuscript: urn:nabu:middle-turkic:<shelfmark> (upstream's
    # shelfmark verbatim, e.g. JSul.III.65). Passage = one folio side of one
    # chapter, its lines joined by line breaks, cited
    # <book>.<chapter>.<folio> (<book>.<folio> for an unchaptered book) with
    # upstream's book number (1 Genesis … 39 Malachi; 100 incipit, 110
    # table of contents; 1 for each Khwarezmian text). A chapter that opens
    # mid-page prints no folio heading; its first lines carry the folio the
    # previous chapter ended on. Upstream sometimes repeats a folio label
    # inside one chapter (JSul.III.65, Esther 1: 5r, 5v, 6r, 5v); the
    # repeat is kept as labelled and its citation takes a -2 suffix.
    # Footnotes (the editors' remarks on scribal errors) ride the passage
    # as "notes". A passage written wholly in Hebrew letters (incipits,
    # colophons, the Hebrew verse opening a reading) is language heb.
    #
    # Search form (conventions §9): a hyphen at a line end joins the word's
    # halves ("tirlik-\nte" → "tirlikte"), other line breaks read as spaces.
    #
    # == Axes
    #
    # Language from the Language field's ISO 639-3 code (zkh, kdr); the
    # Karaim variety label (Eastern, North-Western, South-Western Karaim)
    # rides as "variety" and as the dialect facet, which the lect rule
    # middle-turkic-karaim-variety stages onto kdr:mid/east, kdr:mid/nw,
    # kdr:mid/sw (config/lect_facet_rules.yml). Date: the Date of Copying, the main hand's
    # (the segment with no folio qualifier, else the widest folio range):
    # a year, a "5480 A.M. / 1720 A.D." pair, an "After 1648, before 1687"
    # range, "Around 1362", or a century expression (18th century,
    # mid-19th century, second half of the 19th century, 19th/20th
    # century) → :structured bounds with the raw text, "Around" and "mid-"
    # flagged circa (the card says the year is approximate); "Unknown" (ONUk)
    # dates nothing. Place: the Place of Copying of the same hand
    # (orig_place; "Unknown" names nothing); the present repository and its
    # city ride as repository / settlement.
    #
    # == License (read first-hand 2027-01-01)
    #
    # The home page: "The texts are encoded in EpiDoc-XML and available
    # under the terms and conditions of the Creative Commons Attribution
    # 4.0 International license"; each manuscript page's Licensing field:
    # "Creative Commons Attribution 4.0 International"; the EpiDoc files'
    # <licence target="https://creativecommons.org/licenses/by/4.0/">. Each
    # manuscript's Citation field (the digital edition's editors) rides as
    # metadata "citation". → attribution.
    class MiddleTurkic < Nabu::Adapter
      SLUG = "middle-turkic"
      URN_PREFIX = "urn:nabu:#{SLUG}:".freeze
      LANGUAGES = %w[zkh kdr].freeze
      HEBREW_ONLY = "heb"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "A database of Middle Turkic documents (Uppsala) — Khwarezmian Turkic and Middle Karaim manuscripts",
        license: "CC BY 4.0 — the site's own statement (\"available under the terms and conditions of the " \
                 "Creative Commons Attribution 4.0 International license\") and every manuscript page's " \
                 "Licensing field, read 2027-01-01. Cite: László Károly and Michał Németh (eds), A database of " \
                 "Middle Turkic documents, Uppsala: Department of Linguistics and Philology, " \
                 "https://middleturkic.lingfil.uu.se/, with each manuscript's digital-edition editors " \
                 "(metadata citation).",
        license_class: "attribution",
        upstream_url: MiddleTurkicFetch::BASE,
        parser_family: "middle-turkic-html"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      # Liveness only: the crawl keeps no state file — its state is the held
      # pages and fragments themselves; the two set lists answer for the site.
      def self.http_probe_targets
        MiddleTurkicFetch::SETS.map do |set|
          Nabu::Adapter::HttpProbeTarget.new(label: "Middle Turkic #{set} list",
                                             zip_url: MiddleTurkicFetch.list_url(set),
                                             metadata_url: nil, state_subdir: "", liveness_only: true)
        end
      end

      # const: the requests of a whole first read (2 lists, 14 manuscript
      # pages, one fragment a chapter; counted 2027-01-01), for the price
      # a run is started under.
      FETCH_REQUESTS = 2307

      def self.fetch_declaration = { requests: FETCH_REQUESTS, delay: MiddleTurkicFetch::DELAY }

      # The search derivation (conventions §9).
      def self.search_source(text) = text.gsub("-\n", "").tr("\n", " ")

      def initialize(delay: MiddleTurkicFetch::DELAY)
        super()
        @delay = delay
      end

      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        result = MiddleTurkicFetch.sync!(dir: workdir, delay: @delay, progress: progress)
        notes = "#{result.manuscripts} manuscript(s); #{result.fragments} transcription fragment(s) asked " \
                "(#{result.written} written, #{result.unavailable} without a transcription)"
        notes += "; unreachable, retried next sync: #{result.failed.join(', ')}" unless result.failed.empty?
        progress&.call("#{notes}\n")
        Nabu::FetchReport.new(sha: result.sha, fetched_at: Time.now, notes: notes)
      rescue MiddleTurkicFetch::Error => e
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        census(workdir).fetch(:accepted).each do |set, shelfmark, page|
          yield Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{shelfmark}",
                                      path: File.expand_path(page),
                                      metadata: { "set" => set, "shelfmark" => shelfmark })
        end
      end

      def discovery_skips(workdir)
        census = census(workdir)
        DiscoverySkips.new(
          skipped_by_rule: census[:unavailable].size + census[:textless].size,
          unrecognized: census[:strays].size,
          notes: census[:unavailable].map { |path| "#{path}: #{MiddleTurkicPages::UNAVAILABLE}" } +
                 census[:textless].map { |path| "#{path}: a manuscript page with no transcription held" } +
                 census[:strays].map { |path| "#{path}: not a manuscript page or transcription fragment" }
        )
      end

      def parse(document_ref)
        set = document_ref.metadata.fetch("set")
        shelfmark = document_ref.metadata.fetch("shelfmark")
        description = MiddleTurkicPages.description(SourceRead.utf8_file(document_ref.path, label: document_ref.path))
        language = language_of(description, document_ref)
        document = Nabu::Document.new(
          urn: document_ref.id, language: language, canonical_path: document_ref.path,
          title: [shelfmark, description.summary].reject { |part| part.to_s.empty? }.join(" — "),
          metadata: metadata_for(description, shelfmark)
        )
        append_fragments(document, fragments_dir(document_ref.path, set, shelfmark), description, language)
        raise Nabu::ParseError, "#{document_ref.id}: no transcribed lines" if document.empty?

        document
      end

      # heb for a passage written wholly in Hebrew letters (no Latin letter
      # of the transcription in it), else the manuscript's language.
      def self.passage_language(text, language)
        text.match?(/\p{Hebrew}/) && !text.match?(/\p{Latin}/) ? HEBREW_ONLY : language
      end

      # The main hand's value of a multi-hand field: the segment without a
      # folio qualifier, else the one with the widest folio range.
      def self.main_segment(segments)
        return nil if segments.empty?

        plain = segments.find { |segment| !segment.match?(/,\s*folios?\s/) }
        return plain if plain

        segments.max_by do |segment|
          numbers = segment[/folios?\s+(.*)\z/, 1].to_s.scan(/\d+/).map(&:to_i)
          numbers.size >= 2 ? numbers[1] - numbers[0] : 0
        end.sub(/,\s*folios?\s.*\z/, "")
      end

      CENTURY = /(\d{1,2})(?:st|nd|rd|th)/
      # Upstream's Date of Copying → {"not_before", "not_after", "raw"}, or
      # nil when the date is unknown or unread.
      def self.date_of(raw)
        text = raw.to_s.strip
        bounds = case text
                 when /(\d{3,4})\s*A\.D\.|\A(?:Around |c\. ?)?(\d{4})\z/i
                   [(Regexp.last_match(1) || Regexp.last_match(2)).to_i] * 2
                 when /\AAfter (\d{4}), before (\d{4})\z/i then [Regexp.last_match(1).to_i, Regexp.last_match(2).to_i]
                 when %r{\A#{CENTURY}/#{CENTURY} century\z}o
                   [((Regexp.last_match(1).to_i - 1) * 100) + 1, Regexp.last_match(2).to_i * 100]
                 when /\Amid-#{CENTURY} century\z/io
                   base = (Regexp.last_match(1).to_i - 1) * 100
                   [base + 26, base + 75]
                 when /\ASecond half of the #{CENTURY} century\z/io
                   [((Regexp.last_match(1).to_i - 1) * 100) + 51, Regexp.last_match(1).to_i * 100]
                 when /\AFirst half of the #{CENTURY} century\z/io
                   base = (Regexp.last_match(1).to_i - 1) * 100
                   [base + 1, base + 50]
                 when /\A#{CENTURY} century\z/io
                   [((Regexp.last_match(1).to_i - 1) * 100) + 1, Regexp.last_match(1).to_i * 100]
                 end
        return nil unless bounds

        date = { "not_before" => bounds[0], "not_after" => bounds[1], "raw" => text }
        date["circa"] = true if text.match?(CIRCA)
        date
      end

      # The page's own approximation words: "Around 1362" (K1057), "mid-19th
      # century" (JSul.III.01) — the bounds stay, flagged circa (the makhzan
      # "c. 1500" and DIO "um …" convention). A stated range ("After 1648,
      # before 1687", "Second half of …", "19th/20th century", a century)
      # is already its width and stays unflagged.
      CIRCA = /\A(?:Around |c\. ?|mid-)/i

      private

      def language_of(description, document_ref)
        iso = description.iso.to_s
        return iso if LANGUAGES.include?(iso)

        raise Nabu::ParseError, "#{document_ref.id}: Language code #{iso.inspect} is not one this source carries"
      end

      def metadata_for(description, shelfmark)
        date_raw = self.class.main_segment(description.segments("Date of Copying"))
        place = self.class.main_segment(description.segments("Place of Copying"))
        script = description.segments("Script")
        {
          "shelfmark" => shelfmark,
          "summary" => description.summary,
          "variety" => description.field("Language"),
          "date" => self.class.date_of(date_raw),
          "date_of_copying" => description.field("Date of Copying"),
          "orig_place" => (place unless place.nil? || place.match?(/\AUnknown\z/i)),
          "place_of_copying" => description.field("Place of Copying"),
          "copyist" => description.field("Copyist"),
          "repository" => description.field("Repository"),
          "settlement" => description.field("Country, Settlement"),
          "ms_script" => script.first,
          "ms_script_type" => script.find { |line| line.start_with?("Script type:") }&.delete_prefix("Script type: "),
          "text_language" => description.field("Text Language"),
          "citation" => description.field("Citation"),
          "licensing" => description.field("Licensing"),
          "transcription" => "the editors' Latin transcription; Hebrew-script headings, incipits and verse cues kept",
          "facets" => karaim_variety_facet(description.field("Language"))
        }.reject { |_key, value| value.nil? || value == "" }
      end

      # The Karaim page's Language field is its variety (Eastern,
      # North-Western, South-Western Karaim) — the dialect facet the
      # middle-turkic-karaim-variety lect rule stages onto kdr:mid/east,
      # /nw, /sw. A Khwarezmian page's field names the language: no facet.
      def karaim_variety_facet(label)
        return nil unless label.to_s.end_with?(" Karaim")

        { "dialect" => { "values" => [label] } }
      end

      def fragments_dir(page_path, set, shelfmark)
        root = File.dirname(page_path, 3)
        File.join(root, MiddleTurkicFetch::TRANSCRIPTS_DIR, set, shelfmark)
      end

      # Fragments in upstream's book order (the selector), chapters ascending.
      def append_fragments(document, dir, description, language)
        order = description.books.each_with_index.to_h { |(book, _), index| [book.to_i, index] }
        files = Dir.glob(File.join(dir, "*.html")).filter_map do |path|
          match = /\A(\d{3})\.(\d{3})\.html\z/.match(File.basename(path)) or next
          [match[1].to_i, match[2].to_i, path]
        end
        folio = nil
        seen = Hash.new(0)
        ordered = files.sort_by { |book, chapter, _| [order.fetch(book, order.size + book), chapter] }
        ordered.each do |book, chapter, path|
          fragment = MiddleTurkicPages.fragment(SourceRead.utf8_file(path, label: path), carry_folio: folio)
          next unless fragment.available

          fragment.pages.each do |page|
            folio = page.folio
            append_page(document, book: book, chapter: chapter, page: page, seen: seen, language: language,
                                  heading: fragment.heading)
          end
        end
      end

      def append_page(document, book:, chapter:, page:, seen:, language:, heading:)
        base = [book, (chapter unless chapter.zero?), page.folio || "0"].compact.join(".")
        seen[base] += 1
        citation = seen[base] == 1 ? base : "#{base}-#{seen[base]}"
        text = Normalize.nfc(page.lines.map(&:text).join("\n"))
        lang = self.class.passage_language(text, language)
        urn = "#{document.urn}:#{citation}"
        annotations = { "folio" => page.folio, "book" => book, "lines" => page.lines.size,
                        "first_line" => page.lines.first.number, "heading" => heading }
        annotations["chapter"] = chapter unless chapter.zero?
        annotations["notes"] = page.notes.map { |note| Normalize.nfc(note) } unless page.notes.empty?
        document << Nabu::Passage.new(
          urn: urn, language: lang, text: text,
          text_normalized: Normalize.passage_form(self.class.search_source(text), language: lang, urn: urn),
          annotations: annotations.reject { |_key, value| value.nil? || value == "" }, sequence: document.size
        )
      end

      # {accepted: [[set, shelfmark, page path]], unavailable:, textless:,
      # strays: [relative paths]} over the held tree.
      def census(workdir)
        accepted = []
        unavailable = []
        textless = []
        Dir.glob(File.join(workdir, MiddleTurkicFetch::PAGES_DIR, "*", "*.html")).each do |page|
          set = File.basename(File.dirname(page))
          shelfmark = File.basename(page, ".html")
          fragments = Dir.glob(File.join(workdir, MiddleTurkicFetch::TRANSCRIPTS_DIR, set, shelfmark, "*.html"))
          empty, held = fragments.partition do |path|
            MiddleTurkicPages.unavailable?(SourceRead.utf8_file(path, label: path))
          end
          unavailable.concat(empty.map { |path| relative(workdir, path) })
          held.empty? ? textless << relative(workdir, page) : accepted << [set, shelfmark, page]
        end
        { accepted: accepted, unavailable: unavailable, textless: textless, strays: strays(workdir) }
      end

      def strays(workdir)
        known = %r{\A(?:#{MiddleTurkicFetch::LISTS_DIR}/[\w-]+\.html|#{MiddleTurkicFetch::PAGES_DIR}/[\w-]+/[^/]+\.html|
                    #{MiddleTurkicFetch::TRANSCRIPTS_DIR}/[\w-]+/[^/]+/\d{3}\.\d{3}\.html|README\.md|manifest\.yml)\z}x
        files = Dir.glob(File.join(workdir, "**", "*")).select { |path| File.file?(path) }
        files.map { |path| relative(workdir, path) }.reject { |path| path.start_with?(".") || path.match?(known) }
      end

      def relative(workdir, path) = path.delete_prefix("#{File.expand_path(workdir)}/").delete_prefix("#{workdir}/")
    end
  end
end
