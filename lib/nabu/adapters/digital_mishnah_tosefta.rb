# frozen_string_literal: true

require "fileutils"
require "json"

require_relative "source_read"
require_relative "digital_mishnah"
require_relative "digital_mishnah_tei_parser"

module Nabu
  module Adapters
    # digital-mishnah-tosefta: the Tosefta in the Digital Mishnah Project's
    # data repository (github.com/umd-mith/mishnah-data, tosefta/) — the
    # Vienna manuscript of the Tosefta (siglum S00040, "Text of Tosefta from
    # the Vienna MS"), transcribed word by word with the second hand's
    # deletions and additions tagged, prepared for the project's
    # Mishnah-Tosefta synopsis.
    #
    # == One clone, two sources
    #
    # The repository is cloned ONCE, by digital-mishnah (canonical/
    # digital-mishnah/). This source declares `requires: [digital-mishnah]`
    # and reads tosefta/ in that tree at parse time — the corpus-coranicum
    # sibling shape (architecture §5, the parse-time cross-source canonical
    # read), so the Mishnah's documents and addresses are untouched. Its
    # own canonical dir holds one materialized file, the pin record
    # (PIN_FILE: the clone's slug and the HEAD it was read at), written by
    # the offline fetch; a moved clone re-pins at this source's next sync.
    #
    # == The document and the passage
    #
    # One document per witness per tractate —
    # urn:nabu:digital-mishnah-tosefta:<siglum>:<tractate> — one passage
    # per halakhah, cited <chapter>.<halakhah> (…:S00040:berakhot:1.1), read
    # by the Mishnah witness parser (DigitalMishnahTeiParser) in word mode:
    # each <ab> xml:id is "<siglum>.<order>.<tractate>.<chapter>.
    # <halakhah>[b]" in the project's Tosefta numbering — the Tosefta's own
    # tractate order (Terumot 1.4 before Sheviit and Kilayim, Kelim in three
    # gates, no Avot/Tamid/Middot/Qinnim: 61 tractates, TRACTATES), not the
    # Mishnah's. The second copy a "b" suffix marks (S00040.3.7.1.14b) stays
    # on the citation ("1.14b"). Chapter heads ("פרק ב'") and the
    # end-of-tractate trailers ("סליק מסכתא דשבת") stand outside the
    # halakhot and are not text.
    #
    # The reading text is the Mishnah family's (DigitalMishnahTeiParser):
    # the second hand's deletions (delSpan … anchor) in ⟦…⟧, its additions
    # read through, a damage gap "[…]". Upstream's "?…?" around doubtful
    # letters ("?ב?תרומתן", 1,294 marks) is kept verbatim — canonical
    # means canonical.
    #
    # == The work it lines up with
    #
    # The held Sefaria Tosefta comes in two numberings: Lieberman's edition
    # ("The Tosefta according to codex Vienna", Zeraim through Bava Batra:
    # urn:nabu:sefaria:tosefta-berakhot-lieberman:he:…) and the Vilna
    # edition (tosefta-berakhot, English only). The Vienna witness IS
    # Lieberman's base text and shares his numbering — measured
    # 2026-12-21 on the held catalogue: per-chapter halakhah counts equal in
    # Peah, Kilayim, Maasrot, Maaser Sheni, Hallah, Orlah, Bikkurim,
    # Eruvin, Sheqalim, Rosh Hashanah, Taaniyot, Megillah, Moed Qatan,
    # Hagigah, Ketubot, Nedarim, Qiddushin, within one or two elsewhere
    # (the manuscript's lacunae). So each of those 33 tractates carries the
    # Lieberman segment in "tosefta_work" and joins that work in the
    # registry (Store::WorkRegistry, "tosefta:<segment>"). The 28 tractates
    # past Bava Batra name the Sefaria tractate they witness in
    # "tosefta_witness_of" (WITNESS_OF) and join it as a witness: the only
    # held version is the Vilna edition's partial English, whose numbering
    # the held data cannot confirm against Vienna's, so a shared numbering
    # is never claimed.
    #
    # == Upstream's delivery grains (tosefta/, censused 2026-12-21 at the
    # clone's commit 39389be)
    #
    # 127 files: tosefta/S00040.xml, the one witness file — THE ACCEPTED
    # GRAIN (61 tractates, 6,127 abs); tosefta/S00040/ (61 per-tractate
    # splits of it, no teiHeader: the same text again); tosefta/ref-t.xml
    # (the project's reference text — Vienna, its gaps filled from the
    # editio princeps P120724: a composite, not a witness) and its three
    # working copies ref-t-working.xml, ref-t-old.xml, ref-t-temp.xml;
    # tosefta/ref-t/ (61 per-tractate splits of the reference text).
    # Reconciliation: 1 witness file taken + 4 reference files + 61 + 61
    # split files skipped by rule = 127. Everything outside tosefta/ is the
    # Mishnah source's census.
    #
    # == The licence
    #
    # Read per file as for the Mishnah (DigitalMishnah.licence: the
    # stricter of the availability wording and link). No Tosefta file
    # states one — S00040.xml's publicationStmt has a publisher "TBA" and
    # no availability, and the repository has no LICENSE — so every
    # document is research_private (held for private research: never
    # served through the assistant interface, never redistributed), with
    # the note "no licence statement in the file". A file that one day
    # states a licence carries its class as license_override.
    #
    # == Dates and places
    #
    # The header names the manuscript only by its title (no msDesc, no
    # date, no place) and the project's witness list (mishnah/ref.xml)
    # does not list it: the documents stay undated and unplaced — the
    # asset carries nothing to mine.
    class DigitalMishnahTosefta < Nabu::Adapter
      CLONE_SLUG = DigitalMishnah::MANIFEST.id
      PIN_FILE = "digital-mishnah.pin.json"
      DIR = "tosefta"
      URN_PREFIX = "urn:nabu:digital-mishnah-tosefta:"
      LANGUAGE = DigitalMishnahTeiParser::LANGUAGE

      MANIFEST = Nabu::SourceManifest.new(
        id: "digital-mishnah-tosefta",
        name: "Digital Mishnah — the Tosefta: TEI transcription of the Vienna manuscript",
        license: "Per file (teiHeader availability; the repository has no LICENSE). The Tosefta files " \
                 "state no licence (S00040.xml: publisher \"TBA\", no availability) — held research_private " \
                 "(private research only, never served or redistributed); a file stating a Creative Commons " \
                 "licence would carry its class",
        license_class: "research_private",
        upstream_url: DigitalMishnah::REPO_URL,
        parser_family: "digital-mishnah-tei",
        credit: "Digital Mishnah Project — Hayim Lapin and the Joseph and Rebecca Meyerhoff Center for " \
                "Jewish Studies, University of Maryland (MITH); the Tosefta synopsis transcription of the " \
                "Vienna manuscript"
      )

      # The project's Tosefta numbering (S00040.xml's div2 n values): per
      # order, [title, slug, the Lieberman work segment or nil]. The title
      # is the Tosefta's own tractate name as the file gives it (Pisha,
      # Kippurim, Yom Tov, Taaniyot, Moed, Ahilot); the slug is the Mishnah
      # source's for the same tractate (pesahim, yoma, besah …), so one
      # tractate reads under one slug in both sources. The seder facet
      # values are the Mishnah source's.
      ORDERS = [
        ["Zeraim", "seder-zeraim", [
          %w[Berakhot berakhot tosefta-berakhot-lieberman], %w[Peah peah tosefta-peah-lieberman],
          %w[Demai demai tosefta-demai-lieberman], %w[Terumot terumot tosefta-terumot-lieberman],
          %w[Sheviit sheviit tosefta-sheviit-lieberman], %w[Kilayim kilayim tosefta-kilayim-lieberman],
          %w[Maaserot maaserot tosefta-maasrot-lieberman],
          ["Maaser Sheni", "maaser-sheni", "tosefta-maaser-sheni-lieberman"],
          %w[Hallah hallah tosefta-challah-lieberman], %w[Orlah orlah tosefta-orlah-lieberman],
          %w[Bikkurim bikkurim tosefta-bikkurim-lieberman]
        ]],
        ["Moed", "seder-moed", [
          %w[Shabbat shabbat tosefta-shabbat-lieberman], %w[Eruvin eruvin tosefta-eruvin-lieberman],
          %w[Pisha pesahim tosefta-pesachim-lieberman], %w[Sheqalim sheqalim tosefta-shekalim-lieberman],
          %w[Kippurim yoma tosefta-yoma-lieberman], %w[Sukkah sukkah tosefta-sukkah-lieberman],
          ["Yom Tov", "besah", "tosefta-beitzah-lieberman"],
          ["Rosh Hashanah", "rosh-hashanah", "tosefta-rosh-hashanah-lieberman"],
          %w[Taaniyot taanit tosefta-taanit-lieberman], %w[Megillah megillah tosefta-megillah-lieberman],
          ["Moed", "moed-qatan", "tosefta-moed-katan-lieberman"], %w[Hagigah hagigah tosefta-chagigah-lieberman]
        ]],
        ["Nashim", "seder-nashim", [
          %w[Yevamot yevamot tosefta-yevamot-lieberman], %w[Ketubot ketubot tosefta-ketubot-lieberman],
          %w[Nedarim nedarim tosefta-nedarim-lieberman], %w[Nazir nazir tosefta-nazir-lieberman],
          %w[Sotah sotah tosefta-sotah-lieberman], %w[Gittin gittin tosefta-gittin-lieberman],
          %w[Qiddushin qiddushin tosefta-kiddushin-lieberman]
        ]],
        ["Neziqin", "seder-nezikin", [
          ["Bava Qamma", "bava-qamma", "tosefta-bava-kamma-lieberman"],
          ["Bava Metsia", "bava-metsia", "tosefta-bava-metzia-lieberman"],
          ["Bava Batra", "bava-batra", "tosefta-bava-batra-lieberman"],
          ["Sanhedrin", "sanhedrin", nil], ["Makkot", "makkot", nil], ["Shevuot", "shevuot", nil],
          ["Eduyot", "eduyot", nil], ["Avodah Zarah", "avodah-zarah", nil], ["Horayot", "horayot", nil]
        ]],
        ["Qodashim", "seder-kodashim", [
          ["Zevahim", "zevahim", nil], ["Shehitat Hullin", "hullin", nil], ["Menahot", "menahot", nil],
          ["Bekhorot", "bekhorot", nil], ["Arakhin", "arakhin", nil], ["Temurah", "temurah", nil],
          ["Meilah", "meilah", nil], ["Keritot", "keritot", nil]
        ]],
        ["Toharot", "seder-tahorot", [
          ["Kelim Bava Qamma", "kelim-bava-qamma", nil], ["Kelim Bava Metsia", "kelim-bava-metsia", nil],
          ["Kelim Bava Batra", "kelim-bava-batra", nil], ["Ahilot", "ohalot", nil], ["Negaim", "negaim", nil],
          ["Parah", "parah", nil], ["Niddah", "niddah", nil], ["Miqvaot", "miqvaot", nil],
          ["Toharot", "toharot", nil], ["Makhshirin", "makhshirin", nil], ["Zavim", "zavim", nil],
          ["Yadayim", "yadayim", nil], ["Tevul Yom", "tevul-yom", nil], ["Uqtsin", "uqtsin", nil]
        ]]
      ].freeze

      # Past Bava Batra (no Lieberman volume): the Sefaria Tosefta tractate
      # each witnesses — the segment its urns carry (tosefta-sanhedrin …,
      # the Vilna-based edition). The witness joins that work as a WITNESS,
      # never as the same numbering: the held translation is partial and in
      # places numbered otherwise (live census 2026-12-28 — every held
      # reference exists in Vienna for Sanhedrin, Shevuot, Eduyot, Horayot,
      # Bekhorot, Niddah, Yadayim and Kelim Bava Metsia; not for Avodah
      # Zarah, Makkot, Parah, Zavim, Kelim Bava Qamma and Bava Batra). Five
      # tractates (Temurah, Meilah, Makhshirin, Tevul Yom, Uqtsin) have no
      # Sefaria text held: their segment is Sefaria's own slug for the
      # tractate, so a later load joins.
      WITNESS_OF = {
        "sanhedrin" => "tosefta-sanhedrin", "makkot" => "tosefta-makkot", "shevuot" => "tosefta-shevuot",
        "eduyot" => "tosefta-eduyot", "avodah-zarah" => "tosefta-avodah-zarah", "horayot" => "tosefta-horayot",
        "zevahim" => "tosefta-zevachim", "hullin" => "tosefta-chullin", "menahot" => "tosefta-menachot",
        "bekhorot" => "tosefta-bekhorot", "arakhin" => "tosefta-arakhin", "temurah" => "tosefta-temurah",
        "meilah" => "tosefta-meilah", "keritot" => "tosefta-keritot",
        "kelim-bava-qamma" => "tosefta-kelim-kamma", "kelim-bava-metsia" => "tosefta-kelim-metzia",
        "kelim-bava-batra" => "tosefta-kelim-batra", "ohalot" => "tosefta-oholot", "negaim" => "tosefta-negaim",
        "parah" => "tosefta-parah", "niddah" => "tosefta-niddah", "miqvaot" => "tosefta-mikvaot",
        "toharot" => "tosefta-tahorot", "makhshirin" => "tosefta-makhshirin", "zavim" => "tosefta-zavim",
        "yadayim" => "tosefta-yadayim", "tevul-yom" => "tosefta-tevul-yom", "uqtsin" => "tosefta-oktzin"
      }.freeze

      Tractate = Data.define(:order, :number, :order_name, :seder, :title, :slug, :work, :witness_of)

      # [order, tractate] => Tractate.
      TRACTATES = ORDERS.each_with_index.flat_map do |(order_name, seder, tractates), order_index|
        tractates.each_with_index.map do |(title, slug, work), index|
          tractate = Tractate.new(order: order_index + 1, number: index + 1, order_name: order_name, seder: seder,
                                  title: title, slug: slug, work: work,
                                  witness_of: work ? nil : WITNESS_OF.fetch(slug))
          [[tractate.order, tractate.number], tractate]
        end
      end.to_h.freeze

      # The reference text and its working copies (tosefta/ref-t*.xml).
      REFERENCE_FILE = /\Aref-t(?:-[a-z]+)?\.xml\z/
      REFERENCE_NOTE = "the project's reference text of the Tosefta (Vienna, its gaps filled from the editio " \
                       "princeps — a composite, not a witness) or a working copy of it"

      def self.manifest = MANIFEST

      def self.materialized_paths = [PIN_FILE]

      # No remote of its own: the fetch reads digital-mishnah's clone on
      # disk; the clone's liveness is that source's probe.
      def self.upstream_repo_urls = []

      # +clone_dir+ exists for the tests; no-arg construction reads
      # canonical/digital-mishnah beside the workdir.
      def initialize(clone_dir: nil)
        super()
        @clone_dir = clone_dir
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        census(workdir)[:refs].each(&block)
      end

      def discovery_skips(workdir)
        found = census(workdir)
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: found[:skipped_count], unrecognized: found[:unknown].size,
                                          notes: found[:skipped] + found[:unknown])
      end

      def parse(document_ref)
        meta = document_ref.metadata
        tractate = TRACTATES.fetch([meta.fetch("order"), meta.fetch("tractate")])
        witness = witness(document_ref.path)
        licence = DigitalMishnah.licence(witness.header)
        klass = licence&.klass || DigitalMishnah::UNLICENSED_CLASS

        units = witness.units.select { |unit| [unit.order, unit.tractate] == [tractate.order, tractate.number] }
        citable, textless = units.partition { |unit| !unit.text.empty? && !CelticLeiden.gap_only?(unit.text) }
        metadata = document_metadata(tractate, witness.header, meta.fetch("siglum"), licence)
        metadata["textless_units"] = textless.size unless textless.empty?
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
          title: title(tractate, witness.header), metadata: metadata,
          license_override: klass == MANIFEST.license_class ? nil : klass
        )
        append_passages(document, citable)
        raise ParseError, "#{document_ref.path}: no text for Tosefta #{tractate.title}" if document.empty?

        document
      end

      # Offline: verify the digital-mishnah clone holds tosefta/ and record
      # the HEAD it is read at (PIN_FILE).
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        dir = clone(workdir)
        unless File.directory?(File.join(dir, DIR))
          raise Nabu::FetchError, "#{manifest.id}: the #{CLONE_SLUG} clone has no #{DIR}/ at #{dir} — sync " \
                                  "#{CLONE_SLUG} first (this source reads its tree; requires: [#{CLONE_SLUG}])"
        end
        sha = head(dir)
        FileUtils.mkdir_p(workdir)
        File.write(File.join(workdir, PIN_FILE), "#{JSON.generate('source' => CLONE_SLUG, 'sha' => sha)}\n")
        Nabu::FetchReport.new(sha: sha, fetched_at: Time.now,
                              notes: ["read from canonical/#{CLONE_SLUG} at #{sha[0, 12]}"])
      end

      private

      def clone(workdir) = File.expand_path(@clone_dir || File.join(workdir, "..", CLONE_SLUG))

      def head(dir)
        Nabu::Shell.run("git", "-C", dir, "rev-parse", "HEAD").strip
      rescue Nabu::Shell::Error => e
        raise Nabu::FetchError, "#{manifest.id}: #{dir} is not a git checkout (#{e.message.lines.first&.strip})"
      end

      # The parsed witness file, memoized for the file most recently read.
      def witness(path)
        @witness = [path, DigitalMishnahTeiParser.new(words: true).parse(path)] unless @witness&.first == path
        @witness.last
      end

      # {refs:, skipped:, skipped_count:, unknown:} over the clone's
      # tosefta/, memoized per directory.
      def census(workdir)
        dir = File.join(clone(workdir), DIR)
        (@census ||= {})[dir] ||= begin
          found = { refs: [], skipped: [], skipped_count: 0, unknown: [] }
          scan(dir, found) if File.directory?(dir)
          found[:refs].sort_by!(&:id)
          found
        end
      end

      def scan(dir, found)
        Dir.children(dir).reject { |name| name.start_with?(".") }.sort.each do |name|
          path = File.join(dir, name)
          if File.directory?(path)
            scan_split_dir(path, name, found)
          elsif name.match?(REFERENCE_FILE)
            skip(found, "#{DIR}/#{name}: #{REFERENCE_NOTE}")
          elsif name.end_with?(".xml")
            scan_witness(path, name, found)
          else
            found[:unknown] << "#{DIR}/#{name}: not a witness file"
          end
        end
      end

      def scan_split_dir(path, name, found)
        files = Dir.glob("**/*", base: path).count { |relative| File.file?(File.join(path, relative)) }
        reason = if name == "ref-t"
                   "the reference text split per tractate"
                 elsif File.file?(File.join(File.dirname(path), "#{name}.xml"))
                   "per-tractate splits of the witness file #{name}.xml (the same text again)"
                 end
        note = "#{DIR}/#{name}/: #{files} file#{'s' unless files == 1}"
        reason ? skip(found, "#{note} — #{reason}", count: files) : found[:unknown] << "#{note} unrecognized"
      end

      def skip(found, note, count: 1)
        found[:skipped] << note
        found[:skipped_count] += count
      end

      def scan_witness(path, name, found)
        siglum = name.delete_suffix(".xml")
        text = SourceRead.utf8_file(path, label: manifest.id)
        return found[:unknown] << "#{DIR}/#{name}: no teiHeader" unless DigitalMishnahTeiParser.header_of(text)

        groups, unreferenced = tractate_groups(text)
        unless unreferenced.zero?
          skip(found, "#{DIR}/#{name}: #{unreferenced} body <ab> without a halakhah reference — not citable",
               count: unreferenced)
        end
        groups.each do |(order, number), count|
          tractate = TRACTATES[[order, number]]
          if tractate.nil?
            skip(found, "#{DIR}/#{name}: #{order}.#{number} is no tractate of the project's Tosefta numbering " \
                        "(#{count} ab)")
            next
          end
          found[:refs] << Nabu::DocumentRef.new(
            source_id: manifest.id, id: "#{URN_PREFIX}#{siglum}:#{tractate.slug}", path: File.expand_path(path),
            metadata: { "siglum" => siglum, "order" => order, "tractate" => number }
          )
        end
      end

      # { [order, tractate] => ab count } over the body's live abs, and the
      # count of body abs whose id is no reference.
      def tractate_groups(text)
        body = text.sub(%r{\A.*?</teiHeader>}m, "").gsub(/<!--.*?-->/m, "")
        groups = Hash.new(0)
        unreferenced = 0
        body.scan(/<ab\b([^>]*)>/) do |(attributes)|
          reference = DigitalMishnahTeiParser.reference(attributes[/xml:id="([^"]*)"/, 1])
          reference ? groups[reference.first(2)] += 1 : unreferenced += 1
        end
        [groups, unreferenced]
      end

      def title(tractate, header)
        witness_title = DigitalMishnah.folded(header.at_xpath(".//titleStmt/title"))
        ["Tosefta #{tractate.title}", witness_title].compact.join(" — ")
      end

      def document_metadata(tractate, header, siglum, licence)
        {
          "siglum" => siglum,
          "witness_title" => DigitalMishnah.folded(header.at_xpath(".//titleStmt/title")),
          "genre" => "Tosefta",
          "tractate" => tractate.title,
          "order_name" => tractate.order_name,
          "dm_ref" => "#{tractate.order}.#{tractate.number}",
          "tosefta_work" => tractate.work,
          "tosefta_witness_of" => tractate.witness_of,
          "licence" => licence&.statement,
          "licence_note" => licence ? nil : DigitalMishnah::UNLICENSED_NOTE,
          "licence_link" => licence&.link,
          "facets" => { "seder" => { "value" => tractate.seder, "raw" => tractate.order_name } }
        }.compact
      end

      def append_passages(document, units)
        seen = {}
        units.each do |unit|
          if seen[unit.citation]
            raise ParseError, "#{document.canonical_path}: halakhah #{unit.citation} occurs twice in #{document.urn}"
          end

          seen[unit.citation] = true
          document << Nabu::Passage.new(urn: "#{document.urn}:#{unit.citation}", language: LANGUAGE,
                                        text: unit.text, sequence: document.size, annotations: unit.annotations)
        end
      end
    end
  end
end
