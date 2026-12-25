# frozen_string_literal: true

require "fileutils"
require "json"
require "tmpdir"
require "zlib"
require_relative "dpd_forms"
require_relative "errors"
require_relative "normalize"
require_relative "shell"
require_relative "store"

module Nabu
  # The BUILD half of Nabu::DpdForms: cutting the form table from DPD's
  # release database, which only the dpd adapter's fetch runs. It lives
  # apart from the lookup half (dpd_forms.rb) because it opens a database
  # through the store: the lookup is read by the DPD lemma layer, which the
  # parallels miner's code closure reaches, and store.rb would carry the
  # whole library — every adapter — into that link stamp.
  module DpdForms
    module_function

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
  end
end
