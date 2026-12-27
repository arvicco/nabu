# frozen_string_literal: true

require "fileutils"
require "yaml"
require_relative "errors"
require_relative "query/saved_set"

module Nabu
  # The SANCTIONED write gateway of the reader's saved result sets
  # (architecture §16), driven by `search|concord|lemma … --save NAME`
  # and read by `nabu rerun`. A saved set is the reader's own record —
  # the query, every filter, the library state it ran on, the total and
  # the hit addresses — so it is NOT derived data: it lives under local/
  # (local/saved-sets/<name>.yml, one YAML file per name), survives every
  # rebuild, and is never written into db/. Saving again under a name
  # replaces that name's file; nothing else writes here.
  #
  # NABU_SAVED_SETS_DIR points the gateway at another directory: the
  # scenario runner sets it to a scratch directory of its own, so a gate
  # run of `--save` and `rerun` never writes the reader's real save area.
  class SavedSetShelf
    DIR_ENV = "NABU_SAVED_SETS_DIR"
    DIRNAME = "saved-sets"
    NAME = /\A[[:alnum:]][[:alnum:]_.-]{0,63}\z/

    # A refusal (a name that is no plain file stem, a file that is not a
    # saved set). The CLI reports it; nothing was written.
    class Error < Nabu::Error; end

    def self.dir(config)
      override = ENV.fetch(DIR_ENV, "").strip
      override.empty? ? File.join(config.local_dir, DIRNAME) : File.expand_path(override)
    end

    def self.check_name!(name)
      return name if name.to_s.match?(NAME)

      raise Error, "a saved set's name is one word of letters, digits, '-', '_' or '.', " \
                   "starting with a letter or digit, at most 64 characters (got #{name.to_s.inspect})"
    end

    def initialize(dir:)
      @dir = dir
    end

    attr_reader :dir

    def path_for(name) = File.join(@dir, "#{self.class.check_name!(name)}.yml")

    # Write +record+ (a Query::SavedSet::Record) under its name, whole and
    # at once (a temporary file renamed into place). Returns the path.
    def write(record)
      path = path_for(record.name)
      FileUtils.mkdir_p(@dir)
      temporary = "#{path}.#{Process.pid}.tmp"
      File.write(temporary, record.to_h.to_yaml)
      File.rename(temporary, path)
      path
    ensure
      FileUtils.rm_f(temporary) if temporary && File.exist?(temporary)
    end

    # The record saved under +name+, or nil when none is.
    def read(name)
      path = path_for(name)
      return nil unless File.file?(path)

      data = YAML.safe_load_file(path)
      raise Error, "#{path} is not a saved result set" unless data.is_a?(Hash) && data["name"] && data["command"]

      Query::SavedSet::Record.from_h(data)
    end

    # Every saved record, by name.
    def list
      return [] unless File.directory?(@dir)

      Dir.glob("*.yml", base: @dir).sort.filter_map do |file|
        read(File.basename(file, ".yml"))
      rescue Error
        nil
      end
    end
  end
end
