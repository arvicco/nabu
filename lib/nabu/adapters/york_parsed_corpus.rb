# frozen_string_literal: true

require "stringio"
require "uri"
require_relative "../fetch/zip_fetch"
require_relative "penn_psd_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # The shared layer of the two York parsed corpora of Old English — the
    # York-Toronto-Helsinki Parsed Corpus of Old English Prose (YCOE, slug
    # ycoe) and the York-Helsinki Parsed Corpus of Old English Poetry
    # (YCOEP, slug ycoep). Both are Penn-bracketed in one annotation scheme
    # (the PPCME2 scheme adapted to Old English), both write the Old English
    # letters in the same ASCII codes, both ship as one frozen zip on the
    # Oxford Text Archive's LLDS repository. The subclasses carry what
    # differs: the zip, its layout, the licence statements, the mined
    # metadata. One document per .psd file, one passage per tree.
    #
    # == The character codes (decoded here, at the adapter boundary)
    #
    # YCOE's own documentation (doc/annotation/YcoeMeta.htm, "The text")
    # prints the table: "Special characters (thorn, ash, eth) have been
    # converted to their Helsinki equivalents" — eth +d, Eth +D, thorn +t,
    # Thorn +T, ash +a, Ash +A, e-cedilla +e, barred t +tt, barred l vel.
    # CHARACTER_CODES holds the seven letter codes (e-cedilla decodes to
    # U+0229 ȩ, the letter the table names). Two rows are NOT applied, both
    # declared in UNAPPLIED_ROWS: "+tt" cannot be told apart from +t
    # followed by t, and the corpus's only four "+tt" words read þ + t
    # (eor+ttylion, wi+tteoh, ri+tt, o+ttogen — eorþtylion, wiþteoh …), so
    # +t decodes and the t stays; "vel" is barred l already written out as
    # the Latin word. Any other "+<letter>" is left verbatim and counted on
    # the document as "undefined_codes" (the census of both zips finds only
    # +E, capital e-cedilla, which the table omits: 5 tokens in the parsed
    # prose — PASC+E, ANDRE+E, +Euan, +Efne …; none in the verse). YCOEP
    # ships no documentation; its files use the same codes
    # (+t +d +a +e +A +D +T, and nothing else), so the one table serves
    # both. The decoding applies to the surface text and the token forms;
    # the "tree" annotation, the (ID …) citations and the CODE comments keep
    # upstream's ASCII verbatim. Surface text is NFC.
    #
    # == Two YCOE conventions the surface honours
    #
    # - "$" opens every emended word or word part (YcoeMeta.htm,
    #   "Emendations": "marked as emendations with the emendation symbol $
    #   on the beginning of every word or partial word emended"; censused
    #   only ever word-initial). It leaves the surface; the token keeps the
    #   bare form with "emended" => true.
    # - YCOEP closes 104 trees with the leaf (. FULL-STOP). Undocumented (the
    #   poetry zip has no manual); it is not a punctuation mark the edition
    #   prints, so it leaves the surface and stays a token verbatim.
    #
    # == Upstream defects, set aside by rule and recorded
    #
    # Each file is cut into its top-level blocks (balanced parentheses —
    # leaf text never holds a parenthesis) before the family parser sees
    # them (counts: the dry parse of both pinned zips, 2026-11-29):
    # - a block written without the unlabelled wrapper — "(CODE <R_884>)"
    #   for "( (CODE <R_884>))" (prose 1, verse 2) — is read wrapped,
    #   counted as metadata "unwrapped_blocks";
    # - a tree upstream left without its (ID …) node (prose 1, verse 35 —
    #   the token-number gap shows the ID was simply omitted) takes its
    #   predecessor's ID with "-2" ("-3" for a second in a row) — the pcmep
    #   repeated-ID rule — recorded as metadata "unnumbered_trees"
    #   [{after, id}];
    # - a tree the family parser refuses (an unclosed preterminal such as
    #   "(VB geseon (CONJ &) …" — prose 47 in 25 files, verse 1) mints no
    #   passage, keeps its ordinal, and is recorded as metadata
    #   "set_aside_trees" [{id, reason}]. Its text is not guessed at.
    # The tree annotation, empty categories, CODE leaves and ID-less marker
    # blocks (title, page and verse-line markers) are the family's :ppche
    # profile unchanged; the urn tail is the ID after its first comma.
    #
    # == Fetch
    #
    # One pinned zip per corpus through Nabu::ZipFetch (the etcsl/edb
    # choreography: prepare → verify the sha256 pin → mass-deletion breaker →
    # complete; a mismatch aborts with the tree untouched). The unpacked zip
    # IS upstream's tree — nothing is materialized beside it. Both corpora
    # are frozen deposits (YCOE 2003, YCOEP 2001) → sync_policy frozen.
    class YorkParsedCorpus < Nabu::Adapter
      LANGUAGE = "ang"

      # The table of doc/annotation/YcoeMeta.htm (class notes).
      CHARACTER_CODES = { "+d" => "ð", "+D" => "Ð", "+t" => "þ", "+T" => "Þ",
                          "+a" => "æ", "+A" => "Æ", "+e" => "ȩ" }.freeze
      UNAPPLIED_ROWS = {
        "+tt" => "barred t — indistinguishable from +t followed by t; the corpus's four +tt words read þ + t",
        "vel" => "barred l — already written out as the Latin word vel; nothing to decode"
      }.freeze
      CODE = /\+[A-Za-z]/

      # The Helsinki Corpus Old English sub-periods (Helsinki Corpus period
      # division, varieng.helsinki.fi: I –850, II 850–950, III 950–1050,
      # IV 1050–1150); O1 is open below, as the table prints it.
      HELSINKI_PERIODS = { "1" => [nil, 850], "2" => [850, 950], "3" => [950, 1050], "4" => [1050, 1150] }.freeze

      # Ker's century numerals (s. ix … s. xii, the only ones censused).
      CENTURIES = { "ix" => 9, "x" => 10, "xi" => 11, "xii" => 12 }.freeze
      KER_ELEMENT = /(?<![a-z])(xii|xi|ix|x)(?![a-z])(?:\s*([12])(?!\d)|\s*\(?([1-4])(?:st|nd|rd|th)\s+quarter\)?)?/
      # The one record dated in words (coexodusP: "probably second half of
      # the eleventh century" (not in Ker)).
      WORDED = { "ninth" => 9, "tenth" => 10, "eleventh" => 11, "twelfth" => 12 }.freeze
      HALVES = { "first" => "1", "second" => "2" }.freeze
      WORDED_HALF = /(first|second) half of the (ninth|tenth|eleventh|twelfth) century/

      ID_NODE = /\(ID\s+([^\s()]+)\)/
      # Every top-level block opens "( (" — the unlabelled wrapper.
      WRAPPED = /\A\(\s*\(/
      # A preterminal that is neither an (ID …) nor a (CODE …) leaf.
      CONTENT_LEAF = /\((?!(?:ID|CODE)\s)[^\s()]+\s+[^\s()]+\s*\)/
      SET_ASIDE_BLOCK = "( (CODE <SET_ASIDE>))"
      FULL_STOP = "FULL-STOP"
      EMENDATION = "$"
      private_constant :ID_NODE, :WRAPPED, :CONTENT_LEAF, :SET_ASIDE_BLOCK, :FULL_STOP, :EMENDATION, :KER_ELEMENT

      def self.decode(text)
        text.gsub(CODE) { |code| CHARACTER_CODES.fetch(code, code) }
      end

      # { "+E" => n } over the decoded +forms+; empty when every code is defined.
      def self.undefined_codes(forms)
        forms.each_with_object(Hash.new(0)) do |form, counts|
          decode(form).scan(CODE) { |code| counts[code] += 1 }
        end.sort.to_h
      end

      # Ker's manuscript date → the :structured hash: every century element
      # ("xi", "xi1", "xi (3rd quarter)") bounds its century, half or
      # quarter; in./med./ex. and the x/xi turn are DECLARED COARSE (the
      # whole century); a raw that names several dates spans them all. nil
      # when no numeral is found (never a guess).
      def self.ker_date(raw)
        return nil if raw.nil?

        spans = raw.downcase.scan(KER_ELEMENT).map { |numeral, half, quarter| ker_span(numeral, half, quarter) }
        spans += raw.downcase.scan(WORDED_HALF).map do |half, ordinal|
          ker_span(WORDED.fetch(ordinal), HALVES.fetch(half), nil)
        end
        return nil if spans.empty?

        { "not_before" => spans.map(&:first).min, "not_after" => spans.map(&:last).max, "raw" => raw }
      end

      def self.ker_span(numeral, half, quarter)
        start = ((CENTURIES.fetch(numeral, numeral) - 1) * 100) + 1
        if half then [start + ((half.to_i - 1) * 50), start + (half.to_i * 50) - 1]
        elsif quarter then [start + ((quarter.to_i - 1) * 25), start + (quarter.to_i * 25) - 1]
        else [start, start + 99]
        end
      end
      private_class_method :ker_span

      # A Helsinki period digit → {label, not_before, not_after}; nil for X.
      def self.helsinki_period(digit)
        span = HELSINKI_PERIODS[digit] or return nil

        { "label" => "O#{digit}", "not_before" => span[0], "not_after" => span[1] }.compact
      end

      # "o23" → ["2", "3"] (composition, manuscript); "o3" → ["3", "3"];
      # "ox2" → ["x", "2"] (YcoeFiles.htm: the first period is composition,
      # the second manuscript; X unknown). nil without an extension.
      def self.period_digits(extension)
        match = /\Ao([x\d])(\d)?\z/.match(extension.to_s) or return nil

        [match[1], match[2] || match[1]]
      end

      # Subclasses set the zip; +pin+ overrides it (tests; a re-pin drill).
      def initialize(pin: self.class::ZIP_SHA256)
        super()
        @pin = pin
      end

      def self.materialized_paths = []

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: File.basename(URI(self::ZIP_URL).path), zip_url: self::ZIP_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::ZipFetch::STATE_FILE
        )]
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        psd_files(workdir).sort_by { |rel| name(rel) }.each do |rel|
          block.call(Nabu::DocumentRef.new(
                       source_id: manifest.id, id: "#{self.class::URN_PREFIX}#{name(rel)}",
                       path: File.expand_path(rel, workdir), metadata: ref_metadata(workdir, rel)
                     ))
        end
      end

      def discovery_skips(workdir)
        others = tree_files(workdir).reject { |rel| psd?(rel) }
        notes = others.map { |rel| [rel, grain_note(rel)] }
        known, unknown = notes.partition { |_rel, note| note }
        DiscoverySkips.new(skipped_by_rule: known.size, unrecognized: unknown.size,
                           notes: known.map { |rel, note| "#{rel}: #{note}" } +
                                  unknown.map { |rel, _| "#{rel}: not a corpus file — unrecognized, review" })
      end

      def parse(document_ref)
        text = SourceRead.utf8_file(document_ref.path, label: manifest.id)
        prepared, extras, poems = prepare(text, document_ref.metadata.fetch("stem"))
        parsed = PennPsdParser.new.parse(
          StringIO.new(prepared), urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
                                  title: document_title(document_ref, extras),
                                  conventions: :ppche, metadata: document_metadata(document_ref).merge(extras),
                                  annotate: ->(id) { { "poem" => poems[id] } }
        )
        decoded(parsed)
      end

      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::ZipFetch.new(url: self.class::ZIP_URL, dir: workdir,
                                   attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        begin
          fetch.prepare!
          verify_pin!(fetch)
          guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
          fetch.complete!
        ensure
          fetch.cleanup!
        end
        Nabu::FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: fetch_notes(fetch))
      rescue ZipFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "#{manifest.id} fetch failed into #{workdir}: #{e.message}"
      end

      private

      # -- subclass hooks ------------------------------------------------------

      # Workdir-relative path → the skip note for a non-.psd file, nil when
      # the file is not a known grain.
      def grain_note(_rel) = nil

      def document_metadata(document_ref) = { "file" => document_ref.metadata.fetch("file") }

      def document_title(document_ref, _extras) = document_ref.metadata.fetch("name")

      # Track poem titles from marker blocks (YCOEP); the prose does not.
      def poem_title(_block) = nil

      def psd_dir = ""

      # -- discovery -------------------------------------------------------------

      def psd?(rel) = File.dirname(rel) == (psd_dir.empty? ? "." : psd_dir) && rel.end_with?(".psd")

      def psd_files(workdir) = tree_files(workdir).select { |rel| psd?(rel) }

      # The corpus's own file name, ".psd" off: "cocathom1.o3.psd" →
      # cocathom1.o3 (the period extension stays — codocu2.o12 and
      # codocu2.o2 are two files).
      def name(rel) = File.basename(rel, ".psd")

      # The name up to its first dot — the file part of every tree ID.
      def stem(rel) = File.basename(rel).split(".", 2).first

      def ref_metadata(_workdir, rel)
        extension = name(rel).split(".", 2)[1]
        { "file" => rel, "name" => name(rel), "stem" => stem(rel), "helsinki_period" => extension }.compact
      end

      # Every file under the workdir, relative, minus dot-entries (the attic,
      # the ZipFetch state file).
      def tree_files(workdir)
        return [] unless Dir.exist?(workdir)

        Dir.glob("**/*", base: workdir).sort.select { |rel| File.file?(File.join(workdir, rel)) }
      end

      # -- the tree pass (class notes, "Upstream defects") -------------------------

      # [text for the family parser, metadata extras, { tree ID => poem }].
      def prepare(text, stem)
        out = +""
        state = { previous: nil, repeats: Hash.new(1), unnumbered: [], set_aside: [], poems: {}, poem: nil,
                  titles: [], unwrapped: 0 }
        cursor = 0
        top_level_spans(text, stem).each do |from, to|
          out << text[cursor...from] << prepared_block(text[from..to], stem, state)
          cursor = to + 1
        end
        out << text[cursor..]
        [out, extras(state), state[:poems]]
      end

      def prepared_block(block, stem, state)
        unless block.match?(WRAPPED)
          block = "( #{block})"
          state[:unwrapped] += 1
        end
        id = block[ID_NODE, 1]
        synthetic = id.nil? && block.match?(CONTENT_LEAF)
        if synthetic
          base = state[:previous] || "#{stem},0"
          id = "#{base}-#{state[:repeats][base] += 1}"
          block = block.sub(/\)\z/, " (ID #{id}))")
          state[:unnumbered] << { "after" => state[:previous], "id" => id }.compact
        end
        return marker(block, state) if id.nil?

        state[:previous] = id unless synthetic
        if (reason = tree_error(block))
          state[:set_aside] << { "id" => id, "reason" => reason }
          return SET_ASIDE_BLOCK
        end
        state[:poems][id] = state[:poem] if state[:poem]
        block
      end

      def marker(block, state)
        if (title = poem_title(block))
          state[:poem] = title
          state[:titles] << title
        end
        block
      end

      def extras(state)
        extras = {}
        extras["poems"] = state[:titles] unless state[:titles].empty?
        extras["unnumbered_trees"] = state[:unnumbered] unless state[:unnumbered].empty?
        extras["set_aside_trees"] = state[:set_aside] unless state[:set_aside].empty?
        extras["unwrapped_blocks"] = state[:unwrapped] unless state[:unwrapped].zero?
        extras
      end

      # Top-level balanced spans [[from, to], …]; an imbalance quarantines
      # the whole file (never censused in either zip).
      def top_level_spans(text, stem)
        spans = []
        depth = 0
        from = nil
        text.each_char.with_index do |char, index|
          if char == "("
            from = index if depth.zero?
            depth += 1
          elsif char == ")"
            depth -= 1
            raise ParseError, "#{stem}: unbalanced parentheses at offset #{index}" if depth.negative?

            spans << [from, index] if depth.zero?
          end
        end
        raise ParseError, "#{stem}: unbalanced parentheses (unexpected end of file)" unless depth.zero?

        spans
      end

      # The family parser's verdict on one tree alone: nil when it reads
      # (a tree with no surface is fine — it simply mints no passage).
      def tree_error(block)
        PennPsdParser.new.parse(StringIO.new(block), urn: "urn:nabu:probe", language: LANGUAGE,
                                                     canonical_path: "tree", conventions: :ppche)
        nil
      rescue ParseError => e
        return nil if e.message.include?("surface-empty")

        e.message.sub(/\Atree: (?:tree block #\d+(?: \(document order\))?: )?/, "")
      end

      # -- decoding (class notes) ---------------------------------------------------

      def decoded(parsed)
        forms = []
        passages = parsed.filter_map do |passage|
          tokens = passage.annotations.fetch("tokens").map { |t| token(t) }
          forms.concat(tokens.filter_map { |t| t["form"] })
          text = surface(passage.text)
          next if text.empty?

          [passage, text, tokens]
        end
        undefined = self.class.undefined_codes(forms)
        metadata = undefined.empty? ? parsed.metadata : parsed.metadata.merge("undefined_codes" => undefined)
        document = Nabu::Document.new(urn: parsed.urn, language: parsed.language, title: parsed.title,
                                      canonical_path: parsed.canonical_path, metadata: metadata)
        passages.each do |passage, text, tokens|
          document << Nabu::Passage.new(urn: passage.urn, language: passage.language, text: text,
                                        sequence: passage.sequence,
                                        annotations: passage.annotations.merge("tokens" => tokens).compact)
        end
        raise ParseError, "#{parsed.canonical_path}: every tree was surface-empty" if document.empty?

        document
      end

      def token(token)
        form = token["form"] or return token
        return token.merge("form" => self.class.decode(form)) unless form.start_with?(EMENDATION) && form.size > 1

        token.merge("form" => self.class.decode(form.delete_prefix(EMENDATION)), "emended" => true)
      end

      def surface(text)
        words = text.split.reject { |word| word == FULL_STOP }
        Nabu::Normalize.nfc(self.class.decode(words.map { |word| word.delete_prefix(EMENDATION) }.join(" ")))
      end

      # -- fetch ------------------------------------------------------------------------

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "#{manifest.id}: downloaded artifact misses the sha256 pin (expected #{@pin}, got #{fetch.sha}) " \
              "— the deposit is frozen, so this is corruption or a re-deposit; read " \
              "#{manifest.upstream_url} before re-pinning"
      end

      def fetch_notes(fetch)
        base = fetch.not_modified? ? "not modified (304)" : "LLDS deposit sha pin verified"
        [base, attic_notes(fetch.atticked)].compact.join("; ")
      end
    end
  end
end
