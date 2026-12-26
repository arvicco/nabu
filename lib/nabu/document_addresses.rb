# frozen_string_literal: true

require "json"
require "uri"
require "yaml"
require "time"
require_relative "shell"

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

    # The blob forms of the hosts whose permanent file address is stated in
    # their own documentation: GitHub ("Getting permanent links to files":
    # /OWNER/REPO/blob/COMMIT/PATH) and GitLab ("Permalinks":
    # /GROUP/PROJECT/-/blob/COMMIT/PATH). Other hosts get none.
    BLOB_FORMS = {
      "github.com" => "%<repo>s/blob/%<sha>s/%<path>s",
      "gitlab.com" => "%<repo>s/-/blob/%<sha>s/%<path>s"
    }.freeze
    COMMIT = /\A\h{40}\z/

    # The address of a git-fetched document's own file in upstream's
    # repository at the pinned commit — built only from what is held: the
    # source's ONE pin (+pins+, Query::UpstreamPins; several repositories
    # leave unrecorded which holds the file), a full commit id, a host in
    # BLOB_FORMS, and the document's stored +canonical_path+ under
    # canonical/<slug>/ where that tree is the repository's checkout (its
    # .git is there). nil whenever any of it is missing.
    #
    # A document the pin no longer holds — its file kept in the attic
    # (.attic/<path>, upstream deleted it) or the document withdrawn
    # (+withdrawn_at+, upstream changed or dropped it) — answers its file
    # at the last commit that held it instead (#held_commit), or nil when
    # the local history shows none: never the pin, where the file is gone
    # or holds other text.
    def self.git_blob(slug:, canonical_path:, pins:, withdrawn_at: nil)
      return nil unless pins.size == 1 && canonical_path

      pin = pins.first
      repo = pin.repo_url.to_s.strip.delete_suffix("/").delete_suffix(".git")
      form = BLOB_FORMS[repo[%r{\Ahttps://([^/]+)/[^/]+/}, 1].to_s.downcase]
      return nil unless form && pin.sha.to_s.match?(COMMIT)

      relative = relative_path(slug, canonical_path) or return nil
      upstream = relative.delete_prefix(ATTIC)
      sha = pin.sha
      if upstream != relative || withdrawn_at
        root = canonical_path.delete_suffix(relative).delete_suffix("/")
        sha = held_commit(root, upstream, before: withdrawn_at) or return nil
      end
      format(form, repo: repo, sha: sha,
                   path: upstream.split("/").map { |part| URI.encode_www_form_component(part).gsub("+", "%20") }
                                 .join("/"))
    end

    ATTIC = ".attic/"

    # The last commit in +root+'s history that held +path+ as the document
    # knew it: the last commit touching the path (before +before+, when
    # the document was withdrawn) deleted or rewrote it, so its parent
    # holds the earlier file; a commit that added it holds it itself. nil
    # when neither holds the file (or git cannot say — a shallow clone's
    # edge).
    def self.held_commit(root, path, before:)
      args = ["git", "-C", root, "log", "-1", "--format=%H"]
      args << "--before=#{before.is_a?(Time) ? before.iso8601 : before}" if before
      change = Shell.run(*args, "HEAD", "--", path).strip
      return nil unless change.match?(COMMIT)

      ["#{change}^", change].each do |rev|
        sha = Shell.run("git", "-C", root, "rev-parse", "--verify", "--quiet", "#{rev}^{commit}").strip
        return sha if holds?(root, sha, path)
      rescue Shell::Error
        next
      end
      nil
    rescue Shell::Error
      nil
    end

    def self.holds?(root, sha, path)
      Shell.run("git", "-C", root, "cat-file", "-e", "#{sha}:#{path}")
      true
    rescue Shell::Error
      false
    end
    private_class_method :held_commit, :holds?

    # +canonical_path+ relative to its canonical/<slug>/ checkout, or nil
    # when it lies outside one or that tree carries no .git.
    def self.relative_path(slug, canonical_path)
      marker = "/#{slug}/"
      cut = canonical_path.index(marker) or return nil
      root = canonical_path[0, cut + marker.size - 1]
      return nil unless File.directory?(File.join(root, ".git"))

      canonical_path[(cut + marker.size)..]
    end
    private_class_method :relative_path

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
