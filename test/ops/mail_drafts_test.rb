# frozen_string_literal: true

require "test_helper"
require "json"
require "nabu/ops/mail_drafts"

module Ops
  # Nabu::Ops::MailDrafts — the saved-message reader of `rake boards:desk`, over
  # MailFetch's JMAP seam. Response shapes are SPEC-DERIVED (RFC 8620
  # §2/§3.7 for the session and back-references, RFC 8621 §2.3 Mailbox/query,
  # §4.4/§4.2 Email/query + Email/get), not recorded.
  class MailDraftsTest < Minitest::Test
    TOKEN = "fmu1-test-token-never-printed"
    API = "https://api.fastmail.com/jmap/api/"
    ACCOUNT = "u1234abcd"
    SESSION = { "primaryAccounts" => { "urn:ietf:params:jmap:mail" => ACCOUNT }, "apiUrl" => API }.freeze

    def mailbox_answer(ids = ["mb-drafts"])
      { "methodResponses" => [["Mailbox/query", { "accountId" => ACCOUNT, "ids" => ids }, "0"]] }
    end

    EMAILS_ANSWER = {
      "methodResponses" => [
        ["Email/query", { "accountId" => ACCOUNT, "ids" => %w[e1 e2], "total" => 2 }, "0"],
        ["Email/get", { "accountId" => ACCOUNT, "list" => [
          { "id" => "e2", "subject" => "Second", "to" => nil, "receivedAt" => "2026-12-19T00:00:00Z" },
          { "id" => "e1", "subject" => "Re: the corpus", "to" => [{ "name" => "Ed", "email" => "ed@example.org" }],
            "receivedAt" => "2026-12-10T08:00:00Z" }
        ] }, "1"]
      ]
    }.freeze

    def http(answers)
      @requests = []
      queue = answers.dup
      lambda do |method, url, headers, body = nil|
        @requests << { method: method, url: url, headers: headers, body: body && JSON.parse(body) }
        status, payload = queue.shift
        [status, payload.is_a?(String) ? payload : JSON.generate(payload)]
      end
    end

    def read(answers) = Nabu::Ops::MailDrafts.new(token: TOKEN, http: http(answers)).read

    def test_reads_count_subject_recipients_and_save_time_oldest_first
      listing = read([[200, SESSION], [200, mailbox_answer], [200, EMAILS_ANSWER]])
      assert_equal 2, listing.total
      assert_equal ["Re: the corpus", "Second"], listing.drafts.map(&:subject)
      assert_equal [["ed@example.org"], []], listing.drafts.map(&:to)
      assert_equal Time.utc(2026, 12, 10, 8), listing.drafts.first.saved_at
    end

    def test_only_query_and_get_methods_are_called_with_the_token_in_the_header_only
      read([[200, SESSION], [200, mailbox_answer], [200, EMAILS_ANSWER]])
      methods = @requests.filter_map { |r| r[:body] }.flat_map { |b| b["methodCalls"].map(&:first) }
      assert_equal %w[Mailbox/query Email/query Email/get], methods
      assert_equal({ "role" => "drafts" }, @requests[1][:body]["methodCalls"][0][1]["filter"])
      assert_equal({ "inMailbox" => "mb-drafts" }, @requests[2][:body]["methodCalls"][0][1]["filter"])
      @requests.each do |request|
        assert_equal "Bearer #{TOKEN}", request[:headers]["Authorization"]
        refute_includes request[:url], TOKEN
        refute_includes request[:body].to_json, TOKEN
      end
    end

    def test_a_refused_session_raises_without_the_token
      error = assert_raises(Nabu::Ops::MailFetch::Error) { read([[401, "{}"]]) }
      assert_equal "the JMAP session was refused (HTTP 401)", error.message
      refute_includes error.message, TOKEN
    end

    def test_no_drafts_mailbox_or_a_method_error_raise_a_reason
      error = assert_raises(Nabu::Ops::MailFetch::Error) { read([[200, SESSION], [200, mailbox_answer([])]]) }
      assert_match(/no mailbox whose role is drafts/, error.message)

      forbidden = { "methodResponses" => [["error", { "type" => "forbidden" }, "0"]] }
      error = assert_raises(Nabu::Ops::MailFetch::Error) { read([[200, SESSION], [200, forbidden]]) }
      assert_equal "Mailbox/query failed: forbidden", error.message
    end

    def test_an_unreachable_host_and_a_non_json_answer_raise_a_reason
      down = Nabu::Ops::MailDrafts.new(token: TOKEN, http: ->(*_args) { raise SocketError, "getaddrinfo" })
      error = assert_raises(Nabu::Ops::MailFetch::Error) { down.read }
      assert_equal "api.fastmail.com unreachable (SocketError)", error.message

      error = assert_raises(Nabu::Ops::MailFetch::Error) { read([[200, "<html>"]]) }
      assert_equal "the session is not JSON", error.message
    end
  end
end
