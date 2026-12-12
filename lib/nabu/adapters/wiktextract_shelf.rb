# frozen_string_literal: true

require "fileutils"
require "json"

require_relative "wiktextract"

module Nabu
  module Adapters
    # A wiktionary shelf's fetch on the wiktextract route: no network of
    # its own. It asks the wiktextract module (canonical/wiktextract, a
    # `requires:` of every family row) for its language's split file and
    # places it into the shelf's canonical dir under the file name the
    # shelf has always discovered — a hard link (no second copy on disk;
    # a copy across file systems), swapped in by rename. Discover, the
    # document id and every entry URN stay what they were on the retired
    # per-language GET (the split is the same records in the same order;
    # Wiktextract class note).
    #
    # Beside the file sits PIN_FILE: the dump's url and Last-Modified
    # (what the remote probe reads for drift — a newer dump reads as
    # behind), the dump's sha256, the code, the record count and the
    # file's own sha256 (the FetchReport pin). A placement whose pin
    # already names the split's sha256 is left alone (idempotent). The
    # retired route's .file-fetch.json is removed on the first placement:
    # it pinned a file this route no longer reads.
    module WiktextractShelf
      PIN_FILE = ".wiktextract.json"

      # One file a shelf places: its Wiktionary lang_code, the subdir of
      # the shelf's canonical dir ("" for the single-file shelves) and the
      # file name its discover globs for.
      Placement = Data.define(:code, :subdir, :filename)

      # Errors a hard link raises where a copy still works.
      LINK_REFUSED = [Errno::EXDEV, Errno::EPERM, Errno::ENOTSUP, Errno::EMLINK].freeze

      module_function

      def fetch!(source_id:, workdir:, placements:, progress: nil)
        dump_dir = Wiktextract.dir_for(workdir)
        splits = Wiktextract.ensure_split!(dump_dir, codes: placements.map(&:code).uniq, progress: progress)
        dump = Wiktextract.dump_state(dump_dir)
        notes = placements.map { |placement| place!(workdir, placement, splits.fetch(placement.code), dump) }
        Nabu::FetchReport.new(sha: splits.fetch(placements.last.code).sha256, fetched_at: Time.now,
                              notes: notes.join(" · "))
      rescue Nabu::FetchError => e
        raise Nabu::FetchError, "#{source_id}: #{e.message}"
      end

      # The remote-probe target of one placement: the dump's URL, drift
      # read from the placement's pin.
      def probe_target(label:, subdir: "")
        Nabu::Adapter::HttpProbeTarget.new(label: label, zip_url: Wiktextract::DUMP_URL, metadata_url: nil,
                                           state_subdir: subdir, state_file: PIN_FILE)
      end

      def place!(workdir, placement, split, dump)
        if split.records.zero?
          raise Nabu::FetchError, "no record of the wiktextract dump carries lang_code #{placement.code.inspect} " \
                                  "— check the shelf's Wiktionary code"
        end

        dir = File.join(workdir, placement.subdir)
        target = File.join(dir, placement.filename)
        pin_path = File.join(dir, PIN_FILE)
        FileUtils.mkdir_p(dir)
        changed = !(File.file?(target) && read_pin(pin_path)["sha256"] == split.sha256)
        if changed
          link_or_copy!(split.path, target)
          write_pin!(pin_path, split, dump)
        end
        FileUtils.rm_f(File.join(dir, Nabu::FileFetch::STATE_FILE))
        "#{placement.code} #{split.records} records #{split.sha256[0, 8]}#{' (unchanged)' unless changed}"
      end

      def link_or_copy!(source, target)
        staged = "#{target}.placing"
        FileUtils.rm_f(staged)
        begin
          File.link(source, staged)
        rescue *LINK_REFUSED
          FileUtils.cp(source, staged)
        end
        File.rename(staged, target)
      end

      def write_pin!(path, split, dump)
        pin = { "url" => Wiktextract::DUMP_URL, "last_modified" => dump["last_modified"],
                "dump_sha256" => dump["sha256"], "lang_code" => split.code, "records" => split.records,
                "sha256" => split.sha256 }
        File.write(path, "#{JSON.pretty_generate(pin)}\n")
      end

      def read_pin(path)
        File.file?(path) ? JSON.parse(File.read(path)) : {}
      rescue JSON::ParserError
        {}
      end
    end
  end
end
