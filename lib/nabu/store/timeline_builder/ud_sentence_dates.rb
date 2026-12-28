# frozen_string_literal: true

require "json"

require_relative "../../period_bands"

module Nabu
  module Store
    module TimelineBuilder
      # The UD treebanks' sentence-comment dates and places → the timeline.
      # A UD document is one split FILE (train/dev/test) holding many
      # upstream texts, so the dating claims ride the passages: the
      # ConlluParser's METADATA_COMMENTS whitelist carries each sentence's
      # date (newdoc-scoped, so every sentence of a dated letter carries
      # its letter's date) into passage annotations, and this lane projects
      # them FROM THE CATALOG (the NikhEntryDates stance — annotations are
      # load-verified f(canonical); no re-parse, no revision bump).
      #
      # The claims (census of canonical/ud, 2026-10-19):
      #   date_created  birchbark — 1,203 letters in 25 bands ("1180-1200",
      #                 "1025-1050", "after 1400", "before 1300")
      #   created       rnc 56 / ruthenian 4 ("1652", "1698-05-02",
      #                 "1630—1635", "1391.08.25;1500-1600" — alternatives)
      #   date          ruthenian 79 ("1653", "1652-1653"); egyptian-pc
      #                 3,089 ("5th Dynasty" 1,258 / "6th Dynasty" 1,831 —
      #                 banded through config/period_bands.yml)
      #   place         egyptian-pc — "Saqqara" on all 3,089
      # Plus the treebank-level DERIVED claims (UD v2.19): the Zhelekhivka
      # articles' and the 1526 New Testament's years from their own newdoc
      # ids, and DIPI's Ashokan edicts — the reign band, placed by site.
      # Every such claim dates the text itself (the letter, the charter, the
      # pyramid inscription, the newspaper article, the edict) — the
      # artifact class (date_class NULL). The one exception: UD_Latin-CIRCSE's
      # classical texts date by their authors' lives, class lifetime.
      #
      # Rows (axis_source "ud-sentences"):
      #   * a passage-grain run per stretch of consecutive sentences sharing
      #     one claim (upstream document id + date + place) — a sentence
      #     without a claim BREAKS the run, never silently covered;
      #   * one document-grain ENVELOPE row (min..max of the runs; the
      #     distinct places joined "; ", the multi-place convention). A
      #     document whose single run covers every sentence keeps only the
      #     envelope — the run would restate it.
      # A claim the grammar cannot read (prose, an unruled period label)
      # mints no bounds; with a place it still rows (place-only).
      module UdSentenceDates
        SLUG = "ud"
        AXIS_SOURCE = "ud-sentences"

        # First present wins (no sentence carries two of them).
        DATE_KEYS = %w[date_created created date].freeze
        PLACE_KEY = "place"
        DOCUMENT_KEY = "newdoc_id"

        PROBE_FIELDS = (DATE_KEYS + [PLACE_KEY]).freeze

        YEAR = /\A(\d{3,4})\z/
        # "1698-05-02" / "1391.08.25" — a dated day: its year is the grain
        # (the day rides date_raw).
        DAY = /\A(\d{3,4})[-.]\d{2}[-.]\d{2}\z/
        RANGE = /\A(\d{3,4})\s*[-–—]\s*(\d{3,4})\z/
        AFTER = /\Aafter\s+(\d{3,4})\z/i
        BEFORE = /\Abefore\s+(\d{3,4})\z/i

        BATCH = 2_000

        # Treebank-level claims for treebanks whose sentences carry no date
        # comment but whose upstream ids or README state one (UD v2.19,
        # read at the r2.19 tag 2026-11-26), keyed by the treebank slug in
        # the document urn. A sentence's own comment date always wins.
        #   newdoc_year  — the year the treebank's own newdoc id carries
        #                  (Zhelekhivka: each article's id ends in its year;
        #                  Swedish-Modern: NT1526:MRK — the 1526 New
        #                  Testament); raw = the id itself
        #   band + sites — DIPI's every sentence is an Ashokan edict (README:
        #                  "under the reign of Ashoka (r. 268--232 BCE)"),
        #                  placed by its sent_id prefix (girnar-1-1); an
        #                  unknown prefix mints the band without a place
        #                  (Japanese-Modern: the Meiroku zasshi's run,
        #                  1874–1875, with no sites at all)
        #   sent_id_year — the year (or year range) the sentence's own
        #                  sent_id opens with, before the text's short name
        #                  (CorAG 1460_Bearn_…, 1214-1342_Deux_…; ALTM
        #                  1314_Atir_…, 1425_Style_…) — the date each README
        #                  gives its texts (read at r2.19, 2026-12-12); raw
        #                  = the year_name prefix
        #   sent_id_authors — UD_Latin-CIRCSE: the sent_id names the text
        #                  (Latin_SenecaYounger_HercF_poetry-1, TacGerma-Q-01-1),
        #                  and each text dates by its author's life, class
        #                  lifetime (the author's, not a witness's):
        #                  Seneca the Younger c. 4 BCE – 65 CE, Tacitus
        #                  c. 56 – c. 120 (the handbook dates — OCD⁴)
        #   sent_id_sources — the Uralic treebanks (UD 2.19, read at the
        #                  r2.19 tag 2026-12-23): each names a text's year
        #                  inside its sent_ids in a scheme of its own. A
        #                  rule is [pattern, fixed year or nil]: the first
        #                  pattern matching the sent_id claims the year its
        #                  `year` group captures (else the fixed year), raw
        #                  = its `raw` group. Only ids the README ties to a
        #                  dated source, or ids that are themselves a dated
        #                  session or issue, are read; the grammar readers'
        #                  examples (EKS:2011, MKS:2008, OKK:2000 — the
        #                  reader's year, not the quoted text's) and the
        #                  2018 annotation batches (…_brat_2018) mint
        #                  nothing. Every claim dates the printed or
        #                  recorded text: artifact class.
        SENT_ID_YEAR = /\A((\d{4})(?:-(\d{4}))?_[^_]+)_/
        # A dissertation's or article's quotation of a dated work: the year
        # closing the quoted author's tag (ProxorovP1989, Evsevev1928; a
        # DDMM day before it in Gorjkij01011955).
        QUOTED = ->(citer) { /\A#{citer}:\w+:(?<raw>\p{L}+(?:\d{4})?(?<year>\d{4}))(?::|\z)/ }
        URALIC_SOURCES = {
          # README "Sources": the four running texts whose id year agrees
          # with the listed edition (Gluxov 1929, Anoshkin 1936 in Sjatko,
          # Dunjashin 1930, Chetvergov 1992) and Nujanj Vidjaz 2007.
          # Kutorkin's Lazhnicya Sura II stays out: its ids say 1976, the
          # README 1967. Erina's 1997 dissertation quotes dated works.
          "erzya-jr" => [
            [/\A(?<raw>(?:GluxovP_KedrovojPeshtj|AnoshkinV_ValskenjGudok|DunjashinAlex_Pidsi-palakst|
                 ChetvergovJevgenij_Velenj-vajgeljtj)_(?<year>\d{4})):/x, nil],
            [/\A(?<raw>NujanjVidjaz(?<year>2007)):/, nil],
            [QUOTED.call("ErinaO1997"), nil]
          ],
          # README "Sources": Mishanina 1972 (Moksha magazine), Kuznecov
          # 1975, Pyanzin 1991; Kehayov 2020 quotes dated works.
          "moksha-jr" => [
            [/\A(?<raw>MishaninaValentina_LiendenyOchkonyasa_Moksha-(?<year>1972))-/, nil],
            [/\A(?<raw>KuznetsovJu_SembosyUshetkshniKista_Saransk-(?<year>1975))-/, nil],
            [/\A(?<raw>PyanzinF:SedityTerdemancKoryas:(?<year>1991)):/, nil],
            [QUOTED.call("KehayovP2020"), nil]
          ],
          # README "Sources used": its table maps each sentence id start to
          # the publishing year (Minin's story, 1962, names no year in the id).
          "komi-zyrian-lattice" => [
            [/\A(?<raw>(?:belykh|falkner|goffensefer|koskabyr|rossinskiy|uspensky)(?<year>\d{4})a)\./, nil],
            [/\A(?<raw>kpv_1-7_Vyl_tujod_(?<year>1939)_09_10)_/, nil],
            [/\A(?<raw>Minin:OjsjaCvettez):/, 1962]
          ],
          # README "References": the literary works the ids name, each with
          # its year (Fadeev, Fedoseev, Kanjukov, Minin, Shadrin), and
          # Minin's "Ojsja cvettez" as 1964 (this README's own date for
          # it). The dialectology and grammars it quotes (Batalova 1975,
          # Ponomareva 2016, Nekrasova & Sergeeva 2018) mint nothing.
          "komi-permyak-uh" => [
            [/\A(?<raw>(?:FadeevTP|FedoseevSA|KaniukovVI|MininIA|ShadrinI)_(?<year>\d{4})):/, nil],
            [/\A(?<raw>Minin:OjsjaCvettez):/, 1964]
          ],
          # README: the sent_ids are the IKDP corpus's own, each opening
          # with its recording session's date (kpv_izva20140325; 0000 for
          # an unknown month and day).
          "komi-zyrian-ikdp" => [
            [/\A(?<raw>kpv_[a-z]+(?<year>\d{4})\d{4})(?!\d)/, nil]
          ],
          # The Estonian Reference Corpus file ids EDT keeps: a periodical's
          # code and its issue date or number (aja_pm20000218 Postimees,
          # aja_ee199920 Eesti Ekspress); fiction (ilu_) names no year.
          "estonian-edt" => [
            [/\A(?<raw>aja_[a-z]+(?<year>(?:19|20)\d{2})\d*)_/, nil],
            [/\A(?<raw>tea_eesti_arst_(?<year>2004))_/, nil]
          ]
        }.freeze
        SENECA = [[-4, 65, "range"], "Seneca the Younger (c. 4 BCE – 65 CE)"].freeze
        TACITUS = [[56, 120, "range"], "Tacitus (c. 56 – c. 120)"].freeze
        LIFETIME = "lifetime" # Query::DateBasis::LIFETIME (pinned by test)
        DERIVED = {
          "ukrainian-zhelekhivka" => { newdoc_year: /_(\d{4})\z/ },
          "swedish-modern" => { newdoc_year: /\ANT(\d{4}):/ },
          "prakrit-dipi" => {
            band: [-268, -232, "reign"], raw: "reign of Ashoka (r. 268–232 BCE)",
            sites: { "girnar" => "Girnar", "shahbazgarhi" => "Shahbazgarhi", "kalsi" => "Kalsi",
                     "mansehra" => "Mansehra", "jaugada" => "Jaugada", "dhauli" => "Dhauli" }
          },
          "old-occitan-corag" => { sent_id_year: SENT_ID_YEAR },
          "old-french-altm" => { sent_id_year: SENT_ID_YEAR },
          "middle-french-altm" => { sent_id_year: SENT_ID_YEAR },
          "latin-circse" => {
            sent_id_authors: { /\ALatin_SenecaYounger_/ => SENECA, /\ASenPhoen-/ => SENECA, /\ATacGerma-/ => TACITUS }
          },
          # Every sentence is from the Meiroku zasshi (README: "CHJ Meiji
          # Era / Taishō Era Series I: Magazines - Meiroku Zasshi samples"),
          # which ran from 1874 to 1875; the sent_ids name only the article
          # (1-o_yo-1), so the treebank takes the magazine's run, unplaced.
          "japanese-modern" => { band: [1874, 1875, "range"], raw: "Meiroku zasshi (1874–1875)", sites: {} },
          **URALIC_SOURCES.transform_values { |rules| { sent_id_sources: rules } }
        }.freeze

        module_function

        # Returns {documents:, runs:, undated:} — documents gaining an
        # envelope row, passage-grain runs, sentences carrying a claim the
        # grammar could not read (the honest residue).
        def build(catalog:, canonical_dir: nil) # rubocop:disable Lint/UnusedMethodArgument
          counts = { documents: 0, runs: 0, undated: 0 }
          source_id = catalog[:sources].where(slug: SLUG).get(:id)
          return counts if source_id.nil?

          buffer = []
          claimed_documents(catalog, source_id).each do |document_id|
            buffer.concat(document_rows(catalog, document_id, counts))
            if buffer.size >= BATCH
              catalog[:document_axes].multi_insert(buffer)
              buffer = []
            end
          end
          catalog[:document_axes].multi_insert(buffer) unless buffer.empty?
          counts
        end

        # The per-source seam (the MetadataDates contract): drop this lane's
        # rows, re-project. Returns rows inserted; 0 for any other slug.
        def refresh_source!(catalog:, slug:)
          return 0 unless slug == SLUG

          catalog[:document_axes].where(axis_source: AXIS_SOURCE).delete
          outcome = build(catalog: catalog)
          outcome[:documents] + outcome[:runs]
        end

        # Live documents with at least one passage whose annotations name a
        # claim key (a LIKE superset probe — the JSON parse decides).
        def claimed_documents(catalog, source_id)
          probe = Sequel.|(*PROBE_FIELDS.map { |field| Sequel.like(:annotations_json, %(%"#{field}"%)) })
          documents = catalog[:documents].where(source_id: source_id, withdrawn: false).select(:id)
          probed = catalog[:passages].where(document_id: documents, withdrawn: false).where(probe)
                                     .distinct.select_map(:document_id)
          derived = Sequel.|(*DERIVED.keys.map { |slug| Sequel.like(:urn, "urn:nabu:ud:#{slug}:%") })
          (probed + catalog[:documents].where(source_id: source_id, withdrawn: false).where(derived)
                                       .select_map(:id)).uniq.sort
        end

        # The DERIVED rule of the document's treebank, or nil.
        def derived_rule(catalog, document_id)
          urn = catalog[:documents].where(id: document_id).get(:urn).to_s
          DERIVED[urn.split(":")[3]]
        end

        def document_rows(catalog, document_id, counts)
          runs, total = scan_runs(catalog, document_id, counts, derived_rule(catalog, document_id))
          return [] if runs.empty?

          counts[:documents] += 1
          rows = [envelope_row(document_id, runs)]
          return rows if runs.size == 1 && runs.first[:from_seq].zero? && runs.first[:span] == total

          counts[:runs] += runs.size
          rows + runs.map { |run| run_row(document_id, run) }
        end

        # Walk the document's live passages in order, folding consecutive
        # identical claims into runs. Returns [runs, passage count].
        def scan_runs(catalog, document_id, counts, rule = nil)
          runs = []
          current = nil
          total = 0
          catalog[:passages].where(document_id: document_id, withdrawn: false)
                            .order(:sequence).select_map(%i[sequence annotations_json urn])
                            .each do |sequence, json, urn|
                              total += 1
                              claim = passage_claim(json, counts, rule: rule, urn: urn)
                              if claim.nil?
                                runs << current if current
                                current = nil
                              elsif current && current[:key] == claim[:key] && current[:to_seq] == sequence - 1
                                current[:to_seq] = sequence
                                current[:span] += 1
                              else
                                runs << current if current
                                current = claim.merge(from_seq: sequence, to_seq: sequence, span: 1)
                              end
                            end
          runs << current if current
          [runs, total]
        end

        # The sentence's claim — {key:, raw:, bounds:, place:} — or nil when
        # it names neither a readable date nor a place.
        def passage_claim(json, counts, rule: nil, urn: nil)
          annotations = JSON.parse(json.to_s)
          raw = DATE_KEYS.lazy.map { |key| annotations[key] }.find { |value| value.is_a?(String) && !value.empty? }
          place = annotations[PLACE_KEY]
          place = nil unless place.is_a?(String) && !place.strip.empty?
          bounds = raw && claim_bounds(raw)
          counts[:undated] += 1 if raw && bounds.nil?
          return derived_claim(annotations, rule, urn) if raw.nil? && place.nil? && rule
          return nil if bounds.nil? && place.nil?

          { key: [annotations[DOCUMENT_KEY], raw, place], raw: bounds && raw, bounds: bounds, place: place }
        rescue JSON::ParserError
          nil
        end

        # A DERIVED rule's claim for one sentence, or nil when it reads
        # nothing (a newdoc id without the year shape mints no bounds).
        def derived_claim(annotations, rule, urn)
          newdoc = annotations[DOCUMENT_KEY]
          if rule[:newdoc_year]
            year = newdoc.is_a?(String) && newdoc[rule[:newdoc_year], 1]
            return nil unless year

            year = Integer(year, 10)
            return { key: [newdoc, newdoc, nil], raw: newdoc, bounds: [year, year, "year"], place: nil }
          end
          return sent_id_claim(newdoc, urn, rule[:sent_id_year]) if rule[:sent_id_year]
          return author_claim(newdoc, urn, rule[:sent_id_authors]) if rule[:sent_id_authors]
          return source_claim(newdoc, urn, rule[:sent_id_sources]) if rule[:sent_id_sources]

          site = urn.to_s.split(":").last.to_s.split("-").first
          place = rule[:sites][site]
          { key: [newdoc, rule[:raw], place], raw: rule[:raw], bounds: rule[:band], place: place }
        end

        # The sent_id_year claim: the year (or range) opening the sentence's
        # sent_id — the last urn segment — or nil when it does not open so
        # (a backwards range is not guessed).
        def sent_id_claim(newdoc, urn, pattern)
          match = pattern.match(urn.to_s.split(":").last.to_s) or return nil
          from = Integer(match[2], 10)
          bounds = match[3] ? ordered(from, Integer(match[3], 10)) : [from, from, "year"]
          return nil if bounds.nil?

          { key: [newdoc, match[1], nil], raw: match[1], bounds: bounds, place: nil }
        end

        # The sent_id_authors claim: the author's life of the text the
        # sentence's sent_id names (class lifetime), or nil when no
        # pattern names it.
        def author_claim(newdoc, urn, authors)
          sent_id = urn.to_s.split(":").last.to_s
          _, (bounds, raw) = authors.find { |pattern, _| pattern.match?(sent_id) }
          return nil unless bounds

          { key: [newdoc, raw, nil], raw: raw, bounds: bounds, place: nil, date_class: LIFETIME }
        end

        # The sent_id_sources claim: the year the first matching rule reads
        # from the whole sent_id (the passage urn after its document's five
        # segments — these ids carry colons), or nil when no rule matches.
        def source_claim(newdoc, urn, rules)
          sent_id = urn.to_s.split(":", 6)[5].to_s
          rules.each do |pattern, fixed|
            match = pattern.match(sent_id) or next
            year = fixed || Integer(match[:year], 10)
            return { key: [newdoc, match[:raw], nil], raw: match[:raw], bounds: [year, year, "year"], place: nil }
          end
          nil
        end

        # A date claim → [not_before, not_after, precision], or nil. ";"
        # separates alternatives (rnc's "1391.08.25;1500-1600" — the
        # original's day and its copy's century): every alternative must
        # read, and the envelope spans them all.
        def claim_bounds(raw)
          alternatives = raw.split(";").map(&:strip)
          spans = alternatives.map { |alternative| alternative_bounds(alternative) }
          return nil if spans.empty? || spans.include?(nil)
          return spans.first if spans.size == 1

          lowers = spans.map(&:first)
          uppers = spans.map { |span| span[1] }
          [lowers.include?(nil) ? nil : lowers.min, uppers.include?(nil) ? nil : uppers.max, "range"]
        end

        def alternative_bounds(text)
          case text
          when YEAR, DAY
            year = Integer(::Regexp.last_match(1), 10)
            [year, year, "year"]
          when RANGE then ordered(Integer(::Regexp.last_match(1), 10), Integer(::Regexp.last_match(2), 10))
          when AFTER then [Integer(::Regexp.last_match(1), 10), nil, "range"]
          when BEFORE then [nil, Integer(::Regexp.last_match(1), 10), "range"]
          else period_bounds(text)
          end
        end

        def ordered(from, to)
          from <= to ? [from, to, "range"] : nil
        end

        # A period label through the ruled table; a dynasty label wears
        # precision "dynasty" (the AED header lane's grain name).
        def period_bounds(text)
          band = Nabu::PeriodBands.default&.lookup(text)
          return nil if band.nil?

          [band[0], band[1], text.match?(/Dynasty/i) ? "dynasty" : "period"]
        end

        # NB: every row carries the SAME column set (multi_insert takes its
        # columns from the first row).
        def envelope_row(document_id, runs)
          dated = runs.select { |run| run[:bounds] }
          places = runs.filter_map { |run| run[:place] }.uniq
          classes = dated.map { |run| run[:date_class] }.uniq
          row(document_id, envelope_bounds(dated), envelope_raw(dated), places.empty? ? nil : places.join("; "),
              nil, nil, date_class: classes.size == 1 ? classes.first : nil)
        end

        def run_row(document_id, run)
          row(document_id, run[:bounds], run[:raw], run[:place], run[:from_seq], run[:to_seq],
              date_class: run[:date_class])
        end

        # date_class: NULL (the artifact's own date) except the authors'
        # lifetime claims (sent_id_authors).
        def row(document_id, bounds, raw, place, from_seq, to_seq, date_class: nil)
          { document_id: document_id,
            not_before: bounds&.at(0), not_after: bounds&.at(1), precision: bounds&.at(2),
            date_raw: raw, place_name: place, date_class: date_class,
            passage_seq_from: from_seq, passage_seq_to: to_seq,
            axis_source: AXIS_SOURCE }
        end

        def envelope_bounds(dated)
          return nil if dated.empty?
          return dated.first[:bounds] if dated.map { |run| run[:bounds] }.uniq.size == 1

          lowers = dated.map { |run| run[:bounds][0] }
          uppers = dated.map { |run| run[:bounds][1] }
          [lowers.include?(nil) ? nil : lowers.min, uppers.include?(nil) ? nil : uppers.max, "range"]
        end

        # One claim → its raw; several → the earliest and latest claims'
        # raws ("1160-1180 … 1420-1430").
        def envelope_raw(dated)
          raws = dated.map { |run| run[:raw] }.uniq
          return raws.first if raws.size <= 1

          first = dated.min_by { |run| run[:bounds][0] || -Float::INFINITY }[:raw]
          last = dated.max_by { |run| run[:bounds][1] || Float::INFINITY }[:raw]
          first == last ? first : "#{first} … #{last}"
        end
      end
    end
  end
end
