# frozen_string_literal: true

require "fileutils"
require "yaml"

require_relative "../errors"

module Nabu
  module Ops
    # The write-through of ONE two-level key of the settings overlay
    # (local/config/settings.yml) — `bin/nabu requests board PATH` sets
    # boards.run_requests through it. The overlay holds secrets (a mailbox
    # token), so this edits TEXT, never re-dumps the mapping: every other
    # line stays byte for byte, the file keeps its mode, and nothing of
    # its content is ever printed, logged or put in an error. The edit is
    # checked before it is written: the new text must parse, carry the
    # value at the key, and equal the old mapping everywhere else.
    class SettingsLine
      class Error < Nabu::Error; end

      def initialize(path:)
        @path = path
      end

      # Set +keys+ ([parent, child]) to +value+; returns :added or
      # :replaced. Refuses (Error, the file untouched) when the parent key
      # holds a scalar or the result would not read back as intended.
      def set!(keys:, value:)
        parent, child = keys
        raise Error, "a settings line is two keys deep" unless keys.size == 2 && parent && child

        text = File.file?(@path) ? File.binread(@path).force_encoding(Encoding::UTF_8) : +""
        before = parse(text, "the settings overlay does not read as a mapping now — nothing written")
        lines = text.lines
        verb, edited = edit(lines, parent, child, scalar(value))
        after = parse(edited, "the edit would not read back — nothing written")
        check!(before, after, parent, child, value)
        write!(edited)
        verb
      end

      private

      def scalar(value) = YAML.dump(value.to_s).sub(/\A--- /, "").sub(/\n\.\.\.\n\z/, "\n").chomp

      def edit(lines, parent, child, value)
        head = lines.index { |line| line.match?(/\A#{Regexp.escape(parent)}:[ \t]*(#.*)?\r?\n?\z/) }
        if head.nil?
          if lines.any? { |line| line.start_with?("#{parent}:") }
            raise Error, "#{parent} holds a value, not a mapping — nothing written"
          end

          base = lines.join
          base += "\n" unless base.empty? || base.end_with?("\n")
          return [:added, "#{base}#{parent}:\n  #{child}: #{value}\n"]
        end

        stop = ((head + 1)...lines.size).find { |i| lines[i].match?(/\A[^\s#]/) } || lines.size
        block = ((head + 1)...stop)
        found = block.find { |i| lines[i].match?(/\A[ \t]+#{Regexp.escape(child)}:(\s|\z)/) }
        if found
          indent = lines[found][/\A[ \t]+/]
          ending = lines[found][/\r?\n\z/] || ""
          edited = lines.dup
          edited[found] = "#{indent}#{child}: #{value}#{ending}"
          return [:replaced, edited.join]
        end

        indent = block.filter_map { |i| lines[i][/\A[ \t]+(?=[^\s#])/] }.first || "  "
        edited = lines.dup
        edited[head] = "#{edited[head]}\n" unless edited[head].end_with?("\n")
        edited.insert(head + 1, "#{indent}#{child}: #{value}\n")
        [:added, edited.join]
      end

      def parse(text, refusal)
        data = text.strip.empty? ? {} : YAML.safe_load(text)
        data = {} if data.nil?
        raise Error, refusal unless data.is_a?(Hash)

        data
      rescue Psych::Exception
        raise Error, refusal
      end

      def check!(before, after, parent, child, value)
        raise Error, "the edit would not carry the value — nothing written" unless after.dig(parent,
                                                                                             child) == value.to_s

        strip = lambda do |data|
          copy = data.dup
          rest = copy[parent].is_a?(Hash) ? copy[parent].except(child) : copy[parent]
          rest.nil? || rest == {} ? copy.delete(parent) : copy[parent] = rest
          copy
        end
        return if strip.call(before) == strip.call(after)

        raise Error,
              "the edit would change other settings — nothing written"
      end

      def write!(text)
        mode = File.file?(@path) ? File.stat(@path).mode & 0o7777 : 0o600
        FileUtils.mkdir_p(File.dirname(@path))
        tmp = "#{@path}.#{Process.pid}.tmp"
        File.open(tmp, File::WRONLY | File::CREAT | File::TRUNC, mode) { |file| file.write(text) }
        File.chmod(mode, tmp)
        File.rename(tmp, @path)
      rescue SystemCallError, IOError => e
        FileUtils.rm_f(tmp) if tmp
        raise Error, "the settings overlay could not be written (#{e.class}) — nothing written"
      end
    end
  end
end
