# frozen_string_literal: true

require "stringio"
require "uri"
require_relative "../fetch/zip_fetch"
require_relative "penn_psd_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # PCEEC2 — the Parsed Corpus of Early English Correspondence, second
    # edition (annotated by Ann Taylor, Arja Nurmi, Anthony Warner, Susan
    # Pintzuk and Terttu Nevalainen; revised, corrected and lemmatized by
    # Beatrice Santorini, 2022; compiled by the CEEC Project Team,
    # Helsinki): 4,969 private and official letters written in England
    # 1410–1681 — the Paston, Cely, Stonor and Plumpton family papers,
    # Thomas More to his daughter, Henry VIII's love letters, the Bacon,
    # Cornwallis and Barrington circles, Dorothy Osborne, Pepys, Marvell —
    # 2,159,132 words in 84 letter collections, every sentence parsed in
    # the Penn historical-corpora scheme and every word lemmatized against
    # the Oxford English Dictionary's headwords; every tree carries its
    # letter's sociolinguistic record (writer, recipient, their sex,
    # relationship and birth year, the letter's date and authenticity).
    #
    # == Upstream's delivery grains (census of the pinned zip, 2026-11-29)
    #
    # The LLDS record holds two zips of the GitHub repo beatrice57/pceec2:
    # Version 1.0 and "Version 1.1: Streamlined filenames, deleted obsolete
    # files, and a few more minor corrections (commit 680522a)" — the pin
    # is 1.1 (sequence 3). It unpacks to one top directory, pceec2-main/
    # (unwrapped by ZipFetch), 187 files:
    # - data/lemmatized/*.lem (84) → the corpus text: the parsed trees with
    #   a lemma fused onto every word ("Loue#love_n1"). THE DOCUMENT GRAIN
    #   is the LETTER inside a file: every letter opens with its Helsinki
    #   text identifier and letter code — ( (CODE <Q_HEN_A_1600S_T_
    #   WFAWNTE>)) ( (CODE <L_HENSLO_001>)) — and every one of its trees
    #   carries (METADATA … (LETTER HENSLO_001:…)) naming the same letter
    #   (no tree in the release disagrees with its segment), so the files
    #   cut cleanly at the <Q_…> blocks: urn:nabu:pceec2:<letter code,
    #   lower-cased> (urn:nabu:pceec2:henslo_001). The letter is the unit
    #   the corpus's whole metadata layer describes — writer, recipient,
    #   date — so it is the document; one passage per tree, urn tail the
    #   tree ID after the collection ("HENSLO,F83.16" → F83.16,
    #   "BACON,I,7.001.5" → I,7.001.5).
    # - data/parsed/*.psd (84) → REJECTED, skipped by rule: the same trees
    #   without lemmas, and a few parse corrections behind the .lem (7
    #   files differ beyond the lemmas — brereto, cely, fleming, hoskyns,
    #   jones, parkhur, stockwe).
    # - data/aif_2026_11_03.csv → MINED (the "associated information file":
    #   one row per letter with the correspondents' titles and roles, "API"),
    #   never a document.
    # - docs/ (ten .html pages and caution.GIF) → the corpus documentation,
    #   skipped by rule; README.rst, LICENSE.rst → read for the manifest,
    #   skipped by rule; .gitattributes, .gitignore and three .DS_Store
    #   files (top, data/, docs/) → repo and Finder housekeeping, skipped by
    #   rule.
    # Reconciliation: 84 accepted + 1 mined + 102 skipped by rule (84 .psd
    # + 11 docs + 2 readme/licence + 5 housekeeping) = the 187 members, 0
    # unrecognized; 4,969 letters in the 84 files (the LLDS record: "84
    # texts … 2,159,132 words"). Dry parse of the pinned zip (2026-11-29):
    # 4,969 documents (3,960 en, 1,009 enm), 105,382 passages — every tree
    # the files hold, 0 errors, 0 set aside — carrying 2,382,506 word and
    # punctuation tokens (2,031,341 lemmatized), 205,070 empty categories
    # and 16,806 code-lane markers; ~18 s single-process.
    # The CSV has 4,970 rows: KNYVETT_045 has a row but no letter in the
    # files (knyvett.lem ends at KNYVETT_044), and MORE_03 is the CSV's
    # spelling of MORE_033 (ROW_ALIASES).
    #
    # == Text: the penn-psd family's :pceec profile
    #
    # PPCHE leaves with "#lemma"; the (METADATA …) node is never text; the
    # Helsinki character codes (+t þ, +g ȝ, +L £ …) and the punctuation
    # entities (<paren> …) decode; superscript brackets (M=r=) and the
    # emendation "$" leave the surface (the parser's class notes;
    # docs/coding_conventions.html is the table). The lemma "NA" mints no
    # lemma key. Spelling: the letters' own, as the editions print them.
    #
    # == Mined axes (the letter's METADATA record, then the CSV row)
    #
    # The METADATA fields (docs/metadata.html: author and recipient name :
    # gender : relationship : date of birth : age; letter reference : time
    # period : date : authenticity : recipient classification; "_" = not
    # known) ride verbatim: author, author_gender, author_relationship,
    # author_birth, author_age, recipient (the same five), letter_period,
    # letter_date, authenticity, recipient_class; the Q text identifier
    # rides as text_identifier, the CSV's author/recipient API as
    # author_api/recipient_api, its "Change from 2006?" as aif_change.
    # docs/metadata.html: "corrections have been made to the associated
    # METADATA nodes only" — the METADATA node, not the Q code, is read.
    # - Date: letter_date → the :structured envelope — "1569" one year,
    #   "1569?" the same with the conjecture kept raw, "1510S" the decade
    #   (1510–1519; "1500S and 1600S indicate the first decade of each
    #   century"), "1530S?" likewise.
    # - Kind: every document is a letter; recipient_class (FAMILY_NUCLEAR,
    #   FAMILY_OTHER, FAMILY_SERVANT, FRIEND, OTHER) folds in
    #   config/kind_map.yml.
    # - Lect: letter_period is the Helsinki period (M3 1350–1420, M4
    #   1420–1500, E1–E3 1500–1710) → language enm for M3/M4, en for E1–E3;
    #   the pceec2 rules in config/lect_facet_rules.yml stage the label
    #   (M3 → enm:m3, M4 → enm:m4, E1–E3 → en:early).
    # - Place: none — the corpus records no place of writing.
    #
    # == License (nc) — and a conflicting statement in the zip
    #
    # The LLDS record states "This item is Publicly Available and licensed
    # under: Creative Commons - Attribution-NonCommercial-ShareAlike 4.0
    # International (CC BY-NC-SA 4.0)" → nc. The zip's own LICENSE.rst
    # (the GitHub repo's) says instead: "The files in this repository are
    # distributed under the same license as the 2006 release:" pointing at
    # the 2006 PCEEC record (handle 20.500.14106/2510, the Oxford Text
    # Archive's academic-use agreement). The deposit record is the explicit
    # statement for this deposit and is followed; the conflict is recorded
    # here and in the manifest, both statements verbatim.
    #
    # == fetch / sync policy
    #
    # One pinned zip through Nabu::ZipFetch (prepare → verify the sha256
    # pin → mass-deletion breaker → complete), the ycoe choreography; the
    # unpacked zip IS upstream's tree. A new LLDS version is an owner
    # re-pin → sync_policy manual.
    class Pceec2 < Nabu::Adapter
      SLUG = "pceec2"
      URN_PREFIX = "urn:nabu:pceec2:"
      RECORD_URL = "https://llds.ling-phil.ox.ac.uk/llds/xmlui/handle/20.500.14106/2589"
      ZIP_URL = "https://llds.ling-phil.ox.ac.uk/llds/xmlui/bitstream/handle/20.500.14106/2589/" \
                "pceec2-main.zip?sequence=3&isAllowed=y"
      # sha256 of the 28,501,803-byte Version 1.1 zip (Last-Modified
      # 2026-11-06), downloaded 2026-11-29.
      ZIP_SHA256 = "1b86a3b1670291df7a4b8b827aeaa51abfb5b907fad0145d4d26ff4977dd8e66"

      LEM_DIR = "data/lemmatized"
      PSD_DIR = "data/parsed"
      AIF = %r{\Adata/aif_[\w-]+\.csv\z}
      LETTER_CODE = /^\( \(CODE <L_([^>]+)>\)\)\s*$/
      Q_BLOCK = /^(?=\( \(CODE <Q_[^>]+>\)\)\s*$)/
      PERSON_FIELDS = %w[gender relationship birth age].freeze
      LETTER_FIELDS = %w[letter_period letter_date authenticity recipient_class].freeze
      MIDDLE_ENGLISH = %w[M3 M4].freeze
      # The CSV's letter references that spell a letter otherwise.
      ROW_ALIASES = { "MORE_03" => "MORE_033" }.freeze
      HOUSEKEEPING = { ".gitattributes" => "the git repo's attribute file",
                       ".gitignore" => "the git repo's ignore list", ".DS_Store" => "Finder litter" }.freeze

      LLDS_STATEMENT = "This item is Publicly Available and licensed under: Creative Commons - " \
                       "Attribution-NonCommercial-ShareAlike 4.0 International (CC BY-NC-SA 4.0)"
      ZIP_STATEMENT = "The files in this repository are distributed under the same license as the 2006 " \
                      "release: https://llds.ling-phil.ox.ac.uk/llds/xmlui/handle/20.500.14106/2510"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "PCEEC2 — Parsed Corpus of Early English Correspondence, second edition",
        license: "CC BY-NC-SA 4.0. The LLDS record (#{RECORD_URL}), verbatim: \"#{LLDS_STATEMENT}\". The " \
                 "zip's own LICENSE.rst says otherwise, verbatim: \"#{ZIP_STATEMENT}\" (the 2006 PCEEC " \
                 "deposit, Oxford Text Archive academic-use terms); the deposit record is the explicit " \
                 "statement for this deposit and is followed. Read 2026-11-29",
        license_class: "nc",
        upstream_url: RECORD_URL,
        parser_family: "penn-psd",
        credit: "Parsed Corpus of Early English Correspondence, second edition (2022). Annotated by Ann " \
                "Taylor, Arja Nurmi, Anthony Warner, Susan Pintzuk and Terttu Nevalainen; revised, " \
                "corrected and lemmatized by Beatrice Santorini; compiled by the CEEC Project Team"
      )

      def self.manifest = MANIFEST

      def self.materialized_paths = []

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: File.basename(URI(ZIP_URL).path), zip_url: ZIP_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::ZipFetch::STATE_FILE
        )]
      end

      # The letter's date field → the :structured hash (class notes); the
      # raw always rides, bounds only for the censused shapes.
      def self.letter_date(raw)
        match = /\A(\d{4})(S?)(\??)\z/.match(raw.to_s)
        return raw && { "raw" => "#{raw} (letter record)" } unless match

        year = match[1].to_i
        last = match[2].empty? ? year : year + 9
        { "not_before" => year, "not_after" => last, "raw" => "#{raw} (letter record)" }
      end

      # "WILLIAM_FAWNTE:MALE:_:1575?:_" → { name, gender, … } ("_" absent).
      def self.person(raw)
        name, *fields = raw.split(":")
        PERSON_FIELDS.zip(fields).each_with_object({ "name" => name }) do |(key, value), person|
          person[key] = value unless value.nil? || value == "_"
        end
      end

      # +pin+ overrides the zip sha (tests; a re-pin drill).
      def initialize(pin: ZIP_SHA256)
        super()
        @pin = pin
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        lem_files(workdir).each do |rel|
          path = File.expand_path(rel, workdir)
          SourceRead.utf8_file(path, label: SLUG).scan(LETTER_CODE).each do |(code)|
            block.call(Nabu::DocumentRef.new(
                         source_id: SLUG, id: "#{URN_PREFIX}#{code.downcase}", path: path,
                         metadata: { "file" => rel, "letter" => code, "collection" => File.basename(rel, ".lem") }
                       ))
          end
        end
      end

      def discovery_skips(workdir)
        notes = []
        unknown = []
        tree_files(workdir).each do |rel|
          next if lem?(rel) || rel.match?(AIF)

          if (note = skip_note(rel)) then notes << "#{rel}: #{note}"
          else unknown << "#{rel}: not a corpus file — unrecognized, review"
          end
        end
        DiscoverySkips.new(skipped_by_rule: notes.size, unrecognized: unknown.size, notes: notes + unknown)
      end

      def parse(document_ref)
        code = document_ref.metadata.fetch("letter")
        segment = segments(document_ref.path).fetch(code) do
          raise ParseError, "#{document_ref.path}: no letter #{code}"
        end
        metadata = letter_metadata(segment, code, document_ref)
        PennPsdParser.new.parse(
          StringIO.new(segment), urn: document_ref.id, language: language_for(metadata["letter_period"]),
                                 title: title(metadata, code), canonical_path: document_ref.path,
                                 conventions: :pceec, metadata: metadata
        )
      end

      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::ZipFetch.new(url: ZIP_URL, dir: workdir, attic_dir: File.join(workdir, ATTIC_DIRNAME),
                                   progress: progress)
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
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      private

      # -- discovery ---------------------------------------------------------

      def lem?(rel) = File.dirname(rel) == LEM_DIR && rel.end_with?(".lem")

      def lem_files(workdir) = tree_files(workdir).select { |rel| lem?(rel) }

      def skip_note(rel)
        base = File.basename(rel)
        if File.dirname(rel) == PSD_DIR && rel.end_with?(".psd")
          "the unlemmatized parse of the same trees — the .lem carries every tree with its lemmas and later " \
            "corrections"
        elsif HOUSEKEEPING.key?(base) then HOUSEKEEPING.fetch(base)
        elsif rel.start_with?("docs/") then "the corpus documentation"
        elsif %w[README.rst LICENSE.rst].include?(rel) then "the repo's readme and licence — read for the manifest"
        end
      end

      # Every file under the workdir, relative, dot-files included (the
      # release ships some), minus the attic and the ZipFetch state file.
      def tree_files(workdir)
        return [] unless Dir.exist?(workdir)

        Dir.glob("**/*", File::FNM_DOTMATCH, base: workdir).sort.select do |rel|
          File.file?(File.join(workdir, rel)) && !rel.start_with?("#{ATTIC_DIRNAME}/") &&
            rel != Nabu::ZipFetch::STATE_FILE
        end
      end

      # -- letters -----------------------------------------------------------

      # { letter code => segment text } for one .lem file, memoized for the
      # file last asked (refs arrive file by file). A segment runs from its
      # <Q_…> block to the next; the file head before the first holds only
      # CODE marker blocks.
      def segments(path)
        return @segments.last if @segments&.first == path

        text = SourceRead.utf8_file(path, label: SLUG)
        chunks = text.split(Q_BLOCK).drop(1)
        map = chunks.to_h { |chunk| [chunk[/<L_([^>]+)>/, 1], chunk] }
        @segments = [path, map]
        map
      end

      def letter_metadata(segment, code, document_ref)
        author = segment[/\(AUTHOR ([^\s()]+)\)/, 1]
        recipient = segment[/\(RECIPIENT ([^\s()]+)\)/, 1]
        letter = segment[/\(LETTER ([^\s()]+)\)/, 1]
        raise ParseError, "#{document_ref.path}: letter #{code} carries no METADATA record" unless letter

        stray = segment.scan(/\(LETTER ([^\s():]+):/).flatten.uniq - [code]
        raise ParseError, "#{document_ref.path}: letter #{code} holds trees of #{stray.join(', ')}" unless stray.empty?

        metadata = { "file" => document_ref.metadata.fetch("file"), "letter" => code,
                     "collection" => document_ref.metadata.fetch("collection"),
                     "text_identifier" => segment[/<Q_([^>]+)>/, 1] }
        metadata.merge!(person_metadata("author", author)) if author
        metadata.merge!(person_metadata("recipient", recipient)) if recipient
        LETTER_FIELDS.zip(letter.split(":").drop(1)).each do |key, value|
          metadata[key] = value unless value.nil? || value == "_"
        end
        metadata["date"] = self.class.letter_date(metadata["letter_date"])
        metadata.merge(aif_metadata(document_ref, code)).compact
      end

      def person_metadata(role, raw)
        person = self.class.person(raw)
        person.each_with_object({ role => person.fetch("name") }) do |(key, value), out|
          out["#{role}_#{key}"] = value unless key == "name"
        end
      end

      def aif_metadata(document_ref, code)
        row = aif(File.dirname(document_ref.path, 3)).fetch(code, nil) or return {}

        { "author_api" => row["Author API"], "recipient_api" => row["Recipient API"],
          "aif_change" => row["Change from 2006?"] }.reject { |_, value| value.nil? || value.empty? }
      end

      # letter code => { header => value } from the CSV (comma-separated,
      # no quoting anywhere in the release); {} when absent.
      def aif(workdir)
        (@aif ||= {})[workdir] ||= begin
          rel = tree_files(workdir).find { |name| name.match?(AIF) }
          rel ? aif_rows(File.join(workdir, rel)) : {}
        end
      end

      def aif_rows(path)
        header, *rows = SourceRead.utf8_file(path, label: "#{SLUG} aif").lines.map { |line| line.chomp.split(",", -1) }
        rows.each_with_object({}) do |cells, out|
          record = header.zip(cells).to_h
          code = record.fetch("Letter reference")
          out[ROW_ALIASES.fetch(code, code)] = record
        end
      end

      def language_for(period) = MIDDLE_ENGLISH.include?(period) ? "enm" : "en"

      def title(metadata, code)
        names = [metadata["author"], metadata["recipient"]].compact.map { |name| name.tr("_", " ") }
        names.size == 2 ? "#{names.join(' to ')} (#{code})" : code
      end

      # -- fetch --------------------------------------------------------------

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "#{SLUG}: downloaded zip misses the sha256 pin (expected #{@pin}, got #{fetch.sha}) — LLDS " \
              "re-deposited or the file is corrupt; read #{RECORD_URL} before re-pinning"
      end

      def fetch_notes(fetch)
        base = fetch.not_modified? ? "not modified (304)" : "LLDS deposit sha pin verified"
        [base, attic_notes(fetch.atticked)].compact.join("; ")
      end
    end
  end
end
