# frozen_string_literal: true

require_relative "../../ops/library_state"
require_relative "../../query/concord_export"

# Nabu::CLI — `nabu concord` (KWIC).
# A partial of lib/nabu/cli/query.rb, which loads it.
module Nabu
  class CLI < Thor
    desc "concord QUERY", "Concordance (KWIC): keyword-in-context lines, one per hit, counted, sortable, exportable"
    long_desc <<~HELP, wrap: false
      Keyword-in-context concordance: every hit as one line — left context, the
      matched keyword, right context — with the keyword aligned in a fixed
      column so you can scan a word's usage down the page. The keyword is
      located in the PRISTINE edition text (accents and all), not the folded
      search form: a concordance is for reading real usage.

      Matching is exactly `nabu search`: diacritic- and case-insensitive on both
      sides (μηνιν finds μῆνιν), implicit-AND multiple words (typed with or
      without quotes around the whole query), "quoted phrase", prefix* — and
      --lemma FORM for exact dictionary-form lookup over the treebanks (finds
      every inflected attestation; the keyword column shows the inflected
      form). Where a transliteration's marks are consonants (Ugaritic, Hurrian
      in the Ugaritic alphabet, Phoenician and Punic, Ancient North and Old
      South Arabian) a line stands only with the consonants as typed — ḫlm is
      not hlm or ḥlm, tn is not ṯn; the lines set aside are counted in a note,
      --fold includes them, and with none as typed the fold is served. A word
      typed in the Ugaritic alphabet (𐎁𐎓𐎍) is read as the transliteration
      (bʿl), said in a note. A quoted phrase is the keyword whole; unquoted words that stand
      together in the line are too; otherwise the earliest word. One line per
      passage: a passage with the keyword twice shows its first occurrence.

      THE TOTAL. The last line counts the matching passages. The concordance
      reads up to #{Nabu::Query::Concord::POOL_CEILING} of them in corpus order and works over those;
      past that the total is still exact when one index count answers it (a
      text query under --lang/--source/--axis alone; a --lemma with no
      filter but --lang) or a priced count does (a --lemma under any filter
      it takes, while the candidates stay within the reader budget), and
      otherwise it is printed as "at least N" — a bounded count, said so
      (`nabu search QUERY --count` counts every one).

      ORDER (--sort): corpus order (urn/citation) by default; left1/left2 —
      the first/second word before the keyword; right1/right2 — after it
      (left and right mean left1 and right1); date — the document's date,
      earliest first, undated last; source — by source. Words compare
      case- and accent-blind in the hit's language.

      SAMPLE (--sample N [--seed S]): N lines drawn at random from the
      matches read; the same seed over the same library gives the same
      lines (the footer prints the seed it drew with when none is given).

      TAKE AWAY (--out FILE [--format csv|jsonl]): every line read (or the
      sample) written to FILE — the format from --format or the file's
      extension — with FILE.manifest.json beside it: the query, filters,
      sort, sample and seed, the library state, the total, the date, and
      the licences and sources of the rows. The file's row count equals the
      printed total whenever the total is exact and no sample was drawn.

      Filters (as in search): --lang, --license, --source, --axis, --from/--to,
      --century, --date-basis, --place, --kind, --type, --facet, --lect,
      --script, --loans — with a text query and with --lemma alike (a
      filter means on a lemma concordance what it means on `search
      --lemma`; a date with one bound only answers a window only when the
      window reaches that bound, and the footer counts the documents left
      out so). --limit (default 20) caps the lines shown. A --lemma
      concordance sorted by date whose matches overflow the lines read is
      read in the lemma's own date order, so the lines are the oldest
      attestations.

      TIERS: the lines and the exact total come from the core library by
      default — everything outside the printed books of 1500–1800; --tier
      print reads those books alone, --tier all both (the core and print
      totals add up to the whole). The footer names the tier, and a short
      page says once when the other tier has lines too.

      A STAGE IN --lang: `--lang lat:med` keeps the Latin passages of
      documents at the Medieval Latin stage (or a more specific one under
      it) — the stage applied exactly as --lect applies it — and the total
      line names the stage. An id the language registry does not hold is
      refused naming the stages it holds; a stage given both in --lang and
      as a different --lect is refused. Commands that read the language
      alone refuse a stage in their --lang rather than drop it.

      BY SENSE (--sense ID|NAME): where the annotated corpus carries token
      senses (the Digital Corpus of Sanskrit's gold tokens and the Vedic
      treebank cite the ids of the dcs-senses shelf), the lines of ONE
      dictionary sense: the sense picked as `nabu sense` picks it (an id,
      ids joined by commas, or a sense name — a name that names several
      senses is refused with their ids), the passages read from the sense
      index in corpus order, and the keyword the very token that cites the
      sense, cut where that token is written. Each line ends with the
      token's lemma. With --lemma FORM, only that word's tokens in the
      sense: a passage citing the sense through another word gives no
      line, and the footer names those words. The total is exact (with
      --lemma, a floor past the #{Nabu::Query::Concord::POOL_CEILING} passages read). It takes --lemma,
      --source, --limit, --offset and --width; an unbuilt sense index is a
      hint, never a scan.

      KEYWORD: the keyword is found from the terms the match used, so quotes
      of any kind ('word', "word", «word», “word”) and punctuation around a
      word change nothing. A match whose word cannot be found in the line as
      written is never drawn as a line: it is counted under the lines and
      listed by address ("N matches whose word could not be shown in
      context").

      Layout: left context is trimmed to --width cells per side (default 40)
      and right-justified so the keyword column lines up; the right context is
      trimmed to the same width; clipped context is marked with …. Each row
      ends with the passage urn and [language]. Alignment counts East-Asian
      display width (Nabu::Display.width), so a lzh/ojp Han line lines up its
      keyword column exactly where a grc line does — each ideograph two cells.

      Examples:
        nabu concord μῆνιν --lang grc            # every attestation of μῆνιν, KWIC, with the total
        nabu concord μῆνιν --lang grc --sort right1
        nabu concord in principio erat --lang lat
        nabu concord --lemma λέγω --lang grc     # every inflection in context:
                                                 #   λέγουσι, εἶπας, εἰπεῖν…
        nabu concord sapientia --lang lat --sample 25 --seed 7
        nabu concord sapientia --lang lat --from -100 --to 100 --out sapientia.csv
        nabu concord --lemma λόγος --lang grc --from -500 --to -300
        nabu concord --sense 59344                # the sense "finger" (a linear measure)
        nabu concord --sense 59344 --lemma aṅguli # aṅguli in that sense only
    HELP
    option :lang, type: :string, banner: "CODE[:STAGE]",
                  desc: "Restrict to a passage language (e.g. grc, lat); with a stage (lat:med) also to that " \
                        "stage, as --lect applies it"
    option :license, type: :string,
                     desc: "Restrict to an exact license class (open, attribution, nc, …)"
    option :source, type: :string, banner: "SLUG", desc: "Restrict to one source (`nabu list` names the slugs)"
    option :tier, type: :string, enum: Nabu::Query::TierScope::TIERS,
                  desc: "Which part of the library the lines and the total come from: core (the default — " \
                        "everything outside the printed books of 1500–1800), print (those books alone) or all; " \
                        "--source reads its own source's tier"
    option :quality, type: :string, banner: "edited,transcribed",
                     desc: "Keep the sources whose text quality is one of these: edited, transcribed, " \
                           "corrected-ocr, machine-read, raw-ocr, machine-translated (as search --quality)"
    option :min_quality, type: :string, banner: "QUALITY",
                         desc: "Keep the sources at this text quality or better (as search --min-quality)"
    option :axis, type: :string, banner: "NAME[,NAME...]",
                  desc: "Restrict to the members of one or more research axes (config/axes.yml)"
    option :from, type: :numeric, banner: "YEAR",
                  desc: "Earliest date: signed historical year, negative = BCE (-300 = 300 BCE, no year 0)"
    option :to, type: :numeric, banner: "YEAR", desc: "Latest date: signed historical year"
    option :century, type: :numeric, banner: "N",
                     desc: "Shorthand for one century's --from/--to (6 = 6th c. CE, -2 = 2nd c. BCE)"
    option :date_basis, type: :string, banner: "CLASS[,CLASS...]",
                        desc: "Keep documents whose primary date is of this class " \
                              "(artifact, attributed, composition, edition, lifetime, silver)"
    option :place, type: :string, banner: "NAME|ns:id",
                   desc: "Provenance filter: a namespaced ref, a name, or a LIKE pattern (oxyrhynch%)"
    option :kind, type: :string, banner: "CLASS[/SUB[/SUB]]",
                  desc: "Document-kind filter over the ruled cross-corpus classes (as search --kind)"
    option :type, type: :string, banner: "PATTERN", desc: "Inscription-type facet filter (as search --type)"
    option :facet, type: :string, repeatable: true, banner: "NAME=PATTERN",
                   desc: "Facet filter by name (as search --facet; repeatable, AND)"
    option :lect, type: :string, banner: "LECT-ID",
                  desc: "Lect filter (nabu-lects module): this lect id or a more specific one under it"
    option :script, type: :string, banner: "TAG", desc: "Script filter, ISO 15924-style registry tag (latn, xsux)"
    option :loans, type: :string, banner: "CODE", desc: "Keep passages carrying a loan token of this origin code"
    option :limit, type: :numeric, default: 20, desc: "Maximum number of KWIC lines shown"
    option :fold, type: :boolean, default: false,
                  desc: "Fold the marks that are consonants in Ugaritic and like transliterations " \
                        "(ḫlm then also finds hlm, ḥlm)"
    option :offset, type: :numeric, default: 0,
                    desc: "Skip this many lines first, in the lines' order (the next page: --offset 20)"
    option :width, type: :numeric, default: Nabu::Query::Concord::DEFAULT_WIDTH,
                   desc: "Context characters per side (default #{Nabu::Query::Concord::DEFAULT_WIDTH})"
    option :lemma, type: :string, banner: "FORM",
                   desc: "Exact-lemma concordance over the treebanks (replaces the text query)"
    option :sense, type: :string, banner: "ID|NAME",
                   desc: "Concordance by word sense (DCS WordSem): the lines whose token cites this sense — " \
                         "an id or a sense name, as `nabu sense`; with --lemma, that word's tokens in the sense"
    option :sort, type: :string, banner: "POSITION",
                  desc: "Order: left1, left2, right1, right2 (left/right = left1/right1), date, source"
    option :sample, type: :numeric, banner: "N", desc: "Draw N lines at random from the matches read"
    option :seed, type: :numeric, banner: "S", desc: "The sample's seed (the same seed gives the same lines)"
    option :format, type: :string, banner: "csv|jsonl", desc: "The --out file's format (default: its extension)"
    option :out, type: :string, banner: "FILE",
                 desc: "Write every line read (or the sample) to FILE, with FILE.manifest.json beside it"
    option :json, type: :boolean, default: false, desc: Nabu::CLI::ToolJson::OPTION_HELP
    option :save, type: :string, banner: "NAME",
                  desc: "Save the result set as NAME (query, filters, library state, total, addresses): nabu rerun NAME"
    display_option
    def concord(*words)
      return print_tool_json("concord", words.join(" ")) if options[:json]

      query = words.join(" ").strip
      display_mode
      return concord_by_sense(query) if options[:sense]

      lemma = concord_lemma(query)
      request = concord_request(query, lemma)

      config = Nabu::Config.load
      catalog = open_catalog(config)
      fulltext = open_fulltext(config)
      raise Thor::Error, "no index — run nabu sync or nabu rebuild" unless catalog && fulltext
      if lemma && !fulltext.table_exists?(Nabu::Store::Indexer::LEMMA_TABLE)
        raise Thor::Error, "no lemma index (the fulltext index predates lemma search) — " \
                           "run nabu sync or nabu rebuild"
      end

      filters = concord_filters(catalog, config)
      request[:filters] = { lang: options[:lang], license: options[:license] }.merge(filters)
      concordance = Nabu::Query::Concord.new(
        catalog: catalog, fulltext: fulltext, lects: require_lects!(config, options[:lect]) || :auto,
        places: (Nabu::Places.load_default(canonical_dir: config.canonical_dir) if options[:place])
      )
      registry = Nabu::TierList.load(config.sources_path)
      concordance.tier_scope = lane_tier_scope(catalog, registry)
      offset = request[:offset]
      page = concordance.page(
        query.empty? ? nil : query, lemma: lemma, lang: options[:lang], license: options[:license],
                                    limit: offset + options[:limit].to_i, width: options[:width].to_i,
                                    filters: filters,
                                    sort: options[:sort], sample: request[:sample], seed: request[:seed],
                                    all: !options[:out].nil?, fold: options[:fold]
      )
      if options[:out]
        write_concordance(page, request, catalog: catalog, config: config)
      else
        print_concord_page(page, offset: offset)
        short = page.rows.size < offset + options[:limit].to_i
        say_lane_tier(concordance.tier_scope, registry, note: concordance.tier_note, short: short) do |other|
          concord_other_tier?(catalog, fulltext, registry, other, query, lemma)
        end
        say_quality_kept
        print_display_footer
      end
      say_window_left_out(**filters.except(:from, :to, :lect, :loans, :script),
                          lect: filters[:lect], script: filters[:script]&.strip&.downcase,
                          license: options[:license])
    rescue Nabu::Error => e
      raise Thor::Error, "concord: #{e.message}"
    ensure
      catalog&.disconnect
      fulltext&.disconnect
    end

    # const: the concord options the sense lane takes beside --sense
    # (and the presentation switches) — code, not corpus
    SENSE_CONCORD_OPTIONS = %w[sense lemma source limit offset width display json].freeze

    no_commands do
      # `concord --sense`: the lines of one word sense (Query::SenseConcord),
      # read from the catalog's sense index alone — no full-text index.
      def concord_by_sense(query)
        raise Thor::Error, "concord: --sense replaces the text query — give one or the other" unless query.empty?

        extra = options.keys.map(&:to_s) - SENSE_CONCORD_OPTIONS
        extra.reject! { |key| options[key] == self.class.commands["concord"].options[key.to_sym]&.default }
        unless extra.empty?
          raise Thor::Error, "concord: --sense takes --lemma, --source, --limit, --offset and --width — " \
                             "not #{extra.map { |key| "--#{key.tr('_', '-')}" }.join(', ')}"
        end

        config = Nabu::Config.load
        catalog = open_catalog(config)
        raise Thor::Error, "no catalog — run nabu sync or nabu rebuild" unless catalog

        offset = concord_offset(nil)
        lemma = options[:lemma]&.strip
        query = Nabu::Query::SenseConcord.new(catalog: catalog,
                                              facet_map: Nabu::FacetMap.load_default(config: config))
        page = query.page(options[:sense], lemma: (lemma unless lemma.to_s.empty?), source: options[:source],
                                           limit: options[:limit].to_i, offset: offset,
                                           width: options[:width].to_i)
        print_sense_concord(page, offset: offset)
        print_display_footer
      rescue Nabu::Query::Senses::Error => e
        raise Thor::Error, e.message.start_with?("concord:") ? e.message : "concord: #{e.message}"
      ensure
        catalog&.disconnect
      end

      def print_sense_concord(page, offset:)
        say "sense #{sense_concord_heading(page)}" unless page.senses.empty?
        lines = page.lines
        located = lines.select { |line| line.row.located }
        print_concord_rows(located.map(&:row), suffix: located.map { |line| "  (#{line.lemma})" })
        print_unlocated_rows(lines.map(&:row).reject(&:located))
        if page.senses.empty?
          return say "no sense matches #{page.query.inspect} in the sense index (an id, or a sense name — " \
                     "`nabu sense` lists them)"
        end

        say sense_concord_footer(page, offset)
        say "  the sense is cited through other words in: #{sense_concord_others(page.others)}" if page.others.any?
      end

      def sense_concord_heading(page)
        page.senses.map do |sense|
          label = sense.headword ? sense_name_gloss(sense.headword, sense.gloss) : "(not in a loaded shelf)"
          "#{sense.id} #{label}"
        end.join("; ")
      end

      def sense_concord_footer(page, offset)
        shown = page.lines.count { |line| line.row.located }
        total = "#{'at least ' if page.bounded}#{commas(page.total)} " \
                "#{page.total == 1 ? 'matching passage' : 'matching passages'} citing the sense"
        total += " through #{page.lemma}" if page.lemma
        range = offset.positive? && shown.positive? ? " — lines #{offset + 1}–#{offset + shown}" : ""
        note = page.bounded ? "; the first #{commas(page.read)} of its #{commas(page.passages)} passages read" : ""
        "#{shown} #{shown == 1 ? 'line' : 'lines'} of #{total} (KWIC; the keyword is the token citing the " \
          "sense; corpus order#{note})#{range}"
      end

      def sense_concord_others(others)
        shown = others.first(8).map { |word, count| "#{word} (#{commas(count)})" }
        shown << "… #{others.size - 8} more" if others.size > 8
        shown.join(", ")
      end

      # Does the other tier (+other+, an unbounded scope) hold a line? One
      # capped count (a text query) or a one-hit lemma read.
      def concord_other_tier?(catalog, fulltext, registry, other, query, lemma)
        scope = Nabu::Query::TierScope.bounded(other, Nabu::Store::TierRuns.snapshot(catalog),
                                               registry.tier_slugs("print"))
        if lemma
          probe = Nabu::Query::LemmaSearch.new(catalog: catalog, fulltext: fulltext)
          probe.tier_scope = scope
          return probe.run(lemma, limit: 1, lang: options[:lang], license: options[:license]).any?
        end

        probe = Nabu::Query::Search.new(catalog: catalog, fulltext: fulltext)
        probe.tier_scope = scope
        probe.count(query, lang: options[:lang], license: options[:license], cap: 1).positive?
      end

      # The --lemma value (nil without one), refusing a lemma beside a text
      # query and an empty query.
      def concord_lemma(query)
        lemma = options[:lemma]
        if lemma
          raise Thor::Error, "concord: --lemma replaces the text query — give one or the other" unless query.empty?

          lemma = lemma.strip
          raise Thor::Error, "concord: --lemma needs a lemma" if lemma.empty?
        elsif query.empty?
          raise Thor::Error, "concord: give a query"
        end
        lemma
      end

      # What was asked, validated before any store opens (the manifest's
      # request half).
      def concord_request(query, lemma)
        validate_license!(options[:license])
        Nabu::Query::Concord.sort_name(options[:sort])
        sample = options[:sample]&.to_i
        raise Thor::Error, "concord: --sample takes a count of 1 or more" if sample && sample < 1
        raise Thor::Error, "concord: --seed draws a sample — give --sample N with it" if options[:seed] && !sample
        if options[:format] && !options[:out]
          raise Thor::Error, "concord: --format names the --out file's format — give --out FILE"
        end

        Nabu::Query::ConcordExport.format_for(options[:format], options[:out]) if options[:out]
        { query: (query unless query.empty?), lemma: lemma, sort: options[:sort], sample: sample,
          seed: options[:seed]&.to_i, width: options[:width].to_i, offset: concord_offset(sample) }
      end

      # The document filters, as Concord takes them (TEXT_FILTERS keys);
      # with --lemma the ones it does not take (none of these today — the
      # metre filters are not concord options) are refused by name.
      def concord_filters(catalog, config)
        from, to = date_window
        _names, sources = axis_membership(command: "concord", config: config)
        facets = facet_filters
        filters = { source: options[:source], sources: sources, from: from, to: to, place: options[:place],
                    facets: facets, lect: options[:lect], script: options[:script],
                    date_basis: date_basis_filter, loans: loans_filter }
        Nabu::Query::Concord.refuse_lemma_filters!(filters) if options[:lemma]
        require_timeline!(catalog) if from || to || options[:place] || options[:date_basis]
        require_facets!(catalog) if facets
        validate_source!(catalog, options[:source])
        filters
      end

      # Render a page: the KWIC lines, the notes, the total line.
      def print_concord_page(page, offset: 0)
        rows = page.rows.drop(offset)
        print_concord_rows(rows.select(&:located))
        print_unlocated_rows(rows.reject(&:located))
        concord_notes(page).each { |note| say "note: #{note}" }
        if rows.empty?
          return say("no lines past the first #{offset}") if offset.positive? && page.rows.any?

          return say("no matches#{' among the occurrences read' if page.bounded}")
        end

        footer = concord_footer(page.with(rows: rows))
        say(offset.positive? ? "#{footer} — lines #{offset + 1}–#{offset + rows.size}" : footer)
      end

      # --offset: lines skipped first (0 or more); a sample is drawn whole
      # and an --out file holds every line, so neither pages.
      def concord_offset(sample)
        offset = options[:offset].to_i
        raise Thor::Error, "concord: --offset takes 0 or more" if offset.negative?
        return offset if offset.zero?
        raise Thor::Error, "concord: --offset pages the lines in order — a sample is drawn whole" if sample
        raise Thor::Error, "concord: --offset pages the printed lines — --out writes every line" if options[:out]

        offset
      end

      # The page's notes, and what a page over part of the matches means.
      def concord_notes(page)
        notes = page.notes.dup
        return notes if page.complete || page.cut

        tail = ", and the total past them is a floor — `nabu search --count` counts every one" if
          page.bounded && !page.uncounted
        notes << "the lines come from the first #{commas(page.read)} matches in corpus order#{tail}"
      end

      # Render KWIC rows (P8-3): left + keyword + right (each side already
      # trimmed to width by Concord), then the urn + [language] tag. The left
      # context is a fixed width, so keyword columns align down the page.
      # Non-gold lemma-mode rows carry the search --lemma tag (P26-4 silver,
      # P34-3 equivalence); gold and text-mode rows render exactly as before.
      # +suffix+: a text per row put at its end (the sense lane's lemma).
      def print_concord_rows(rows, suffix: [])
        width = options[:width].to_i
        qualities = rows.empty? ? {} : source_text_qualities
        rows.each_with_index do |row, index|
          tier = row.tier && row.tier != "gold" ? " [#{row.tier}]" : ""
          quality = Nabu::TextQuality.tag(qualities[row.source])
          tier += " [#{quality}]" if quality
          left, keyword, right = concord_display_pieces(row, width)
          say "#{left}#{keyword}#{right}  #{row.urn}#{" [#{row.language}]" if row.language}#{tier}#{suffix[index]}"
        end
      end

      # The matches whose word could not be found in the line as written:
      # never drawn as a line (no context could be cut), counted in a
      # sentence and listed by address so each can be read whole.
      def print_unlocated_rows(rows)
        return if rows.empty?

        noun = rows.size == 1 ? "match whose word" : "matches whose word"
        say "#{rows.size} #{noun} could not be shown in context (read the passage whole with nabu show):"
        rows.each { |row| say "  #{row.urn}#{" [#{row.language}]" if row.language}" }
      end

      # "N lines of TOTAL matching passages (…; order)" — the total exact or
      # said to be bounded; the sample's seed; each non-gold share counted
      # so a mixed page is never silently mixed.
      def concord_footer(page)
        rows = page.rows.select(&:located)
        lines = "#{rows.size} #{rows.size == 1 ? 'line' : 'lines'}"
        lines += " sampled (seed #{page.seed})" if page.seed
        footer = "#{lines} of #{concord_total(page)} (KWIC; keyword in pristine text; #{concord_order(page)})"
        silver = rows.count { |row| row.tier == "silver" }
        footer += " — #{silver} silver (automatic lemmatization)" if silver.positive?
        equivalence = rows.count { |row| row.tier == "equivalence" }
        footer += " — #{equivalence} equivalence (Classical-Latin equivalents)" if equivalence.positive?
        footer
      end

      def concord_total(page)
        noun = page.total == 1 ? "matching passage" : "matching passages"
        stage = " in #{page.stage.name} (#{page.stage.lect})" if page.stage
        "#{'at least ' if page.bounded}#{commas(page.total)} #{noun}#{stage}"
      end

      def concord_order(page)
        case page.sort
        when nil then "corpus order"
        when "date" then "sorted by date, undated last"
        when "source" then "sorted by source"
        else "sorted by #{page.sort} (#{page.sort.start_with?('left') ? 'before' : 'after'} the keyword)"
        end
      end

      # --out: the rows to FILE and the manifest beside it, then one line
      # saying what was written.
      def write_concordance(page, request, catalog:, config:)
        path = options[:out]
        format = Nabu::Query::ConcordExport.format_for(options[:format], path)
        ledger = open_readonly_ledger(config)
        state = Nabu::Ops::LibraryState.current(catalog: catalog, ledger: ledger)
        manifest = Nabu::Query::ConcordExport.manifest(page: page, request: request, library_state: state,
                                                       format: format, file: path)
        File.write(path, Nabu::Query::ConcordExport.serialize(page.rows, format))
        manifest_path = Nabu::Query::ConcordExport.manifest_path(path)
        File.write(manifest_path, "#{JSON.pretty_generate(manifest)}\n")
        concord_notes(page).each { |note| say "note: #{note}" }
        say "wrote #{commas(page.rows.size)} #{page.rows.size == 1 ? 'line' : 'lines'} to #{path} " \
            "(#{format}; manifest #{manifest_path}) — of #{concord_total(page)}"
      ensure
        ledger&.disconnect
      end

      # Concord's columns were padded by Concord over the PRE-display pieces;
      # a display transform (stripped marks, isolate wrapping, token coloring)
      # changes their cell width, so re-pad here over DISPLAY CELLS
      # (Nabu::Display.rjust/ljust — ANSI SGR and isolates count 0, wide
      # clusters count 2) to keep the keyword column at exactly +width+ cells.
      def concord_display_pieces(row, width)
        left = display_text(row.left.sub(/\A +/, ""), row.language)
        right = display_text(row.right.sub(/ +\z/, ""), row.language)
        keyword = display_text(row.keyword, row.language)
        [Nabu::Display.rjust(left, width), keyword, Nabu::Display.ljust(right, width)]
      end
    end
  end
end
