# frozen_string_literal: true

require "json"
require "yaml"

module Nabu
  module Store
    # The work registry: one work across the documents that hold it. The
    # library holds the Iliad four times in Greek (Perseus, the CLLG
    # Thesaurus edition, GLAUx, Diorisis) beside Perseus' English, and
    # nothing in a document row says they are one work. This builder files
    # every live document under the work its OWN held identifiers name, and
    # records the role each holding plays — edition, witness, translation
    # or excerpt — in two derived tables (migration 058): `works` and
    # `work_documents`.
    #
    # == Where the identity comes from
    #
    # Identifiers the held data already carries, never a title match:
    # - CTS works: every `urn:cts:<namespace>:<group>.<work>.<edition>`
    #   document (Perseus, First1KGreek, the CLLG editions, PTA, Formulae,
    #   the Perseus treebanks) files under "cts:<group>.<work>". GLAUx's
    #   urn is the TLG number ("0012-001" → tlg0012.tlg001; a split
    #   "0007-051a" is an excerpt of tlg0007.tlg051), Diorisis states it in
    #   tlg_author/tlg_id, PTA in tlg (beside its own pta urn), LASLA's code
    #   maps through the same table the same-sentence identity reads
    #   (config/same_sentence.yml lasla_works).
    # - New Testament book codes: SBLGNT, Nestle 1904 (macula-greek),
    #   OpenGNT, the STEPBible TAGNT, the Robinson–Pierpont Byzantine text
    #   and Tischendorf's eighth edition mint one document per book under
    #   one shared code ("urn:nabu:sblgnt:matt"); the TLG numbers the 27
    #   books in canonical order (tlg0031.tlg001 Matthew … tlg027
    #   Revelation), so the code names the CTS work (NT_BOOKS).
    # - Patristic clavis numbers: PTA's cpg and Pinakes oeuvre id, the
    #   Sources Chrétiennes volumes' CPG and pinakes identifiers.
    # - Tohoku numbers: the Degé Kangyur/Tengyur text and 84000's English
    #   translation carry the same toh number in their urns.
    # - Trismegistos text numbers (tm_nr / tm / Trismegistos fields, and
    #   "tm:" entries in a record's related list) join the editions of one
    #   inscription or papyrus across EDH, EDR, the papyri, I.Sicily and
    #   the rest.
    # - Record cross-references a source states as the SAME text in another
    #   database (RELATED_SOURCES: I.Sicily's EDCS/EDR/EDH numbers, IRT's
    #   EDH number, eBL/Achemenet/Oracc/MTAAC pointing at the CDLI tablet
    #   record) join that record. Other sources' related lists (ETCSL's
    #   cross-references to other compositions) are references, not
    #   identity, and join nothing.
    # - Mishnah tractates: Sefaria files each tractate per version under the
    #   work segment of its urn (urn:nabu:sefaria:mishnah-berakhot:he:…,
    #   pirkei-avot for Avot), and every Digital Mishnah witness document
    #   names the same segment in its "mishnah_work" — so the printed
    #   versions, the translations and the manuscript witnesses of one
    #   tractate are one work, "mishnah:<segment>". The work's language is
    #   hbo by rule (three English versions of a tractate never outvote it).
    # - Tosefta tractates, the same way: Sefaria's Tosefta urns file under
    #   their work segment ("tosefta:tosefta-berakhot-lieberman" — the
    #   Lieberman edition and the Vilna edition are separate segments with
    #   separate numberings, never merged), and a Digital Mishnah Tosefta
    #   witness names the segment whose numbering it shares in its
    #   "tosefta_work" (the Vienna manuscript: Lieberman's, Zeraim through
    #   Bava Batra). Language hbo by rule.
    # - CDLI P-numbers: an Oracc edition of tablet P500443 and CDLI's own
    #   record are one tablet. A tablet that names a Q-number composite
    #   (CDLI "Lexical 000002, ex. 065") is that composite's WITNESS — it
    #   joins the composite's work without merging it with the other
    #   compositions the same tablet may carry.
    # - Cameron numbers (Old English): the DOE corpus's header idno, ASPR's
    #   poem id (its Waldere pair mapped onto the DOE numbering,
    #   ASPR_CAMERON) and a YCOE Text Information record naming ONE number
    #   ("cameron:A3.6"). A YCOE file bundling several texts (a list or a
    #   range) and ASPR's per-piece Paris Psalter, Meters and psalm
    #   fragments (A5.x, A6.x, A24.x, where DOE holds one text each) join
    #   nothing — part and whole, declared coarse.
    # - Syriaca.org work numbers: a Digital Syriac Corpus document names
    #   its own work (title/@ref) and the series ladder above it
    #   (parent_work_refs, nearest first). Its own work files under
    #   "syriaca:<n>" like any shared identifier; its NEAREST parent makes
    #   it an EXCERPT of that work, joined without being unioned with the
    #   parent's other parts (the composite-witness mechanism), the work
    #   titled by the parent title the documents carry. The outer rungs
    #   of the ladder file nothing. Measured on the live catalogue
    #   (read-only dry run, 2026-12-20): 27 works, 590 of the 632 held
    #   documents filed (588 excerpts of 25 series — the Ascetic
    #   Discourses 93, Narsai's homilies 81, the Hymns on Nisibis 73 … —
    #   and two works held twice).
    # - Jonas numbers (Old French): the Geste corpus's TEI files carry the
    #   IRHT Jonas repertory's work number (TEI/@corresp "jns5643", metadata
    #   "jonas"), so the digitized editions and fresh manuscript
    #   transcriptions of one chanson de geste — eleven witnesses of Garin
    #   le Lorrain, four of Otinel — are one work, "jonas:<n>". Their titles
    #   are "<poem> — <witness>", so the work takes the poem's name (the
    #   commonest part before the dash), never one witness's subtitle.
    # - The Online Critical Pseudepigrapha files every version of a work
    #   (1 Enoch in Ge'ez, Aramaic, Greek and Latin) under the work its own
    #   file is ("ocp:1En"); a Greek version the TLG canon numbers carries
    #   that number too (metadata tlg, verified against the held CLLG and
    #   First1K editions), joining their editions.
    # Where the data cannot say it, config/works.yml declares a holder
    # under a work key with its role and the evidence (the DCLP papyri of
    # the Iliad, the Arabic and Polish Iliads).
    #
    # Documents sharing an identifier are one work, transitively; a work
    # held by one document only is not registered (nothing to connect).
    # The Taishō numbers CBETA carries have no second holder in the
    # library today, so no CBETA work registers — declared coarseness.
    #
    # == Roles
    #
    # declared role > witness (a tablet of a composite) > excerpt (GLAUx's
    # split documents, LASLA's one-book documents) > translation (a holding
    # whose language is not the work's) > edition. The work's language is its CTS text group's
    # (tlg/pta → grc, phi/stoa → lat), else the commonest language among
    # holdings outside the translation-only sources (84000).
    #
    # == Cost
    #
    # One temp table of identifier rows filled per rule — SQL json_extract
    # over the declared sources' documents, a document-urn GLOB, one pass
    # over the declared related lists — then a grouped query keeps the
    # identifiers two documents share, a union over those, one keyed read
    # of the linked documents, and a wholesale rewrite of the two tables.
    # No passage is read. Rebuilt in every builder pass.
    module WorkRegistry
      WORKS = :works
      HOLDINGS = :work_documents
      TOKENS = :work_identity_tokens
      # commentary: a work of its own declared to comment on the work it
      # joins (Michael of Ephesus on the Nicomachean Ethics) — it joins as a
      # JOINING kind, so its own work and the commented one never merge.
      ROLES = %w[edition witness translation excerpt commentary].freeze
      CONFIG_PATH = File.expand_path("../../../config/works.yml", __dir__)

      # Sources whose every document is a translation (84000 translates the
      # Kangyur and Tengyur into English).
      TRANSLATION_SOURCES = %w[e84000].freeze

      # Trismegistos fields, by the sources that carry them.
      TM_FIELDS = {
        "$.tm_nr" => %w[edh edr papyri-ddbdp edb elephantine kyprianos],
        "$.tm" => %w[isicily damos usep itant riig]
      }.freeze

      # A single-record pointer into another database, stated as the same
      # text: source => { json path => urn template }.
      POINTER_FIELDS = {
        "isicily" => { "$.edcs" => "urn:nabu:edcs:%s" },
        "irt" => { "$.edh" => "urn:nabu:edh:hd%s" }
      }.freeze

      # Sources whose related list names the SAME text in another database.
      RELATED_SOURCES = %w[papyri-ddbdp ceipom isicily usep itant tir ashli irt ircyr
                           coptic-scriptorium achemenet ebl oracc cdli mtaac].freeze
      # The related-urn targets that are a text record (CDLI seal S-numbers
      # are other objects and join nothing).
      RECORD_URN = /\Aurn:nabu:(?:edh:hd\d+|edcs:\d+|edr:edr\d+|cdli:[pq]\d+|oracc:[^:]+:[PQ]\d+)\z/
      COMPOSITE_URN = /\Aurn:nabu:cdli:q\d+\z/

      # Sources read row by row in Ruby (small; their identity lives in the
      # urn or a metadata field a rule decodes).
      RUBY_SOURCES = %w[glaux diorisis lasla pta cllg-sc derge-kangyur derge-tengyur e84000
                        coptic-scriptorium oracc doec aspr ycoe
                        sblgnt macula-greek opengnt stepbible-tagnt rp-byzantine tischendorf ocp
                        digital-mishnah geste digital-mishnah-tosefta].freeze
      # Cameron's number for one Old English text ("A3.6", "B14.32",
      # "B2.4.2.A"): a YCOE record naming a list or a range bundles several
      # texts in one file and joins nothing.
      CAMERON = /\A[A-F]\d+(?:\.\d+)*(?:\.[A-Z])?\z/
      # ASPR numbers the two Waldere fragments A8.1 / A8.2 where the DOE
      # corpus numbers them A8 / A8.1 (the first lines agree: "Hyrde hyne
      # georne" is ASPR A8.1 and DOE A8) — mapped, never joined by the
      # colliding A8.1.
      ASPR_CAMERON = { "A8.1" => "A8", "A8.2" => "A8.1" }.freeze
      # The per-book New Testament editions and the book codes their urns
      # share, in the TLG's canonical order: the code at index i is
      # tlg0031.tlg(i+1) (the CLLG editions' titles: tlg001 Evangelium
      # secundum Matthaeum … tlg027 Apocalypsis Joannis).
      NT_BOOK_SOURCES = %w[sblgnt macula-greek opengnt stepbible-tagnt rp-byzantine tischendorf].freeze
      NT_BOOKS = %w[matt mark luke john acts rom 1cor 2cor gal eph phil col 1thess 2thess 1tim 2tim titus phlm
                    heb jas 1pet 2pet 1john 2john 3john jude rev].freeze
      # The Sefaria urns of the Mishnah's tractates (the work segment is the
      # urn's fourth field); a commentary ("bartenura-on-mishnah-…") is not
      # matched.
      SEFARIA_MISHNAH_GLOBS = ["urn:nabu:sefaria:mishnah-*", "urn:nabu:sefaria:pirkei-avot:*"].freeze
      MISHNAH_WORK = /\A(?:mishnah-[a-z-]+|pirkei-avot)\z/
      # The Sefaria urns of the Tosefta's tractates, both editions.
      SEFARIA_TOSEFTA_GLOB = "urn:nabu:sefaria:tosefta-*"
      TOSEFTA_WORK = /\Atosefta-[a-z-]+\z/
      # Work families whose language is fixed by rule, not by the tally.
      FAMILY_LANGUAGE = { "mishnah" => "hbo", "tosefta" => "hbo" }.freeze
      # Work families whose holdings are titled "<work> — <holding>" (the
      # Jonas chansons de geste "<poem> — <witness>", the Mishnah and the
      # Tosefta "<tractate> — <version>", the Pseudepigrapha "<work> —
      # <version or excerpting work>"): the work takes the part BEFORE the
      # dash. Everywhere else the dash parts an author from a title
      # ("Homer — Iliad") and the part after it is the work's.
      HEAD_TITLE_FAMILIES = %w[jonas mishnah ocp tosefta].freeze
      CTS_URN = /\Aurn:cts:[^:]+:([^.:]+)\.([^.:]+)\./
      CANONICAL_GROUP = /\A(?:tlg|phi|stoa)\d/
      GROUP_LANGUAGE = { "tlg" => "grc", "pta" => "grc", "phi" => "lat", "stoa" => "lat" }.freeze
      # Key preference: the family a work is filed under when its holdings
      # carry several identifiers.
      FAMILY_RANK = %w[declared cts toh cpg pinakes syriaca composite tm record phi].freeze

      # The Digital Syriac Corpus's Syriaca.org work refs (an empty
      # ".../work/" ref, on nine held documents, names nothing).
      SYRIACA_SOURCE = "syriac-corpus"
      SYRIACA_WORK = %r{\Ahttps?://syriaca\.org/work/(\d+)\z}

      Holder = Data.define(:key, :urn, :role, :evidence)
      Declared = Data.define(:holders)
      Summary = Data.define(:works, :documents, :by_family, :declared, :declared_missing, :conflations,
                            :seconds) do
        def initialize(declared_missing: [], conflations: 0, **) = super
      end

      module_function

      def available?(catalog)
        catalog.table_exists?(WORKS) && catalog.table_exists?(HOLDINGS)
      end

      # The ruled exceptions (config/works.yml): works: { key => [ {urn,
      # role, evidence}, … ] }. Validated loudly: an unknown role or a
      # holder without its evidence is a config error.
      def load_declared(path = CONFIG_PATH)
        config = File.file?(path) ? YAML.safe_load_file(path) : nil
        works = (config || {}).fetch("works", nil) || {}
        holders = works.flat_map do |key, entries|
          Array(entries).map { |entry| declared_holder(path, key.to_s, entry) }
        end
        Declared.new(holders: holders)
      end

      def declared_holder(path, key, entry)
        urn, role, evidence = entry.values_at("urn", "role", "evidence").map { |value| value.to_s.strip }
        unless ROLES.include?(role)
          raise ValidationError, "#{path}: #{key} #{urn}: role #{role.inspect} is not one of #{ROLES.join(', ')}"
        end
        raise ValidationError, "#{path}: #{key}: a holder needs a urn and its evidence" if urn.empty? || evidence.empty?

        Holder.new(key: key, urn: urn, role: role, evidence: evidence)
      end

      # Re-derive both tables wholesale. Returns a Summary.
      def rebuild!(catalog:, declared: load_declared)
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        catalog.synchronize do
          catalog.create_table!(TOKENS, temp: true) do
            Integer :document_id, null: false
            String :token, null: false
            String :kind, null: false
          end
          builder = Build.new(catalog, declared)
          summary = builder.run
          catalog.drop_table?(TOKENS)
          summary.with(seconds: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)
        end
      end

      # "works: 2 works · 7 documents (cts 1, tm 1) · declared 1 · 0.4s"
      def report_line(summary)
        families = summary.by_family.sort_by { |family, count| [-count, family] }
                                    .map { |family, count| "#{family} #{count}" }.join(", ")
        line = "works: #{summary.works} works · #{summary.documents} documents"
        line << " (#{families})" unless families.empty?
        line << " · declared #{summary.declared}"
        line << " (#{summary.declared_missing.size} not held)" unless summary.declared_missing.empty?
        line << " · #{summary.conflations} carrying two canonical CTS works" if summary.conflations.positive?
        line << " · #{format('%.1f', summary.seconds)}s"
        line
      end

      # The family a work key belongs to (the summary's tally).
      def family(key)
        return "composite" if key.match?(COMPOSITE_URN)
        return "record" if key.start_with?("urn:")

        key.split(":", 2).first
      end

      # A title or identifier folded for lookup — the same-sentence title
      # fold (marks, case and punctuation dropped), so the query side folds
      # identically.
      def fold(text) = SentenceIdentity.fold_title(text)

      # One build: the token pass, the union, the write.
      class Build
        # One work in the making: its documents (joined by shared
        # identifiers), its witnesses (document => the composite token) and
        # the witness tokens it answers to.
        Component = Struct.new(:documents, :witnesses, :tokens)

        # Token kinds that join a work without unioning it: a composite's
        # witness and a Syriaca parent work's part.
        JOINING_KINDS = %w[witness part commentary].freeze

        def initialize(catalog, declared)
          @catalog = catalog
          @declared = declared
          @excerpts = Set.new
          @parts = Set.new
          @part_titles = {}
          @declared_roles = {}
          @commentaries = Set.new
          @declared_missing = []
          @source_ids = catalog[:sources].select_hash(:slug, :id)
        end

        def run
          collect_tokens
          components = union
          write(components)
        end

        private

        def tokens = @catalog[TOKENS]

        def live(slugs = nil)
          dataset = @catalog[:documents].where(Sequel[:documents][:withdrawn] => false)
          slugs ? dataset.where(Sequel[:documents][:source_id] => @source_ids.values_at(*slugs).compact) : dataset
        end

        def insert(rows)
          rows.each_slice(5_000) { |slice| tokens.import(%i[document_id token kind], slice) }
        end

        # -- the identifier rows ----------------------------------------------

        def collect_tokens
          insert(live.where(Sequel.lit("documents.urn GLOB 'urn:cts:*'")).select_map(%i[id urn]).filter_map do |id, urn|
            group, work = CTS_URN.match(urn)&.captures
            [id, "cts:#{group}.#{work}", "same"] if group
          end)
          ruby_rules
          sefaria_mishnah
          tm_fields
          pointer_fields
          related_lists
          syriaca_works
          declared_holders
          self_urns
        end

        def ruby_rules
          rows = live(RUBY_SOURCES).join(:sources, id: :source_id)
                                   .select_map([Sequel[:documents][:id], Sequel[:documents][:urn],
                                                Sequel[:sources][:slug], Sequel[:documents][:metadata_json]])
          insert(rows.flat_map do |id, urn, slug, json|
            identifiers(id, urn, slug, json).compact.uniq.map { |token| [id, token, "same"] }
          end)
        end

        def identifiers(id, urn, slug, json)
          case slug
          when "glaux" then glaux(id, urn)
          when "diorisis" then diorisis(parse(json))
          when "lasla" then [lasla(id, parse(json))]
          when "pta" then pta(parse(json))
          when "cllg-sc" then cllg_sc(urn, parse(json))
          when "derge-kangyur", "derge-tengyur", "e84000" then [urn[/:toh([\w-]+)\z/, 1]&.then { "toh:#{_1}" }]
          when "coptic-scriptorium" then [trismegistos(parse(json)["Trismegistos"])]
          when "oracc" then [urn[/:([PQ]\d{6})\z/, 1]&.then { "urn:nabu:cdli:#{_1.downcase}" }]
          when "doec", "ycoe" then [cameron(parse(json)["cameron_number"])]
          when "aspr" then [cameron(urn.delete_prefix("urn:nabu:aspr:"))&.then { aspr_cameron(_1) }]
          when *NT_BOOK_SOURCES then [nt_book(urn)]
          when "ocp" then ocp(parse(json))
          when "digital-mishnah" then [mishnah(parse(json)["mishnah_work"])]
          when "geste" then [jonas(parse(json)["jonas"])]
          when "digital-mishnah-tosefta" then [tosefta(parse(json)["tosefta_work"])]
          else []
          end
        end

        def jonas(number)
          number.to_s.match?(/\A\d+\z/) ? "jonas:#{number}" : nil
        end

        def mishnah(work)
          work.to_s.match?(MISHNAH_WORK) ? "mishnah:#{work}" : nil
        end

        def sefaria_mishnah
          globs = SEFARIA_MISHNAH_GLOBS.map { |glob| Sequel.lit("documents.urn GLOB ?", glob) }
          rows = live(%w[sefaria]).where(Sequel.|(*globs)).select_map(%i[id urn])
          insert(rows.filter_map { |id, urn| mishnah(urn.split(":")[3])&.then { [id, _1, "same"] } })
          tosefta_urns = Sequel.lit("documents.urn GLOB ?", SEFARIA_TOSEFTA_GLOB)
          rows = live(%w[sefaria]).where(tosefta_urns).select_map(%i[id urn])
          insert(rows.filter_map { |id, urn| tosefta(urn.split(":")[3])&.then { [id, _1, "same"] } })
          tosefta_witnesses
        end

        # A Vienna tractate past Bava Batra names the Sefaria tractate it
        # witnesses ("tosefta_witness_of"): it joins that work as a witness,
        # never as the same numbering.
        def tosefta_witnesses
          rows = live(%w[digital-mishnah-tosefta]).select_map(%i[id metadata_json])
          insert(rows.filter_map do |id, json|
            tosefta(parse(json)["tosefta_witness_of"])&.then { [id, _1, "witness"] }
          end)
        end

        def tosefta(work)
          work.to_s.match?(TOSEFTA_WORK) ? "tosefta:#{work}" : nil
        end

        def parse(json)
          JSON.parse(json.to_s)
        rescue JSON::ParserError
          {}
        end

        def glaux(id, urn)
          author, work, part = urn.match(/:(\d{4})-(\d{3})([a-z]?)\z/)&.captures
          return [] unless author

          @excerpts << id unless part.empty?
          ["cts:tlg#{author}.tlg#{work}"]
        end

        def nt_book(urn)
          index = NT_BOOKS.index(urn[/:([^:]+)\z/, 1])
          index && format("cts:tlg0031.tlg%03d", index + 1)
        end

        # The work the version's own file is, and the TLG work a Greek
        # version carries (class note).
        def ocp(meta)
          work = meta["work"].to_s
          tlg = meta["tlg"].to_s
          [work.empty? ? nil : "ocp:#{work}", tlg.match?(/\Atlg\d{4}\.tlg\d{3}\z/) ? "cts:#{tlg}" : nil]
        end

        def diorisis(meta)
          author, work = meta.values_at("tlg_author", "tlg_id")
          author && work ? ["cts:tlg#{author}.tlg#{work}"] : []
        end

        # A LASLA code names the work, a trailing number its book
        # ("CaesBG1" is book 1 of the Gallic War): a book is an excerpt.
        def lasla(id, meta)
          @lasla_works ||= SentenceIdentity.load_table.lasla_works
          code = meta["lasla_code"].to_s
          work = @lasla_works[code.sub(/\d+\z/, "")]
          return nil unless work

          @excerpts << id if code.match?(/\d\z/)
          "cts:#{work}"
        end

        def pta(meta)
          ids = meta["identifiers"].is_a?(Hash) ? meta["identifiers"] : {}
          [meta["tlg"].to_s.match?(/\Atlg\d{4}\.tlg\d{3}\z/) ? "cts:#{meta['tlg']}" : nil,
           clavis("cpg", meta["cpg"] || ids["CPG"]), clavis("pinakes", ids["Pinakes-Oeuvre"])]
        end

        def cllg_sc(urn, meta)
          editions = Array(meta["editions"]).grep(Hash).map { |edition| edition["identifiers"] }
          [meta["identifiers"], *editions].grep(Hash).flat_map do |set|
            [clavis("cpg", set["CPG"]), clavis("pinakes", set["pinakes"])]
          end + [clavis("pinakes", urn[/\Apinakes:(\d+):/, 1])]
        end

        def cameron(value)
          number = value.to_s.strip
          number.match?(CAMERON) ? "cameron:#{number}" : nil
        end

        def aspr_cameron(token)
          number = token.delete_prefix("cameron:")
          "cameron:#{ASPR_CAMERON.fetch(number, number)}"
        end

        def clavis(family, value)
          value = value.to_s.strip
          value.match?(/\A\d[\d.]*\z/) ? "#{family}:#{value}" : nil
        end

        # "108370", or upstream's link "<a href='…/text/107926'>107926</a>".
        def trismegistos(value)
          number = value.to_s[/\A\s*(\d+)\s*\z/, 1] || value.to_s[%r{trismegistos\.org/text/(\d+)}, 1]
          number && "tm:#{number}"
        end

        def tm_fields
          TM_FIELDS.each do |path, slugs|
            value = Sequel.function(:json_extract, Sequel[:documents][:metadata_json], path)
            insert(live(slugs).where(Sequel.lit("CAST(? AS TEXT) GLOB '[0-9]*'", value))
                              .select_map([Sequel[:documents][:id], value.as(:value)])
                              .map { |id, number| [id, "tm:#{number}", "same"] })
          end
        end

        def pointer_fields
          POINTER_FIELDS.each do |slug, fields|
            fields.each do |path, template|
              value = Sequel.function(:json_extract, Sequel[:documents][:metadata_json], path)
              rows = live([slug]).exclude(value => nil).select_map([Sequel[:documents][:id], value.as(:value)])
              insert(rows.select { |_id, number| number.to_s.match?(/\A\d+\z/) }
                         .map { |id, number| [id, format(template, number), "same"] })
            end
          end
        end

        def related_lists
          ids = @source_ids.values_at(*RELATED_SOURCES).compact
          return if ids.empty?

          rows = @catalog.from(:documents, Sequel.lit("json_each(documents.metadata_json, '$.related') AS related"))
                         .where(Sequel[:documents][:source_id] => ids, Sequel[:documents][:withdrawn] => false)
                         .where(Sequel.lit("json_valid(documents.metadata_json)"))
                         .select_map([Sequel[:documents][:id], Sequel[:documents][:urn], Sequel[:related][:value]])
          insert(rows.filter_map { |id, urn, value| related_token(id, urn, value.to_s) })
        end

        def related_token(id, urn, value)
          case value
          when /\Atm:(\d+)\z/ then [id, "tm:#{Regexp.last_match(1)}", "same"]
          when /\Aedcs:(\d+)\z/ then [id, "urn:nabu:edcs:#{Regexp.last_match(1)}", "same"]
          when /\Aedr:(\d+)\z/ then [id, format("urn:nabu:edr:edr%06d", Regexp.last_match(1).to_i), "same"]
          when /\Aphi:(\d+)\z/ then [id, "phi:#{Regexp.last_match(1)}", "same"]
          when RECORD_URN
            target = value.sub(/:([PQ]\d+)\z/) { ":#{Regexp.last_match(1)}" }
            kind = target.match?(COMPOSITE_URN) && !urn.match?(/:[qQ]\d+\z/) ? "witness" : "same"
            [id, target, kind]
          end
        end

        # Own work → "same"; nearest parent → "part" (an excerpt joining
        # the parent's work, the witness mechanism), with the parent title
        # the document carries when its titles and refs line up.
        def syriaca_works
          rows = live([SYRIACA_SOURCE]).select_map(%i[id metadata_json]).flat_map do |id, json|
            syriaca_tokens(id, parse(json))
          end
          rows.each { |id, token, kind| @parts << [id, token] if kind == "part" }
          insert(rows)
        end

        def syriaca_tokens(id, meta)
          own = meta["work"].to_s[SYRIACA_WORK, 1]
          refs = Array(meta["parent_work_refs"])
          parent = refs.first.to_s[SYRIACA_WORK, 1]
          titles = Array(meta["parent_works"])
          @part_titles["syriaca:#{parent}"] ||= titles.first.to_s.strip if parent && titles.size == refs.size
          [own && [id, "syriaca:#{own}", "same"], parent && [id, "syriaca:#{parent}", "part"]].compact
        end

        def declared_holders
          ids = live.where(Sequel[:documents][:urn] => @declared.holders.map(&:urn)).select_hash(:urn, :id)
          rows = []
          @declared.holders.each do |holder|
            id = ids[holder.urn]
            next @declared_missing << holder.urn if id.nil?

            if holder.role == "commentary"
              @commentaries << [id, holder.key]
              next rows << [id, holder.key, "commentary"]
            end

            @declared_roles[id] = holder.role
            rows << [id, holder.key, "same"]
          end
          insert(rows)
        end

        # A document whose own urn another holding names carries it too.
        def self_urns
          targets = tokens.where(Sequel.lit("token GLOB 'urn:*'")).select(:token)
          insert(live.where(Sequel[:documents][:urn] => targets).select_map(%i[id urn]).map do |id, urn|
            [id, urn, "same"]
          end)
        end

        # -- the union --------------------------------------------------------

        def union
          shared = tokens.where(kind: "same").select(:token).group(:token)
                         .having(Sequel.function(:count, :document_id).distinct > 1)
          witnessed = tokens.where(kind: JOINING_KINDS).select(:token)
          pairs = tokens.where(kind: "same").where(Sequel.|({ token: shared }, { token: witnessed }))
                        .distinct.select_map(%i[document_id token])
          parent = {}
          root = lambda do |doc|
            doc = parent[doc] = parent[parent[doc]] while parent[doc] != doc
            doc
          end
          first = {}
          pairs.each do |doc, token|
            parent[doc] ||= doc
            if (seen = first[token]) then parent[root.call(doc)] = root.call(seen)
            else first[token] = doc
            end
          end
          components = Hash.new { |hash, key| hash[key] = Component.new(Set.new, {}, Set.new) }
          pairs.map(&:first).each { |doc| components[root.call(doc)].documents << doc }
          tokens.where(kind: JOINING_KINDS).distinct.select_map(%i[document_id token]).each do |doc, token|
            holder = first[token]
            component = components[holder ? root.call(holder) : "witness:#{token}"]
            component.tokens << token
            component.witnesses[doc] ||= token unless component.documents.include?(doc)
          end
          components.values.select { |component| (component.documents.size + component.witnesses.size) > 1 }
        end

        # -- the write --------------------------------------------------------

        def write(components)
          ids = components.flat_map { |component| component.documents.to_a + component.witnesses.keys }.uniq
          info = document_info(ids)
          own = own_tokens(components.flat_map { |component| component.documents.to_a })
          works = components.map { |component| shape(component, info, own) }.sort_by { |work| work.fetch(:key) }
          # Shaped first, written in one transaction in the catalogue's write
          # window (BuilderWrite): a registry that comes out empty where the
          # last build filed works is rolled back and fails.
          BuilderWrite.replace!(@catalog, builder: "works", rows: -> { @catalog[WORKS] }) do
            @catalog[HOLDINGS].delete
            @catalog[WORKS].delete
            works.each_with_index do |work, index|
              @catalog[WORKS].insert(work.fetch(:row).merge(id: index + 1))
              @catalog[HOLDINGS].import(%i[work_id document_id role basis],
                                        work.fetch(:holdings).map { |holding| [index + 1, *holding] })
            end
          end
          summarize(works)
        end

        def summarize(works)
          Summary.new(works: works.size, documents: works.sum { |work| work.fetch(:holdings).size },
                      by_family: works.map { |work| WorkRegistry.family(work.fetch(:key)) }.tally,
                      declared: @declared_roles.size, declared_missing: @declared_missing,
                      conflations: works.count { |work| work.fetch(:canonical) > 1 }, seconds: 0)
        end

        def document_info(ids)
          ids.each_slice(5_000).with_object({}) do |slice, info|
            @catalog[:documents].join(:sources, id: :source_id).where(Sequel[:documents][:id] => slice)
                                .select(Sequel[:documents][:id], Sequel[:documents][:urn], Sequel[:documents][:title],
                                        Sequel[:documents][:language], Sequel[:sources][:slug])
                                .each { |row| info[row.fetch(:id)] = row }
          end
        end

        def own_tokens(ids)
          ids.each_slice(5_000).with_object(Hash.new { |hash, key| hash[key] = [] }) do |slice, own|
            tokens.where(kind: "same", document_id: slice).distinct.select_map(%i[document_id token])
                  .each { |doc, token| own[doc] << token }
          end
        end

        def shape(component, info, own)
          identifiers = (component.documents.flat_map { |doc| own[doc] } + component.tokens.to_a).uniq.sort
          key = identifiers.min_by { |token| rank(token) }
          docs = (component.documents.to_a + component.witnesses.keys).filter_map { |doc| info[doc] }
          language = work_language(key, docs)
          holdings = docs.map do |doc|
            id = doc.fetch(:id)
            role = role(id, doc, component, language)
            basis = if @declared_roles.key?(id) then "declared"
                    elsif component.witnesses.key?(id) then component.witnesses[id]
                    else own[id].min_by { |token| rank(token) }
                    end
            [id, role, basis.to_s]
          end
          roles = holdings.to_h { |id, role, _basis| [id, role] }
          { key: key, holdings: holdings.sort,
            canonical: identifiers.count { |token| token.match?(/\Acts:(?:tlg|phi|stoa)\d/) },
            row: { key: key, title: work_title(key, docs, roles, language), language: language,
                   identifiers: JSON.generate(identifiers), names: names(docs, identifiers),
                   documents: holdings.size } }
        end

        def rank(token)
          family = token_family(token)
          sub = family == "cts" && !token.delete_prefix("cts:").match?(CANONICAL_GROUP) ? 1 : 0
          [FAMILY_RANK.index(family) || FAMILY_RANK.size, sub, token]
        end

        def token_family(token)
          return "declared" if @declared.holders.any? { |holder| holder.key == token }
          return "composite" if token.match?(COMPOSITE_URN)
          return "record" if token.start_with?("urn:")

          token.split(":", 2).first
        end

        def role(id, doc, component, language)
          return @declared_roles[id] if @declared_roles.key?(id)

          if component.witnesses.key?(id)
            return "commentary" if @commentaries.include?([id, component.witnesses[id]])

            return @parts.include?([id, component.witnesses[id]]) ? "excerpt" : "witness"
          end
          return "excerpt" if @excerpts.include?(id)
          return "translation" if language && doc.fetch(:language) != language

          "edition"
        end

        def work_language(key, docs)
          group = key.to_s[/\Acts:([a-z]+)\d/, 1]
          return GROUP_LANGUAGE[group] if GROUP_LANGUAGE.key?(group)
          return FAMILY_LANGUAGE[token_family(key)] if FAMILY_LANGUAGE.key?(token_family(key))

          originals = docs.reject do |doc|
            TRANSLATION_SOURCES.include?(doc.fetch(:slug)) || @declared_roles.key?(doc.fetch(:id))
          end
          tally = originals.filter_map { |doc| doc.fetch(:language) }.tally
          tally.min_by { |language, count| [-count, language] }&.first
        end

        # The commonest edition title in the work's language (an author
        # prefix "Homer — " and a CDLI exemplar tail ", ex. 065" dropped),
        # the shortest on a tie; any holding's title when no edition has one.
        def title(docs, roles, language)
          titles = title_pool(docs, roles, language).filter_map { |doc| short_title(doc.fetch(:title)) }
          titles.tally.min_by { |text, count| [-count, text.length, text] }&.first
        end

        # The editions in the work's language; every holding when none of
        # them carries a title.
        def title_pool(docs, roles, language)
          pool = docs.select { |doc| roles[doc.fetch(:id)] == "edition" && doc.fetch(:language) == language }
          pool.none? { |doc| doc.fetch(:title) } ? docs : pool
        end

        # A family whose titles lead with the work takes the head
        # (HEAD_TITLE_FAMILIES); a Syriaca parent work none of whose
        # holdings is an edition takes the parent title its parts carry.
        def work_title(key, docs, roles, language)
          return head_title(title_pool(docs, roles, language)) if HEAD_TITLE_FAMILIES.include?(token_family(key))

          part_title = @part_titles[key]
          return part_title if part_title && !part_title.empty? && !roles.value?("edition")

          title(docs, roles, language)
        end

        # "<work> — <holding>" titles: the commonest head, the shortest on
        # a tie.
        def head_title(docs)
          heads = docs.filter_map { |doc| doc.fetch(:title).to_s.split(" — ").first&.strip }.reject(&:empty?)
          heads.tally.min_by { |text, count| [-count, text.length, text] }&.first
        end

        def short_title(title)
          text = title.to_s.split(" — ").last.to_s.sub(/, ex\. \d+\z/, "").strip
          text.empty? ? nil : text
        end

        def names(docs, identifiers)
          forms = docs.flat_map { |doc| [doc.fetch(:title), short_title(doc.fetch(:title))] }
          forms += identifiers.flat_map { |token| [token, token.sub(/\A(?:cts|tm|cpg|pinakes|phi):/, "")] }
          forms += identifiers.grep(/\Atoh:/).map { |token| token.delete(":") }
          forms += identifiers.filter_map { |token| @part_titles[token] }
          folded = forms.compact.map { |form| WorkRegistry.fold(form) }.reject(&:empty?).uniq.sort
          "\n#{folded.join("\n")}\n"
        end
      end
    end
  end
end
