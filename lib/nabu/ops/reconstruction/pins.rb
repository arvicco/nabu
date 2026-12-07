# frozen_string_literal: true

require "json"

module Nabu
  module Ops
    module Reconstruction
      # PINNED DOWNLOADS: a source whose adapter fetches one fixed artifact
      # and refuses any other — it declares a sha256 pin as a constant
      # (RELEASE_SHA256, ZIP_SHA256, …: any constant whose name ends in
      # SHA256 holding a 64-hex digest, or a list/map of them), and its
      # fetch arm records the downloaded body's sha256 in its state file
      # inside the canonical tree (".zip-fetch.json", ".file-fetch.json",
      # every "<arm>-fetch.json" carrying a "sha256" key).
      #
      # A pinned source's arrival is judged with no tolerance: the reference
      # manifest records each state file's sha256 (Pins.for), the receiving
      # verify re-reads them (Pins.read) and any difference — a changed
      # digest, a state file missing — is a failure. The state files are
      # looked for at the tree's top and one level down (a lane's own
      # subdirectory); dot-directories (.attic, .locks) are never entered.
      module Pins
        HEX = /\A\h{64}\z/
        STATE_GLOB = "{,*/}.*-fetch.json"

        # Does +klass+ declare a sha256 pin?
        def self.pinned?(klass)
          klass.constants(false).any? do |name|
            name.to_s.end_with?("SHA256") && pin_value?(klass.const_get(name, false))
          end
        rescue NameError
          false
        end

        def self.pin_value?(value)
          case value
          when String then value.match?(HEX)
          when Array then value.any? { |item| pin_value?(item) }
          when Hash then value.values.any? { |item| pin_value?(item) }
          else false
          end
        end
        private_class_method :pin_value?

        # { "relpath/.x-fetch.json" => "<sha256>" } for every fetch state
        # file under +tree+ that records a sha256, sorted; {} when the tree
        # holds none or is absent.
        def self.read(tree)
          return {} unless Dir.exist?(tree.to_s)

          Dir.glob(STATE_GLOB, base: tree).sort.each_with_object({}) do |rel, pins|
            sha = state_sha(File.join(tree, rel))
            pins[rel] = sha if sha
          end
        end

        # The reference's record for one registry entry: its pins when the
        # adapter declares one and the tree holds a recorded digest, else nil.
        def self.for(entry, canonical_dir:)
          return nil if entry.nil? || canonical_dir.nil?
          return nil unless pinned?(entry.adapter_class)

          pins = read(File.join(canonical_dir, entry.slug))
          pins.empty? ? nil : pins
        rescue Nabu::Error
          nil
        end

        def self.state_sha(path)
          data = JSON.parse(File.read(path))
          sha = data.is_a?(Hash) ? data["sha256"] : nil
          sha.is_a?(String) && sha.match?(HEX) ? sha : nil
        rescue JSON::ParserError, SystemCallError
          nil
        end
        private_class_method :state_sha
      end
    end
  end
end
