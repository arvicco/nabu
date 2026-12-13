# frozen_string_literal: true

require "nokogiri"

module Nabu
  module Adapters
    # The Digital Fragmenta Historicorum Graecorum (DFHG; University of
    # Leipzig, ed. Monica Berti; dfhg-project.org): Karl Müller's
    # Fragmenta Historicorum Graecorum (Paris, Didot, 1841–1873, five
    # volumes) as data — the fragments of 636 Greek historians, each
    # quotation with the WITNESS that preserves it (the source author and
    # passage, Müller's Latin lemma: "Ap. Plutarch. De malign. Herodot.
    # p. 869, A, B …"), the Greek (or Latin) quoted text, Müller's Latin
    # translation and his commentary, and the extant texts Müller printed
    # whole (Apollodorus' Bibliotheca, the Marmor Parium, Agathangelos …).
    #
    # == Fetch: six repositories, one breaker
    #
    # Upstream is six git repositories under github.com/dfhg-project —
    # volume_1, volume_2, volume_3, volume_4, volume_5_1, volume_5_2 (the
    # fifth volume's two parts). #fetch composes one GitFetch per repo
    # into canonical/dfhg/<repo>/ the way DharmaTamil does: every repo
    # prepared, ONE mass-deletion breaker over all their deletions, then
    # every repo merged, with per-repo ledger pins. The sparse cone is the
    # EpiDoc grain plus the README (licence provenance): /data/epidoc_xml/
    # and /README.md. Pure git trees — nothing is materialized beside
    # upstream's files.
    #
    # == Grains and reconciliation (census of the six master trees, 2026-12-13)
    #
    # Each repo serves the same records in two serializations, one file
    # per historian each, plus (volumes 1–3) a CSV concordance:
    # - data/epidoc_xml/<AUTHOR>.xml — EpiDoc, the edition's structure
    #   (volume > section > work > book > chapter divs, the printed page
    #   breaks) and every record: a fragment as <cit n> (<bibl> the
    #   witness, <quote> the text, <note type="translation"/"commentary">),
    #   an extant-text paragraph as <p n> (text + translation note). THE
    #   DOCUMENT GRAIN: 636 files (22 + 98 + 134 + 362 + 9 + 11) — the
    #   project's 636 historians; 8,213 <cit> — its 8,213 fragments —
    #   and 2,139 <p>; the <quote>s hold 593,085 whitespace words.
    # - data/xml/<AUTHOR>.xml — a flat <fragment>/<extant_text> export of
    #   the same database. REJECTED: it is the lossier serialization (635
    #   files — TITUS_POMPONIUS_ATTICUS.xml is a 47-byte malformed stub
    #   and others are missing; 8,162 fragment records against the
    #   EpiDoc's 8,213, 2,127 extant records against 2,139). Outside the
    #   sparse cone; a specimen in the fixture tree is counted by rule in
    #   #discovery_skips if one is ever present.
    # - lofts_cite_urns_dfhg<N>.csv (volumes 1–3) — LOFTS urn → CITE urn
    #   pairs; the CITE urn is a per-author running number that repeats
    #   (not an identity), so the concordance adds nothing the EpiDoc
    #   urns lack. Outside the cone.
    # Reconciliation (dry parse of the six full trees, 2026-12-13): 636
    # EpiDoc files = upstream's 636 historians → 552 documents + 84
    # skipped by rule — NAME-ONLY historians, every record of the file
    # empty (Anaxis of Boeotia: one <cit n=""> with no witness, text or
    # translation; Müller names the historian, nothing survives). 10,352
    # records (8,213 fragments = upstream's 8,213, + 2,139 extant-text
    # paragraphs) = 10,185 passages (8,049 fragment + 2,136 extant) + 83
    # empty records inside parsed files ("textless_records") + the 84 in
    # the skipped files. The quotations of the minted fragments hold
    # 593,085 whitespace words — upstream's own count, exactly.
    #
    # == Identity
    #
    # Document = one historian file, urn:nabu:dfhg:<LOFTS author id> —
    # the header's own CITE author urn (urn:cite:lofts:fhg.1.charon →
    # urn:nabu:dfhg:fhg.1.charon), derived from the path at discovery
    # (volume dir 5_1 → "5-1", the basename downcased with its dots
    # dropped: C._ACILIUS_GLABRIO → c_acilius_glabrio) and verified
    # against the header at parse (a mismatch quarantines). Passage =
    # one record, urn:nabu:dfhg:<the record's LOFTS urn> (the ref target's
    # urn, re-namespaced: …fhg.1.charon.charonis_fragmenta.persica:1).
    # Upstream gives ONE number to all the witnesses of one Müller
    # fragment (Acusilaus fr. 1 is quoted by Plato, the Theocritus
    # scholia and Damascius: three records, one LOFTS urn — 612 urns
    # repeat, over 1,513 records), so the second and later records under
    # one urn take ":w<k>" in document order (…genealogiae:1,
    # …genealogiae:1:w2, …genealogiae:1:w3) — the witness ordinal.
    #
    # == Languages and the translation layer
    #
    # Each record's text is the quotation (<quote>, or the <p>'s text):
    # Greek above all, Latin where the witness is a Latin author (Pliny,
    # Censorinus, Jerome …), and in volume 5 part 2 (Langlois' Armenian
    # historians) French. The language is read from the script (Greek
    # letters the majority → grc) and, for Latin-script text, French by
    # its accents and function words, else lat. Müller's Latin
    # translation rides the passage as annotation "translation" — the
    # annotation-held aligned layer (Nabu::TranslationKeys; the tamilex /
    # coptic-scriptorium shape: one rendering per passage, searchable
    # through `search --translations`). Where upstream gives NO quotation
    # but a rendering (Langlois' French for the Armenian originals
    # upstream does not carry; four Latin editorial lines in Nicolaus),
    # the rendering IS the passage text, flagged "text_is_translation"
    # (357 passages). Where only the witness survives (a bare pointer —
    # "Diogenes L. Prooem. §II de Aegyptiorum philosophia theologica." —
    # or a witness line that swallowed its quotation), the witness IS the
    # text, flagged "text_is_witness" (62). Records with nothing at all
    # mint nothing and are counted. Census of the 10,185 passages: grc
    # 9,195, lat 633, fra 357; 8,274 carry a translation (Latin, save the
    # Rosetta Stone's French).
    #
    # Per passage also: "witness" (the <bibl> — the source-author
    # citation, verbatim), "commentary", "fragment" / "paragraph"
    # (upstream's n), "record" (fragment | extant_text), "lofts_urn",
    # "page" (the printed FHG page: a <pb n> closes its page, so a record
    # takes the next break's n), and the enclosing div titles
    # ("section", "work", "book", "chapter", "work_section",
    # "sub_volume") verbatim.
    #
    # == Link policy toward cllg-freed (both kept)
    #
    # cllg-freed (the TLG E canon) carries 285 works whose TLG canon line
    # names "FHG <volume>, Ed. Müller" — the SAME printed edition, there
    # as continuous TLG text without witnesses, translation or fragment
    # numbers. Both sources are kept, neither defers: DFHG's gain is the
    # per-record structure (witness, stable fragment urn, Latin
    # translation, commentary, page) and the historians the TLG does not
    # carry from Müller. Dry census 2026-12-13 (the cllg-freed catalog
    # line's first name word against the DFHG file name's first token,
    # within the same FHG volume): 242 of the 285 works match a DFHG
    # historian (221 distinct DFHG files at first match; some names are
    # shared — four Andrones, six Asclepiadae in one volume); the other 43
    # are spelling variants (Androtion / ANDROTIO, Dinon / DINO,
    # Ber(oss)us / BEROSUS) and the TLG's bracketed pseudepigrapha. So
    # roughly 350–415 of DFHG's 636 historians have no FHG text in
    # cllg-freed at all. No cross-source link rows are minted; the two
    # are different witnesses of one printed edition, the cllg-freed
    # ↔ perseus-greek overlap posture.
    #
    # == Dates (composition class, declared coarse)
    #
    # The files carry no per-historian date. Müller arranged the volumes
    # chronologically and upstream's own volume descriptions state each
    # volume's span (the repo READMEs): volume 1 "from the 6th century
    # through the 2nd century BC" → [-600, -101]; volume 2 historians
    # "from 520 through 247 BC" → [-520, -247] (its three named whole
    # histories — Diodorus, Polybius, Dionysius of Halicarnassus — stand
    # outside that span and stay undated); volume 3 "from … 247 BC
    # through … 306 CE" → [-247, 306]; volume 4 "from … 306 CE through
    # the reign of … Phocas (602–610 CE)" → [306, 610]. These ride
    # "date" (class composition, basis "volume"), the cgpg per-volume
    # precedent. Volume 5's two parts state no span: undated, but every
    # document carries the printed volume's year ("edition_year", the
    # timeline's edition-class fallback).
    #
    # == License
    #
    # Every EpiDoc header: <licence target="http://creativecommons.org/
    # licenses/by-sa/4.0/">Available under a Creative Commons Attribution-
    # ShareAlike 4.0 International License</licence>; each README:
    # "Contents of the DFHG project are licensed under a Creative Commons
    # Attribution-ShareAlike 4.0 International License" → attribution.
    class Dfhg < Adapter
      SLUG = "dfhg"
      ORG_URL = "https://github.com/dfhg-project"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Digital Fragmenta Historicorum Graecorum (DFHG) — Müller's FHG with Latin translations",
        license: "CC BY-SA 4.0 (\"Available under a Creative Commons Attribution-ShareAlike 4.0 " \
                 "International License\" — every EpiDoc header and each repository README). Cite the " \
                 "DFHG project (ed. Monica Berti, University of Leipzig) and Müller's FHG",
        license_class: "attribution",
        upstream_url: ORG_URL,
        parser_family: "dfhg-epidoc"
      )

      # The six volume repositories, in volume order.
      REPOS = %w[volume_1 volume_2 volume_3 volume_4 volume_5_1 volume_5_2].freeze

      SPARSE = ["/data/epidoc_xml/", "/README.md"].freeze

      EPIDOC_DIR = File.join("data", "epidoc_xml")
      FLAT_DIR = File.join("data", "xml")

      # Upstream's volume spans (repo READMEs; class note), signed years.
      VOLUME_SPANS = {
        "volume_1" => [-600, -101],
        "volume_2" => [-520, -247],
        "volume_3" => [-247, 306],
        "volume_4" => [306, 610]
      }.freeze

      # The READMEs' wording for each span, verbatim — the "raw" of the date.
      VOLUME_SPAN_RAW = {
        "volume_1" => "19 authors dating from the 6th century through the 2nd century BC",
        "volume_2" => "historians from 520 through 247 BC",
        "volume_3" => "from the beginning of the reign of Ptolemy III in 247 BC through the " \
                      "beginning of the reign of Constantine the Great in 306 CE",
        "volume_4" => "from the beginning of the reign of Costantine the Great in 306 CE through " \
                      "the reign of the emperor Phocas (602-610 CE)"
      }.freeze

      # Volume 2's whole histories, named beside — not inside — its span.
      SPAN_EXCEPTIONS = %w[
        fhg.2.diodorus_siculus fhg.2.polybius_megalopolitanus fhg.2.dionysius_halicarnassensis
      ].freeze

      # The skip reason for a historian whose records are all empty.
      NAME_ONLY = "name-only historian (no record carries text, translation or witness)"

      DIV_TITLES = %w[sub_volume section work work_section book chapter].freeze

      # French by its accents (Müller's Latin writes circumflexed genitives —
      # Attacorûm, dîs, Italicôn — but never é/è/à/ç) or by three distinct
      # French function words (a Latin paragraph quoting one French map
      # title carries two).
      FRENCH_ACCENT = /[éèêàç]/i
      FRENCH_WORD = /\b(?:le|les|des|du|une|dans|avec|pour|sur|au|aux|elle|ses|son|été)\b/i
      FRENCH_WORDS_NEEDED = 3

      def self.manifest = MANIFEST

      def self.upstream_repo_urls = REPOS.map { |repo| "#{ORG_URL}/#{repo}" }

      # The record's language from its text (class note): grc when Greek
      # letters are the majority, else fra on French marks, else lat.
      def self.language_of(text)
        letters = text.scan(/\p{L}/)
        greek = letters.count { |letter| letter.match?(/\p{Greek}/) }
        return "grc" if greek * 2 > letters.size

        french?(text) ? "fra" : "lat"
      end

      def self.french?(text)
        return true if text.match?(FRENCH_ACCENT)

        text.scan(FRENCH_WORD).map(&:downcase).uniq.size >= FRENCH_WORDS_NEEDED
      end

      # The document id the path implies (class note: Identity).
      def self.author_id(path)
        volume = File.basename(File.dirname(path, 3)).delete_prefix("volume_").tr("_", "-")
        "fhg.#{volume}.#{File.basename(path, '.xml').downcase.delete('.')}"
      end

      def discover(workdir)
        return enum_for(:discover, workdir) unless block_given?

        epidoc_paths(workdir).each do |path|
          yield Nabu::DocumentRef.new(
            source_id: SLUG, id: "urn:nabu:#{SLUG}:#{self.class.author_id(path)}", path: path,
            metadata: { "repo" => File.basename(File.dirname(path, 3)) }
          )
        end
      end

      def discovery_skips(workdir)
        flat = repos.flat_map { |repo| Dir.glob(File.join(workdir, repo, FLAT_DIR, "*.xml")) }.sort
        notes = flat.map { |path| "#{relative(workdir, path)}: flat XML export (the rejected grain)" }
        DiscoverySkips.new(skipped_by_rule: flat.size, notes: notes)
      end

      def parse(document_ref)
        doc = Nokogiri::XML(SourceRead.utf8_file(document_ref.path, label: "dfhg"), &:strict)
        doc.remove_namespaces!
        verify_identity!(doc, document_ref)
        build_document(doc, document_ref)
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "#{document_ref.path}: malformed XML (#{e.message})"
      end

      def fetch(workdir, progress: nil, force: false)
        pulls = git_pulls(workdir, progress)
        pulls.each_value(&:prepare!)
        guard_mass_deletion!(workdir, pulls.values.flat_map(&:doomed_paths), force: force)
        pulls.each_value(&:complete!)
        shas = pulls.transform_values(&:head_sha)
        Nabu::FetchReport.new(sha: shas.values.last, fetched_at: Time.now,
                              notes: fetch_notes(shas, pulls),
                              repos: shas.to_h { |repo, sha| [repo_url_for(repo), sha] })
      rescue Nabu::Shell::Error => e
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      private

      # Seams for tests (the house local-git pattern).
      def repos = REPOS

      def repo_url_for(repo) = "#{ORG_URL}/#{repo}"

      def git_pulls(workdir, progress)
        repos.to_h do |repo|
          [repo, Nabu::GitFetch.new(
            repo_url: repo_url_for(repo), dir: File.join(workdir, repo),
            attic_dir: File.join(workdir, ATTIC_DIRNAME, repo), progress: progress, sparse: SPARSE
          )]
        end
      end

      def fetch_notes(shas, pulls)
        notes = shas.map { |repo, sha| "#{repo}=#{sha}" }.join(" ")
        atticked = pulls.values.sum { |pull| pull.atticked.size }
        atticked.positive? ? "#{notes} · atticked #{atticked} upstream-deleted file(s)" : notes
      end

      def epidoc_paths(workdir)
        repos.flat_map { |repo| Dir.glob(File.join(workdir, repo, EPIDOC_DIR, "*.xml")).sort }
      end

      def relative(workdir, path) = path.delete_prefix("#{workdir}/")

      def verify_identity!(doc, ref)
        cref = doc.at_xpath("//sourceDesc//author/ref/@cRef")&.value
        expected = "urn:cite:lofts:#{ref.id.delete_prefix("urn:nabu:#{SLUG}:")}"
        return if cref == expected

        raise Nabu::ParseError, "#{ref.path}: header author urn #{cref.inspect} ≠ the path's #{expected}"
      end

      def build_document(doc, ref)
        author_urn = ref.id.delete_prefix("urn:nabu:#{SLUG}:")
        records = Records.new(doc, urn_prefix: "urn:nabu:#{SLUG}:")
        passages = records.passages
        raise Nabu::DocumentSkipped.new("#{ref.path}: #{NAME_ONLY}", reason: NAME_ONLY) if passages.empty?

        document = Nabu::Document.new(
          urn: ref.id, language: majority_language(passages), canonical_path: ref.path,
          title: title(doc), metadata: metadata(doc, ref, author_urn, records)
        )
        passages.each { |passage| document << passage }
        document
      end

      def majority_language(passages)
        passages.map(&:language).tally.max_by { |language, count| [count, language == "grc" ? 1 : 0] }.first
      end

      def author_name(doc) = squeeze(doc.at_xpath("//sourceDesc//author/ref")&.text)

      def volume_label(doc) = squeeze(doc.at_xpath("//sourceDesc//biblScope[@unit='volume']")&.text)

      def title(doc)
        "#{author_name(doc)} — Fragmenta Historicorum Graecorum, #{volume_label(doc)}"
      end

      def metadata(doc, ref, author_urn, records)
        repo = ref.metadata["repo"]
        {
          "author" => author_name(doc),
          "lofts_urn" => "urn:cite:lofts:#{author_urn}",
          "volume" => volume_label(doc),
          "repo" => repo,
          "editor" => "Karl Müller",
          "edition_year" => doc.at_xpath("//sourceDesc//imprint/date")&.text&.strip,
          "internet_archive" => doc.at_xpath("//sourceDesc//biblStruct/ref/@target")&.value,
          "license" => squeeze(doc.at_xpath("//publicationStmt//licence")&.text),
          "sections" => records.titles("section"),
          "works" => records.titles("work"),
          "fragment_records" => records.counts["fragment"],
          "extant_text_records" => records.counts["extant_text"],
          "textless_records" => records.counts["textless"],
          "date" => volume_date(repo, author_urn)
        }.reject { |_, value| value.nil? || value == [] || value == "" }
      end

      def volume_date(repo, author_urn)
        span = VOLUME_SPANS[repo] or return nil
        return nil if SPAN_EXCEPTIONS.include?(author_urn)

        { "not_before" => span.first, "not_after" => span.last, "raw" => VOLUME_SPAN_RAW[repo],
          "basis" => "volume", "class" => "composition" }
      end

      def squeeze(text) = text.nil? ? nil : Nabu::Normalize.nfc(text.gsub(/\s+/, " ").strip)

      # The records of one EpiDoc file in document order (class note).
      class Records
        attr_reader :counts

        def initialize(doc, urn_prefix:)
          @doc = doc
          @urn_prefix = urn_prefix
          @counts = Hash.new(0)
          @titles = Hash.new { |hash, key| hash[key] = [] }
          @passages = nil
        end

        def passages = (@passages ||= walk)

        def titles(subtype)
          passages
          @titles[subtype].uniq
        end

        private

        # A <pb n="N"/> CLOSES printed page N (the flat export's per-record
        # page agrees: Charon fr. 1–5 sit before <pb n="32"/> and on p. 32),
        # so a record's page is the n of the next page break after it.
        def walk
          seen = Hash.new(0)
          records = []
          unpaged = []
          @doc.xpath("//body//*[self::pb or self::cit or self::p]").each do |node|
            if node.name == "pb"
              unpaged.each { |annotations| annotations["page"] = node["n"] }
              unpaged.clear
              next
            end

            built = record(node, seen)
            next @counts["textless"] += 1 unless built

            records << built
            unpaged << built[:annotations]
          end
          records.each_with_index.map do |built, sequence|
            Nabu::Passage.new(urn: built[:urn], language: Dfhg.language_of(built[:text]), text: built[:text],
                              annotations: built[:annotations].compact, sequence: sequence)
          end
        end

        def record(node, seen)
          kind = node.name == "cit" ? "fragment" : "extant_text"
          @counts[kind] += 1
          ref = node.at_xpath("./ref")
          lofts = ref["target"].to_s.split("#", 2).last
          original, translation = texts(node, ref)
          witness = clean(ref.at_xpath("./bibl")&.text)
          text = original || translation || witness
          return nil if text.nil?

          seen[lofts] += 1
          urn = "#{@urn_prefix}#{lofts.delete_prefix('urn:lofts:')}"
          urn += ":w#{seen[lofts]}" if seen[lofts] > 1
          { urn: urn, text: text, annotations: annotations_for(node, ref, kind, lofts, original, translation) }
        end

        def texts(node, ref)
          original = node.name == "cit" ? ref.at_xpath("./quote")&.text : ref.xpath("./text()").map(&:text).join(" ")
          [clean(original), clean(ref.at_xpath("./note[@type='translation']")&.text)]
        end

        # The record's layers (class note). The text's source decides the
        # flags: a quotation carries its translation beside it; a rendering
        # standing in for an absent quotation is flagged text_is_translation;
        # a bare witness standing in for both, text_is_witness.
        def annotations_for(node, ref, kind, lofts, original, translation)
          annotations = {
            "record" => kind,
            (kind == "fragment" ? "fragment" : "paragraph") => node["n"].to_s.strip.then { _1.empty? ? nil : _1 },
            "lofts_urn" => lofts,
            "witness" => clean(ref.at_xpath("./bibl")&.text),
            "commentary" => clean(ref.at_xpath("./note[@type='commentary']")&.text),
            "page" => nil
          }.merge(context(node))
          if original then annotations["translation"] = translation
          elsif translation then annotations["text_is_translation"] = true
          else
            annotations.delete("witness")
            annotations["text_is_witness"] = true
          end
          annotations
        end

        # The enclosing div titles, outermost first (class note).
        def context(node)
          node.ancestors("div").reverse.each_with_object({}) do |div, out|
            subtype = div["subtype"]
            next unless DIV_TITLES.include?(subtype)

            title = clean(div.at_xpath("./head//title | ./ab//title")&.text)
            next if title.nil?

            out[subtype] = title
            @titles[subtype] << title
          end
        end

        def clean(text)
          return nil if text.nil?

          squeezed = Nabu::Normalize.nfc(text.gsub(/\s+/, " ").strip)
          squeezed.match?(/\p{L}|\p{N}/) ? squeezed : nil
        end
      end
    end
  end
end
