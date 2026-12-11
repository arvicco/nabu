# frozen_string_literal: true

require "yaml"
require_relative "../../byte_progress"
require_relative "destination"
require_relative "manifest"
require_relative "receive"
require_relative "transfer"

module Nabu
  module Ops
    module Reconstruction
      # Finding an export on the mounted drives, so the receiving side of a
      # transfer needs no path from the operator: `reconstruct receive` and
      # `reconstruct check` with no argument look for an export's record
      # (Transfer::MANIFEST_FILE) on every mounted volume — at the volume's
      # top, in each folder on it, and in each folder one further down;
      # never deeper (a drive's own trees are never walked).
      #
      # The volumes are the entries of each volumes directory (/Volumes on
      # macOS). The system volume (an entry resolving to /) is skipped, and
      # so is anything that cannot be read or is hidden (a dot-entry such as
      # .Spotlight-V100): quietly, since a drive's own housekeeping folders
      # are no export. A record that does not parse as a transfer record is
      # no export either.
      #
      # The volumes directories are injectable: ENV_VAR (a list of
      # directories separated by ":") stands in for /Volumes — a drill aid,
      # for proving a transfer end to end on one machine against a scratch
      # directory of pretend drives.
      class Discovery
        ENV_VAR = "NABU_TRANSFER_VOLUMES"
        RECORD = Transfer::MANIFEST_FILE

        # One export found: its folder (the export's DEST), the record's
        # date, the bytes its record digested (nil when none), whether it is
        # the whole library, and the scope of the export that last wrote
        # it (nil for a whole or combined-set copy, or a record that
        # predates scopes being recorded).
        Found = Data.define(:dest, :as_of, :bytes, :whole, :scope) do
          def record = File.join(dest, RECORD)

          def kind_words
            return "the whole library" if whole
            return "scoped: #{scope}" if scope

            "not the whole library (the combined set, or a part whose scope the record does not name)"
          end

          def describe
            # The bytes of the files the record digested — less than the
            # export card's du figure, which counts disk blocks.
            size = bytes ? "#{ByteProgress.human(bytes)} of files" : "size not recorded"
            "#{dest} — #{as_of || 'undated'}, #{size}, #{kind_words}"
          end

          # Does the record name +scope+ (a Scope) as the one its export
          # took? The same tokens, in any order.
          def scope?(scope)
            !self.scope.nil? && tokens(self.scope) == tokens(scope.to_s)
          end

          private

          def tokens(text) = text.to_s.split(/[\s,]+/).reject(&:empty?).sort
        end

        # The volumes directories: ENV_VAR's list when set, else /Volumes.
        def self.volume_dirs(env: ENV)
          given = env[ENV_VAR].to_s.split(File::PATH_SEPARATOR).reject(&:empty?)
          given.empty? ? [Destination::VOLUMES] : given
        end

        def initialize(volume_dirs:)
          @volume_dirs = volume_dirs.map { |dir| File.expand_path(dir) }
        end

        attr_reader :volume_dirs

        # The mounted volumes looked at (the system volume left out).
        def volumes
          @volumes ||= @volume_dirs.flat_map do |dir|
            children(dir).map { |name| File.join(dir, name) }.select { |path| volume?(path) }
          end
        end

        # Every export found on the volumes, by folder; with +scope+, only
        # the records of that scope.
        def records(scope: nil)
          found = volumes.flat_map { |volume| candidates(volume) }.filter_map { |dir| read(dir) }
          found = found.select { |row| row.scope?(scope) } if scope
          found.sort_by(&:dest)
        end

        # What the volumes hold, as lines: each export found (all of them,
        # whatever the scope asked), or the one line saying none is there
        # and which volumes were looked at.
        def listing
          found = records
          return ["  on the mounted drives: no export — #{looked_at}"] if found.empty?

          ["  on the mounted drives:"] + found.map { |row| "    #{row.describe}" }
        end

        # "looked in: /Volumes/A, /Volumes/B (…)" or the empty case.
        def looked_at
          return "no drive is mounted (looked in #{@volume_dirs.join(', ')})" if volumes.empty?

          "looked on #{volumes.join(', ')} (at the top of each, and two folder levels down)"
        end

        private

        def volume?(path)
          File.directory?(path) && File.realpath(path) != "/"
        rescue SystemCallError
          false
        end

        # The volume's top, each folder on it, and each folder within those.
        def candidates(volume)
          first = subdirs(volume)
          [volume] + first + first.flat_map { |dir| subdirs(dir) }
        end

        def subdirs(dir)
          paths = children(dir).reject { |name| name.start_with?(".") }.map { |name| File.join(dir, name) }
          paths.select { |path| File.directory?(path) && !File.symlink?(path) }
        end

        def children(dir)
          Dir.children(dir).sort
        rescue SystemCallError
          []
        end

        def read(dir)
          path = File.join(dir, RECORD)
          return nil unless File.file?(path)

          record = Manifest.load(path)
          return nil unless record.is_a?(Hash) && record["trees"].is_a?(Array)

          bytes = record["trees"].filter_map { |tree| tree["bytes"] }
          Found.new(dest: dir, as_of: record.dig("reference", "as_of"), bytes: bytes.empty? ? nil : bytes.sum,
                    whole: Receive.whole_record?(record), scope: record["scope"])
        rescue Psych::Exception, SystemCallError
          nil
        end
      end
    end
  end
end
