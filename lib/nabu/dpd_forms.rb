# frozen_string_literal: true

require "json"
require "tmpdir"
require "zlib"
require_relative "errors"
require_relative "normalize"
require_relative "shell"
require_relative "store"

module Nabu
  # The Digital Pāḷi Dictionary's FORM TABLE — every inflected and sandhi
  # form DPD lists, with the headwords it belongs to — and the exact-match
  # lookup over it: the lemma layer DPD lays on the held tipitaka-lk Pāli
  # (Store::DpdFormLayer).
  #
  # == The table
  #
  # DPD's release database (dpd.db.tar.xz, a SQLite build, pinned to one
  # release by the dpd adapter's fetch) carries a `lookup` table: one row
  # per form (lookup_key, roman), with the DPD headword ids it inflects
  # (`headwords`), DPD's compound and sandhi splits (`deconstructor`, a
  # list of alternatives "a + b + c"), and the form's Sinhala-script
  # spellings (`sinhala`, with and without zero-width joiners). The fetch
  # cuts what the lookup needs into one gzipped TSV beside the archive
  # (#build!): a header line naming the release and the archive's sha256,
  # then per row with a headword or a split
  #
  #   lookup_key \t lemmas \t splits \t sinhala spellings
  #
  # lemmas "|"-joined and distinct in DPD's headword order, each headword's
  # lemma_1 with its homonym number dropped ("dhamma 1.01" → "dhamma": the
  # number distinguishes meanings, not lemmas, and the held Pāli lemma
  # layer writes lemmas the same way); splits "|"-joined as DPD lists them;
  # spellings "|"-joined, NFC, joiners removed. Rows sorted by key, the
  # gzip stamped with no time — the same archive builds the same bytes.
  #
  # == The lookup (Table)
  #
  # A word of the held text (Sinhala script, or roman) is folded — NFC,
  # zero-width joiners removed, lowercased, ṁ read as DPD's ṃ — and matched
  # EXACTLY. No morphology is guessed and no context is read:
  #
  # - a form with headwords answers all of them (kind :form); several
  #   distinct lemmas = an ambiguous form, every candidate kept;
  # - a form DPD lists only as a compound or sandhi answers the headwords
  #   of every part of every listed split (kind :split) — DPD's first
  #   split is not reliably the right one (suttādivaṇṇanā: "su + tādi +
  #   vaṇṇanā" first, "sutta + ādi + vaṇṇanā" second), so none is chosen;
  # - anything else gets no lemma (kind :none).
  #
  # Measured 2026-12-25 on the pinned release: against the 45,176 located
  # hand judgments of DPD's editor (the gold of the held pali-canon-lemmas
  # source, roman SuttaCentral text) the right lemma is among the
  # candidates for 43,683 (96.7%) — 98.2% of the 44,463 words the table
  # answers; a single-candidate answer is right 98.3% of the time, an
  # ambiguous one holds the right lemma 98.1%. On all 232,051 held
  # tipitaka-lk Pāli passages (6,093,789 words): 90.3% answer as a form
  # (1.49 candidates each), 8.1% only through splits (4.49 candidates
  # each — every part of every split), 1.6% not at all; 37% of the words
  # are ambiguous. DPD's examples are also the text its lookup was built
  # from, so the gold figure is a ceiling.
  module DpdForms
    RELEASE = "v0.4.20261124"
    ARCHIVE_URL = "https://github.com/digitalpalidictionary/dpd-db/releases/download/#{RELEASE}/dpd.db.tar.xz".freeze
    # sha256 of the release asset (171,320,116 B), read 2026-12-25.
    ARCHIVE_SHA256 = "2dc01e40edd32e61a0ce3236169de15e972275aee9fa032b2e40a1076eaaa267"
    DIRNAME = "forms"           # under canonical/dpd/
    ARCHIVE_DIR = "archive"     # forms/archive/ — the FileFetch target
    ARCHIVE_NAME = "dpd.db.tar.xz"
    DB_MEMBER = "dpd.db"
    TABLE_FILE = "dpd-forms.tsv.gz"
    HEADER_TAG = "#dpd-forms"
    LANGUAGE = "pli"
    JOINERS = "‌‍"
    HOMONYM = /\s+\d+(?:\.\d+)?\z/

    # What one build wrote: rows kept, those answering with headwords and
    # those answering only through splits, distinct spellings, the release.
    Census = Data.define(:rows, :form_rows, :split_rows, :spellings, :release)

    module_function

    # canonical/dpd/forms/dpd-forms.tsv.gz for the dpd workdir +dpd_dir+.
    def table_path(dpd_dir) = File.join(dpd_dir.to_s, DIRNAME, TABLE_FILE)

    def archive_path(dpd_dir) = File.join(dpd_dir.to_s, DIRNAME, ARCHIVE_DIR, ARCHIVE_NAME)

    # The lookup fold, both sides: NFC, joiners out, lowercase, ṁ → ṃ.
    def fold(word) = Normalize.nfc(word).delete(JOINERS).downcase.tr("ṁ", "ṃ")

    # The header of a built table ({"release", "archive_sha256"}), or nil
    # when there is no table.
    def header(path)
      return nil unless File.file?(path)

      tag, release, sha = Zlib::GzipReader.open(path) { |gz| gz.gets.to_s.chomp.split("\t") }
      return nil unless tag == HEADER_TAG

      { "release" => release, "archive_sha256" => sha }
    rescue Zlib::Error
      nil
    end

    # Extract the database from the release +archive+ into a private temp
    # dir and build the table at +out_path+ (the 2.3 GB database never
    # lands in the workdir).
    def build_from_archive!(archive:, out_path:, archive_sha256:)
      Dir.mktmpdir("nabu-dpd-forms") do |tmp|
        Shell.run("tar", "-xJf", archive, "-C", tmp, DB_MEMBER)
        build!(db_path: File.join(tmp, DB_MEMBER), out_path: out_path, archive_sha256: archive_sha256)
      end
    rescue Shell::Error => e
      raise Nabu::Error, "dpd forms: extracting #{DB_MEMBER} from #{archive} failed: #{e.message}"
    end

    # Build the table from a release database at +db_path+ (written to a
    # sibling temp file, then moved into place).
    def build!(db_path:, out_path:, archive_sha256:)
      db = Store.connect(db_path, readonly: true)
      release = db[:db_info].where(key: "dpd_release_version").get(:value).to_s
      headword = :lemma_1 # rubocop:disable Naming/VariableNumber -- upstream's column name
      lemmas = db[:dpd_headwords].select_hash(:id, headword).transform_values { |l| Normalize.nfc(l.sub(HOMONYM, "")) }
      counts = Hash.new(0)
      spellings = Set.new
      partial = "#{out_path}.partial"
      FileUtils.mkdir_p(File.dirname(out_path))
      Zlib::GzipWriter.open(partial) do |gz|
        gz.mtime = 1 # no build time in the bytes (0 would mean "now")
        gz.write("#{HEADER_TAG}\t#{release}\t#{archive_sha256}\n")
        db[:lookup].select(:lookup_key, :headwords, :deconstructor, :sinhala).order(:lookup_key).each do |row|
          line = table_line(row, lemmas, spellings, counts) or next
          gz.write(line)
        end
      end
      FileUtils.mv(partial, out_path)
      Census.new(rows: counts[:rows], form_rows: counts[:form], split_rows: counts[:split],
                 spellings: spellings.size, release: release)
    ensure
      db&.disconnect
      FileUtils.rm_f(partial) if partial
    end

    def table_line(row, lemmas, spellings, counts)
      forms = json_list(row[:headwords]).filter_map { |id| lemmas[id] }.uniq
      splits = json_list(row[:deconstructor])
      return nil if forms.empty? && splits.empty?

      counts[:rows] += 1
      counts[forms.empty? ? :split : :form] += 1
      sinhala = json_list(row[:sinhala]).map { |s| fold(s) }.uniq
      spellings.merge(sinhala)
      [fold(row[:lookup_key]), forms.join("|"), splits.join("|"), sinhala.join("|")].join("\t") << "\n"
    end

    def json_list(value)
      value.to_s.strip.empty? ? [] : JSON.parse(value)
    end

    private_class_method :table_line, :json_list

    # The loaded table: exact-match lookup of held words.
    class Table
      # One word's answer: its candidate lemmas (distinct, DPD's order) and
      # how they were found (:form, :split, :none).
      Resolution = Data.define(:lemmas, :kind)

      NONE = Resolution.new(lemmas: [].freeze, kind: :none)
      # A run of letters, marks and joiners is a word when it holds a
      # Sinhala or a Latin letter (digits and punctuation never are).
      WORD = /[\p{L}\p{M}‌‍]+/
      SCRIPT = /[\p{Sinhala}\p{Latin}]/

      attr_reader :release, :size

      def self.load(path)
        raise Nabu::Error, "no DPD form table at #{path} — run `nabu sync dpd` first" unless File.file?(path)

        new(path)
      end

      def initialize(path)
        @entries = {}   # roman key → [lemmas, split parts]
        @sinhala = {}   # sinhala spelling → [roman keys]
        interned = {}
        Zlib::GzipReader.open(path) do |gz|
          header = gz.gets.to_s.chomp.split("\t")
          raise Nabu::Error, "#{path}: not a DPD form table" unless header.first == DpdForms::HEADER_TAG

          @release = header[1]
          gz.each_line { |line| add(line.chomp, interned) }
        end
        @size = @entries.size
        @memo = {}
      end

      # +word+'s Resolution (memoized per folded word).
      def candidates(word)
        key = DpdForms.fold(word)
        @memo[key] ||= resolve_key(key)
      end

      # +text+ → [[word, Resolution], …] in text order.
      def resolve(text)
        text.to_s.scan(WORD).filter_map { |word| [word, candidates(word)] if word.match?(SCRIPT) }
      end

      private

      def add(line, interned)
        key, forms, splits, spellings = line.split("\t", -1)
        lemmas = forms.to_s.split("|").map { |l| interned[l] ||= l.freeze }.freeze
        parts = splits.to_s.split("|").flat_map { |split| split.split(" + ") }.map(&:strip).uniq.freeze
        @entries[key] = [lemmas, parts]
        spellings.to_s.split("|").each { |spelling| (@sinhala[spelling] ||= []) << key }
      end

      def resolve_key(key)
        keys = key.match?(/\p{Sinhala}/) ? @sinhala.fetch(key, []) : [key]
        entries = keys.filter_map { |k| @entries[k] }
        forms = entries.flat_map(&:first).uniq
        return Resolution.new(lemmas: forms, kind: :form) unless forms.empty?

        parts = entries.flat_map(&:last).uniq
        lemmas = parts.flat_map { |part| @entries.dig(DpdForms.fold(part), 0) || [] }.uniq
        lemmas.empty? ? NONE : Resolution.new(lemmas: lemmas, kind: :split)
      end
    end
  end
end
