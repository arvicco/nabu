# frozen_string_literal: true

require "fileutils"
require "yaml"

module Nabu
  class Backup
    # The generations on a backup target: TARGET/generations/<UTC stamp>/,
    # each a whole copy of the backup set whose unchanged files are hard
    # links into the previous generation (rsync --link-dest). One bad night
    # — a deletion, a corrupted file — no longer overwrites the last good
    # copy: the older generations keep the state they were taken in.
    #
    # A generation is COMPLETE when its MARKER is written (the run's
    # record: sections, sizes, verified or not), the run's last act on the
    # target. The newest marked generation is the next run's link base; a
    # target still holding the old single-copy layout (TARGET/canonical,
    # …) offers that copy as the first generation's base instead, so the
    # move to generations costs no second copy (the old copy is left in
    # place — it is never deleted by this class).
    #
    # Retention (#prune!, run only after a VERIFIED run): the newest +keep+
    # verified generations stay; older verified ones go, and so do
    # unfinished or unverified ones older than the newest verified. Only
    # directories under TARGET/generations whose names are generation
    # stamps are ever removed.
    class Generations
      DIRNAME = "generations"
      MARKER = ".nabu-backup.yml"
      NAME = /\A\d{8}T\d{6}Z(?:-\d+)?\z/

      def initialize(target)
        @target = target
      end

      def dir = File.join(@target, DIRNAME)

      def path(name) = File.join(dir, name)

      # Generation names, oldest first.
      def all
        return [] unless Dir.exist?(dir)

        Dir.children(dir).select { |name| name.match?(NAME) && File.directory?(path(name)) }.sort
      end

      # The generation's record, nil when unfinished.
      def marker(name)
        file = File.join(path(name), MARKER)
        return nil unless File.file?(file)

        data = YAML.safe_load_file(file)
        data.is_a?(Hash) ? data : nil
      rescue Psych::Exception
        nil
      end

      def verified?(name) = marker(name)&.fetch("verified", false) == true

      def verified = all.select { |name| verified?(name) }

      # The newest generation with a record (verified or not).
      def newest_marked = all.reverse.find { |name| marker(name) }

      # The link base for +section+ (its directory name in a generation):
      # the newest marked generation's copy, else the old single-copy
      # layout's, else nil.
      def base_for(section)
        name = newest_marked
        candidate = name && File.join(path(name), section)
        return candidate if candidate && File.directory?(candidate)

        legacy = File.join(@target, section)
        File.directory?(legacy) ? legacy : nil
      end

      # A fresh generation name for +time+ (a suffix when the stamp exists).
      def fresh_name(time)
        stamp = time.utc.strftime("%Y%m%dT%H%M%SZ")
        name = stamp
        index = 1
        name = "#{stamp}-#{index += 1}" while File.exist?(path(name))
        name
      end

      def write_marker(name, record)
        File.write(File.join(path(name), MARKER), YAML.dump(record))
      end

      # Remove what the retention rule lets go; returns the removed names.
      def prune!(keep:, current:)
        good = verified
        newest = good.last
        kept = good.last(keep) + [current]
        doomed = all.reject { |name| kept.include?(name) }.select do |name|
          good.include?(name) || (newest && name < newest)
        end
        doomed.each { |name| remove!(name) }
        doomed
      end

      private

      def remove!(name)
        raise ArgumentError, "not a generation: #{name}" unless name.match?(NAME)

        FileUtils.rm_rf(path(name))
      end
    end
  end
end
