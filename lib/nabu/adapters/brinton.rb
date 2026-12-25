# frozen_string_literal: true

require_relative "brinton_parser"
require_relative "source_read"
require_relative "../fetch/file_fetch"

module Nabu
  module Adapters
    # Daniel G. Brinton's Library of Aboriginal American Literature
    # (Philadelphia, 1882–1890): the five volumes that print native texts of
    # Mexico and Central America with Brinton's English, in the Project
    # Gutenberg HTML editions keyed by the Online Distributed Proofreading
    # Team (David Starner, Ben Beasley, Julia Miller and others). Parser
    # family brinton-html.
    #
    #   ebook  book            language  what it is
    #   14993  rig-veda        nci       Rig Veda Americanus (1890): the twenty
    #                                    sacred hymns Sahagún's informants
    #                                    recorded, with their Nahuatl gloss
    #   12219  nahuatl-poetry  nci       Ancient Nahuatl Poetry (1890): 27 songs
    #                                    of the Cantares Mexicanos manuscript
    #   20775  annals          cak       The Annals of the Cakchiquels (1885):
    #                                    the Xahil chronicle of Sololá
    #   20205  maya            yua       The Maya Chronicles (1882): five katun
    #                                    chronicles of the Books of Chilam Balam
    #                                    and Nakuk Pech's chronicle of Chicxulub
    #   40559  gueguence       nah       The Güegüence (1883): the comedy ballet
    #                                    in the Nahuatl-Spanish of Nicaragua
    #
    # == Documents
    #
    # One document per hymn, song or chronicle (urn:nabu:brinton:rig-veda.i,
    # …:nahuatl-poetry.xxvii, …:maya.mani), one for each of the Annals and
    # the Güegüence (urn:nabu:brinton:annals); a passage per verse, stanza,
    # numbered paragraph or speech, keyed as the book numbers it (the
    # BrintonParser notes). Brinton's English is never mixed in: each
    # document has an English sibling "<urn>-en" (kind translation) with the
    # same passage keys. The Rig Veda's Nahuatl gloss rides the hymn's
    # document as passages "g1" … (annotation layer gloss), without English.
    #
    # == Grains + reconciliation (read 2026-12-25)
    #
    # Each ebook directory on the mirror serves the HTML edition (<n>-h/
    # <n>-h.htm, images beside it), plain-text twins (<n>-0.txt, <n>-8.txt,
    # <n>.txt), zips of each, a page-image zip (20775) and an old/ directory.
    # Taken: the HTML edition (the only one keeping the two columns and the
    # anchors apart). Rejected: the plain-text twins (never fetched; counted
    # by rule if found), the images (Parra's letters in the Annals are read
    # from their file names), the zips and old/. Inside the HTML only the
    # text and translation are read; Brinton's introductions, notes,
    # vocabularies and indexes are not text of the work.
    #
    # Dry parse of the five files (2026-12-25): 55 documents + 55 English
    # siblings. Rig Veda 20 hymns, 112 verses + 83 gloss verses (the TOC's
    # twenty hymns); Nahuatl Poetry 27 songs, 226 stanzas (the TOC's
    # XXVII); Annals 229 paragraphs and section heads (Brinton's §1–§164
    # plus the unnumbered year entries and heads); Maya Chronicles 6
    # chronicles, 111 paragraphs (the TOC's I–V and the Chronicle of
    # Chicxulub); Güegüence 314 speeches on pages 6–72 (the TOC's text and
    # translation, 6–73). Every English key pairs.
    #
    # == Licence
    #
    # The books were printed 1882–1890 (Brinton died 1899): public domain.
    # The Gutenberg packaging (14993, verbatim): "This eBook is for the use of
    # anyone anywhere at no cost and with almost no restrictions whatsoever";
    # the Project Gutenberg License §1.C: "we do not claim a right to prevent
    # you from copying, distributing, performing, displaying or creating
    # derivative works based on the work as long as all references to
    # Project Gutenberg are removed." The parse keeps only the text and
    # translation → open.
    #
    # == Fetch: the mirror, never www.gutenberg.org
    #
    # Gutenberg's robot policy sends automated access to the mirrors: one
    # FileFetch per book from gutenberg.pglaf.org (the project's own mirror),
    # each into its ebook subdir, PAUSE apart — five GETs, about 2.2 MB.
    class Brinton < Nabu::Adapter
      SLUG = "brinton"
      URN_PREFIX = "urn:nabu:brinton:"
      MIRROR = "https://gutenberg.pglaf.org"
      PAUSE = 2.0
      EDITION = "Brinton's Library of Aboriginal American Literature"

      Book = Data.define(:ebook, :key, :language, :title, :genre, :date, :single)

      BOOKS = [
        Book.new(ebook: 14_993, key: "rig-veda", language: "nci", single: false, genre: "hymns",
                 title: "Rig Veda Americanus (Brinton, Philadelphia 1890)",
                 date: { "not_before" => 1558, "not_after" => 1577, "class" => "artifact",
                         "raw" => "the hymns as Sahagún's Nahua informants dictated them, Tepepulco and " \
                                  "Tlatelolco c. 1558–1561, copied into the Florentine Codex by 1577; " \
                                  "pre-Conquest compositions (Brinton, 1890)" }),
        Book.new(ebook: 12_219, key: "nahuatl-poetry", language: "nci", single: false, genre: "songs",
                 title: "Ancient Nahuatl Poetry (Brinton, Philadelphia 1890)",
                 date: { "not_before" => 1550, "not_after" => 1600, "class" => "artifact",
                         "raw" => "the Cantares Mexicanos manuscript, written down in the second half of the " \
                                  "sixteenth century; several songs older, ascribed to fifteenth-century " \
                                  "rulers (Brinton, 1890)" }),
        Book.new(ebook: 20_775, key: "annals", language: "cak", single: true, genre: "annals",
                 title: "The Annals of the Cakchiquels (Brinton, Philadelphia 1885)",
                 date: { "not_before" => 1571, "not_after" => 1604, "class" => "composition",
                         "raw" => "written by members of the Xahil family at Sololá, Francisco Hernández " \
                                  "Arana from 1571 and Francisco Díaz to 1604 (Brinton, 1885)" }),
        Book.new(ebook: 20_205, key: "maya", language: "yua", single: false, genre: "chronicles",
                 title: "The Maya Chronicles (Brinton, Philadelphia 1882)",
                 date: { "not_before" => 1550, "not_after" => 1800, "class" => "artifact",
                         "raw" => "the Books of Chilam Balam of Mani, Tizimin and Chumayel and the Pérez " \
                                  "codex, copied in the colonial period from older records; Nakuk Pech's " \
                                  "chronicle of Chicxulub written about 1562 (Brinton, 1882)" }),
        Book.new(ebook: 40_559, key: "gueguence", language: "nah", single: true, genre: "drama",
                 title: "The Güegüence (Brinton, Philadelphia 1883)",
                 date: { "not_before" => 1524, "not_after" => 1730, "class" => "composition",
                         "raw" => "author and date unknown; Brinton assigns \"the early portion of the " \
                                  "eighteenth century as the latest date for its composition\", Berendt " \
                                  "the first periods of the Spanish occupation; the text is Berendt's copy " \
                                  "of 1874 (Brinton, 1883)" })
      ].freeze
      CHICXULUB_DATE = { "not_before" => 1562, "not_after" => 1562, "class" => "composition",
                         "raw" => "written by Nakuk Pech about 1562 (Brinton, 1882)" }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Brinton's Library of Aboriginal American Literature — Nahuatl, Kaqchikel and Yucatec Maya texts",
        license: "Public domain (printed 1882–1890); Project Gutenberg HTML editions, verbatim (ebook 14993): " \
                 "\"This eBook is for the use of anyone anywhere at no cost and with almost no restrictions " \
                 "whatsoever\"; Project Gutenberg License §1.C: \"we do not claim a right to prevent you from " \
                 "copying, distributing, performing, displaying or creating derivative works based on the work " \
                 "as long as all references to Project Gutenberg are removed\"",
        license_class: "open",
        upstream_url: "#{MIRROR}/",
        parser_family: "brinton-html",
        credit: "Daniel G. Brinton, Library of Aboriginal American Literature (1882–1890); Project Gutenberg " \
                "editions by the Online Distributed Proofreading Team"
      )

      def self.manifest = MANIFEST

      # The mirror path of an ebook's HTML edition (20775 → 2/0/7/7/20775/).
      def self.mirror_url(ebook)
        digits = ebook.to_s.chars[0...-1]
        "#{MIRROR}/#{digits.join('/')}/#{ebook}/#{ebook}-h/#{ebook}-h.htm"
      end

      def self.filename(book) = "#{book.ebook}-h.htm"

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        BOOKS.map do |book|
          Nabu::Adapter::HttpProbeTarget.new(label: filename(book), zip_url: mirror_url(book.ebook), metadata_url: nil,
                                             state_subdir: book.ebook.to_s, state_file: Nabu::FileFetch::STATE_FILE)
        end
      end

      def initialize(pause: PAUSE)
        super()
        @pause = pause
        @units = {}
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        BOOKS.each do |book|
          path = book_path(workdir, book)
          next unless File.file?(path)

          units(book, path).each do |unit|
            urn = unit_urn(book, unit)
            meta = { "book" => book.key, "unit" => unit.id }
            yield Nabu::DocumentRef.new(source_id: SLUG, id: urn, path: File.expand_path(path), metadata: meta)
            yield Nabu::DocumentRef.new(source_id: SLUG, id: "#{urn}-en", path: File.expand_path(path),
                                        metadata: meta.merge("kind" => "translation"))
          end
        end
      end

      # The plain-text twins, if found beside an HTML edition, count by rule.
      def discovery_skips(workdir)
        twins = BOOKS.flat_map do |book|
          Dir.glob(File.join(workdir, book.ebook.to_s, "*.txt")).map { |path| path.delete_prefix("#{workdir}/") }
        end.sort
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: twins.size,
          notes: twins.map { |rel| "#{rel}: skipped by rule — the plain-text twin of the HTML edition" }
        )
      end

      def parse(document_ref)
        book = BOOKS.find { |candidate| candidate.key == document_ref.metadata["book"] } or
          raise ParseError, "#{document_ref.id}: no Brinton book #{document_ref.metadata['book'].inspect}"
        unit = units(book, document_ref.path).find { |candidate| candidate.id == document_ref.metadata["unit"] } or
          raise ParseError, "#{document_ref.id}: unit #{document_ref.metadata['unit'].inspect} not in #{book.key}"
        english = document_ref.metadata["kind"] == "translation"
        build(document_ref, book, unit, english: english)
      end

      def fetch(workdir, progress: nil, force: false)
        fetches = BOOKS.to_h do |book|
          dir = File.join(workdir, book.ebook.to_s)
          [book, Nabu::FileFetch.new(url: self.class.mirror_url(book.ebook), dir: dir,
                                     filename: self.class.filename(book), progress: progress,
                                     attic_dir: File.join(workdir, ATTIC_DIRNAME, book.ebook.to_s))]
        end
        fetches.each_value.with_index do |fetch, index|
          sleep(@pause) if index.positive? && @pause.positive?
          fetch.prepare!
        end
        guard_mass_deletion!(workdir, fetches.values.flat_map(&:doomed_paths), force: force)
        fetches.each_value(&:complete!)
        Nabu::FetchReport.new(sha: fetches.values.map(&:sha).join(":"), fetched_at: Time.now,
                              notes: fetch_notes(fetches))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      private

      def book_path(workdir, book) = File.join(workdir, book.ebook.to_s, self.class.filename(book))

      def unit_urn(book, unit) = book.single ? "#{URN_PREFIX}#{book.key}" : "#{URN_PREFIX}#{book.key}.#{unit.id}"

      # One parse per book file and content (discover and every parse of
      # its units share it).
      def units(book, path)
        html = SourceRead.utf8_file(path, label: "#{SLUG} #{book.ebook}")
        digest = html.hash
        cached = @units[path]
        return cached.last if cached && cached.first == digest

        units = BrintonParser.new.units(book.key, html)
        @units[path] = [digest, units]
        units
      end

      def build(document_ref, book, unit, english:)
        language = english ? "eng" : book.language
        segments = english ? unit.english : unit.original
        title = english ? (unit.title_en || unit.title) : unit.title
        document = Nabu::Document.new(urn: document_ref.id, language: language,
                                      title: "#{book.title} — #{title}#{' (English)' if english}",
                                      canonical_path: document_ref.path,
                                      metadata: metadata(book, unit, english: english))
        segments.each_with_index do |segment, sequence|
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{segment.key}", language: language,
                                        text: segment.text, sequence: sequence, annotations: segment.annotations)
        end
        raise ParseError, "#{document_ref.id}: no #{language} text in #{book.key}/#{unit.id}" if document.empty?

        document
      end

      def metadata(book, unit, english:)
        date = unit.id == "chicxulub" ? CHICXULUB_DATE : book.date
        {
          "kind" => english ? "translation" : nil,
          "book" => book.key,
          "ebook" => book.ebook,
          "series" => EDITION,
          "genre" => book.genre,
          "title_native" => english ? unit.title : nil,
          "date" => date.dup
        }.compact
      end

      def fetch_notes(fetches)
        modified = fetches.values.count { |fetch| !fetch.not_modified? }
        base = modified.zero? ? "not modified (304 ×#{fetches.size})" : "#{modified} of #{fetches.size} updated"
        [base, attic_notes(fetches.values.flat_map(&:atticked))].compact.join("; ")
      end
    end
  end
end
