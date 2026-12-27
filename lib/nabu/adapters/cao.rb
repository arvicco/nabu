# frozen_string_literal: true

require_relative "cao_html_parser"
require_relative "source_read"
require_relative "../fetch/file_fetch"

module Nabu
  module Adapters
    # CAO — the Corpus dell'antico occitano (Università di Napoli Federico
    # II and partner units; ISBN 978-88-6887-117-8, DOI
    # 10.6093/978-88-6887-117-8, FedOA Press): diplomatic editions of the
    # troubadour chansonniers — the manuscripts that carry the troubadour
    # lyric, transcribed line by line, column by column, each poem tagged with
    # its BdT number — and four Occitan prose translations. The library's
    # first troubadour lyric of size. Parser family cao-html.
    #
    # == Licence (read first-hand 2026-12-27)
    #
    # The FedOA Press catalogue page of the corpus (book 298, which links the
    # edition at www.rialto.unina.it): "Questo volume è pubblicato con la
    # licenza Creative Commons Attribuzione 4.0 Internazionale." with the CC
    # BY 4.0 badge → attribution. The host: robots.txt disallows only
    # /wp-admin/ for all agents.
    #
    # == Host
    #
    # The bare name rialto.unina.it does not resolve (2026-12-27); the site
    # answers at www.rialto.unina.it (the name FedOA links), which every URL
    # here uses.
    #
    # == Delivery grains (the index page www.rialto.unina.it/cao-indice/,
    # censused 2026-12-27)
    #
    # ACCEPTED: the 25 diplomatic edition pages the index links
    # (/cao/diplomatiche/<slug>/) — 21 chansonnier editions (A B C D E F Fa G
    # H M Mh2 N O P Q S T1+T3 T2 U c f; H and P partial) and 4 prose
    # translations — one document each, urn:nabu:cao:<slug>. Each is one
    # HTML page of 0.1–8.6 MB (49 MB together); 25 paced requests.
    # REJECTED: the notes pages (/cao/note/note-<x>/ — the editors' palaeo-
    # graphical apparatus, folio by folio), the interpretative editions (PDFs
    # under /wp-content/uploads/ for 13 of the 25 — a normalized reading
    # text; the diplomatic transcription is the witness), the WordPress JSON
    # API (/wp-json/wp/v2/cao_diplomatiche/<id> — the same page content as
    # data) and the two GATTO query front-ends (caodiweb / caoinweb.ovi.cnr.it,
    # search interfaces, no download). None is fetched; a file of theirs
    # found in the tree is skipped by rule.
    #
    # == Identity
    #
    # Document = one edition page (a manuscript, or the T1+T3 pair the
    # editors give on one page). Passage = one written column of the
    # manuscript (…:cao:c:47vA, the editors' own column label; "0" for lines
    # before the first label; a repeated label takes ":b2"). The text joins
    # the column's lines into one reading (CaoHtmlParser: a word divided at a
    # line end is rejoined); the lines ride the "lines" annotation verbatim
    # with their numbers, and the editors' poem references in the column ride
    # "items" (BdT number, author abbreviation, the manuscript's item number)
    # — a poem crossing columns is cited where it begins.
    #
    # Count reconciliation (dry parse 2026-12-27): see the fixture README —
    # 25 documents of 25 index links, the poem references against the
    # editors' own item numbering.
    #
    # == The mined axes
    #
    # The pages carry no date and no place of writing for any manuscript —
    # only the holding library's shelfmark (metadata "shelfmark", from the
    # edition heading). Dating and places are therefore declared pending on a
    # curated table of the chansonniers' datings and origins (an outside
    # read, not this asset). Lect: pro; the four prose texts likewise.
    class Cao < Nabu::Adapter
      SLUG = "cao"
      LANGUAGE = "pro"
      BASE = "https://www.rialto.unina.it/cao/diplomatiche"
      FILENAME = "index.html"
      # const: seconds between two page requests of one fetch — the site is
      # a small university WordPress; 25 pages
      PAUSE = 5

      # slug → [siglum or short name, genre label (kind_map.yml folds it),
      # title when the page's heading is not a chansonnier's]
      CHANSONNIERS = {
        "a" => "A", "b" => "B", "c" => "C", "d" => "D", "e" => "E", "f-2" => "F", "fa" => "Fa", "g" => "G",
        "h" => "H", "m" => "M", "mh2" => "Mh2", "n" => "N", "o" => "O", "p" => "P", "q" => "Q", "s" => "S",
        "t1" => "T1, T3", "t2" => "T2", "u" => "U", "c-2" => "c", "f" => "f"
      }.freeze
      EDITIONS = CHANSONNIERS.transform_values { |siglum| [siglum, "chansonnier"] }.merge(
        "passione-volg" => ["Passione", "passion treatise",
                            "Occitan translation of a Passion attributed to St Bernard"],
        "practica-oculorum-volg" => ["Practica oculorum", "medical treatise",
                                     "Occitan translation of the Practica oculorum of Benvenutus Grapheus"],
        "indulgenza-volg" => ["Indulgenza", "indulgence treatise",
                              "Occitan translation of the Tractatus de indulgentia S. Mariae de Portiuncula"],
        "terzordine-volg" => ["Terz'Ordine", "papal rule",
                              "Occitan translation of the bulls Supra montem and Felicis recordationis " \
                              "(the rule of the Franciscan Third Order)"]
      ).freeze
      REJECTED = [
        [%r{\Anote(?:-[\w-]+)?/}, "an editors' notes page (palaeographical apparatus) — rejected grain"],
        [/\.pdf\z/i, "an interpretative edition (PDF reading text) — rejected grain"],
        [%r{\Awp-json/}, "the WordPress JSON API (the same page content as data) — rejected grain"]
      ].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "CAO — Corpus dell'antico occitano: diplomatic editions of the troubadour chansonniers",
        license: "CC BY 4.0 (FedOA Press, book 298, verbatim: \"Questo volume è pubblicato con la licenza " \
                 "Creative Commons Attribuzione 4.0 Internazionale.\")",
        license_class: "attribution",
        upstream_url: "https://www.rialto.unina.it/cao-indice/",
        parser_family: "cao-html",
        credit: "Corpus dell'antico occitano (CAO), ed. by the CAO research units, coord. Oriana Scarpati, " \
                "Università di Napoli Federico II, FedOA Press, DOI 10.6093/978-88-6887-117-8"
      )

      def self.manifest = MANIFEST

      # The editions are fetched page by page over HTTP, not from a
      # repository: the probe asks the index page for liveness only (the
      # pages carry no version to compare).
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "rialto.unina.it CAO index", zip_url: MANIFEST.upstream_url, metadata_url: nil,
          state_subdir: "", liveness_only: true
        )]
      end

      def self.page_url(slug) = "#{BASE}/#{slug}/"

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        EDITIONS.each_key do |slug|
          path = File.join(workdir, slug, FILENAME)
          next unless File.file?(path)

          block.call(Nabu::DocumentRef.new(source_id: SLUG, id: "urn:nabu:#{SLUG}:#{slug}",
                                           path: File.expand_path(path), metadata: { "slug" => slug }))
        end
      end

      def discovery_skips(workdir)
        files = tree_files(workdir) - EDITIONS.keys.map { |slug| "#{slug}/#{FILENAME}" }
        notes = files.map do |rel|
          rule = REJECTED.find { |pattern, _| rel.match?(pattern) }
          rule ? "#{rel}: skipped by rule — #{rule.last}" : "#{rel}: unrecognized — review"
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: notes.count { |note| note.include?("by rule") },
                                          unrecognized: notes.count { |note| note.include?("unrecognized") },
                                          notes: notes)
      end

      def parse(document_ref)
        slug = document_ref.metadata.fetch("slug")
        html = SourceRead.utf8_file(document_ref.path, label: document_ref.path)
        page = CaoHtmlParser.new.page(html, name: document_ref.path)
        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
                                      title: title(slug, page), metadata: metadata(slug, page))
        seen = Hash.new(0)
        page.columns.each_with_index do |column, sequence|
          count = (seen[column.label] += 1)
          key = count > 1 ? "#{column.label}:b#{count}" : column.label
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{key}", language: LANGUAGE, text: column.text,
                                        sequence: sequence, annotations: annotations(column))
        end
        document
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.id}: #{e.message}"
      end

      # The 25 pages, one paced GET each (conditional on the stored
      # Last-Modified), two-phase so the breaker sees every doomed path
      # before the tree changes.
      def fetch(workdir, progress: nil, force: false)
        fetches = EDITIONS.keys.to_h do |slug|
          [slug, Nabu::FileFetch.new(url: self.class.page_url(slug), dir: File.join(workdir, slug),
                                     filename: FILENAME, attic_dir: File.join(workdir, ATTIC_DIRNAME, slug),
                                     progress: progress)]
        end
        fetches.each_value.with_index do |page, index|
          pause if index.positive?
          page.prepare!
        end
        guard_mass_deletion!(workdir, fetches.values.flat_map(&:doomed_paths), force: force)
        fetches.each_value(&:complete!)
        report(fetches)
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "cao fetch failed into #{workdir}: #{e.message}"
      end

      private

      def pause = sleep(PAUSE)

      def tree_files(workdir)
        return [] unless Dir.exist?(workdir)

        # Every page lands in a directory of its own; a file at the root
        # (a checkout's README) is no upstream grain, a dot-path is state.
        Dir.glob("*/**/*", base: workdir).reject do |rel|
          File.directory?(File.join(workdir, rel)) || rel.split("/").any? { |part| part.start_with?(".") }
        end.sort
      end

      def title(slug, page)
        name, _genre, prose_title = EDITIONS.fetch(slug)
        shelf = shelfmark(slug, page)
        base = prose_title || "Chansonnier #{name}"
        [base, shelf].compact.join(" — ")
      end

      # The heading after the edition's own words: "Edizione diplomatica
      # [parziale] del canzoniere C Paris, BnF, fr. 856" → "Paris, BnF, fr.
      # 856"; a prose page's heading names its manuscript after "ms." or the
      # work's title; nil when the heading names none (A, D, Fa).
      def shelfmark(slug, page)
        heading = page.heading.to_s
        name = EDITIONS.fetch(slug).first
        if EDITIONS.fetch(slug)[2]
          heading[/(?:\bms\. .*|Basel, .*)\z/]&.strip
        else
          rest = heading.sub(/\AEdizione diplomatica (?:parziale )?(?:del canzoniere )?/, "")
          rest = rest.sub(/\A#{Regexp.escape(name.split(',').first)}(?: e T3)?(?: \([^)]*\))?\s*/, "")
          rest.strip.empty? ? nil : rest.strip.delete_suffix(".")
        end
      end

      def metadata(slug, page)
        name, genre, = EDITIONS.fetch(slug)
        {
          "siglum" => name, "genre" => genre, "shelfmark" => shelfmark(slug, page),
          "edition_heading" => page.heading, "editors" => page.editors, "release" => page.release,
          "url" => self.class.page_url(slug),
          "bdt" => page.columns.flat_map { |column| column.items.flat_map { |item| item["bdt"] || [] } }.uniq.sort
        }.reject { |_, value| value.nil? || (value.respond_to?(:empty?) && value.empty?) }
      end

      def annotations(column)
        {
          "column" => column.label, "lines" => column.lines,
          "items" => (column.items unless column.items.empty?),
          "remarks" => (column.remarks unless column.remarks.empty?)
        }.compact
      end

      def report(fetches)
        shas = fetches.transform_values(&:sha)
        Nabu::FetchReport.new(sha: shas.values.last, fetched_at: Time.now,
                              notes: attic_notes(fetches.values.flat_map(&:atticked)),
                              repos: shas.transform_keys { |slug| self.class.page_url(slug) })
      end
    end
  end
end
