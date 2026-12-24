# frozen_string_literal: true

require_relative "../normalize"
require_relative "../shell"
require_relative "../fetch/file_fetch"
require_relative "../stext_layout"
require_relative "../jenner_khmer"

module Nabu
  module Adapters
    # Philip N. Jenner, A Dictionary of Pre-Angkorian Khmer (Pacific
    # Linguistics 597, 2009; 620 pages) and A Dictionary of Angkorian Khmer
    # (Pacific Linguistics 598, 2009; 778 pages), ANU Open Research — the
    # lexicon of the Old Khmer inscriptions, 7th to 14th century, each word
    # with its putative pronunciation, etymology (modern Khmer reflex,
    # Sanskrit or Pāli source), senses, every attestation by K-number
    # with date and edition, and quotations translated. Two dictionary
    # shelves, jenner-preangkorian and jenner-angkorian, language okz.
    # Page reading and segmentation: Nabu::JennerKhmer.
    #
    # == Upstream and grains
    #
    # Each record of the repository serves one PDF (the ORIGINAL bundle)
    # beside DSpace's own text extraction (the TEXT bundle, a derived
    # .txt — rejected: it is the same text layer flattened, losing the
    # bold heads the segmentation needs) and a thumbnail. Inside each PDF:
    #   front matter  597: PDF pp. 1–28 · 598: pp. 1–23 (title, preface,
    #                 plan, abbreviations, bibliography, alphabetical order)
    #                 — REJECTED, skipped by rule
    #   the body      597: PDF pp. 29–648 = folios 1–620 · 598: pp. 24–801
    #                 = folios 1–778 — THE GRAIN; the record is the entry.
    # No back matter: both books end on their last entry (au).
    #
    # == Reconciliation
    #
    # The books advertise no entry count. The cross-check is independent:
    # the plain text layer (mutool txt), where an entry opens a paragraph
    # with "headword /pronunciation/", "headword.  See", or a bracketed
    # etymology; the class note in the adapter's census records both
    # numbers per volume at the first full parse.
    #
    # == Entry shape (language okz)
    #
    # - entry_id: the first form as printed, with "^n" for a homonym
    #   ("ka^1", "*kak"); a recurring key takes ":2" in book order.
    # - headword: that form without the homonym number; headword_folded:
    #   the okz search form ("kaṅsatāla" → "kansatala", the fold the
    #   DHARMA inscriptions are searched with), the asterisk of an
    #   unattested form dropped.
    # - gloss: the first sense, its part of speech and footnote marks
    #   dropped, cut at the first semicolon.
    # - body: the entry paragraph, the senses one per line, the
    #   attestations, the quotations, then the entry's footnotes and the
    #   printed page.
    # - annotations: variants, homonym, pronunciation, etymology,
    #   counterpart ("none" where Jenner's dagger marks no form in the
    #   companion dictionary), word_class (the first sense's part of
    #   speech), attested_from/attested_to (the A.D. years of the
    #   attestations), hapax/passim, page.
    # - citations: one per attestation, keyed to the DHARMA inscription
    #   (cts_work urn:nabu:dharma-khmer:INSCIK<5-digit K-number>, the
    #   passage face+line when the K-number carries a lettered face), so
    #   `define` resolves it into the held inscriptions — to the passage
    #   where it exists, else to the document.
    # - crossrefs: "See …" and "Cf. …" pointers (kinds see / cf.),
    #   headword-keyed by fold.
    #
    # == License
    #
    # The repository records read (2026-12-21 and 2026-12-24): dc.rights
    # "Author/s retain copyright", "CC BY-SA 4.0"; dc.rights.license
    # "Released under Creative Commons License (Attribution 4.0
    # International)"; rights URI creativecommons.org/licenses/by/4.0. The
    # record states both BY and BY-SA; taken as CC BY-SA 4.0, the narrower
    # → attribution with the share-alike rider. The PDFs' own page reads
    # "Copyright in this edition is vested with Pacific Linguistics".
    #
    # == Fetch
    #
    # One FileFetch per PDF, each into its own directory (pl597/, pl598/),
    # sha256-pinned and verified before the tree mutates. Published books:
    # sync_policy manual; a new file is an owner re-pin.
    class JennerKhmer < Nabu::Adapter
      Volume = Data.define(:key, :dir, :file, :url, :sha256, :slug, :title, :body_pages, :counterpart)

      BITSTREAM = "https://openresearch-repository.anu.edu.au/server/api/core/bitstreams"
      VOLUMES = [
        Volume.new(key: "597", dir: "pl597", file: "597 Jenner.pdf",
                   url: "#{BITSTREAM}/61e1ea15-abb9-420d-b52f-b0f9bf807925/content",
                   sha256: "2c0940e082ccc0c14e718cf9fac73ce3b8d47f451aaf76d8f69ef01698c6d3bc",
                   slug: "jenner-preangkorian", title: "A Dictionary of Pre-Angkorian Khmer (Jenner)",
                   body_pages: 29..648, counterpart: "no form registered in the Angkorian dictionary"),
        Volume.new(key: "598", dir: "pl598", file: "598 Jenner.pdf",
                   url: "#{BITSTREAM}/7969050b-1ebc-4f1e-8125-9942742eb332/content",
                   sha256: "aac5258eb7d9aabfb5177e1b0f9e0af95b99e00798cbe2633bd3e33948778567",
                   slug: "jenner-angkorian", title: "A Dictionary of Angkorian Khmer (Jenner)",
                   body_pages: 24..801, counterpart: "no equivalent in the pre-Angkorian corpus")
      ].freeze

      LANGUAGE = "okz"
      CHUNK_PAGES = 40
      DHARMA_PREFIX = "urn:nabu:dharma-khmer:INSCIK"

      MANIFEST = Nabu::SourceManifest.new(
        id: "jenner-khmer",
        name: "Jenner, Dictionaries of Pre-Angkorian and Angkorian Khmer (Pacific Linguistics 597, 598)",
        license: "CC BY-SA 4.0 — the ANU Open Research records state dc.rights \"Author/s retain " \
                 "copyright\", \"CC BY-SA 4.0\" and dc.rights.license \"Released under Creative Commons " \
                 "License (Attribution 4.0 International)\"; taken as the narrower, BY-SA. Credit: Philip N. " \
                 "Jenner, A Dictionary of Pre-Angkorian Khmer (PL 597, doi:10.15144/PL-597) and A Dictionary " \
                 "of Angkorian Khmer (PL 598, doi:10.15144/PL-598), Pacific Linguistics, ANU, 2009.",
        license_class: "attribution",
        upstream_url: "https://doi.org/10.15144/PL-598",
        parser_family: "jenner-stext",
        credit: "Philip N. Jenner, A Dictionary of Pre-Angkorian Khmer and A Dictionary of Angkorian " \
                "Khmer (Pacific Linguistics 597, 598; Canberra 2009), CC BY-SA 4.0"
      )

      def self.manifest = MANIFEST

      def self.content_kind = :dictionary

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        VOLUMES.map do |v|
          Nabu::Adapter::HttpProbeTarget.new(label: v.file, zip_url: v.url, metadata_url: nil,
                                             state_subdir: v.dir, state_file: Nabu::FileFetch::STATE_FILE)
        end
      end

      # +extract+ (path, "a-b") → stext XML is the mutool seam (the suite
      # runs against recorded extractions); +volumes+ exists for the tests.
      def initialize(extract: nil, volumes: VOLUMES, chunk_pages: CHUNK_PAGES)
        super()
        @extract = extract || ->(path, pages) { Nabu::StextLayout.extract(path, pages: pages) }
        @volumes = volumes
        @chunk_pages = chunk_pages
        @census = {}
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        @volumes.each do |v|
          path = File.join(workdir, v.dir, v.file)
          next unless File.file?(path)

          yield Nabu::DocumentRef.new(source_id: manifest.id, id: "#{manifest.id}:#{v.key}",
                                      path: File.expand_path(path), metadata: { "volume" => v.key })
        end
      end

      # The front-matter pages (skipped by rule) and the segmenter census
      # of the last parse of each volume.
      def discovery_skips(_workdir)
        notes = []
        skipped = 0
        @volumes.each do |v|
          census = @census[v.key] or next
          skipped += census[:front_pages] + census[:skipped].size
          notes << "#{v.file}: PDF pp. 1–#{v.body_pages.first - 1} front matter (#{census[:front_pages]} pages) " \
                   "skipped by rule"
          census[:skipped].each { |s| notes << "#{v.file}: #{s}" }
          notes << "#{v.file}: #{census[:entries]} entries; anomalies #{census[:anomalies].inspect}"
        end
        notes << "entry-grain census rides the parse — none ran on this instance" if notes.empty?
        DiscoverySkips.new(skipped_by_rule: skipped, notes: notes)
      end

      def parse(document_ref)
        volume = @volumes.find { |v| v.key == document_ref.metadata.fetch("volume") }
        segmenter = segment(document_ref.path, volume)
        document = Nabu::DictionaryDocument.new(slug: volume.slug, language: LANGUAGE, title: volume.title,
                                                canonical_path: document_ref.path)
        skipped = Minter.new(volume, segmenter).mint(document)
        @census[volume.key] = { front_pages: volume.body_pages.first - 1, skipped: skipped,
                                entries: document.count, anomalies: segmenter.anomalies.dup }
        document
      rescue Nabu::StextLayout::Error, Nabu::ValidationError => e
        raise Nabu::ParseError, "jenner-khmer: #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        fetches = @volumes.map do |v|
          FileFetch.new(url: v.url, dir: File.join(workdir, v.dir), filename: v.file,
                        attic_dir: File.join(workdir, ATTIC_DIRNAME, v.dir), progress: progress)
        end
        fetches.zip(@volumes).each do |fetch, v|
          fetch.prepare!
          verify_pin!(fetch, v) unless fetch.not_modified?
        end
        guard_mass_deletion!(workdir, fetches.flat_map(&:doomed_paths), force: force)
        fetches.each(&:complete!)
        FetchReport.new(sha: fetches.map(&:sha).join("+"), fetched_at: Time.now,
                        notes: attic_notes(fetches.flat_map(&:atticked)))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "jenner-khmer fetch failed into #{workdir}: #{e.message}"
      end

      # The okz search form, an unattested form's asterisk dropped.
      def self.fold(form)
        key = form.to_s.delete("*†()[]").sub(/[.,;:]+\z/, "").strip
        folded = Normalize.search_form(Normalize.nfc(key), language: LANGUAGE).strip
        folded.empty? ? nil : folded
      end

      private

      def verify_pin!(fetch, volume)
        return if fetch.sha == volume.sha256

        raise Nabu::FetchError,
              "jenner-khmer: #{volume.file} drifted — fetched sha256 #{fetch.sha} != pinned #{volume.sha256}; " \
              "review upstream and re-pin (owner decision)"
      end

      # Every body page, CHUNK_PAGES at a time, through one segmenter.
      def segment(path, volume)
        segmenter = Nabu::JennerKhmer::Segmenter.new
        volume.body_pages.each_slice(@chunk_pages) do |slice|
          xml = @extract.call(path, "#{slice.first}-#{slice.last}")
          Nabu::JennerKhmer.pages(xml, first_index: slice.first).each do |page|
            # The running head's folio; the first body page carries none (the
            # book title), so the page count stands in (measured: the two agree
            # on every page of both books).
            counted = page.index - volume.body_pages.first + 1
            segmenter.anomalies[:folio_mismatch] += 1 if page.folio && page.folio != counted
            segmenter.feed(page.with(folio: page.folio || counted))
          end
        end
        segmenter
      end

      # Records → entries.
      class Minter
        POS = /\A(?:\d+\.\s+)?((?:[a-z]{1,6}\.){1,3}(?:,\s*[a-z]+\.)?)\s+/
        K_REF = %r{K\.\s?(\d+)(?:/\d+)?([A-Z]{0,2})(?:/([IVX]+))?(?:\s?:\s?(\d+))?}
        YEAR = /A\.D\.\s?(\d{3,4})(?:-(\d{1,4}))?/
        XREF = /\b(See|Cf\.)\s+(.+?)(?:\.(?=\s|\z)|\z)/

        def initialize(volume, segmenter)
          @volume = volume
          @segmenter = segmenter
        end

        # Mints every record; returns the notes of records skipped by rule.
        def mint(document)
          skipped = []
          ids = Hash.new(0)
          @segmenter.records.each do |record|
            entry = entry(record, ids)
            if entry.nil?
              skipped << "a record on folio #{record.folio} with no headword skipped by rule"
              next
            end
            document << entry
          end
          skipped
        end

        private

        def entry(record, ids)
          body_lines = record.lines.select { |l| l.kind == :body }
          head = head(body_lines.first)
          return nil if head[:headword].nil?

          paragraph = Nabu::JennerKhmer.join_lines(body_lines.map { |l| Nabu::JennerKhmer.render(l) })
          parts = parts(paragraph)
          attest = Nabu::JennerKhmer.join_lines(lines_of(record, :attestation).map { |l| Nabu::JennerKhmer.render(l) })
          base = head[:key]
          ids[base] += 1
          id = ids[base] == 1 ? base : "#{base}:#{ids[base]}"
          Nabu::DictionaryEntry.new(
            entry_id: id, key_raw: head[:raw], language: LANGUAGE, headword: head[:headword],
            headword_folded: JennerKhmer.fold(head[:headword]) || head[:headword],
            gloss: gloss(parts[:definition]), body: Normalize.nfc(body(record, paragraph, parts, attest)),
            citations: citations(attest), crossrefs: crossrefs(parts[:definition]),
            annotations: annotations(record, head, parts, attest)
          )
        end

        def lines_of(record, kind) = record.lines.select { |l| l.kind == kind }

        # The bold forms before the etymology: [form, homonym digits].
        def head(line)
          return { headword: nil } if line.nil?

          forms = []
          current = nil
          line.glyphs.each do |g|
            break if g.char == "["

            if g.char == "/" # the pronunciation's slash (sometimes set bold) closes a form
              forms << current if current
              current = nil
              next
            end

            if g.bold && !g.char.match?(/[ក-៿]/)
              if current && !current[:homonym].empty?
                forms << current
                current = nil
              end
              current ||= { text: +"", homonym: +"" }
              current[:text] << g.char
            elsif g.raised && current
              current[:homonym] << g.char
            elsif current
              forms << current
              current = nil
            end
          end
          forms << current if current
          variants = forms.flat_map { |f| split_variants(f) }.reject { |v| v[:form].empty? }
          return { headword: nil } if variants.empty?

          first = variants.first
          key = first[:homonym].empty? ? first[:form] : "#{first[:form]}^#{first[:homonym]}"
          { headword: Normalize.nfc(first[:form]), homonym: first[:homonym].empty? ? nil : first[:homonym].to_i,
            key: Normalize.nfc(key), variants: variants.map { |v| Normalize.nfc(v[:display]) },
            raw: Normalize.nfc(Nabu::JennerKhmer.render(line).strip) }
        end

        # A bold run "kaṅval ~ kamvala" (the homonym digit closes its last form).
        def split_variants(run)
          pieces = run[:text].split("~").map { |p| p.strip.sub(/[.,;:]+\z/, "").strip }
          pieces.each_with_index.map do |form, i|
            homonym = i == pieces.size - 1 ? run[:homonym] : ""
            sup = homonym.each_char.map { |d| Nabu::JennerKhmer::SUPERSCRIPTS.fetch(d.to_i) }.join
            { form: form, homonym: homonym, display: "#{form}#{sup}" }
          end
        end

        # The entry paragraph cut into pronunciation, etymology, definition.
        def parts(paragraph)
          open = paragraph.index("[")
          head_text = open ? paragraph[0...open] : paragraph
          pronunciation = head_text[%r{/[^/]+/}]
          if open
            close = matching(paragraph, open)
            etymology = paragraph[open..close]
            dagger = paragraph[0...open].rstrip.end_with?("†")
            definition = paragraph[(close + 1)..].to_s.sub(/\A[.\s#{Nabu::JennerKhmer::SUPERSCRIPTS.join}]+/o, "")
          else
            dagger = false
            definition = if (see = head_text.index(/(?<=\s)(?:See|Cf\.)\s/))
                           head_text[see..]
                         else
                           head_text.sub(%r{\A.*?(?:/[^/]+/\s*(?:\(\?\))?)?\.\s+}m, "")
                         end
          end
          { pronunciation: pronunciation, etymology: etymology, dagger: dagger, definition: definition.strip }
        end

        def matching(text, open)
          depth = 0
          (open...text.size).each do |i|
            depth += 1 if text[i] == "["
            depth -= 1 if text[i] == "]"
            return i if depth.zero?
          end
          text.size - 1
        end

        def senses(definition)
          definition.split(/\s+(?=\d+\.\s)/).map(&:strip).reject(&:empty?)
        end

        def gloss(definition)
          first = senses(definition).first.to_s
          return nil if first.empty? || first.match?(/\A(See|Cf\.)\s/)

          text = first.sub(POS, "").sub(/\A\d+\.\s+/, "")
          text = text.delete(Nabu::JennerKhmer::SUPERSCRIPTS.join).split(";").first.to_s
          text = text.sub(/\s+(See|Cf\.)\s.*\z/, "").strip.sub(/[.:,]\z/, "")
          text.empty? ? nil : Normalize.nfc(text)
        end

        def word_class(definition)
          senses(definition).first.to_s[POS, 1]
        end

        def body(record, paragraph, parts, attest)
          head_end = paragraph.length - parts[:definition].length
          lines = [paragraph[0...head_end].strip]
          lines.concat(senses(parts[:definition]))
          lines << attest unless attest.empty?
          lines.concat(examples(record))
          notes = @segmenter.notes_for(record)
          unless notes.empty?
            lines << "Notes:"
            notes.each { |n, text| lines << "#{n}. #{text.strip}" }
          end
          lines << "p. #{record.folio}" if record.folio
          lines.reject(&:empty?).join("\n")
        end

        # Quotations: a line at the first indent opens one, deeper lines continue it.
        def examples(record)
          lines = lines_of(record, :example)
          return [] if lines.empty?

          indent = lines.map(&:x0).min
          lines.slice_before { |l| (l.x0 - indent).abs < 2.0 }.map do |group|
            Nabu::JennerKhmer.join_lines(group.map { |l| Nabu::JennerKhmer.render(l) })
          end
        end

        def citations(attest)
          matches = attest.to_enum(:scan, K_REF).map { Regexp.last_match }
          cites = matches.map do |match|
            number, face, roman, line = match.captures
            label = Normalize.nfc(match[0].strip)
            cite = line && roman.nil? ? "#{face}#{line}" : nil
            Nabu::DictionaryCitation.new(urn_raw: label, cts_work: format("#{DHARMA_PREFIX}%05d", number.to_i),
                                         citation: cite, label: label)
          end
          cites.uniq(&:urn_raw)
        end

        def crossrefs(definition)
          pointers = definition.scan(XREF).flat_map do |kind, list|
            list.split(/,\s*/).filter_map do |item|
              target = item.split("~").first.to_s.strip.sub(/[.;:]+\z/, "")
              next if target.empty? || !target.match?(/\p{L}/) || target.split.size > 3

              Nabu::DictionaryCrossref.new(kind: kind == "See" ? "see" : "cf.", label: "#{kind} #{item.strip}",
                                           target: Normalize.nfc(target),
                                           target_folded: JennerKhmer.fold(target))
            end
          end
          pointers.uniq { |x| [x.kind, x.target] }
        end

        def annotations(record, head, parts, attest)
          years = attest.scan(YEAR).flat_map do |from, to|
            to ? [from.to_i, widen(from, to)] : [from.to_i]
          end
          {
            "variants" => head[:variants].size > 1 ? head[:variants] : nil,
            "homonym" => head[:homonym],
            "pronunciation" => parts[:pronunciation],
            "etymology" => parts[:etymology] && Normalize.nfc(parts[:etymology]),
            "counterpart" => parts[:dagger] ? @volume.counterpart : nil,
            "word_class" => word_class(parts[:definition]),
            "attested_from" => years.min, "attested_to" => years.max,
            "hapax" => attest.include?("hapax") || nil,
            "passim" => attest.include?("passim") || nil,
            "page" => record.folio,
            "shape" => parts[:definition].match?(/\ASee\s/) ? "cross-reference" : nil
          }.compact
        end

        # "578-677" → 677; a short tail ("1378-477") borrows the head's digits.
        def widen(from, to)
          return to.to_i if to.size >= from.size

          (from[0, from.size - to.size] + to).to_i
        end
      end
    end
  end
end
