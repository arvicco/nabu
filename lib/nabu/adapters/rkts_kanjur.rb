# frozen_string_literal: true

require_relative "rkts_parser"

module Nabu
  module Adapters
    # rkts-kanjur: two more witnesses of the Tibetan Kanjur beside the held
    # Derge (derge-kangyur) — the LHASA Kanjur (rKTs sigla H; the Zhol
    # blocks, carved in the early 20th century and completed in 1934) and the
    # LITHANG Kanjur (sigla J; the blocks carved at 'Jang Sa tham, Lijiang,
    # completed in 1621, later moved to Lithang) — as
    # the full e-texts served by rKTs, Resources for Kanjur and Tanjur
    # Studies (Vienna; github.com/brunogml/rKTs). The e-texts are
    # Adarsha's (etexts/README.md: "H | Adarsha", "J | Adarsha"), laid on
    # rKTs's own catalogue of each edition. Text in EWTS (Extended Wylie)
    # romanization, verbatim. First registrant of the `rkts-etext` family
    # (RktsParser).
    #
    # == License
    #
    # The repository README, verbatim: "The data is under the CC0 License.
    # If you use these files we ask you to provide a reference to this
    # github repository and to the rKTs project." The e-texts themselves
    # come from Adarsha, which states no licence; the texts are canonical
    # scripture translated 8th–14th centuries, the blocks 17th and 20th
    # century — public domain. Admitted with credit (rKTs, the repository,
    # Adarsha) → class attribution, the credit line on every surface.
    #
    # == Upstream's delivery grains (census at 0d1f88cb, 2026-12-11)
    #
    # - etexts/H (100 files, 156,990,392 bytes) and etexts/J (110 files,
    #   152,709,445 bytes): one XML file per printed VOLUME, named by the
    #   BDRC volume image-group (4027 …, 1KG9868 …), one <item> per folio
    #   line. The volume is NOT the document — one volume holds many texts
    #   and one text may run over several volumes. Two volume files carry
    #   no catalogue item and are skipped by rule: H 4126.xml (0 bytes, a
    #   placeholder) and J 1KG9977.xml (the Lithang par byang — the
    #   printing colophon/dedication, dated Tianqi 3 = 1623).
    # - Collections/<sigla> <name>/<sigla>.xml, the rKTs CATALOGUE of each
    #   edition — TAKEN as the document grain: one <item> per text (H 812,
    #   J 1,121), its <loc> folio-line spans keying it into the volumes.
    #   Items skipped by rule (each a counted note): the one ref-less J
    #   item; items whose span the e-text does not carry (a start label
    #   absent from the volume — H95a/H95b, the catalogue's foliation of
    #   mdo sde ka runs to 581 where the e-text volume ends at 470).
    # - the catalogue's <bampo>/<chap> sub-spans — sub-text structure, not
    #   documents (not read); the catalogue's English <note> — modern
    #   annotation, left out.
    # - Collections/D Derge Kanjur/D.xml — rKTs's Derge catalogue, read
    #   ONLY as the rkts-id → Toh crosswalk onto the held derge-kangyur.
    # - etexts/D and etexts/D Tanjur (the Esukhia Derge — HELD as
    #   derge-kangyur/derge-tengyur), etexts/Gpb (the Old Tantra
    #   collection — another canon, not this source), etexts/Segmented
    #   (one sample file), the per-volume pagination JSON (~3 GB), the
    #   other ~80 collection catalogues, the Kernel and sql_export —
    #   outside the sparse cone, never fetched.
    #
    # == Identity
    #
    # Document = one catalogue item of one edition:
    # urn:nabu:rkts-kanjur:<ref> with the edition's own ref lowercased —
    # h21, h95a, and a parenthesised part letter as a dash suffix (J8(b)
    # → j8-b). The sigla prefix tells the editions apart; metadata "rkts"
    # (the rKTs Kanjur kernel id) RELATES them — the same work in Lhasa,
    # Lithang and every other rKTs edition carries the same id — and
    # "derge_toh" (via D.xml) names the held Derge document(s) of the
    # same work (toh<N>, derge-kangyur's own document key).
    #
    # == Passages: one per folio line
    #
    # urn:nabu:rkts-kanjur:<ref>:<folio><side>.<line> (h22:252b.2 — the
    # derge shelf's page.line grain, so witnesses cite alike); a text
    # spanning more than one volume volume-prefixes its citations
    # (h6:10.1b.1), the derge multi-volume rule. Texts begin and end
    # mid-line: a line two texts share (one's end, the next's start) is a
    # passage of BOTH, flagged annotation shared_line. Span edge cases:
    # a one-label span is one line; an open end ("87b1-") runs to the
    # next catalogued start in the volume, else the volume's end; a
    # doubled folio ("281/285a1") tries each reading; an END beyond the
    # e-text volume's last folio (H95: 575b7 against a 470-folio e-text)
    # runs to the volume end with a span_note; any other unresolvable
    # span skips its item by rule. The volume's title-page lines (1a)
    # belong to no text and never become passages.
    #
    # == Fetch
    #
    # One sparse GitFetch (SPARSE_PATHS) of the 3.6 GB repository —
    # ~310 MB of e-texts plus three catalogues and both READMEs.
    class RktsKanjur < Nabu::Adapter
      REPO_URL = "https://github.com/brunogml/rKTs"

      LANGUAGE = "xct"

      Edition = Data.define(:sigla, :name, :catalog, :etexts, :date, :imprint)

      EDITIONS = [
        Edition.new(
          sigla: "H", name: "Lhasa",
          catalog: File.join("Collections", "H Lhasa Kanjur", "H.xml"), etexts: File.join("etexts", "H"),
          # rKTs' own collection page: "In the early 20th century a new set of
          # carved block were produced in Lhasa … The work was completed in 1934."
          date: { "not_before" => 1900, "not_after" => 1934, "class" => "edition",
                  "raw" => "Lhasa (Zhol) Kanjur: blocks carved in the early 20th century, completed 1934 (rKTs)" },
          imprint: "Zhol par khang, Lhasa"
        ),
        Edition.new(
          sigla: "J", name: "Lithang",
          catalog: File.join("Collections", "J Lithang Kanjur", "J.xml"), etexts: File.join("etexts", "J"),
          # rKTs' own collection page: "Date of production: 1621 … this edition
          # which was completed in 1621"; the upper bound is the edition's own
          # par byang, dated Tianqi 3 (1623).
          date: { "not_before" => 1621, "not_after" => 1623, "class" => "edition",
                  "raw" => "'Jang Sa tham / Lithang Kanjur: completed at Lijiang in 1621 (rKTs), the " \
                           "edition's par byang dated Tianqi 3 (1623); the blocks were later moved to Lithang" },
          imprint: "'Jang Sa tham (Lijiang), later Lithang"
        )
      ].freeze

      DERGE_CATALOG = File.join("Collections", "D Derge Kanjur", "D.xml")

      SPARSE_PATHS = ["/README.md", "/etexts/README.md", "/etexts/H/", "/etexts/J/",
                      "/Collections/H Lhasa Kanjur/H.xml", "/Collections/J Lithang Kanjur/J.xml",
                      "/Collections/D Derge Kanjur/D.xml"].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "rkts-kanjur",
        name: "rKTs Kanjur e-texts: the Lhasa and Lithang Kanjur (Resources for Kanjur and Tanjur Studies, Vienna)",
        license: "Repository README, verbatim: \"The data is under the CC0 License. If you use these files we " \
                 "ask you to provide a reference to this github repository and to the rKTs project.\" The " \
                 "e-texts are Adarsha's (etexts/README.md: H and J \"Adarsha\"), which states no licence; the " \
                 "texts themselves — canonical scripture, the Lhasa blocks completed in 1934 and the Lithang blocks " \
                 "completed in 1621 — are public domain. Admitted with credit.",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "rkts-etext",
        credit: "rKTs — Resources for Kanjur and Tanjur Studies, University of Vienna " \
                "(github.com/brunogml/rKTs); e-texts by Adarsha"
      )

      def self.manifest
        MANIFEST
      end

      # The discovery census of one workdir (refs, skip notes, stray files).
      Census = Data.define(:refs, :skips, :strays)

      # A resolved catalogue item before it becomes a ref: the item, its
      # edition, and one span hash per volume (indices into the volume's
      # lines, plus what the census learned about the edges).
      Resolved = Data.define(:edition, :item, :spans, :note)
      private_constant :Census, :Resolved

      # +repo_url+ exists for the tests (a local upstream repo); real syncs
      # keep REPO_URL. No-arg construction stays the registry contract.
      def initialize(repo_url: REPO_URL)
        super()
        @repo_url = repo_url
        @census = {}
        @volume_lines = {}
      end

      def fetch(workdir, progress: nil, force: false)
        @census = {}
        git_fetch!(repo_url: @repo_url, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        census(workdir).refs.each(&block)
      end

      def discovery_skips(workdir)
        result = census(workdir)
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: result.skips.size, unrecognized: result.strays.size,
          notes: result.skips + result.strays.map { |path| "not a volume e-text: #{path}" }
        )
      end

      def parse(document_ref)
        meta = document_ref.metadata
        spans = meta.fetch("spans")
        multi_volume = spans.map { |span| span["voln"] }.uniq.size > 1
        dir = File.dirname(document_ref.path)
        passages = spans.flat_map { |span| span_passages(dir, span, multi_volume) }
        raise ParseError, "#{document_ref.id}: the catalogue span holds no text lines" if passages.empty?

        build_document(document_ref, passages, meta.fetch("document"))
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.id}: #{e.message}"
      end

      private

      def census(workdir)
        @census[File.expand_path(workdir)] ||= build_census(workdir)
      end

      def build_census(workdir)
        refs = []
        skips = []
        strays = []
        derge = derge_crosswalk(workdir)
        EDITIONS.each do |edition|
          catalog = File.join(workdir, edition.catalog)
          next unless File.file?(catalog)

          files = Dir.glob(File.join(workdir, edition.etexts, "*")).select { |path| File.file?(path) }.sort
          strays.concat(files.reject { |path| path.end_with?(".xml") }.map { |path| relative(workdir, path) })
          volumes = files.select { |path| path.end_with?(".xml") }.to_h { |path| [File.basename(path, ".xml"), path] }
          items = RktsParser.read_catalog(catalog)
          indexes = {}
          resolved = items.filter_map { |item| resolve(edition, item, volumes, indexes, skips) }
          close_open_ends(resolved, indexes)
          mark_shared_lines(resolved)
          resolved.each { |entry| refs << document_ref(workdir, entry, derge) }
          skips.concat(volume_skips(workdir, edition, items, volumes))
        end
        Census.new(refs: refs, skips: skips, strays: strays)
      end

      # rkts id → the Derge Toh keys of the same work (derge-kangyur's
      # document keys), from rKTs's Derge catalogue.
      def derge_crosswalk(workdir)
        path = File.join(workdir, DERGE_CATALOG)
        return {} unless File.file?(path)

        RktsParser.read_catalog(path).each_with_object(Hash.new { |h, k| h[k] = [] }) do |item, map|
          next unless item.rkts && item.ref&.match?(/\AD\d/)

          map[item.rkts] << "toh#{item.ref.delete_prefix('D').downcase}"
        end
      end

      def resolve(edition, item, volumes, indexes, skips)
        label = "#{edition.sigla} #{item.ref || '(no ref)'}"
        if item.ref.nil?
          skips << "#{edition.name}: catalogue item with no <ref> (rkts #{item.rkts || 'none'}) — no edition " \
                   "number to key it"
          return nil
        end
        if item.locs.empty?
          skips << "#{label}: catalogue item with no <loc>"
          return nil
        end

        notes = []
        spans = item.locs.map do |loc|
          span = resolve_loc(loc, volumes, indexes, notes)
          unless span.is_a?(Hash)
            skips << "#{item.ref} #{loc.json}:#{loc.span} — #{span}"
            return nil
          end
          span
        end
        Resolved.new(edition: edition, item: item, spans: spans, note: notes.empty? ? nil : notes.join("; "))
      end

      # A span hash, or a String saying why the loc does not resolve.
      def resolve_loc(loc, volumes, indexes, notes)
        path = volumes[loc.json]
        return "volume e-text #{loc.json}.xml absent" unless path

        index = (indexes[path] ||= volume_index(path))
        starts, ends = RktsParser.span_candidates(loc.span)
        return "no start label in the catalogue span" if starts.empty?

        start = starts.filter_map { |candidate| index[:labels][candidate] }.first
        return "start #{starts.first} not in the e-text volume" unless start

        finish = resolve_end(loc, ends, index, notes)
        return finish if finish.is_a?(String)
        return "span runs backwards in the e-text volume" if finish && finish < start

        { "path" => path, "file" => File.basename(path), "json" => loc.json, "voln" => loc.voln,
          "span" => loc.span, "section" => loc.section, "start" => start, "end" => finish }
      end

      # The end index; nil for an open end (closed by close_open_ends); a
      # String when it does not resolve. An end folio beyond the e-text
      # volume's last folio runs to the volume end, noted.
      def resolve_end(loc, ends, index, notes)
        return nil if ends.empty?

        finish = ends.filter_map { |candidate| index[:labels][candidate] }.first
        return finish if finish

        wanted = RktsParser.folio_number(ends.first)
        last = RktsParser.folio_number(index[:last_label])
        return "end #{ends.first} not in the e-text volume" unless wanted && last && wanted > last

        notes << "catalogue end #{ends.first} (#{loc.json}) lies beyond the e-text volume's last line " \
                 "#{index[:last_label]}; the text is taken to the volume end"
        index[:last]
      end

      def volume_index(path)
        lines = RktsParser.read_volume(path)
        labels = {}
        lines.each_with_index { |line, i| labels[line.label] ||= i }
        { labels: labels, last: lines.size - 1, last_label: lines.last&.label }
      end

      # An open end runs to the next catalogued start in the same volume
      # (that line shared), else to the volume's last line.
      def close_open_ends(resolved, indexes)
        all = resolved.flat_map(&:spans)
        all.each do |span|
          next unless span["end"].nil?

          later = all.filter_map do |other|
            other["start"] if other["path"] == span["path"] && other["start"] > span["start"]
          end
          span["end"] = later.min || indexes.fetch(span["path"])[:last]
        end
      end

      # A line that ends one text and starts another belongs to both.
      def mark_shared_lines(resolved)
        spans = resolved.flat_map(&:spans)
        starts = spans.map { |span| [span["path"], span["start"]] }.tally
        ends = spans.map { |span| [span["path"], span["end"]] }.tally
        spans.each do |span|
          own = span["start"] == span["end"] ? 1 : 0
          span["shared_start"] = (ends.fetch([span["path"], span["start"]], 0) - own).positive?
          span["shared_end"] = (starts.fetch([span["path"], span["end"]], 0) - own).positive?
        end
      end

      def volume_skips(workdir, edition, items, volumes)
        catalogued = items.flat_map { |item| item.locs.map(&:json) }.uniq
        volumes.sort.filter_map do |json, path|
          if File.empty?(path)
            "#{relative(workdir, path)}: an empty volume file (#{edition.name}) — no text"
          elsif !catalogued.include?(json)
            "#{relative(workdir, path)}: no catalogue item names this #{edition.name} volume"
          end
        end
      end

      def relative(workdir, path)
        path.delete_prefix("#{File.expand_path(workdir)}/").delete_prefix("#{workdir}/")
      end

      def document_ref(workdir, entry, derge)
        item = entry.item
        spans = entry.spans.map { |span| span.except("path") }
        Nabu::DocumentRef.new(
          source_id: manifest.id,
          id: "urn:nabu:#{manifest.id}:#{slug(item.ref)}",
          path: File.expand_path(entry.spans.first["path"], workdir),
          metadata: { "spans" => spans, "document" => document_metadata(entry, spans, derge) }
        )
      end

      def slug(ref)
        ref.downcase.gsub(/\(([^)]*)\)/) { "-#{Regexp.last_match(1)}" }
      end

      def document_metadata(entry, spans, derge)
        item = entry.item
        edition = entry.edition
        meta = {
          "edition" => edition.name, "sigla" => edition.sigla, "ref" => item.ref, "rkts" => item.rkts,
          "derge_toh" => (derge[item.rkts] if item.rkts && derge.key?(item.rkts)),
          "title" => item.title, "sanskrit_title" => item.sanskrit_title,
          "section" => spans.first["section"], "volumes" => spans.map { |span| span["voln"] }.uniq,
          "loc" => spans.map { |span| "#{span['voln']}:#{span['span']}" },
          "span_note" => entry.note, "date" => edition.date, "imprint" => edition.imprint
        }
        meta.merge!(persons("translator", item.translators))
        meta.merge!(persons("revisor", item.revisors))
        meta.compact
      end

      def persons(role, list)
        return {} if list.empty?

        rids = list.map(&:rid)
        out = { "#{role}s" => list.map(&:name) }
        out["#{role}_rids"] = rids if rids.any?
        out
      end

      # -- parse -----------------------------------------------------------------

      def span_passages(dir, span, multi_volume)
        lines = volume_lines(File.join(dir, span["file"]))
        first = span["start"]
        last = span["end"]
        (first..last).filter_map do |i|
          line = lines[i]
          text = Nabu::Normalize.nfc(line.text).strip
          next if text.empty?

          annotations = {}
          annotations["volume"] = span["voln"] if multi_volume
          annotations["shared_line"] = true if (i == first && span["shared_start"]) || (i == last && span["shared_end"])
          label = RktsParser.passage_label(line.label)
          label = "#{span['voln']}.#{label}" if multi_volume
          { label: label, text: text, annotations: annotations }
        end
      end

      # The last two volumes read stay in memory: documents arrive in
      # catalogue order, so consecutive texts share a volume.
      def volume_lines(path)
        return @volume_lines[path] if @volume_lines.key?(path)

        @volume_lines.shift while @volume_lines.size >= 2
        @volume_lines[path] = RktsParser.read_volume(path)
      end

      def build_document(document_ref, passages, meta)
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
          title: meta["title"], metadata: meta.except("title")
        )
        seen = Hash.new(0)
        passages.each_with_index do |values, sequence|
          count = (seen[values[:label]] += 1)
          label = count > 1 ? "#{values[:label]}:b#{count}" : values[:label]
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{label}", language: LANGUAGE,
                                        text: values[:text], annotations: values[:annotations], sequence: sequence)
        end
        document
      end
    end
  end
end
