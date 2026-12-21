# frozen_string_literal: true

require "json"

require_relative "../errors"
require_relative "../config"
require_relative "mail_fetch"

module Nabu
  module Ops
    # `rake "mail:draft_attach[DRAFT_ID,PATH]"` — attach one local file to a
    # message saved in the mailbox whose JMAP role is "drafts" (RFC 8620
    # core, RFC 8621 mail), so a prepared message that should carry a file
    # reaches its reviewer with the file in place.
    #
    # JMAP cannot edit a message in place, so the file is uploaded as a
    # blob and ONE Email/set both creates a copy of the draft (its header
    # fields, recipients, keywords, mailbox, thread references and body
    # parts, each part reusing its blob byte for byte) with the file added
    # as an attachment part, and destroys the original — never two copies
    # side by side. An Email/get in the same request reads the copy back
    # (by result reference) and its id, recipients, subject and
    # attachments are printed.
    #
    # NEVER SENDS, by construction: the methods called are Mailbox/query,
    # Email/get, Email/set and — only to restore a draft the server
    # destroyed while refusing its copy — Email/import. No EmailSubmission
    # method and no submission capability appear anywhere here.
    #
    # Refusals, all before anything changes: a message that is not in the
    # mailbox whose role is drafts, an unknown id, a file of the same name
    # already attached, a path outside .docs/artifacts/ (unless
    # allow_outside), a missing, empty or over-20-MB file, and a token
    # without write access to mail (the message names the scope to grant).
    #
    # The token travels only in the Authorization header; no line or
    # error carries it.
    class MailDraftAttach
      SESSION_URL = MailFetch::SESSION_URL
      CORE = MailFetch::CORE
      MAIL = MailFetch::MAIL
      USING = [CORE, MAIL].freeze
      # The settings overlay's keys, in order of preference: a token minted
      # for this task, else the read tools' token (which then must carry
      # write access to mail).
      TOKEN_KEYS = [%w[email drafts_token], %w[email download_token]].freeze
      MAX_BYTES = 20 * 1024 * 1024
      CREATE_KEY = "draft"

      # Copied onto the new message when the original carries them.
      COPIED = %w[from sender to cc bcc replyTo subject sentAt messageId inReplyTo references
                  mailboxIds keywords receivedAt].freeze
      LEAF = %w[type charset disposition cid language location name blobId].freeze
      PART_PROPERTIES = %w[partId blobId size name type charset disposition cid language location subParts].freeze
      READ_BACK = %w[id mailboxIds to cc bcc subject attachments].freeze
      READ_BACK_PARTS = %w[blobId name type size].freeze

      TYPES = {
        ".pdf" => "application/pdf", ".txt" => "text/plain", ".md" => "text/markdown",
        ".csv" => "text/csv", ".tsv" => "text/tab-separated-values", ".json" => "application/json",
        ".xml" => "application/xml", ".html" => "text/html", ".htm" => "text/html",
        ".yml" => "application/yaml", ".yaml" => "application/yaml", ".zip" => "application/zip",
        ".gz" => "application/gzip", ".tar" => "application/x-tar", ".png" => "image/png",
        ".jpg" => "image/jpeg", ".jpeg" => "image/jpeg", ".gif" => "image/gif", ".svg" => "image/svg+xml",
        ".webp" => "image/webp", ".docx" => "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        ".odt" => "application/vnd.oasis.opendocument.text"
      }.freeze
      DEFAULT_TYPE = "application/octet-stream"
      # Method-level errors (RFC 8620 §3.6.2) that mean the token lacks write access.
      SCOPE_ERRORS = %w[accountReadOnly forbidden].freeze

      class Error < Nabu::Error; end

      # The copy as read back from the server after the change.
      Result = Data.define(:id, :replaced, :to, :cc, :bcc, :subject, :attachments)

      # [key name, token] from the settings overlay under +local_dir+: the
      # first of TOKEN_KEYS present. None = one line naming both keys and
      # the file (never a value).
      def self.token!(local_dir:)
        settings = Nabu::Config.local_settings(local_dir)
        TOKEN_KEYS.each do |key|
          token = settings.dig(*key).to_s.strip
          return [key.join("."), token] unless token.empty?
        end
        raise Error, "no #{TOKEN_KEYS.map { |k| k.join('.') }.join(' or ')} in " \
                     "#{Nabu::Config.local_settings_path(local_dir)} (a Fastmail API token with write access to mail)"
      end

      # +http+ is MailFetch's seam: (method, url, headers, body) → [status
      # Integer, body String]. +token_key+ only names the token in the
      # scope message.
      def initialize(token:, artifacts_dir:, token_key: "the token", http: MailFetch.method(:http_call),
                     log: $stdout)
        @token = token
        @token_key = token_key
        @artifacts = artifacts_dir
        @http = http
        @log = log
      end

      def run(draft_id, path, allow_outside: false)
        file = checked_file!(path, allow_outside)
        session = session!
        account = writable_account!(session)
        api = session.fetch("apiUrl") { raise Error, "the session names no API URL" }
        draft = draft!(api, account, draft_id, File.basename(file))
        blob = upload!(session, account, file)
        replace!(api, account, draft, attachment_part(blob, File.basename(file)))
      end

      private

      # -- the local file ---------------------------------------------------

      def checked_file!(path, allow_outside)
        raise Error, "no file at #{path}" unless File.file?(path)

        real = File.realpath(path)
        unless allow_outside || inside_artifacts?(real)
          raise Error, "#{path} is outside .docs/artifacts/ (#{@artifacts}); " \
                       "pass the anywhere flag to attach a file from elsewhere"
        end
        size = File.size(real)
        raise Error, "#{path} is empty" if size.zero?
        raise Error, "#{path} is #{size} bytes, over the 20 MB cap (#{MAX_BYTES} bytes)" if size > MAX_BYTES

        real
      end

      def inside_artifacts?(real)
        return false unless File.directory?(@artifacts)

        root = File.realpath(@artifacts)
        real.start_with?("#{root}/")
      end

      # -- the session and the scope ------------------------------------------

      def scope_error(why)
        Error.new("#{@token_key} cannot change messages: #{why}. It needs Fastmail's Email scope with write " \
                  "access (an API token whose Email access is not read-only; JMAP capability #{MAIL} on a " \
                  "writable account). Sending (Email submission) is not needed — leave it off.")
      end

      def session!
        status, body = call(:get, SESSION_URL)
        raise scope_error("the session was refused (HTTP #{status})") if status == 403
        raise Error, "the JMAP session was refused (HTTP #{status}) — check the token" if status == 401
        raise Error, "the JMAP session answered HTTP #{status}" unless (200..299).cover?(status)

        parse(body, "the session")
      end

      def writable_account!(session)
        unless session.fetch("capabilities", {}).key?(MAIL)
          raise scope_error("the session offers no mail capability (#{MAIL})")
        end

        account = session.dig("primaryAccounts", MAIL) or
          raise scope_error("the session names no primary mail account")
        details = session.dig("accounts", account) || {}
        unless details.fetch("accountCapabilities", {}).key?(MAIL)
          raise scope_error("the account carries no mail capability")
        end
        raise scope_error("the account is read-only for this token") if details["isReadOnly"]

        account
      end

      # -- the draft ------------------------------------------------------------

      def draft!(api, account, draft_id, name)
        responses = post!(api, [
                            ["Mailbox/query", { "accountId" => account, "filter" => { "role" => "drafts" } }, "0"],
                            ["Email/get", { "accountId" => account, "ids" => [draft_id],
                                            "properties" => COPIED + %w[id blobId bodyStructure attachments],
                                            "bodyProperties" => PART_PROPERTIES }, "1"]
                          ])
        role_box = Array(result!(responses, "Mailbox/query")["ids"]).first or
          raise Error, "the account has no mailbox whose role is drafts"
        draft = Array(result!(responses, "Email/get")["list"]).find { |email| email["id"] == draft_id } or
          raise Error, "message #{draft_id} not found in the account"
        unless (draft["mailboxIds"] || {})[role_box]
          raise Error, "message #{draft_id} is not a draft (not in the mailbox whose role is drafts); refused"
        end
        if Array(draft["attachments"]).any? { |part| part["name"] == name }
          raise Error, "draft #{draft_id} already carries an attachment named #{name}; nothing changed"
        end
        raise Error, "draft #{draft_id} has no body structure" unless draft["bodyStructure"].is_a?(Hash)

        draft
      end

      # -- the upload -----------------------------------------------------------

      def upload!(session, account, file)
        template = session.fetch("uploadUrl") { raise Error, "the session names no upload URL" }
        limit = session.dig("capabilities", CORE, "maxSizeUpload")
        if limit && File.size(file) > limit
          raise Error, "the file is #{File.size(file)} bytes, over the server's upload limit of #{limit}"
        end

        type = TYPES.fetch(File.extname(file).downcase, DEFAULT_TYPE)
        status, body = call(:post, MailFetch.expand(template, "accountId" => account), File.binread(file),
                            headers: { "Content-Type" => type })
        raise scope_error("the upload was refused (HTTP #{status})") if [401, 403].include?(status)
        raise Error, "the upload answered HTTP #{status}; nothing changed" unless (200..299).cover?(status)

        blob = parse(body, "the upload response")
        unless blob["blobId"] && blob["size"] == File.size(file)
          raise Error, "the upload came back as #{blob['size'].inspect} bytes for #{File.size(file)}; nothing changed"
        end

        blob.merge("type" => blob["type"] || type)
      end

      # -- the replacement ------------------------------------------------------

      def attachment_part(blob, name)
        { "blobId" => blob["blobId"], "type" => blob["type"], "name" => name, "disposition" => "attachment" }
      end

      def copy_part(part)
        if part["subParts"]
          { "type" => part["type"], "subParts" => part["subParts"].map { |sub| copy_part(sub) } }
        else
          part.slice(*LEAF).compact
        end
      end

      def new_message(draft, file_part)
        root = copy_part(draft["bodyStructure"])
        body = if root["type"].to_s.casecmp?("multipart/mixed")
                 root.merge("subParts" => root["subParts"] + [file_part])
               else
                 { "type" => "multipart/mixed", "subParts" => [root, file_part] }
               end
        draft.slice(*COPIED).compact.merge("bodyStructure" => body)
      end

      def replace!(api, account, draft, file_part)
        old = draft.fetch("id")
        create = { CREATE_KEY => new_message(draft, file_part) }
        responses = post!(api, [
                            ["Email/set", { "accountId" => account, "create" => create, "destroy" => [old] }, "0"],
                            ["Email/get", { "accountId" => account, "properties" => READ_BACK,
                                            "bodyProperties" => READ_BACK_PARTS,
                                            "#ids" => { "resultOf" => "0", "name" => "Email/set",
                                                        "path" => "/created/#{CREATE_KEY}/id" } }, "1"]
                          ])
        set = result!(responses, "Email/set")
        created = (set["created"] || {})[CREATE_KEY]
        destroyed = Array(set["destroyed"]).include?(old)
        return refused_copy!(api, account, draft, set, destroyed) unless created
        return undo_copy!(api, account, old, created["id"], set) unless destroyed

        report(read_back!(responses, created["id"]), old)
      end

      # The copy was refused. When the original went anyway, put it back from
      # its own raw message blob into the same mailbox with its keywords.
      def refused_copy!(api, account, draft, set, destroyed)
        why = set.dig("notCreated", CREATE_KEY, "type") || "no reason given"
        raise Error, "the copy was refused (#{why}); nothing changed" unless destroyed

        restored = restore!(api, account, draft)
        raise Error, "the copy was refused (#{why}) and the server removed the original; it was restored as " \
                     "#{restored} (same mailbox and keywords, without the file)"
      end

      def restore!(api, account, draft)
        email = { "blobId" => draft.fetch("blobId"), "mailboxIds" => draft["mailboxIds"],
                  "keywords" => draft["keywords"] || {}, "receivedAt" => draft["receivedAt"] }.compact
        responses = post!(api, [["Email/import", { "accountId" => account, "emails" => { "restore" => email } }, "0"]])
        result!(responses, "Email/import").dig("created", "restore", "id") or
          raise Error, "the copy was refused, the original was removed, and restoring it failed — " \
                       "its raw blob is #{draft['blobId']}"
      end

      # The original would not go: take the copy back out so no twin stays.
      def undo_copy!(api, account, old, new_id, set)
        why = set.dig("notDestroyed", old, "type") || "no reason given"
        responses = post!(api, [["Email/set", { "accountId" => account, "destroy" => [new_id] }, "0"]])
        if Array(result!(responses, "Email/set")["destroyed"]).include?(new_id)
          raise Error, "the original #{old} could not be removed (#{why}); the copy was taken out again — " \
                       "nothing changed"
        end

        raise Error, "TWO copies now exist: #{old} (could not be removed: #{why}) and #{new_id} (with the file); " \
                     "remove one by hand"
      end

      def read_back!(responses, new_id)
        Array(result!(responses, "Email/get")["list"]).find { |email| email["id"] == new_id } or
          raise Error, "the copy #{new_id} was made but could not be read back"
      end

      def report(email, old)
        result = Result.new(id: email["id"], replaced: old, to: addresses(email["to"]), cc: addresses(email["cc"]),
                            bcc: addresses(email["bcc"]), subject: email["subject"].to_s,
                            attachments: Array(email["attachments"]).map do |part|
                              "#{part['name']} · #{part['type']} · #{part['size']} bytes"
                            end)
        @log.puts("draft replaced: #{old} → #{result.id}")
        { "to" => result.to, "cc" => result.cc, "bcc" => result.bcc }.each do |field, list|
          @log.puts("  #{field}: #{list.join(', ')}") unless list.empty?
        end
        @log.puts("  subject: #{result.subject}")
        result.attachments.each { |line| @log.puts("  attachment: #{line}") }
        result
      end

      def addresses(list)
        Array(list).map { |a| a["name"].to_s.strip.empty? ? a["email"].to_s : "#{a['name']} <#{a['email']}>" }
      end

      # -- JMAP plumbing --------------------------------------------------------

      def call(method, url, body = nil, headers: {})
        @http.call(method, url, { "Authorization" => "Bearer #{@token}" }.merge(headers), body)
      rescue SocketError, SystemCallError, Timeout::Error, IOError, OpenSSL::SSL::SSLError,
             Net::HTTPBadResponse => e
        raise Error, "#{URI(url).host} unreachable (#{e.class.name.split('::').last})"
      end

      def post!(api, calls)
        status, body = call(:post, api, JSON.generate("using" => USING, "methodCalls" => calls),
                            headers: { "Content-Type" => "application/json" })
        raise scope_error("the API refused the request (HTTP #{status})") if status == 403
        raise Error, "the JMAP API answered HTTP #{status}" unless (200..299).cover?(status)

        Array(parse(body, "the API response")["methodResponses"])
      end

      def result!(responses, name)
        found = responses.find { |response_name, _args, _tag| response_name == name }
        return found[1] if found

        error = responses.find { |response_name, _args, _tag| response_name == "error" }
        type = error ? error[1]["type"] : "no response"
        raise scope_error("#{name} answered #{type}") if SCOPE_ERRORS.include?(type)

        raise Error, "#{name} failed: #{type}"
      end

      def parse(body, what)
        data = JSON.parse(body)
        raise Error, "#{what} is not a JSON object" unless data.is_a?(Hash)

        data
      rescue JSON::ParserError
        raise Error, "#{what} is not JSON"
      end
    end
  end
end
