# frozen_string_literal: true

require "json"
require "time"

require_relative "mail_fetch"

module Nabu
  module Ops
    # The saved-message reader of `rake boards:desk`: the messages saved in the
    # mailbox whose JMAP role is "drafts" — how many, and per message its
    # subject, recipients and save time — read live over JMAP (RFC 8620
    # core, RFC 8621 mail) with the same read-only token and HTTP seam as
    # MailFetch.
    #
    # READ-ONLY by construction: the Session GET and two POSTs carrying
    # only query/get methods (Mailbox/query; Email/query + Email/get). No
    # /set, /copy, /import or upload method exists here. The token rides
    # only in the Authorization header; no message, line or error carries
    # it. Every failure raises MailFetch::Error with a plain reason.
    class MailDrafts
      LIMIT = 50
      PROPERTIES = %w[subject to receivedAt].freeze

      # One saved message: +to+ the recipient addresses (empty when none),
      # +saved_at+ the time the server holds for it (JMAP receivedAt).
      Draft = Data.define(:subject, :to, :saved_at)
      # +total+ is the server's count; +drafts+ at most LIMIT of them,
      # oldest first.
      Listing = Data.define(:total, :drafts)

      # +http+ is MailFetch's seam: (method, url, headers, body) →
      # [status Integer, body String].
      def initialize(token:, http: MailFetch.method(:http_call))
        @token = token
        @http = http
      end

      def read
        session = session!
        account = session.dig("primaryAccounts", MailFetch::MAIL) or
          raise MailFetch::Error, "the session names no primary mail account"
        api = session.fetch("apiUrl") { raise MailFetch::Error, "the session names no API URL" }
        mailbox = drafts_mailbox!(api, account)
        listing(api, account, mailbox)
      end

      private

      def auth = { "Authorization" => "Bearer #{@token}" }

      def call(method, url, body = nil)
        headers = body ? auth.merge("Content-Type" => "application/json") : auth
        @http.call(method, url, headers, body)
      rescue SocketError, SystemCallError, Timeout::Error, IOError, OpenSSL::SSL::SSLError,
             Net::HTTPBadResponse => e
        raise MailFetch::Error, "#{URI(url).host} unreachable (#{e.class.name.split('::').last})"
      end

      def session!
        status, body = call(:get, MailFetch::SESSION_URL)
        raise MailFetch::Error, "the JMAP session was refused (HTTP #{status})" if [401, 403].include?(status)
        raise MailFetch::Error, "the JMAP session answered HTTP #{status}" unless (200..299).cover?(status)

        parse(body, "the session")
      end

      def drafts_mailbox!(api, account)
        responses = post!(api, [["Mailbox/query", { "accountId" => account, "filter" => { "role" => "drafts" } },
                                 "0"]])
        args = result!(responses, "Mailbox/query")
        Array(args["ids"]).first or raise MailFetch::Error, "the account has no mailbox whose role is drafts"
      end

      def listing(api, account, mailbox)
        responses = post!(api, [
                            ["Email/query", { "accountId" => account, "filter" => { "inMailbox" => mailbox },
                                              "sort" => [{ "property" => "receivedAt", "isAscending" => true }],
                                              "limit" => LIMIT, "calculateTotal" => true }, "0"],
                            ["Email/get", { "accountId" => account, "properties" => PROPERTIES,
                                            "#ids" => { "resultOf" => "0", "name" => "Email/query",
                                                        "path" => "/ids" } }, "1"]
                          ])
        query = result!(responses, "Email/query")
        got = result!(responses, "Email/get")
        order = Array(query["ids"])
        drafts = Array(got["list"]).sort_by { |email| order.index(email["id"]) || order.size }.map { |e| draft(e) }
        Listing.new(total: query["total"] || drafts.size, drafts: drafts)
      end

      def draft(email)
        to = Array(email["to"]).filter_map { |address| address["email"] }
        saved = email["receivedAt"] && Time.iso8601(email["receivedAt"]).utc
        Draft.new(subject: email["subject"].to_s, to: to, saved_at: saved)
      rescue ArgumentError
        Draft.new(subject: email["subject"].to_s, to: to, saved_at: nil)
      end

      def post!(api, calls)
        request = { "using" => [MailFetch::CORE, MailFetch::MAIL], "methodCalls" => calls }
        status, body = call(:post, api, JSON.generate(request))
        raise MailFetch::Error, "the JMAP API answered HTTP #{status}" unless (200..299).cover?(status)

        Array(parse(body, "the API response")["methodResponses"])
      end

      def result!(responses, name)
        found = responses.find { |response_name, _args, _tag| response_name == name }
        return found[1] if found

        error = responses.find { |response_name, _args, _tag| response_name == "error" }
        raise MailFetch::Error, "#{name} failed: #{error ? error[1]['type'] : 'no response'}"
      end

      def parse(body, what)
        data = JSON.parse(body)
        raise MailFetch::Error, "#{what} is not a JSON object" unless data.is_a?(Hash)

        data
      rescue JSON::ParserError
        raise MailFetch::Error, "#{what} is not JSON"
      end
    end
  end
end
