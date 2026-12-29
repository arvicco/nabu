# frozen_string_literal: true

require_relative "text_fabric"

module Nabu
  module Adapters
    # CUC — the Copenhagen Ugaritic Corpus: the CACCHT project's Text-Fabric
    # edition of the alphabetic-cuneiform tablets of Ugarit and Ras Ibn Hani
    # (github.com/DT-UCPH/cuc). A text-fabric registrant; all corpus policy
    # lives here, the family stays format-only.
    #
    # == Version pin and fetch
    #
    # PINNED to the tf/0.4.0 dataset directory (46 feature files ≈ 5.4 MB,
    # written 2026-11-24): the sparse GitFetch cone declares ["tf/0.4.0",
    # "README.md"] (the README carries the human license badge and the
    # coverage list). Upstream lands each release in a NEW directory, so the
    # pin holds until it is moved here. The cone only ever WIDENS on an
    # existing checkout (GitFetch#widen_sparse_cone!), so a tree fetched at
    # the earlier tf/0.2.8 pin keeps that directory beside the new one.
    #
    # == License (verbatim, every .tf header, re-read 2026-12-13)
    #
    # "@licence=Creative Commons Attribution-NonCommercial 4.0
    # International License" + "@licenceUrl=http://creativecommons.org/
    # licenses/by-nc/4.0/" (upstream's British spelling of the key); the
    # README's CC BY-NC 4.0 badge and Zenodo DOI 10.5281/zenodo.10695308
    # agree → class nc, recorded on every serving surface.
    #
    # == Identity: document = tablet, passage = column + line
    #
    # The corpus's own citation grain (otext sectionTypes tablet,column,
    # line; sectionFeatures tablet,column,line_label). tablet.tf names a
    # tablet by its KTU number, or by its Ras Ibn Hani excavation number
    # (RIH II, 2019) when the text has no KTU number yet:
    #
    # - "KTU <n>.<n>"  → urn:nabu:cuc:ktu-<n>.<n> (unchanged from the
    #   tf/0.2.8 pin: all 279 tablets held there keep their urn — the names
    #   are byte-identical at tf/0.4.0, none renamed);
    # - "RIH <yy>/<nn><L>" → urn:nabu:cuc:rih-<yy>.<nn><L> — the slash
    #   becomes the dot of the KTU shape, the letter suffix stays as
    #   printed, and the edition's square brackets (a restored part of the
    #   excavation number: "RIH 84/14[A]", "RIH 84/[30B]", "RIH 86/[03]")
    #   drop from the urn — a citation, not content — and stay verbatim in
    #   the title and metadata. 15 tablets carry this shape at tf/0.4.0.
    #
    # Any other name shape is upstream drift: the tablet is NOT yielded and
    # is counted as unrecognized in the discovery census (never guessed,
    # and never fatal to the rest of the corpus). A RIH text that later
    # gains a KTU number will be renamed upstream and so change urn — the
    # urn follows upstream's own name, on purpose.
    #
    # Passage urns are <doc-urn>:<column>.<line_label>. Column labels are
    # roman numerals ("I".."VIII") or "fragm. a/b/c" (a fragment section
    # with its own line numbering); the urn strips the label's whitespace
    # ("fragm.a"), the "column" annotation keeps it verbatim. line_label
    # (the line's address as printed) equals the integer line number on
    # every line at the pin; it rides annotations only where it differs.
    #
    # == Text and tokens
    #
    # Passage text is the corpus's own text-orig-full rendering —
    # {sign}{after} per slot (otext.tf) — so word dividers read where the
    # tablet has them: at tf/0.4.0 the divider is no longer a sign but the
    # "after" material of the slot it follows ("ašr . nkl w ib ."). The
    # line is assembled byte-verbatim, NFC at the boundary, trailing
    # whitespace stripped. Leading spaces are tablet position ("gap"
    # signs), "x" the illegible sign, "…" a break — all kept as shipped.
    # The edition's emendations (emen.tf, per sign) are printed into the
    # line in Leiden brackets — restored signs in [ ], signs the scribe
    # omitted in ⟨ ⟩ (EMENDATION_MARKS) — so a restoration never reads as
    # preserved text: "ttpp . anhb[m . d alp . šd]" (KTU 1.3 III 1). The
    # index form joins a word across a bracket (Normalize.join_split_words),
    # so every word indexes as before; the whole release was checked token
    # for token against the unmarked rendering (2026-12-29: 3,637 of 9,390
    # lines marked, no indexed word changed).
    # Lines that render whitespace-only are SKIPPED (a text store cannot
    # hold an empty passage) and listed in document metadata "empty_lines"
    # as citation labels, so the gap is visible.
    #
    # Tokens are WORD-grain: "n" (the TF word node — release-local: Text-
    # Fabric renumbers nodes per release), "type" (upstream's word
    # category: lexical, unreadable, gap, numeric, logogram, editorial,
    # divider), "form" (g_cons, the consonantal word, absent where none),
    # "trailer"/"utrailer"/"trailer_emen" (the interword divider in Latin
    # and Ugaritic script and its emendation), and "signs" — one entry per
    # sign slot: "sign" (transliteration) + "usign" (Ugaritic cuneiform)
    # always, then verbatim when present: "after"/"uafter" (the divider
    # following the sign), "type" (cons, sep, gap, unreadable, divider,
    # number, logogram…), "cert", "emen", "alt", "cont", "sign_source" (the
    # original spelling of a normalized short-alphabet letter) and
    # "sign_index".
    #
    # == Language — word grain upstream, line grain here
    #
    # language.tf is WORD-grain (Ugaritic 31,941 / Hurrian 681 / Akkadian
    # 130 words; absent on 260 where no language is assigned or a passage
    # is given two languages without saying which word is which).
    # Censused: no line mixes languages, so the passage carries its words'
    # language losslessly — uga / xhu / akk (the stored text is Latin
    # transliteration; the artifact's Ugaritic alphabet is recorded per
    # code in config/artifact_scripts.yml). A line whose words carry two
    # languages is upstream drift: ParseError (the tablet quarantines,
    # the rest load). A line with no assigned word takes its tablet's
    # language when tablet_language names exactly one, else "und"
    # (the three "Hurrian and Ugaritic" tablets with unassigned lines, and
    # the three tablets with no language at all: KTU 5.24, 5.27, 7.191).
    # The document's language is the majority language of its assigned
    # words; with none assigned, tablet_language's single language, else
    # "und". tablet_language rides metadata verbatim, and "languages"
    # lists every determined code the tablet's passages carry (the
    # language facet; "und" is not a claim and stays out).
    # Any language value not in LANGUAGE_BY_VALUE is a ParseError — a
    # language is never guessed.
    #
    # == Line, column and tablet features
    #
    # Line-grain features ride passage annotations verbatim when present:
    # surface (obv./rev./edges — tf/0.4.0's cleaned successor of side.tf),
    # surface_cert, surface_source (the RIH II French label), numbering
    # ("relative" where a prime or lacuna precedes), line_mark and
    # line_mark_cert (an epigraphic tick), erratum (the improved reading's
    # source), number. Boundary nodes (rulings and breaks between lines:
    # boundary_kind/boundary_source, prev/next edges) ride the line they
    # follow ("position" after) or, with no preceding line, the line they
    # precede ("before"); a boundary touching no line rides document
    # metadata "boundaries". Tablet grain rides document metadata:
    # tablet_info (as "info", verbatim), rih (the Ras Ibn Hani citation —
    # for 75 texts beside their KTU name), source_edition (as "edition": "RIH II" — the siglum, not a date), and
    # the alias nodes — the three superseded KTU numbers
    # (KTU 1.8, 1.99, 2.19) whose text now lives inside another tablet —
    # as "catalogue_aliases" on the tablet holding that text.
    #
    # == Mined axes
    #
    # - genre: "ktu_category" — the KTU catalogue division the tablet's own
    #   number names ("KTU 2" = letters …), folded in config/kind_map.yml.
    #   A tablet named by RIH number carries none.
    # - place: "findspot" — "Ras Ibn Hani" for every text of the RIH II
    #   edition (source_edition / rih: RIH numbers ARE the Ras Ibn Hani
    #   excavation registry). The KTU-only tablets carry no per-tablet
    #   find-spot in the asset (KTU spans "Ugarit, Ras Ibn Hani and other
    #   places"), so none is claimed — declared coarse.
    # - date: the asset carries no date feature (46 files censused).
    #
    # == Census (otype.tf at the pin, 2026-12-13) and reconciliation
    #
    # 177,132 signs / 33,012 words / 9,554 lines / 534 columns / 456
    # tablets / 1,417 boundaries / 3 aliases. Upstream's README advertises
    # "456 texts" (366 KTU + 90 RIH II) — exact. Discovery yields 455: KTU
    # 1.150 is a tablet node over one synthetic slot with no line at this
    # release, SKIPPED by rule (counted in discovery_skips).
    class Cuc < Nabu::Adapter
      REPO_URL = "https://github.com/DT-UCPH/cuc"

      VERSION = "0.4.0"

      # The sparse cone: the pinned dataset + the README carrying the human
      # license badge and coverage list.
      SPARSE_PATHS = ["tf/#{VERSION}", "README.md"].freeze

      TF_DIR = File.join("tf", VERSION).freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "cuc",
        name: "CUC — Copenhagen Ugaritic Corpus (CACCHT/DT-UCPH, Text-Fabric tf/#{VERSION})",
        license: "CC BY-NC 4.0 (every .tf header verbatim, upstream's British spelling of the key: " \
                 "\"@licence=Creative Commons Attribution-NonCommercial 4.0 International License\" + " \
                 "\"@licenceUrl=http://creativecommons.org/licenses/by-nc/4.0/\"; README badge and " \
                 "Zenodo DOI 10.5281/zenodo.10695308 agree)",
        license_class: "nc",
        upstream_url: REPO_URL,
        parser_family: "text-fabric"
      )

      URN_PREFIX = "urn:nabu:cuc:"

      KTU_NAME = /\AKTU (\d+\.\d+)\z/
      RIH_NAME = %r{\ARIH (\d+)/(\d+)([A-Z]?)\z}

      # language.tf / tablet_language.tf values → registry codes.
      LANGUAGE_BY_VALUE = { "Ugaritic" => "uga", "Hurrian" => "xhu", "Akkadian" => "akk" }.freeze

      UNDETERMINED = "und"

      # Ras Ibn Hani: the find-spot every RIH II text names by its number.
      RIH_FINDSPOT = "Ras Ibn Hani"

      # Sign-grain features riding each token's "signs" entries verbatim.
      # emen.tf values printed as Leiden brackets in the passage text
      # (Krummrey–Panciera): "restored" (63,879 signs at the pin) → [ ],
      # "missing" (142, a sign the scribe left out, supplied) → ⟨ ⟩.
      # "excised", "redundant" and "remark" stay unmarked in the text: CUC
      # does not say which bracket its sources print for them; the value
      # rides every sign's token entry either way.
      EMENDATION_MARKS = { "restored" => %w[[ ]].freeze, "missing" => %w[⟨ ⟩].freeze }.freeze

      SIGN_FEATURES = %w[after uafter type cert emen alt cont sign_source sign_index].freeze

      # Word-grain features riding tokens verbatim (beside form = g_cons).
      WORD_FEATURES = %w[type trailer utrailer trailer_emen].freeze

      # Line-grain features riding passage annotations verbatim.
      LINE_FEATURES = %w[surface surface_cert surface_source numbering line_mark line_mark_cert
                         erratum number].freeze

      # Tablet-grain features riding document metadata verbatim.
      # ktu.tf and tablet@rih.tf are not carried: censused, ktu always
      # equals the tablet name where present, and tablet@rih always equals
      # rih where present and the tablet name otherwise.
      TABLET_FEATURES = { "tablet_info" => "info", "rih" => "rih", "source_edition" => "edition",
                          "tablet_language" => "tablet_language" }.freeze

      def self.manifest
        MANIFEST
      end

      # One DocumentRef per tablet node with a recognized name and at least
      # one line, sorted by urn. A workdir without the pinned dataset
      # (pre-fetch) yields nothing.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        census(workdir)[:refs].each(&block)
      end

      def discovery_skips(workdir)
        census = census(workdir)
        notes = census[:unrecognized].map do |name|
          "tablet #{name.inspect}: not a KTU or RIH name shape (or its urn collides) — upstream drift"
        end
        census[:lineless].each { |name| notes << "tablet #{name.inspect}: no line at this release — skipped by rule" }
        DiscoverySkips.new(skipped_by_rule: census[:lineless].size, unrecognized: census[:unrecognized].size,
                           notes: notes)
      end

      def parse(document_ref)
        corpus = corpus(document_ref.path)
        build_document(
          corpus,
          urn: document_ref.id,
          tablet: document_ref.metadata.fetch("tablet"),
          node: document_ref.metadata.fetch("node")
        )
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force,
                   sparse: SPARSE_PATHS)
      end

      # "KTU 1.24" → "ktu-1.24"; "RIH 84/14[A]" → "rih-84.14A"; nil for any
      # other shape.
      def self.urn_tail(name)
        if (match = KTU_NAME.match(name))
          "ktu-#{match[1]}"
        elsif (match = RIH_NAME.match(name.delete("[]")))
          "rih-#{match[1]}.#{match[2]}#{match[3]}"
        end
      end

      private

      # Seam for tests (the house local-git pattern).
      def repo_url
        REPO_URL
      end

      def census(workdir)
        dir = File.join(workdir, TF_DIR)
        @census ||= {}
        @census[dir] ||= build_census(dir)
      end

      def build_census(dir)
        empty = { refs: [], unrecognized: [], lineless: [] }
        return empty unless File.file?(File.join(dir, "otype.tf")) && File.file?(File.join(dir, "tablet.tf"))

        corpus = corpus(dir)
        minted = corpus.tablets.map { |node, name| [node, name, self.class.urn_tail(name)] }
        counts = minted.map(&:last).compact.tally
        census = minted.each_with_object(empty) do |(node, name, tail), acc|
          if tail.nil? || counts[tail] > 1
            acc[:unrecognized] << name
          elsif corpus.lines_of(node).empty?
            acc[:lineless] << name
          else
            acc[:refs] << Nabu::DocumentRef.new(source_id: manifest.id, id: "#{URN_PREFIX}#{tail}", path: dir,
                                                metadata: { "tablet" => name, "node" => node })
          end
        end
        census[:refs].sort_by!(&:id)
        census
      end

      def corpus(dir)
        @corpus ||= {}
        @corpus[dir] ||= Corpus.new(Nabu::Adapters::TextFabric::Dataset.new(dir))
      end

      def build_document(corpus, urn:, tablet:, node:)
        lines = corpus.lines_of(node)
        raise ParseError, "#{corpus.dir}: tablet #{tablet} (node #{node}) has no lines" if lines.empty?

        tablet_codes = corpus.tablet_language_codes(node)
        built = lines.map { |line| build_line(corpus, line, tablet_codes: tablet_codes) }
        kept, empty = built.partition { |line| line[:text] }
        raise ParseError, "#{corpus.dir}: tablet #{tablet} renders entirely whitespace" if kept.empty?

        language = document_language(built, tablet_codes)
        document = Nabu::Document.new(
          urn: urn, language: language, title: tablet, canonical_path: corpus.dir,
          metadata: document_metadata(corpus, node, tablet: tablet, kept: kept, empty: empty)
        )
        kept.each_with_index do |line, sequence|
          document << passage(line, urn: urn, sequence: sequence)
        end
        document
      end

      def document_metadata(corpus, node, tablet:, kept:, empty:)
        metadata = { "tablet" => tablet }
        TABLET_FEATURES.each do |feature, key|
          value = corpus.tablet_feature(feature, node)
          metadata[key] = value unless value.nil?
        end
        languages = kept.map { |line| line[:language] }.uniq.sort - [UNDETERMINED]
        metadata["languages"] = languages unless languages.empty?
        category = KTU_NAME.match(tablet)&.then { |match| "KTU #{match[1].split('.').first}" }
        metadata["ktu_category"] = category if category
        metadata["findspot"] = RIH_FINDSPOT if metadata.key?("rih") || metadata["edition"] == "RIH II"
        aliases = corpus.aliases_in(node)
        metadata["catalogue_aliases"] = aliases unless aliases.empty?
        loose = corpus.loose_boundaries_in(node)
        metadata["boundaries"] = loose unless loose.empty?
        metadata["empty_lines"] = empty.map { |line| line[:cite] } unless empty.empty?
        metadata
      end

      # Majority language of the tablet's assigned words; with none
      # assigned, tablet_language's single language, else "und".
      def document_language(built, tablet_codes)
        counts = Hash.new(0)
        built.each { |line| line[:word_codes].each { |code| counts[code] += 1 } }
        return counts.max_by { |code, count| [count, code] }.first unless counts.empty?

        tablet_codes.size == 1 ? tablet_codes.first : UNDETERMINED
      end

      def passage(line, urn:, sequence:)
        annotations = { "column" => line[:column], "line" => line[:line] }
        annotations["line_label"] = line[:label] unless line[:label] == line[:line].to_s
        annotations.merge!(line[:features])
        annotations["boundaries"] = line[:boundaries] unless line[:boundaries].empty?
        annotations["tokens"] = line[:tokens]
        Nabu::Passage.new(urn: "#{urn}:#{line[:cite]}", language: line[:language], text: line[:text],
                          annotations: annotations, sequence: sequence)
      end

      # One line of a tablet. :text is nil for a whitespace-only render,
      # which the document builder records instead of minting a passage.
      def build_line(corpus, line, tablet_codes:)
        span = corpus.slot_span(line.node)
        raise ParseError, "#{corpus.dir}: line node #{line.node} has no slots" if span.nil?

        text = Nabu::Normalize.nfc(marked_text(corpus, span))
        words = corpus.words_in(span)
        word_codes = words.filter_map { |word| corpus.word_language(word.node) }
        {
          cite: "#{line.column.gsub(/\s+/, '')}.#{line.label}",
          column: line.column, line: line.number, label: line.label,
          text: (text.match?(/\A\p{Space}*\z/) ? nil : text),
          language: line_language(corpus, line, word_codes, tablet_codes),
          word_codes: word_codes,
          features: corpus.line_features(line.node),
          boundaries: corpus.boundaries_of(line.node),
          tokens: words.map { |word| token(corpus, word) }
        }
      end

      # text-orig-full ({sign}{after}) with the edition's EMENDATION_MARKS
      # around each run of equally emended signs. A bracket opens at the
      # run's first non-blank sign and closes after its last sign, before
      # that sign's divider; a run of blank positions only (lost signs
      # with no reading) takes no bracket — tablet layout, as shipped.
      def marked_text(corpus, span)
        text = +""
        run = nil
        opened = false
        pending_after = ""
        (span.first..span.last).each do |slot|
          mark = EMENDATION_MARKS[corpus.sign_feature("emen", slot)]
          if mark != run
            close_mark(text, run.last) if opened
            run = mark
            opened = false
          end
          text << pending_after
          sign = corpus.sign(slot)
          if run && !opened && sign.match?(/\S/)
            text << run.first
            opened = true
          end
          text << sign
          pending_after = corpus.sign_feature("after", slot).to_s
        end
        close_mark(text, run.last) if opened
        (text << pending_after).rstrip
      end

      # +mark+ appended to +text+ ahead of its trailing blanks.
      def close_mark(text, mark)
        blanks = text[/\s*\z/]
        text.insert(text.length - blanks.length, mark)
      end

      def line_language(corpus, line, word_codes, tablet_codes)
        codes = word_codes.uniq
        if codes.size > 1
          raise ParseError, "#{corpus.dir}: line node #{line.node} mixes languages #{codes.inspect} — " \
                            "censused never at the pin; upstream drift"
        end
        return codes.first if codes.size == 1

        tablet_codes.size == 1 ? tablet_codes.first : UNDETERMINED
      end

      def token(corpus, word)
        token = { "n" => word.node }
        form = corpus.word_feature("g_cons", word.node)
        token["form"] = form if form
        WORD_FEATURES.each do |name|
          value = corpus.word_feature(name, word.node)
          token[name] = value unless value.nil?
        end
        token["signs"] = (word.first..word.last).map { |slot| sign_entry(corpus, slot) }
        token
      end

      def sign_entry(corpus, slot)
        entry = { "sign" => corpus.sign(slot), "usign" => corpus.usign(slot) }
        SIGN_FEATURES.each do |name|
          value = corpus.sign_feature(name, slot)
          entry[name] = value unless value.nil?
        end
        entry
      end

      # The CUC-shaped view over a TextFabric::Dataset: which features ride
      # where is cuc POLICY, so it lives here, not in the family.
      class Corpus
        Line = Data.define(:node, :number, :label, :column)
        Word = Data.define(:node, :first, :last)

        def initialize(dataset)
          @dataset = dataset
        end

        def dir = @dataset.dir

        # { tablet node => name } in node order — restricted to otype's
        # tablet range.
        def tablets
          @tablets ||= begin
            first, last = type_span("tablet")
            @dataset.feature("tablet").each_pair
                    .select { |node, _name| node.between?(first, last) }.to_h
          end
        end

        def tablet_feature(name, tablet_node)
          @dataset.feature(name).fetch(tablet_node)
        end

        # tablet_language's codes: "Hurrian and Ugaritic" → ["xhu", "uga"];
        # [] where absent.
        def tablet_language_codes(tablet_node)
          value = @dataset.feature("tablet_language").fetch(tablet_node)
          return [] if value.nil?

          value.split(" and ").map { |name| code!(name, "tablet_language.tf", tablet_node) }
        end

        # Lines of a tablet in slot order, each with its integer number,
        # printed label and enclosing column label (every line is censused
        # inside exactly one column).
        def lines_of(tablet_node)
          span = slot_span(tablet_node)
          return [] if span.nil?

          line_slot_spans.filter_map do |first, _last, node|
            next unless first.between?(span.first, span.last)

            Line.new(node: node, number: @dataset.feature("line").fetch(node),
                     label: @dataset.feature("line_label").fetch(node).to_s, column: column_of(first))
          end
        end

        def slot_span(node)
          ranges = @dataset.slot_ranges(node)
          return nil if ranges.nil? || ranges.empty?

          [ranges.first.first, ranges.last.last]
        end

        # otext's text-orig-full: {sign}{after}.
        def rendered(slot) = "#{sign(slot)}#{@dataset.feature('after').fetch(slot, '')}"
        def sign(slot) = @dataset.feature("sign").fetch(slot, "")
        def usign(slot) = @dataset.feature("usign").fetch(slot, "")

        def sign_feature(name, slot)
          @dataset.feature(name).fetch(slot)
        end

        def word_feature(name, node)
          @dataset.feature(name).fetch(node)
        end

        def line_features(line_node)
          Cuc::LINE_FEATURES.each_with_object({}) do |name, features|
            value = @dataset.feature(name).fetch(line_node)
            features[name] = value unless value.nil?
          end
        end

        # A word's language code, nil where upstream assigns none; an
        # unknown value fails loudly.
        def word_language(word_node)
          value = @dataset.feature("language").fetch(word_node)
          value && code!(value, "language.tf", word_node)
        end

        # Boundaries attached to a line: those following it ("after"), and
        # those with no preceding line that precede it ("before").
        def boundaries_of(line_node)
          boundary_index[:lines].fetch(line_node, [])
        end

        # Boundaries touching no line whose anchor slot lies in the tablet.
        def loose_boundaries_in(tablet_node)
          in_span(tablet_node, boundary_index[:loose])
        end

        # The superseded KTU numbers whose text lies inside the tablet.
        def aliases_in(tablet_node)
          in_span(tablet_node, alias_list)
        end

        # Words whose first slot lies in +span+, ascending (words are
        # censused contiguous and never crossing line boundaries).
        def words_in(span)
          list = word_list
          index = list.bsearch_index { |word| word.first >= span.first } || list.size
          words = []
          while index < list.size && list[index].first <= span.last
            words << list[index]
            index += 1
          end
          words
        end

        private

        def code!(value, file, node)
          Cuc::LANGUAGE_BY_VALUE.fetch(value) do
            raise Nabu::ParseError, "#{dir}: #{file} says #{value.inspect} for node #{node} — not a " \
                                    "censused language, and a language is never guessed"
          end
        end

        # [slot, entry] pairs whose slot lies in the tablet's span.
        def in_span(tablet_node, pairs)
          span = slot_span(tablet_node)
          return [] if span.nil?

          pairs.filter_map { |slot, entry| entry if slot.between?(span.first, span.last) }
        end

        def boundary_index
          @boundary_index ||= begin
            index = { lines: {}, loose: [] }
            type_ranges("boundary").each do |first, last|
              (first..last).each { |node| index_boundary(index, node) }
            end
            index
          end
        end

        # A boundary oslots does not cover has no position (a trimmed
        # dataset); every boundary node is covered at the pin.
        def index_boundary(index, node)
          span = slot_span(node)
          return if span.nil?

          entry = { "kind" => @dataset.feature("boundary_kind").fetch(node),
                    "source" => @dataset.feature("boundary_source").fetch(node) }.compact
          previous = edge_target("boundary_prev", node)
          following = edge_target("boundary_next", node)
          if previous
            (index[:lines][previous] ||= []) << entry.merge("position" => "after")
          elsif following
            (index[:lines][following] ||= []) << entry.merge("position" => "before")
          else
            index[:loose] << [span.first, entry]
          end
        end

        def edge_target(name, node)
          value = @dataset.feature(name).fetch(node)
          value && TextFabric.integer!(value, path: File.join(dir, "#{name}.tf"))
        end

        def alias_list
          @alias_list ||= type_ranges("alias").flat_map do |first, last|
            (first..last).filter_map do |node|
              span = slot_span(node)
              next if span.nil?

              entry = { "alias" => @dataset.feature("catalogue_alias").fetch(node),
                        "target" => @dataset.feature("catalogue_target").fetch(node),
                        "source" => @dataset.feature("catalogue_alias_source").fetch(node) }.compact
              [span.first, entry]
            end
          end
        end

        def type_ranges(type)
          @dataset.type_ranges.fetch(type, [])
        end

        def type_span(type)
          ranges = @dataset.type_ranges.fetch(type) do
            raise Nabu::ParseError, "#{dir}: otype.tf declares no #{type.inspect} nodes"
          end
          [ranges.first.first, ranges.last.last]
        end

        # The column label enclosing +slot+ — every line is censused inside
        # exactly one column, so a miss is damage.
        def column_of(slot)
          spans = column_slot_spans
          index = spans.bsearch_index { |first, _last, _node| first > slot }
          index = index.nil? ? spans.size - 1 : index - 1
          if index.negative? || slot > spans[index][1]
            raise Nabu::ParseError, "#{dir}: slot #{slot} lies in no column — otext promises " \
                                    "tablet,column,line sectioning"
          end

          @dataset.feature("column").fetch(spans[index][2])
        end

        def column_slot_spans
          @column_slot_spans ||= grain_slot_spans("column")
        end

        def line_slot_spans
          @line_slot_spans ||= grain_slot_spans("line")
        end

        # Ascending [first_slot, last_slot, node] for one grain.
        def grain_slot_spans(type)
          first, last = type_span(type)
          spans = []
          @dataset.feature("oslots").each_pair do |node, spec|
            next unless node.between?(first, last)

            ranges = TextFabric.parse_ranges(spec, path: File.join(dir, "oslots.tf"))
            spans << [ranges.first.first, ranges.last.last, node]
          end
          spans.sort
        end

        # Ascending Words (first-slot order).
        def word_list
          @word_list ||= grain_slot_spans("word").map do |first, last, node|
            Word.new(node: node, first: first, last: last)
          end
        end
      end
    end
  end
end
