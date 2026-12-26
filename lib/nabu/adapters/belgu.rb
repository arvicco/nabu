# frozen_string_literal: true

require "json"

require_relative "belgu_html_parser"
require_relative "source_read"
require_relative "../fetch/zip_fetch"
require_relative "../normalize"

module Nabu
  module Adapters
    # Belgü (belgu.org; github.com/humanova/belgu) — the catalogue of Old
    # Turkic runic inscriptions: 750 finds from the Orkhon and Mongolian
    # stelae, the Yenisei epitaphs, the Altai, Talas, Fergana and
    # Kazakhstan rocks and objects, the European finds and the Turfan and
    # Dunhuang runic manuscripts, every published edition of each side by
    # side — bitig.kz (Türik Bitig, the N. Bazylkhan 2005 text base), the
    # Turkic Academy's Türk Bitig Yazıtları Kataloğu (2023–2026), the
    # Uppsala Database of Turkic Runiform Inscriptions (Károly & Rentzsch)
    # and VATEC's Irk Bitig. Belgü gives no readings of its own: its work
    # is the Unicode runic (mapped from the editions' font keys), the
    # alignment and the merged records.
    #
    # == Upstream and grains
    #
    # The data bundle the site is built from sits on Zenodo; this adapter
    # takes the author's other official channel instead, the GitHub
    # release of the rendered site (belgu-offline-2026-12-12.zip, tag
    # snapshot-2026-12-12, 758,017,170 bytes, sha256-pinned), unpacked
    # whole into canonical/belgu/ by Nabu::ZipFetch. Every grain it
    # serves, and what is taken:
    #   en/f/<find>/index.html   one find page — THE DOCUMENT
    #                            (urn:nabu:belgu:<find>), when it carries a
    #                            reading
    #   idx/finds.json           the find index — consumed as metadata (the
    #                            coordinates and their precision)
    #   en/f pages without one   the catalogue publishes no reading —
    #                            skipped by rule
    #   en/f pages whose only    the Turkic Academy's readings of the
    #   readings are in another  Bugut Sogdian and Brahmi faces (TB-1) and
    #   script                   the Huis Tolgoi Brahmi text (TB-2): not
    #                            Old Turkic runic — skipped by rule
    #   en/{o,tb,u,x,r}/*.html   redirect stubs to a find page (the
    #                            sources' own ids) — skipped by rule
    #   tr/ ru/ kk/              the same site in its other interface
    #                            languages (same readings, other
    #                            translations) — skipped by rule
    #   en/ site pages, index.html, README.txt, idx/ (search, map and
    #   sign indexes), derived/, assets/, img/ (photos, drawings, glyphs),
    #   files/ (modern literature PDFs) — skipped by rule
    #
    # == Reconciliation (the snapshot read in full, 2026-12-11)
    #
    # Upstream advertises 750 inscriptions, 533 with text (README; the
    # find index's per-find line count is non-zero on exactly 533). The
    # 750 find pages: 573 accepted + 175 without a reading + 2 whose
    # readings are all another script's = 750. The 573 are the 533 plus
    # 40 finds whose register line count is 0 although the catalogue
    # prints a reading (mostly the Altai rock texts TB-384…TB-467; the
    # Turfan manuscripts TB-206 and TB-212; Kazakh and Tuvan finds; TB-606
    # with Uppsala's Uibat VII). 4,857 passages
    # (4,921 edition lines, less the 64 Sogdian/Brahmi lines of TB-1 and
    # TB-2); 12,689 other release files skipped by rule, 0 unrecognized.
    #
    # Re-pinned 2026-12-26 from snapshot-2026-12-08, which upstream
    # removed, to snapshot-2026-12-12: the same 573 documents and 4,857
    # passages, every passage and every document's metadata identical
    # (read in full, both trees); the find pages differ only in the
    # footer's date, and the new zip adds twelve image folders. Upstream's
    # commits between the two are site layout (map, home, about pages).
    #
    # == Documents and passages
    #
    # Document = find; passage = one line of one edition,
    # urn:nabu:belgu:<find>:<ed>.<row> — <ed> the page's edition key (b
    # bitig.kz, t1… the catalogue, one per entry or quoted reading, u1
    # Uppsala, v1 VATEC), <row> the reader's aligned row. Passages run
    # edition by edition (the page's own edition order), row by row. The
    # text is the runic line (Unicode Old Turkic, script Orkh) with the
    # edition's transcription as annotation "transcription"; a line with
    # no runic in that edition (most catalogue lines, all of VATEC's) has
    # its transcription as the text (script Latn, text_layer
    # transcription). Annotations name the edition (label + siglum), the
    # shown line number, the edition's record id and the face or section
    # heading. The "transcription" annotation is a declared searchable
    # layer (Nabu::AnnotationKeys, folded as the passage's otk), so
    # `search --annotations` finds a runic line by the Latin a reader types.
    #
    # The ◇ lines: a sign of disputed value — the site keeps bitig.kz's
    # stored font keys in the original font and never maps the line to
    # Unicode (105 lines). There is no runic text to take: the keys ride
    # verbatim as "runic_legacy_keys" and the transcription is the text.
    # A sign without a Unicode letter inside a mapped line is ⬚ (the
    # house placeholder), its value listed in "unencoded_signs"; the
    # catalogue's per-sign mapping confidence is counted
    # ("signs_medium_confidence", "signs_low_confidence") and a line
    # mapped at low confidence as a whole says "runic_confidence" low.
    #
    # Left out: every translation (the editions' own Turkish, English,
    # Kazakh and Russian renderings are modern authored work; the English
    # of the catalogue lines and the English names are machine
    # translations), the descriptions, data sheets, literature lists,
    # sign tables and images. A header value shown in machine English is
    # taken in its original (the catalogue's Turkish), which the page
    # keeps in the value's title.
    #
    # == Axes
    #
    # date — the header's Date: "8th–9th c." → a century envelope,
    # "692–693 CE" → years, a trailing "(744–840)" → those years; other
    # prose ("Late Avar period") rides raw only (MetadataDates
    # :structured). place — the header's Place (the find place) with the
    # find index's coordinates when they are exact or a locality
    # geocode; district/province/region centres are kept as
    # "coord_level" but mint no point. Region rides as a facet. lect —
    # otk, the bare anchor (config/postures/belgu.yml). script — Orkh on
    # runic text, Latn on transcription text.
    #
    # == License
    #
    # Belgü's README: "Texts, readings, translations, images and data stay
    # under their sources' terms, as credited on the site." Its sources
    # page: bitig.kz "© Abai Kazakh National Pedagogical University"; the
    # Uppsala records "CC BY-NC-SA 4.0"; the Turkic Academy catalogue and
    # VATEC state no licence in the release. The inscriptions themselves
    # (6th–11th c.) are public domain; the editions' readings are admitted
    # with credit — every document names its editions and source records.
    # Class nc (the strictest licence stated, Uppsala's NC). The fixture
    # bytes stay out of git (local/fixtures/belgu/).
    #
    # == fetch / sync policy
    #
    # One pinned release zip over HTTPS (GitHub redirects to its object
    # store); a tagged release is frozen → sync_policy manual, and a new
    # snapshot is an adapter edit (re-pin RELEASE_URL + RELEASE_SHA256). A
    # body missing the pin is refused before the tree changes.
    class Belgu < Nabu::Adapter
      RELEASE_TAG = "snapshot-2026-12-12"
      RELEASE_URL = "https://github.com/humanova/belgu/releases/download/#{RELEASE_TAG}/belgu-offline-2026-12-12.zip".freeze
      RELEASE_SHA256 = "977f94596110f5d6337c535a450226c610873e95f5a09370dd3efa0676eb541b"
      URN_PREFIX = "urn:nabu:belgu:"
      SITE = "https://belgu.org/en/f/"
      LANGUAGE = "otk"
      PAGES = "en/f/*/index.html"
      FINDS = File.join("idx", "finds.json")
      RUNIC = /[\u{10C00}-\u{10C4F}]/
      # The catalogue's readings of a non-runic face carry their script in
      # the record id (TB-1:sogdian0, TB-1:brahmi1, TB-2:brahmi0).
      OTHER_SCRIPT = /\Aturkicacademy:[^ ]*:TB-\d+:(?:sogdian|brahmi)\d*:/
      # The page's edition key letter → the record-id prefix of its source.
      RECORD_PREFIX = { "b" => "bitig:", "t" => "turkicacademy:", "u" => "runiform:", "v" => "vatec:" }.freeze
      # The find index's coordinate precision levels that mint a point:
      # exact (bitig.kz / Uppsala) and a locality geocode (Belgü's
      # gazetteer); district, province and region centres do not.
      POINT_LEVELS = %w[exact site].freeze
      # The header's links to the other catalogues of a find.
      CROSS_REFERENCES = ["Gorno-Altai", "Uppsala", "British Library", "3D"].freeze

      # Every other file in the release, by rule (first match wins).
      SKIP_RULES = [
        [%r{\Aen/(?:o|tb|u|x|r)/[^/]+\.html\z}, "redirect stub to a find page"],
        [%r{\A(?:tr|ru|kk)/}, "the site in another interface language"],
        [%r{\Aen/(?:[a-z]+\.html|(?:regions|sources|literature|dictionary|signs|search|map|finds|about)/)},
         "site page (regions, sources, literature, dictionary, signs, search, map, about)"],
        [/\A(?:index\.html|README\.txt)\z/, "the offline copy's landing page and readme"],
        [%r{\Aidx/}, "search, map and sign index"],
        [%r{\Aderived/}, "the build's derived tables"],
        [%r{\Aassets/}, "site assets (styles, scripts, fonts)"],
        [%r{\Aimg/}, "image (photo, drawing, glyph)"],
        [%r{\Afiles/}, "modern literature PDF"]
      ].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "belgu",
        name: "Belgü — the catalogue of Old Turkic runic inscriptions (belgu.org)",
        license: "Per edition, as Belgü states: \"Texts, readings, translations, images and data stay under " \
                 "their sources' terms, as credited on the site.\" (README); bitig.kz \"© Abai Kazakh National " \
                 "Pedagogical University\", the Uppsala Database of Turkic Runiform Inscriptions CC BY-NC-SA 4.0, " \
                 "the Turkic Academy catalogue and VATEC no licence stated. The inscriptions (6th–11th c.) are " \
                 "public domain; the editions' runic readings and transcriptions are admitted with credit, every " \
                 "document naming its editions and source records; translations are not taken",
        license_class: "nc",
        upstream_url: "https://github.com/humanova/belgu",
        parser_family: "belgu-html",
        credit: "Belgü (belgu.org), snapshot 2026-12-12, from bitig.kz (Türik Bitig; N. Bazylkhan 2005), the " \
                "Turkic Academy's Türk Bitig Yazıtları Kataloğu, the Uppsala Database of Turkic Runiform " \
                "Inscriptions (L. Károly, J. Rentzsch eds) and VATEC — each document names its editions"
      )

      def self.manifest = MANIFEST

      def self.materialized_paths = [Nabu::ZipFetch::STATE_FILE]

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: File.basename(RELEASE_URL), zip_url: RELEASE_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::ZipFetch::STATE_FILE
        )]
      end

      # -- the rules (class methods so tests pin each one) ------------------

      # The header's Date → the :structured date hash (raw always; bounds
      # when the label reads as years or centuries).
      def self.date_claim(raw)
        text = raw.to_s.strip
        return nil if text.empty?

        bounds = case text
                 when /\A(\d{3,4})(?:–(\d{3,4}))? CE\z/
                   [Integer(Regexp.last_match(1), 10), Integer(Regexp.last_match(2) || Regexp.last_match(1), 10)]
                 when /\A(\d{1,2})(?:st|nd|rd|th)(?:–(\d{1,2})(?:st|nd|rd|th))? c\.\z/
                   first = Integer(Regexp.last_match(1), 10)
                   last = Integer(Regexp.last_match(2) || Regexp.last_match(1), 10)
                   [((first - 1) * 100) + 1, last * 100]
                 when /\((\d{3,4})–(\d{3,4})\)\z/
                   [Integer(Regexp.last_match(1), 10), Integer(Regexp.last_match(2), 10)]
                 end
        return { "raw" => text } unless bounds && bounds.first <= bounds.last

        { "not_before" => bounds.first, "not_after" => bounds.last, "raw" => text }
      end

      # The edition's own record among the row's record ids: the one of
      # its source; for a catalogue edition among several entries, the one
      # whose TB number the siglum ends with.
      def self.record_for(edition_key, sig, records)
        prefix = RECORD_PREFIX[edition_key.to_s[0]] or return nil
        candidates = records.select { |record| record.start_with?(prefix) }
        return candidates.first if candidates.size <= 1

        number = sig.to_s[/ (\d+)\z/, 1]
        number && candidates.find { |record| record.include?(":TB-#{number}:") }
      end

      # -- discovery --------------------------------------------------------

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        census(workdir)[:accepted].each(&block)
      end

      def discovery_skips(workdir)
        result = census(workdir)
        rules = Hash.new(0)
        unrecognized = []
        support_files(workdir).each do |rel|
          rule = SKIP_RULES.find { |pattern, _| pattern.match?(rel) }
          rule ? rules[rule.last] += 1 : unrecognized << rel
        end
        notes = result[:skipped].map do |rule, ids|
          "#{rule}: #{ids.size} (#{ids.first(5).join(', ')}#{' …' if ids.size > 5})"
        end
        notes += rules.map { |note, count| "#{note}: #{count} file#{'s' unless count == 1} skipped by rule" }
        notes += unrecognized.sort.map { |rel| "unrecognized: #{rel}" }
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: result[:skipped].sum { |_, ids| ids.size } + rules.values.sum,
          unrecognized: unrecognized.size, notes: notes
        )
      end

      def parse(document_ref)
        path = document_ref.path
        page = parser.page(SourceRead.utf8_file(path, label: "belgu"), label: path)
        workdir = File.expand_path("../../../..", path)
        find = document_ref.metadata.fetch("find")
        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, canonical_path: path,
                                      title: title(page), metadata: metadata(find, page, finds(workdir)[find]))
        reading_lines(page).each_with_index do |line, index|
          document << passage(document_ref.id, line, edition_label(page, line), index)
        end
        raise ParseError, "#{path}: no Old Turkic reading" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise ParseError, "#{path}: #{e.message}"
      end

      # -- fetch ------------------------------------------------------------

      def initialize(release_sha256: RELEASE_SHA256)
        super()
        @release_sha256 = release_sha256
      end

      def fetch(workdir, progress: nil, force: false)
        zip = Nabu::ZipFetch.new(url: RELEASE_URL, dir: workdir, attic_dir: File.join(workdir, ATTIC_DIRNAME),
                                 progress: progress, stream: true)
        begin
          zip.prepare!
          verify_pin!(zip)
          guard_mass_deletion!(workdir, zip.doomed_paths, force: force) unless zip.not_modified?
          zip.complete!
        ensure
          zip.cleanup!
        end
        @census = nil
        Nabu::FetchReport.new(sha: zip.sha, fetched_at: Time.now, notes: fetch_notes(zip))
      rescue ZipFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "belgu fetch failed into #{workdir}: #{e.message}"
      end

      private

      def parser
        @parser ||= BelguHtmlParser.new
      end

      # One pass over the find pages (memoized per workdir):
      # { accepted: [DocumentRef…] by urn, skipped: { rule => [find ids] } }.
      def census(workdir)
        @census = nil unless @census&.first == workdir
        @census ||= [workdir, build_census(workdir)]
        @census.last
      end

      def build_census(workdir)
        accepted = []
        skipped = Hash.new { |hash, key| hash[key] = [] }
        Dir.glob(File.join(workdir, PAGES)).each do |path|
          find = File.basename(File.dirname(path))
          lines = parser.page(SourceRead.utf8_file(path, label: "belgu"), label: path).lines
          if lines.empty?
            skipped["find page with no reading (the catalogue publishes none)"] << find
          elsif lines.all? { |line| other_script?(line) }
            skipped["find page whose readings are all in another script (Sogdian, Brahmi)"] << find
          else
            accepted << Nabu::DocumentRef.new(source_id: MANIFEST.id, id: "#{URN_PREFIX}#{find}",
                                              path: File.expand_path(path), metadata: { "find" => find })
          end
        end
        { accepted: accepted.sort_by(&:id), skipped: skipped }
      end

      def other_script?(line) = line.records.any? { |record| OTHER_SCRIPT.match?(record) }

      # Every file of the release other than the find pages and the find
      # index (the state file and the attic are the fetch's own).
      def support_files(workdir)
        Dir.glob("**/*", File::FNM_DOTMATCH, base: workdir).reject do |rel|
          rel.end_with?(".") || !File.file?(File.join(workdir, rel)) ||
            rel == Nabu::ZipFetch::STATE_FILE || rel.start_with?("#{ATTIC_DIRNAME}/") ||
            rel == FINDS || File.fnmatch(PAGES, rel, File::FNM_PATHNAME)
        end
      end

      # { find id => the find index row } ({} when absent).
      def finds(workdir)
        @finds = nil unless @finds&.first == workdir
        @finds ||= [workdir, read_finds(workdir)]
        @finds.last
      end

      def read_finds(workdir)
        path = File.join(workdir, FINDS)
        return {} unless File.file?(path)

        JSON.parse(SourceRead.utf8_file(path, label: "belgu")).to_h { |row| [row["href"].to_s.split("/")[1], row] }
      rescue JSON::ParserError => e
        raise ParseError, "#{path}: malformed find index: #{e.message}"
      end

      def title(page)
        name = page.name_machine && page.alt_names.first ? page.alt_names.first : page.name
        siglum = field(page, "Siglum")
        siglum && !name.include?(siglum) ? "#{name} (#{siglum})" : name
      end

      def field(page, label) = page.fields.find { |f| f.label == label }&.value&.then { |v| v.empty? ? nil : v }

      def metadata(find, page, row)
        region = field(page, "Region")
        {
          "find" => find, "page" => "#{SITE}#{find}/", "release" => RELEASE_TAG,
          "siglum" => field(page, "Siglum"), "name" => page.name,
          "name_machine_translated" => page.name_machine || nil, "alt_names" => presence(page.alt_names),
          "region" => region, "status" => field(page, "Status"), "register" => field(page, "Register"),
          "sources" => row && presence(Array(row["sources"])), "material" => field(page, "Material"),
          "held" => field(page, "Held"), "lines_on_object" => field(page, "Lines"),
          "script_variety" => field(page, "Script"), "object" => field(page, "Object"),
          "country" => field(page, "Country"), "cross_references" => cross_references(page),
          "date" => self.class.date_claim(field(page, "Date")), "place" => place(page, row, region),
          "editions" => editions(page), "source_records" => source_records(page),
          "facets" => region && { "region" => { "value" => region } }
        }.compact
      end

      def presence(list) = list.empty? ? nil : list

      def cross_references(page)
        refs = page.fields.select { |f| CROSS_REFERENCES.include?(f.label) }.map do |f|
          { "catalogue" => f.label, "id" => f.value, "url" => f.href }.compact
        end
        presence(refs)
      end

      def place(page, row, region)
        name = field(page, "Place")
        return nil unless name

        level = row && row["coord_level"]
        lat = row && row["lat"]
        lon = row && row["lon"]
        point = POINT_LEVELS.include?(level) && lat.is_a?(Numeric) && lon.is_a?(Numeric)
        { "ancient" => name, "geo" => point ? "#{lat}, #{lon}" : nil, "coord_level" => level,
          "region" => region }.compact
      end

      def editions(page)
        presence(page.editions.map do |edition|
          keys = page.lines.select { |line| line.sig == edition.sig }.map(&:ed).uniq
          { "siglum" => edition.sig, "label" => edition.label, "credit" => edition.credit,
            "keys" => presence(keys) }.compact
        end)
      end

      def source_records(page)
        presence(page.sources.map do |record|
          { "source" => presence_s(record.badge), "item" => record.item, "record" => presence_s(record.record),
            "url" => record.url }.compact
        end)
      end

      def presence_s(text) = text.to_s.empty? ? nil : text

      # The Old Turkic lines, edition by edition in the page's edition
      # order, row by row.
      def reading_lines(page)
        order = page.editions.map(&:sig)
        page.lines.reject { |line| other_script?(line) }
                  .sort_by { |line| [order.index(line.sig) || order.size, line.ed, line.row] }
      end

      def edition_label(page, line) = page.editions.find { |edition| edition.sig == line.sig }&.label

      def passage(doc_urn, line, label, sequence)
        runic = line.runic&.match?(RUNIC) || line.runic&.include?(BelguHtmlParser::UNENCODED)
        annotations = {
          "edition" => label || line.sig, "siglum" => line.sig, "line" => presence_s(line.number),
          "record" => self.class.record_for(line.ed, line.sig, line.records), "section" => line.section,
          "script" => runic ? "Orkh" : "Latn", "text_layer" => runic ? nil : "transcription",
          "transcription" => runic ? line.transcription : nil, "runic_legacy_keys" => line.legacy_keys,
          "unencoded_signs" => presence(line.unencoded),
          "signs_medium_confidence" => line.signs_medium.positive? ? line.signs_medium : nil,
          "signs_low_confidence" => line.signs_low.positive? ? line.signs_low : nil,
          "runic_confidence" => line.low_confidence ? "low" : nil
        }.compact
        Nabu::Passage.new(urn: "#{doc_urn}:#{line.ed}.#{line.row}", language: LANGUAGE,
                          text: runic ? line.runic : line.transcription, sequence: sequence,
                          annotations: annotations)
      end

      def verify_pin!(zip)
        return if zip.not_modified? || zip.sha == @release_sha256

        raise Nabu::FetchError, "belgu: the release zip misses its sha256 pin (got #{zip.sha}, pinned " \
                                "#{@release_sha256}) — refused; a new Belgü snapshot is an adapter edit " \
                                "(re-pin RELEASE_URL + RELEASE_SHA256)"
      end

      def fetch_notes(zip)
        [zip.not_modified? ? "release zip not modified (304)" : "#{File.basename(RELEASE_URL)} sha256 pin verified",
         attic_notes(zip.atticked)].compact.join("; ")
      end
    end
  end
end
