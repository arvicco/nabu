# frozen_string_literal: true

require_relative "../../shell"
require_relative "../../byte_progress"

module Nabu
  module Ops
    module Reconstruction
      # Where an export writes — checked BEFORE the set is sized, listed or
      # copied, so a wrong destination costs one plain line and no wait:
      #
      #   * the path must be a directory, or creatable — its nearest
      #     existing ancestor a writable directory;
      #   * under the volumes directory (/Volumes) its volume must be
      #     mounted: an unplugged or misnamed drive is the common mistake,
      #     and the refusal lists the volumes that ARE mounted;
      #   * once the set is sized, the volume must have room for what the
      #     copy still lacks (the set's size less what the destination
      #     already holds — a re-run needs little).
      class Destination
        # A destination the export cannot write to.
        class Refused < Nabu::Error; end

        VOLUMES = "/Volumes"

        # free: path → bytes available on its volume; used: path → bytes
        # it holds (seams; the defaults ask df and du).
        def initialize(path, volumes_dir: VOLUMES, free: nil, used: nil)
          @path = File.expand_path(path)
          @volumes_dir = volumes_dir
          @free = free || method(:df_available)
          @used = used || method(:du_used)
        end

        attr_reader :path

        # Bytes available on the volume holding +path+ (its nearest
        # existing ancestor), nil when df cannot say.
        def self.available(path) = new(path).available

        def available = @free.call(ancestor)

        # Raises Refused unless the destination is, or can become, a
        # writable directory on a mounted volume.
        def check_path!
          refuse_unmounted!
          raise Refused, "#{@path} is a file — give a directory to export into" if File.file?(@path)

          base = ancestor
          return if File.directory?(base) && File.writable?(base)

          what = base == @path ? "is not writable" : "cannot be created: #{base} is not writable"
          raise Refused, "#{@path} #{what}"
        end

        # Raises Refused when the volume lacks room for +need+ bytes less
        # what the destination already holds. A nil need (sizes skipped)
        # checks nothing.
        def check_space!(need)
          return if need.nil? || need.zero?

          held = File.directory?(@path) ? @used.call(@path) : 0
          lacking = [need - held, 0].max
          available = @free.call(ancestor)
          return if available.nil? || lacking <= available

          raise Refused, "#{@path} has #{ByteProgress.human(available)} free; the set is " \
                         "#{ByteProgress.human(need)}#{held_words(held)} — " \
                         "#{ByteProgress.human(lacking - available)} short"
        end

        private

        def held_words(held)
          held.positive? ? " (#{ByteProgress.human(held)} of it already there)" : ""
        end

        # The nearest existing ancestor (the path itself when it exists).
        def ancestor
          dir = @path
          dir = File.dirname(dir) until File.exist?(dir) || dir == File.dirname(dir)
          dir
        end

        def refuse_unmounted!
          prefix = "#{@volumes_dir.chomp('/')}/"
          return unless @path.start_with?(prefix)

          volume = @path.delete_prefix(prefix).split("/").first
          return if volume.nil? || File.directory?(File.join(@volumes_dir, volume))

          mounted = Dir.exist?(@volumes_dir) ? Dir.children(@volumes_dir).sort : []
          listed = mounted.empty? ? "none" : mounted.join(", ")
          raise Refused, "no volume is mounted at #{File.join(@volumes_dir, volume)} — mounted now: #{listed}. " \
                         "Plug the drive in, or name it as listed"
        end

        def df_available(path)
          row = Nabu::Shell.run("df", "-kP", path).lines.last.to_s.split
          row[3] && (row[3].to_i * 1024)
        rescue Nabu::Error
          nil
        end

        def du_used(path)
          Nabu::Shell.run("du", "-sk", path).to_i * 1024
        rescue Nabu::Error
          0
        end
      end
    end
  end
end
