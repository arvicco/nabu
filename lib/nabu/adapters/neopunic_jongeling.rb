# frozen_string_literal: true

require_relative "../fetch/file_fetch"
require_relative "source_read"
require_relative "neopunic_js_parser"

module Nabu
  module Adapters
    # neopunic-jongeling — the Neo-Punic inscriptions K. Jongeling, formerly
    # of Leiden University, keeps on his own site (punic.co.uk): "the
    # Neo-Punic texts, offered here without discussion, are mainly those
    # that were discussed and translated, as far as possible, in my
    # Handbook of Neo-Punic Inscriptions, Tübingen 2008". Votive stelae to
    # Baal Hammon, epitaphs, building and dedication texts from Tunisia,
    # Algeria and Tripolitania, with the scatter of Malta, Sardinia,
    # Sicily, Spain, Morocco, Egypt, Greece and one stone in Wales —
    # Punic after the fall of Carthage, 2nd century BCE to the 3rd CE.
    #
    # == Licence (read 2026-12-25)
    #
    # The site states none: no licence, terms or copyright line on the
    # home page, the Neo-Punic index or the country pages, and no robots
    # file (/robots.txt answers 404). Ancient text in its editor's
    # transcription, taken and credited (the library's posture on
    # pre-modern text): attribution, crediting Jongeling and the Handbook.
    #
    # == Delivery grains (census 2026-12-25)
    #
    # The index (neopunic-inscr/puninscr.html) names thirteen country
    # pages, each a frameset whose frames are four files under nptxts/:
    #   <c>.html      the TEXTS — one text() call per inscription, under
    #                 place() site headings: TAKEN, one document per text
    #   <c>bib.html   the bibliography per siglum: TAKEN, joined (sigla,
    #                 references)
    #   comment/<n>.html  the two commentary pages the texts link
    #                 (Kef Bezioun N 2, Holt N 1): TAKEN, joined
    #   <c>pic.html   where published photographs and drawings are: REJECTED
    #                 (references only, no text)
    #   <c>pl.html    the site list (the place() headings again): REJECTED
    #   <c>pt.html    the frame's navigation bar: NOT FETCHED
    #   line-drawings/<n>.GIF  Jongeling's drawings (an image): REJECTED,
    #                 the URL rides as metadata "drawing"
    #   concordances/concord.html  a stub (fourteen CIS rows): REJECTED
    #   coins/        Punic and Neo-Punic coin legends after Manfredi's
    #                 repertory — legends, not inscriptions: REJECTED
    #   transrom.ttf, biblio.html (the font; the bibliography key): NOT FETCHED
    # Rejected grains are never fetched; a file of theirs present in the
    # tree is skipped by rule. Requests: 13 text + 13 bibliography + 2
    # commentary pages = 28, one at a time.
    #
    # == Reconciliation (the 2026-12-25 pages)
    #
    # 636 text() entries (Tunisia 294, Algeria 157, Libya 111, Malta 28,
    # Morocco 15, Sardinia 12, Italy 6, Spain 6, Sicily 3, Egypt,
    # Greece, Pantelleria and Wales 1 each) = 593 documents (1,741
    # passages) + 43 skipped by rule, each named in discovery_skips:
    #  11  twins: the bibliography cites an IRT number whose held edition
    #      (source irt, IRT 2009) carries the Neo-Punic in its own division —
    #      IRT_PUNIC below, each checked against the held document on
    #      2026-12-25 (Lepcis Magna N 4, 5, 8, 17a, 17b, 18, 19, 20, 22;
    #      Oea N 1, 2). IRT 319, 347 and 349 hold only the Latin, so the
    #      texts citing them stay
    #  10  the entry carries no transcription, only a pointer to its
    #      edition (Malta N 10, 11, 14, 22–28)
    #  22  no text read: the only line is the editor's note ("unreadable",
    #      "only a few signs remain"), info("unreadable"), an empty "1)"
    #      (Teboursouk N 16–22), or no letter at all ("....", "????????")
    #
    # == Shape
    #
    # urn:nabu:neopunic-jongeling:<siglum folded> (lepcis-magna-n-4,
    # constantine-g-1). Title = Jongeling's siglum, verbatim. Passages =
    # the numbered lines (:1, :2; "block A" lines :a.1; a text without
    # numbers :text) in the transliteration upstream's own page script
    # renders (NeopunicJsParser), each with its Phoenician letters as the
    # "phoenician" annotation when every sign is one of the 22. The Latin,
    # Greek and Libyan of the bilinguals ride their own lanes (:lat.<n>
    # lat, :grc.<n> grc, :lib.<n> nxm); a G-series text is Punic in Greek
    # letters (xpu-Grek). Metadata: the site and the country page as the
    # place, the bibliography and the sigla it cites (KAI, CIS, IPT, IRT,
    # NP, ICO, CIL …), the personal names the page marks, the editor's
    # notes, the drawing's URL, the commentary text. No dates: the pages
    # carry none.
    class NeopunicJongeling < Nabu::Adapter
      SLUG = "neopunic-jongeling"
      BASE = "https://www.punic.co.uk/phoenician/neopunic-inscr/"
      URN_PREFIX = "urn:nabu:neopunic-jongeling:"
      LANGUAGE = "xpu"
      PAUSE = 1.0

      # page stem => the region the index names it by.
      COUNTRIES = {
        "egypt" => "Egypt", "libya" => "Libya", "tunisia" => "Tunisia", "alger" => "Algeria",
        "morocco" => "Morocco", "greece" => "Greece", "malta" => "Malta", "pantelleria" => "Pantelleria",
        "italy" => "Italy", "sardinia" => "Sardinia", "sicily" => "Sicily", "spain" => "Spain", "wales" => "Wales"
      }.freeze

      # IRT numbers whose held edition (irt) carries the Neo-Punic text,
      # checked one by one against the catalogue on 2026-12-25.
      IRT_PUNIC = %w[229 246 294 305 318 321 322 338 481 654 655].to_set.freeze

      SIGLA = /\A(KAI|CIS|IPT|IRT|NP|ICO|CIL|RIL|AE|Trip)\s+(.+)\z/
      CITATION = /\A\p{Lu}[\p{L}-]+(?: \p{Lu}[\p{L}-]+)* \d{4}[a-z]?[,.]/
      LANES = { "lattxt" => %w[lat lat], "grktxt" => %w[grc grc], "libtxt" => %w[lib nxm] }.freeze
      TEXT_CALLS = %w[puntxt lattxt grktxt libtxt].freeze
      # One passage-to-be: its urn tail, text, language and annotations.
      Lane = Data.define(:tail, :text, :language, :annotations) do
        def call(base, sequence)
          Nabu::Passage.new(urn: "#{base}:#{tail}", language: language, text: text, annotations: annotations,
                            sequence: sequence)
        end
      end
      REJECTED = [
        [%r{(?:\A|/)[a-z]+pic\.html\z}, "a pictures page: where photographs and drawings are published, no text"],
        [%r{(?:\A|/)[a-z]+pl\.html\z}, "a site list: the place headings of a texts page again"],
        [%r{(?:\A|/)concord\.html\z}, "the concordance stub (fourteen CIS rows)"],
        [%r{(?:\A|/)coins[a-z]*\.html\z}, "the coin legends: legends after Manfredi's repertory, not inscriptions"],
        [/\.gif\z/i, "a line drawing: an image, its URL rides as metadata"]
      ].freeze
      HOUSEKEEPING = [ATTIC_DIRNAME, Nabu::FileFetch::STATE_FILE].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Neo-Punic inscriptions (K. Jongeling, punic.co.uk)",
        license: "No licence stated on the site (read 2026-12-25); ancient text in K. Jongeling's " \
                 "transcription, taken and credited",
        license_class: "attribution",
        upstream_url: "#{BASE}puninscr.html",
        parser_family: "jongeling-js",
        credit: "K. Jongeling, Neo-Punic texts (punic.co.uk), the basis of his Handbook of Neo-Punic " \
                "Inscriptions (Tübingen: Mohr Siebeck, 2008)"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: "tunisia.html", zip_url: "#{BASE}nptxts/tunisia.html",
                                            metadata_url: nil, state_subdir: "texts/tunisia",
                                            state_file: Nabu::FileFetch::STATE_FILE)]
      end

      # +countries+ narrows the pages (tests); +pause+ the seconds between requests.
      def initialize(countries: COUNTRIES, pause: PAUSE)
        super()
        @countries = countries
        @pause = pause
        @pages = {}
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        classified(workdir).each do |page, index, entry, verdict|
          next unless verdict.nil?

          block.call(Nabu::DocumentRef.new(source_id: SLUG, id: urn(entry.siglum),
                                           path: File.expand_path(texts_path(workdir, page)),
                                           metadata: { "page" => page, "index" => index }))
        end
      end

      def discovery_skips(workdir)
        notes = classified(workdir).filter_map do |page, _index, entry, verdict|
          "texts/#{page}: #{entry.siglum}: #{verdict}" if verdict
        end
        by_rule = notes.size
        unrecognized = 0
        stray_files(workdir).each do |rel|
          if (rule = REJECTED.find { |pattern, _| rel.match?(pattern) })
            by_rule += 1
            notes << "#{rel}: skipped by rule (#{rule.last})"
          else
            unrecognized += 1
            notes << "#{rel}: unrecognized — not a page this adapter reads, review"
          end
        end
        DiscoverySkips.new(skipped_by_rule: by_rule, unrecognized: unrecognized, notes: notes)
      end

      # The page census: text() entries on the pages present.
      def census(workdir)
        { texts: classified(workdir).size }
      end

      def parse(document_ref)
        page = document_ref.metadata.fetch("page")
        entry = entries(document_ref.path).fetch(document_ref.metadata.fetch("index"))
        workdir = File.dirname(document_ref.path, 3)
        lanes = lanes(entry)
        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, title: entry.siglum,
                                      canonical_path: document_ref.path,
                                      metadata: metadata(workdir, page, entry, lanes))
        lanes[:passages].each_with_index { |passage, sequence| document << passage.call(document_ref.id, sequence) }
        raise ParseError, "#{document_ref.id}: no legible line" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      # The text and bibliography pages, then the commentary pages the
      # texts link — each a FileFetch into its own directory, one request
      # at a time; the breaker sees every would-be deletion before any
      # page is written.
      def fetch(workdir, progress: nil, force: false)
        fetches = []
        texts = 0
        @countries.each_key do |page|
          [["nptxts/#{page}.html", "texts/#{page}", "#{page}.html"],
           ["nptxts/#{page}bib.html", "bib/#{page}", "#{page}bib.html"]].each do |remote, dir, name|
            fetch = prepare(workdir, remote, dir, name, progress, fetches)
            next unless name == "#{page}.html"

            body = page_body(fetch, File.join(workdir, dir, name))
            texts += NeopunicJsParser.entries(body).size
            NeopunicJsParser.calls(body).each do |call, value|
              next unless call == "comment"

              stem = value[/\A[\w-]+/]
              prepare(workdir, "comment/#{stem}.html", "comment/#{stem}", "#{stem}.html", progress, fetches)
            end
          end
        end
        guard_mass_deletion!(workdir, fetches.flat_map(&:doomed_paths), force: force)
        fetches.each(&:complete!)
        modified = fetches.count { |fetch| !fetch.not_modified? }
        notes = ["#{texts} texts on #{@countries.size} pages; #{modified} of #{fetches.size} pages fetched",
                 attic_notes(fetches.flat_map(&:atticked))].compact.join("; ")
        Nabu::FetchReport.new(sha: fetches.last&.sha, fetched_at: Time.now, notes: notes)
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      private

      def prepare(workdir, remote, dir, name, progress, fetches)
        sleep(@pause) if fetches.any? && @pause.positive?
        fetch = Nabu::FileFetch.new(url: "#{BASE}#{remote}", dir: File.join(workdir, dir), filename: name,
                                    attic_dir: File.join(workdir, ATTIC_DIRNAME, dir), progress: progress)
        fetch.prepare!
        fetches << fetch
        fetch
      end

      def page_body(fetch, path)
        fetch.body ? decode(fetch.body, path) : read_page(path)
      end

      def texts_path(workdir, page) = File.join(workdir, "texts", page, "#{page}.html")

      # [[page, index, entry, verdict]] — verdict nil for a document, else
      # the skip rule's note.
      def classified(workdir)
        @countries.keys.flat_map do |page|
          path = texts_path(workdir, page)
          next [] unless File.file?(path)

          bib = bibliography(workdir, page)
          entries(path).each_with_index.map { |entry, index| [page, index, entry, verdict(entry, bib)] }
        end
      end

      def verdict(entry, bib)
        twins = twins(references(bib, entry.siglum))
        unless twins.empty?
          whose = twins.size == 1 ? "whose edition holds" : "whose editions hold"
          return "twin of #{twins.join(' and ')}, #{whose} the Neo-Punic"
        end

        lanes = lanes(entry)
        cite = citation_only(entry)
        return "no transcription on the site — it points to #{cite}" if cite
        return nil if lanes[:passages].any? && lanes[:letters]

        if lanes[:passages].any?
          "no sign read — #{lanes[:passages].map(&:text).join(' ')}"
        else
          said = lanes[:notes] + entry.calls.filter_map { |call, v| NeopunicJsParser.plain(v) if call == "info" }
          "no text read — #{said.empty? ? 'the transcription is an empty line' : said.join('; ')}"
        end
      end

      # The edition reference an entry carries instead of a transcription
      # (Malta N 10: puntxt("Garbini 1965, p. 86, tav. 40, 4. ")), else nil.
      def citation_only(entry)
        texts = entry.calls.filter_map { |call, value| [call, value] if TEXT_CALLS.include?(call) }
        return nil unless texts.size == 1 && texts.first.first == "puntxt"

        cite = NeopunicJsParser.plain(texts.first.last)
        cite.match?(CITATION) ? cite : nil
      end

      # The IRT editions held with the Neo-Punic that this bibliography cites.
      def twins(references)
        references.filter_map { |ref| ref[SIGLA, 1] == "IRT" && ref[SIGLA, 2] }
                  .flat_map { |cited| cited.split("cf.").first.scan(/\d+/) }
                  .select { |number| IRT_PUNIC.include?(number) }.uniq
                  .map { |number| "urn:nabu:irt:irt#{number.rjust(4, '0')} (IRT #{number})" }
      end

      # { passages: [Lane], notes: [...], names: [...], letters: bool }
      def lanes(entry)
        greek_punic = entry.siglum.match?(/ G \d/)
        passages = []
        notes = []
        names = []
        entry.calls.each do |call, value|
          case call
          when "puntxt"
            read = NeopunicJsParser.punic(value)
            notes.concat(read[:notes])
            names.concat(read[:names])
            read[:lines].each do |line|
              passages << Lane.new(tail: line.tail, text: line.text, language: LANGUAGE,
                                   annotations: line.phoenician ? { "phoenician" => line.phoenician } : {})
            end
          when *LANES.keys
            prefix, language = LANES.fetch(call)
            language = "xpu-Grek" if call == "grktxt" && greek_punic
            lines, lane_notes = NeopunicJsParser.other_lines(value, greek: call == "grktxt")
            notes.concat(lane_notes)
            lines.each do |tail, text|
              passages << Lane.new(tail: "#{prefix}.#{tail}", text: text, language: language, annotations: {})
            end
          end
        end
        { passages: passages, notes: notes, names: names.uniq,
          letters: passages.any? { |lane| lane.text.match?(/\p{L}/) } }
      end

      def metadata(workdir, page, entry, lanes)
        refs = references(bibliography(workdir, page), entry.siglum)
        {
          "siglum" => entry.siglum,
          "country_page" => page,
          "site" => site(entry),
          "place" => place(page, entry),
          "bibliography" => (refs unless refs.empty?),
          "sigla" => sigla(refs),
          "names" => (lanes[:names] unless lanes[:names].empty?),
          "notes" => (lanes[:notes] unless lanes[:notes].empty?),
          "drawing" => entry.calls.find { |call, _| call == "plaat" }&.then { |_, v| "#{BASE}line-drawings/#{v}.GIF" },
          "commentary" => commentary(workdir, entry),
          "script" => "Neo-Punic"
        }.compact
      end

      def site(entry)
        place = entry.place.to_s
        place.empty? || place.end_with?(" OU") ? nil : Normalize.nfc(place)
      end

      def place(page, entry)
        { "ancient" => site(entry), "country" => @countries.fetch(page) }.compact
      end

      def sigla(refs)
        found = refs.each_with_object({}) do |ref, out|
          next unless (match = ref.match(SIGLA))

          (out[match[1]] ||= []) << match[2]
        end
        found.empty? ? nil : found
      end

      # The bibliography of +siglum+: its own key, else the key a lettered
      # text (N 17a), a "Henchir" heading (the bibliography's "Hr.") or
      # upstream's one typo ("Tunisa OU") folds to.
      def references(bib, siglum)
        bib[siglum] || bib[bib_key(siglum)] || []
      end

      def bib_key(siglum)
        siglum.sub(/\AHenchir /, "Hr. ").sub(/\ATunisa /, "Tunisia ").sub(/(\d+)[a-z]\z/, '\1')
      end

      def bibliography(workdir, page)
        path = File.join(workdir, "bib", page, "#{page}bib.html")
        @bibs ||= {}
        @bibs[path] ||= File.file?(path) ? NeopunicJsParser.bibliography(read_page(path)) : {}
      end

      def commentary(workdir, entry)
        stem = entry.calls.find { |call, _| call == "comment" }&.last.to_s[/\A[\w-]+/]
        return nil unless stem

        path = File.join(workdir, "comment", stem, "#{stem}.html")
        return nil unless File.file?(path)

        html = read_page(path)[%r{<body[^>]*>(.*)</body>}mi, 1].to_s
        html = html.gsub(%r{<script[^>]*>\s*discussie\('([^']*)'[^<]*</script>}i) { "‘#{Regexp.last_match(1)}’" }
                   .gsub(%r{<font face="Transcript[^>]*>(.*?)</font>}mi) do
          NeopunicJsParser.decode_punic(Regexp.last_match(1))
        end
        text = NeopunicJsParser.plain(html)
        text.empty? ? nil : text
      end

      def entries(path)
        @pages[path] ||= NeopunicJsParser.entries(read_page(path))
      end

      def urn(siglum)
        folded = siglum.unicode_normalize(:nfkd).gsub(/\p{Mn}/, "").downcase.gsub(/[^a-z0-9]+/, "-")
        "#{URN_PREFIX}#{folded.gsub(/\A-|-\z/, '')}"
      end

      def read_page(path)
        decode(SourceRead.binary_file(path, &:read).to_s, path)
      end

      # UTF-8 when the bytes are; otherwise IBM437 (DOS): the pages' only
      # stray bytes (tunisia.html 0x80 in a Libyan line, tunisiabib.html
      # 0xF8 in "n° 9") are Ç and ° there — the Ç the Algerian page writes
      # as &Ccedil; in the same Libyan formula.
      def decode(bytes, path)
        SourceRead.utf8(bytes, label: "#{SLUG} #{File.basename(path)}")
      rescue Nabu::ParseError
        bytes.b.force_encoding(Encoding::IBM437).encode(Encoding::UTF_8)
      end

      def stray_files(workdir)
        return [] unless File.directory?(workdir)

        Dir.glob("**/*", File::FNM_DOTMATCH, base: workdir).sort.select do |rel|
          File.file?(File.join(workdir, rel)) && !housekeeping?(rel) && !read_here?(rel)
        end
      end

      def housekeeping?(rel)
        HOUSEKEEPING.any? { |h| rel == h || rel.start_with?("#{h}/") || File.basename(rel) == h }
      end

      def read_here?(rel)
        page = rel.split("/")[1]
        (rel.match?(%r{\Atexts/([a-z]+)/\1\.html\z}) && @countries.key?(page)) ||
          (rel.match?(%r{\Abib/([a-z]+)/\1bib\.html\z}) && @countries.key?(page)) ||
          rel.match?(%r{\Acomment/([\w-]+)/\1\.html\z})
      end
    end
  end
end
