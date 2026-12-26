# frozen_string_literal: true

require "json"
require "yaml"

module Nabu
  # A document's own address upstream — the page where the source shows
  # THIS document — read from the parse-captured metadata field that a
  # source's line in config/document_addresses.yml names. The address is
  # only ever one the catalogue holds: a source without a line, a
  # document without the field, or a value that is not a web address
  # answers nil. No address is built from a pattern.
  #
  # The registry is data: each line is a source slug and the metadata
  # field (a dotted path for a nested one), entered only after the field
  # was read on the live catalogue to differ document by document.
  class DocumentAddresses
    PATH = File.expand_path("../../config/document_addresses.yml", __dir__)
    WEB_ADDRESS = %r{\Ahttps?://\S}

    # The registry file, loaded once per process ({} when absent).
    def self.default
      @default ||= load(PATH)
    end

    def self.load(path)
      return new({}) unless File.file?(path)

      new(YAML.safe_load_file(path) || {})
    end

    # +fields+: slug => metadata field path ("url", "permalink.url").
    attr_reader :fields

    def initialize(fields)
      @fields = fields.to_h { |slug, field| [slug.to_s, field.to_s] }.freeze
    end

    # The address of a document of +slug+ whose metadata is +metadata+ (the
    # stored JSON text, or a parsed Hash), or nil when none is held.
    def url(slug, metadata)
      field = @fields[slug.to_s] or return nil
      value = dig(parse(metadata), field.split("."))
      value.is_a?(String) && value.match?(WEB_ADDRESS) ? value.strip : nil
    end

    private

    def parse(metadata)
      return metadata if metadata.is_a?(Hash)
      return nil if metadata.to_s.strip.empty?

      JSON.parse(metadata.to_s)
    rescue JSON::ParserError
      nil
    end

    def dig(value, keys)
      keys.reduce(value) { |node, key| node.is_a?(Hash) ? node[key] : nil }
    end
  end
end
