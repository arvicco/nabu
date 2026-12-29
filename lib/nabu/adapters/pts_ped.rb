# frozen_string_literal: true

require "cgi"
require_relative "source_read"
require_relative "../query/gloss_mend"

module Nabu
  module Adapters
    # The Pali Text Society's Pāli-English Dictionary (T. W. Rhys Davids and
    # William Stede, 1921–1925), in the text of the 2015 corrected reprint
    # (K. R. Norman, William Pruitt, Peter Jackson) as digitized and
    # proofread by Buddhadust, converted to a tab file by vpnry
    # (github.com/vpnry/ptsped, 2021). Pāḷi headwords in roman script,
    # English articles with the etymologies the PTS reprint dropped.
    # Beside the Digital Pāḷi Dictionary (dpd), deliberately unmerged.
    #
    # Stored language pli (the registry's Pali node, the held Pāḷi tag).
    #
    # == Upstream / grains (verified 2026-12-13, commit a88ef815 of
    # 2021-10-14, the repository's last)
    #
    # The repository serves one dictionary in 17 scripts and two formats:
    # stardict/<script>-PTSPED-2021.zip (StarDict builds for the reader
    # apps) and tabfiles/Tabfile_<script>-PTSPED-2021.zip (tab-separated,
    # "for developers"); in every non-roman build only the headwords are
    # transliterated ("All definitions are in English as of the Pāḷi Roman
    # PTS PED"); dev/ holds the converter scripts and a SQL dump of the same
    # rows. TAKEN: tabfiles/Tabfile_PTSPED-2021.zip (2,359,187 B), the
    # roman tab file — one member, PTSPED-2021 (6,372,691 B): one row per
    # line, "<key>\t<article HTML>" (the HTML itself holds a few tabs, so
    # the row splits on the first). The other 16 scripts, the StarDict
    # builds and dev/ are the same rows in other containers or scripts —
    # not fetched. Fetched from the raw URL at the pinned commit, its
    # sha256 checked between download and any tree mutation.
    #
    # Inside the file:
    # - 3 front-matter rows (000License, 001info, 002info — the licence,
    #   the title page with Buddhadust's editorial notes, Stede's
    #   afterword): skipped by rule, not headwords;
    # - 48 converter twins: the README says "some entries with '-' are
    #   duplicated into two entries" (ati-ambila and atiambila) — the
    #   hyphenless row repeats a hyphenated row's article byte for byte:
    #   skipped by rule, the hyphenated original kept (its bold headword
    #   is the hyphenated form);
    # - every other row is ONE entry: 15,654.
    #
    # Reconciliation (dry parse of the full file, 2026-12-13): 15,705 rows
    # = 15,654 entries + 3 front matter + 48 twins; keys unique, 0 empty.
    # A row may hold several homograph articles (Buddha¹ and Buddha², the
    # print's superscripts, separated by <hr>): the 15,705 rows open 16,388
    # bold-headed articles — the row is the build's own grain, kept. The build
    # states no entry total, nor does the PTS; the print's own count is not
    # printed in the asset, so the reconciliation is against the file.
    #
    # Per entry: entry_id the key verbatim (a few carry a homograph digit,
    # vāseti1); headword the key less a trailing digit; body the article's
    # HTML as lines (<br>, <p>, <hr> break), markup stripped, entities
    # decoded, NFC — the print-page markers ({547} for the 2015 edition's
    # page) kept as text; gloss the first English run after the bold
    # headword — the part of speech "(adjective)" and the bracketed
    # etymology skipped (and a variant spelling before it, "and Kasāva"),
    # a leading sense label "(a)" / "(1)" / "1." dropped, cut before the
    # first text citation ("Vin I 211", "Dhp-a II 85"), ";" or sentence
    # end, at most 100 characters (cut at a comma); nil when the article
    # opens with no such run (Nibbāna opens on its etymology section; the
    # "X at Ja IV 184 is a misreading for Y" notes).
    #
    # Deliberately unmined (declared): the text citations (PTS edition
    # abbreviations, no CTS targets), the parts of speech, and the "see X"
    # / "q.v." pointers stay body text.
    #
    # == License
    #
    # README, "## License", verbatim: "This derived work follows the license
    # stated in the source file: Corrected reprint © The Pali Text Society /
    # Commercial Rights Reserved / Creative Commons Licence by-nc/3.0/";
    # the file's own 000License row says the same. CC BY-NC 3.0 → class nc.
    # The README asks: "Pls keep the license of PTS and make an
    # attribution note to Buddhadust."
    class PtsPed < Nabu::Adapter
      COMMIT = "a88ef8153a75f15c0ecc8d23c4a7348a33a53991"
      ZIP_URL = "https://raw.githubusercontent.com/vpnry/ptsped/#{COMMIT}/tabfiles/Tabfile_PTSPED-2021.zip".freeze
      ZIP_SHA256 = "58db3619c3847748b24107a2391fa80f99d2aa9594a3b3e69730c67e5a207632"
      FILENAME = "PTSPED-2021"
      DICTIONARY_SLUG = "pts-ped"
      LANGUAGE = "pli"
      TITLE = "Pāli-English Dictionary (Pali Text Society, Rhys Davids and Stede; 2015 corrected reprint)"

      MANIFEST = Nabu::SourceManifest.new(
        id: "pts-ped",
        name: "PTS Pāli-English Dictionary — Buddhadust's proofread text, vpnry tab file (2021)",
        license: "CC BY-NC 3.0. The repository README, verbatim: \"This derived work follows the license " \
                 "stated in the source file: Corrected reprint © The Pali Text Society / Commercial Rights " \
                 "Reserved / Creative Commons Licence by-nc/3.0/\" (read 2026-12-13). Credit: the Pali Text " \
                 "Society (T. W. Rhys Davids, William Stede; corrected reprint by K. R. Norman, William Pruitt, " \
                 "Peter Jackson, 2015); digitized and proofread by Buddhadust; converted by vpnry.",
        license_class: "nc",
        upstream_url: "https://github.com/vpnry/ptsped",
        parser_family: "pts-ped-tab",
        credit: "The Pali Text Society's Pāli-English Dictionary; digital text by Buddhadust"
      )

      FRONT_MATTER = /\A\d{3}[A-Za-z]+\z/
      HOMOGRAPH_DIGIT = /\d+\z/
      BREAK = %r{<br\s*/?>|<p\b[^>]*>|</p\s*>|<hr\s*/?>}i
      TAG = /<[^>]+>/
      HEAD = %r{\A\s*<p><b>.*?</b>}m
      SUPERSCRIPT = %r{<sup>.*?</sup>}m
      # "Vin I 211", "A V 110", "Dhp-a II 85", "Snp 609", "M I 429": a text
      # abbreviation (capital-initial, optional -x suffix) and a volume or
      # page number.
      CITATION = /\s(?:[A-Z][a-z]*(?:-[a-z]+)?\.?\s(?:[IVX]+\s)?\d)/
      SENSE_LABEL = /\A(?:\([a-z]\)|\(\d+\)|\d+\.)\s*/
      # "Kasāya and Kasāva [derivation …]": a variant spelling before the
      # etymology.
      VARIANT = /\Aand\s+[^\s\[]+\s*/
      GLOSS_MIN_LETTERS = 3
      GLOSS_MAX = 100
      private_constant :FRONT_MATTER, :HOMOGRAPH_DIGIT, :BREAK, :TAG, :HEAD, :SUPERSCRIPT, :CITATION,
                       :SENSE_LABEL, :VARIANT, :GLOSS_MIN_LETTERS, :GLOSS_MAX

      class << self
        def manifest = MANIFEST

        # Entries, not passages — SyncRunner/Rebuild load through
        # Store::DictionaryLoader (architecture §11).
        def content_kind = :dictionary

        def remote_probe_strategy = :http_zip

        def http_probe_targets
          [Nabu::Adapter::HttpProbeTarget.new(
            label: File.basename(ZIP_URL), zip_url: ZIP_URL, metadata_url: nil,
            state_subdir: "", state_file: Nabu::ZipFetch::STATE_FILE
          )]
        end
      end

      # +pin+ exists for the WebMock'd fetch tests — real syncs keep the
      # frozen ZIP_SHA256.
      def initialize(pin: ZIP_SHA256)
        super()
        @pin = pin
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, FILENAME)
        return unless File.file?(path)

        yield Nabu::DocumentRef.new(
          source_id: manifest.id, id: "#{DICTIONARY_SLUG}:#{FILENAME}", path: File.expand_path(path),
          metadata: { "dictionary" => DICTIONARY_SLUG }
        )
      end

      # The rows skipped by rule inside the one file (class notes), counted.
      def discovery_skips(workdir)
        path = File.join(workdir, FILENAME)
        return Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: 0, notes: []) unless File.file?(path)

        front, twins = rule_skips(rows(path))
        notes = front.map { |key| "#{FILENAME} row #{key}: skipped by rule — front matter, not a headword" } +
                twins.map { |key| "#{FILENAME} row #{key}: skipped by rule — the converter's hyphenless twin" }
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: notes.size, notes: notes)
      end

      def parse(document_ref)
        document = Nabu::DictionaryDocument.new(
          slug: DICTIONARY_SLUG, language: LANGUAGE, title: TITLE, canonical_path: document_ref.path
        )
        all = rows(document_ref.path)
        front, twins = rule_skips(all)
        skipped = (front + twins).to_set
        all.each { |key, html| document << build(key, html) unless skipped.include?(key) }
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{manifest.id}: #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::ZipFetch.new(url: ZIP_URL, dir: workdir,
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
        raise Nabu::FetchError, "pts-ped fetch failed into #{workdir}: #{e.message}"
      end

      private

      # [[key, html]] in file order, NFC; a row without its tab is a parse
      # error (none censused).
      def rows(path)
        SourceRead.utf8_file(path, label: "pts-ped").each_line(chomp: true).reject(&:empty?).map do |line|
          key, html = line.split("\t", 2)
          raise Nabu::ParseError, "pts-ped: #{path}: row #{key.inspect} has no tab" if html.nil?

          [Normalize.nfc(key), Normalize.nfc(html)]
        end
      end

      # [front-matter keys, twin keys]: a hyphenless key whose article is
      # byte-identical to the row of its hyphenated spelling.
      def rule_skips(all)
        front = all.map(&:first).grep(FRONT_MATTER)
        hyphenated = all.select { |key, _| key.include?("-") }.to_h { |key, html| [key.delete("-"), html] }
        twins = all.filter_map { |key, html| key if !key.include?("-") && hyphenated[key] == html }
        [front, twins]
      end

      def build(key, html)
        headword = key.sub(HOMOGRAPH_DIGIT, "")
        headword = key if headword.empty?
        text = body(html, key)
        # A gloss still cut inside its leading note is read again from the
        # article (the reader's own mend, Query::GlossMend), so every
        # surface printing the stored gloss shows a meaning or nothing.
        Nabu::DictionaryEntry.new(
          entry_id: key, key_raw: key, language: LANGUAGE, headword: headword,
          headword_folded: Normalize.search_form(headword, language: LANGUAGE),
          gloss: Nabu::Query::GlossMend.mend(gloss(html), text), body: text
        )
      end

      def body(html, key)
        text = html.split(BREAK).map { |chunk| plain(chunk) }.reject(&:empty?).join("\n")
        raise Nabu::ParseError, "pts-ped: #{key}: empty article" if text.empty?

        text
      end

      def plain(html)
        CGI.unescapeHTML(html.gsub(TAG, "")).gsub(/\s+/, " ").strip
      end

      # The first English run after the bold headword (class notes).
      def gloss(html)
        rest = html.sub(HEAD, "").gsub(SUPERSCRIPT, "")
        lines = rest.split(BREAK).map { |chunk| plain(chunk) }
        first = close_unclosed_note(lines.shift.to_s.sub(/\A[\s:—-]*\([^)]*\)/, "")).strip.sub(VARIANT, "")
        first = skip_bracket(first).sub(/\A[\s.:—-]+/, "")
        first = lines.first.to_s if first.empty? && lines.first.to_s.match?(SENSE_LABEL)
        candidate = trim(first.sub(SENSE_LABEL, ""))
        candidate.scan(/\p{L}/).size >= GLOSS_MIN_LETTERS ? candidate : nil
      end

      # A leading "(" note upstream never closes with ")" (24 articles):
      # closed by a stray "]" (ābandhati "(ā + bandhati, … bandh] to bind
      # to") the meaning follows that bracket; left open around a closed
      # "[…]" (āluḷa "(adjective [from ā + luḷ] being in motion") it follows
      # the last bracket. A note that closes, or has no bracket to end at,
      # is left as it is.
      def close_unclosed_note(text)
        open = text.lstrip
        return text unless open.start_with?("(")

        depth = 0
        open.each_char.with_index do |char, index|
          case char
          when ")" then return text
          when "[" then depth += 1
          when "]"
            return open[(index + 1)..] if depth.zero?

            depth -= 1
          end
        end
        last = open.rindex("]")
        last ? open[(last + 1)..] : text
      end

      # A leading [etymology] (brackets nest) removed.
      def skip_bracket(text)
        return text unless text.start_with?("[")

        depth = 0
        text.each_char.with_index do |char, index|
          depth += 1 if char == "["
          depth -= 1 if char == "]"
          return text[(index + 1)..].strip if depth.zero?
        end
        ""
      end

      def trim(text)
        cut = text.split(CITATION, 2).first.to_s.sub(/\s*\(q\.v\.\)/, "")
        cut = cut.split(/;|\.(?:\s|\z)|\s—\s/, 2).first.to_s.strip
        cut = cut[0, GLOSS_MAX].sub(/[,\s][^,]*\z/, "") if cut.length > GLOSS_MAX
        cut.sub(/[\s,:]+\z/, "")
      end

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "pts-ped: downloaded zip misses the sha256 pin (expected #{@pin}, got #{fetch.sha}) — the file " \
              "at commit #{COMMIT[0, 8]} changed; read upstream before re-pinning ZIP_SHA256"
      end

      def fetch_notes(fetch)
        base = fetch.not_modified? ? "not modified (304)" : "commit #{COMMIT[0, 8]} zip sha pin verified"
        [base, attic_notes(fetch.atticked)].compact.join("; ")
      end
    end
  end
end
