# frozen_string_literal: true

require_relative "korp_jsonl_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # The VNSK adapter: Varhaisnykysuomen korpus, the Corpus of Early Modern
    # Finnish (Institute for the Languages of Finland, Kotus; distributed by
    # the Language Bank of Finland, Kielipankki — Korp version
    # urn:nbn:fi:lb-2016081203, metadata urn:nbn:fi:lb-20140730147,
    # resource page urn:nbn:fi:lb-2021050704). "Written Finnish from the
    # 19th century (mostly from the years between 1810 and 1880)": the
    # books, periodicals, newspapers and dictionaries of the decades in
    # which Finnish became a language of learning and administration —
    # Lönnrot's Kantele and Mehiläinen, Kivi's plays and novel, Juteini,
    # Gottlund, Topelius's folk-poem collections, Turun Viikko-Sanomat,
    # Oulun Viikko-Sanomia, Sanan Saattaja Viipurista, Suometar, Maamiehen
    # Ystävä, the almanac essays, schoolbooks and manuals, Ahlman's and
    # Europaeus's Swedish–Finnish lexicons, the terminology lists, and the
    # Grand Duchy's decrees in Finnish (1811–1897) — 10,015,396 tokens /
    # 780,812 Korp sentences / 783 texts in 93 subcorpora.
    #
    # == Upstream and grains (the acquisition route)
    #
    # The VKS route: no bulk download is served to plain fetchers (Kotus's
    # own kaino.kotus.fi answers every path with a Cloudflare challenge),
    # so Nabu::KorpFetch harvests the anonymous Korp JSON API (PUB) corpus
    # by corpus, sentence by sentence, and lands
    # texts/<CORPUS>/<source stem>.jsonl. Grains upstream serves:
    #   corpus (93 VNSK_* subcorpora, mostly one per author or periodical)
    #       — the harvest unit (a subdir)
    #   text (text_source, 783: one source file per printed work, volume,
    #       newspaper year or decree) — THE DOCUMENT
    #   paragraph (paragraph_id; p3 on most texts, i.e. the whole body) —
    #       carries no segmentation, not taken
    #   sentence_n (the corpus's own code: chapter/poem/item key,
    #       "Kantele1_1829-24", "TVS1820-4-3") — THE PASSAGE, a run of one
    #       code (KorpJsonlParser). Where a text's code never changes (the
    #       lexicons, one code per dictionary) or is absent (the decree
    #       shelf) each Korp sentence is its own passage — a lexicon line
    #       is one entry ("aakkoset *alfabet n.")
    #   Korp sentence — folded into its code's run, or the passage itself
    #       as above
    #   token — word only (no lemma or morphology in the Korp VNSK)
    # Nothing upstream serves is rejected: every corpus is in scope, every
    # text a document.
    #
    # == Reconciliation (census, 2026-12-23)
    #
    # corpus_info: 93 corpora, 10,015,396 tokens, 780,812 sentences;
    # struct_values text_source: 783 texts (asetus 511 · almanakka 37 ·
    # ahlqvist 20 · lonnrot 14 · kivi 12 · hannikainen 11 · tvs 11 ·
    # juteini 10 · the rest 1–7 each). One basename recurs across two
    # corpora (muistelmia1836, lonnrot and ticklen) and none within one,
    # so the per-corpus landing is collision-free. The harvest refuses a
    # page whose hit total differs from corpus_info, so accepted
    # documents = the texts served; the first real harvest re-states it.
    #
    # == Identity
    #
    #   document urn  urn:nabu:vnsk:<corpus>.<source stem>  (lowercased,
    #                 "_rdf" dropped, characters outside letters, digits,
    #                 "_" and "-" read "-": urn:nabu:vnsk:asetus.1882-_vp-_lopetuskasky)
    #   passage urn   <document urn>:<sentence_n, ":" read ".">, or
    #                 :s.<sentence_id> where the text splits by sentence
    #
    # == License
    #
    # EUPL v1.2. Kielipankki's Korp configuration for every VNSK corpus
    # (CSCfi/Kielipankki-korp-corpus-config, corpora/vnsk_*.yaml, read
    # 2026-12-23), verbatim: licence name "EUPL v. 1.2", description
    # "Euroopan unionin yleinen lisenssi v. 1.2 (EUPL)", licence page
    # urn:nbn:fi:lb-2024082108; the resource page: "All versions of this
    # resource are available publicly (PUB)". The VKS ruling (2026-10-21)
    # applies as written: license_class attribution with the share-alike
    # rider (EUPL is copyleft).
    #
    # == Axes
    #
    # date — the text's text_datefrom/text_dateto (YYYYMMDD) on the
    # :structured lane. Seventeen texts carry none: where the title states
    # a year "(1866)" it is the date; "(1800-luku)" / "(1860-luku)" read
    # as the century / decade; otherwise undated (Lönnrot's Valitut
    # teokset, one translation). author — the title's "Name:" head
    # ("Wikman: …", "Kivi, Aleksis: …"); a head marked "(suom.)" names the
    # TRANSLATOR (the corpus prefers originals but holds translations), one
    # marked "(toim.)" the EDITOR.
    # lect — fi throughout; the date band stages it (fi:emod 1810–1880 in
    # the registry; the decrees after 1880 stay bare fi). Swedish glosses
    # inside the lexicons and Swedish/Latin runs read fi (the Korp VNSK
    # carries no language spans — declared coarse). places — no place
    # field (imprint towns stay in the text) — unplaced.
    #
    # == fetch / sync policy
    #
    # The Korp harvest: ~780,000 sentences at 1,000 a request — a
    # measured-rate estimate of ~25–35 minutes off the VKS harvest
    # (167,400 sentences in 5m49s). Closed historical corpus (Korp
    # updated 2016) → sync_policy manual.
    class Vnsk < Nabu::Adapter
      BASE_URL = "https://www.kielipankki.fi/korp/api8"
      CORPORA = %w[AEJMELAEUS AHLHOLM AHLMAN_KIRJAT AHLMAN_SANASTOT AHLQVIST AKIANDER ALMANAKKA AMINOFF
                   ANONYYMI ASETUS AULEN BACKVALL BOCKER BONSDORFF BORENIUS BORG CAJAN CANNELIN CANTELL
                   CANTH CORANDER COSTIANDER DAHLBERG EDLUND EKLOF EUREN EUROPAEUS EUROPAEUS_SANASTOT
                   FABRITIUS FORSMAN FORSTROM FRIMAN FROSTERUS GOTTLUND GRANLUND HANNIKAINEN HJELT HORDH
                   HORNBORG IGNATIUS INGMAN INNAIN JUTEINI KECKMAN KEMELL KILPINEN KIVI KOSKINEN KROHN
                   LAGERVALL LANKELA LAVONIUS LILIUS_ANTON LILIUS_AUKUSTI LONNROT MALMBERG MEHILAINEN MELA
                   MEURMAN MMY MURMAN MUUT NYMAN OVS POLEN POPPIUS PUHUTTELIJA REIN ROOS SALMELAINEN
                   SALONIUS SANALUETTELOT SANDBERG SCHROTER SIRELIUS SKOGMAN SMTR SOHLBERG SOLDAN SSV
                   STAHLBERG TARVANEN TICKLEN TIKKANEN TOPELIUS TOPPELIUS TVS VARELIUS VIRSIKIRJA WALLIN
                   WIKMAN WIWOLIN YKSITT].map { |name| "VNSK_#{name}" }.freeze
      ATTRS = %w[word].freeze
      # The union of the subcorpora's structures (the decree shelf alone
      # carries sentence_type; Korp omits a structure a corpus lacks).
      STRUCTS = %w[text_source text_title text_datefrom text_dateto paragraph_id paragraph_type sentence_id
                   sentence_n sentence_type].freeze
      URN_PREFIX = "urn:nabu:vnsk:"
      LANGUAGE = "fi"
      # "Name: Title" — a head of at most 80 characters with no digit
      # (decree titles open with their year and name no author).
      TITLE_HEAD = /\A(?<head>[^:\d]{2,80}?):\s+\S/
      TRANSLATOR = /\s*\(suom\.[^)]*\)/
      EDITOR = /\s*\(toim\.[^)]*\)/
      TITLE_YEAR = /\((?<year>1[89]\d\d)\)\s*\z/
      TITLE_SPAN = /\((?<start>1[89]\d)0-luku\)/

      MANIFEST = Nabu::SourceManifest.new(
        id: "vnsk",
        name: "VNSK — Varhaisnykysuomen korpus, the Corpus of Early Modern Finnish (Kotus, via Kielipankki Korp)",
        license: "EUPL v1.2 (Kielipankki's Korp configuration for VNSK: licence \"EUPL v. 1.2\" — " \
                 "\"Euroopan unionin yleinen lisenssi v. 1.2 (EUPL)\", licence page " \
                 "urn:nbn:fi:lb-2024082108; Kielipankki category PUB). Copyleft: share-alike rider. " \
                 "Credit Varhaisnykysuomen korpus, Kotimaisten kielten keskus (Institute for the Languages " \
                 "of Finland), Kielipankki, urn:nbn:fi:lb-2016081203",
        license_class: "attribution",
        upstream_url: "https://urn.fi/urn:nbn:fi:lb-2021050704",
        parser_family: "korp-jsonl"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "Korp corpus_info (VNSK)", zip_url: "#{BASE_URL}/corpus_info?corpus=#{CORPORA.join(',')}",
          metadata_url: nil, state_subdir: "", liveness_only: true
        )]
      end

      # One ref per landed texts/<CORPUS>/<stem>.jsonl, sorted by urn.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        jsonl_paths(workdir).map { |path| ref(path) }.sort_by(&:id).each(&block)
      end

      def discovery_skips(workdir)
        root = File.join(workdir, KorpFetch::TEXTS_DIR)
        dirs = Dir.exist?(root) ? Dir.children(root).select { |d| File.directory?(File.join(root, d)) } : []
        stray = (dirs - CORPORA).sort
        Nabu::Adapter::DiscoverySkips.new(unrecognized: stray.size,
                                          notes: stray.map { |dir| "corpus outside the VNSK scope: #{dir}" })
      end

      def parse(document_ref)
        text = SourceRead.utf8_file(document_ref.path, label: "vnsk")
        units, rows = parser.parse(text, label: document_ref.path)
        meta = document_ref.metadata.merge(text_metadata(rows))
        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
                                      title: meta["title"] || meta["vnsk_source"], metadata: meta.except("title"))
        units.each_with_index do |unit, sequence|
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{unit.citation}", language: LANGUAGE,
                                        text: unit.text, annotations: unit.annotations, sequence: sequence)
        end
        document
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        result = Nabu::KorpFetch.sync!(
          base_url: BASE_URL, dir: workdir, attic_dir: File.join(workdir, ATTIC_DIRNAME),
          attrs: ATTRS, structs: STRUCTS, text_key: "text_source", progress: progress,
          guard: ->(doomed) { guard_mass_deletion!(workdir, doomed, force: force) }, **fetch_options
        )
        notes = ["harvested #{result.sentences} sentences / #{result.texts} texts from #{result.corpora.size} corpora",
                 attic_notes(result.atticked)].compact.join("; ")
        FetchReport.new(sha: result.sha, fetched_at: Time.now, notes: notes)
      rescue KorpFetch::Error => e
        raise Nabu::FetchError, "vnsk fetch failed into #{workdir}: #{e.message}"
      end

      private

      def fetch_options = { corpora: CORPORA }

      def parser
        @parser ||= KorpJsonlParser.new(code_key: "sentence_n", split_single_code: true, heading_types: %w[head])
      end

      def jsonl_paths(workdir)
        Dir.glob(File.join(workdir, KorpFetch::TEXTS_DIR, "*", "*.jsonl"))
      end

      def ref(path)
        corpus = File.basename(File.dirname(path))
        stem = Normalize.nfc(File.basename(path, ".jsonl")).delete_suffix("_rdf").downcase
                        .gsub(/[^\p{L}\p{N}_-]+/, "-")
        id = "#{URN_PREFIX}#{corpus.delete_prefix('VNSK_').downcase}.#{stem}"
        Nabu::DocumentRef.new(source_id: MANIFEST.id, id: id, path: File.expand_path(path),
                              metadata: { "language" => LANGUAGE, "korp_corpus" => corpus })
      end

      def text_metadata(rows)
        first = rows.first["structs"]
        meta = { "vnsk_source" => first["text_source"] }
        title = Normalize.nfc(first["text_title"].to_s.strip)
        unless title.empty?
          meta["title"] = title
          meta.merge!(head_person(title))
        end
        date = envelope(rows.map { |row| row["structs"] }) || title_date(title)
        meta["date"] = date if date
        meta
      end

      # The title's "Name:" head: an author, or — marked "(suom.)" — the
      # translator.
      def head_person(title)
        head = TITLE_HEAD.match(title)&.[](:head)&.strip
        return {} unless head

        role, marker = if head.match?(EDITOR) then ["editor", EDITOR]
                       elsif head.match?(TRANSLATOR) then ["translator", TRANSLATOR]
                       else ["author", nil]
                       end
        name = marker ? head.gsub(marker, "").strip : head
        name.empty? ? {} : { role => name }
      end

      def envelope(structs)
        froms = structs.map { |s| s["text_datefrom"].to_s[0, 4] }.grep(/\A\d{4}\z/).map { |y| Integer(y, 10) }
        tos = structs.map { |s| s["text_dateto"].to_s[0, 4] }.grep(/\A\d{4}\z/).map { |y| Integer(y, 10) }
        return nil if froms.empty? || tos.empty?

        { "not_before" => froms.min, "not_after" => tos.max, "raw" => "VNSK text_datefrom/text_dateto" }
      end

      # An undated text's own title: "(1866)" a year, "(1860-luku)" a
      # decade, "(1800-luku)" the century.
      def title_date(title)
        if (year = TITLE_YEAR.match(title))
          y = Integer(year[:year], 10)
          return { "not_before" => y, "not_after" => y, "raw" => "title: (#{y})" }
        end
        span = TITLE_SPAN.match(title)
        return nil unless span

        start = Integer("#{span[:start]}0", 10)
        width = (start % 100).zero? ? 99 : 9
        { "not_before" => start, "not_after" => start + width, "raw" => "title: (#{start}-luku)" }
      end
    end
  end
end
