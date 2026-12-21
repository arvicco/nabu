# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "nabu/ops/mail_draft_attach"

module Ops
  # Nabu::Ops::MailDraftAttach (`rake "mail:draft_attach[DRAFT_ID,PATH]"`):
  # attach one local file to a message saved in the mailbox whose role is
  # drafts, over JMAP, never sending.
  #
  # Every response comes from the SHAPE fixtures in
  # test/fixtures/jmap_drafts (written from RFC 8620/8621, not recorded —
  # see its README); refusal variants edit the parsed shapes.
  class MailDraftAttachTest < Minitest::Test
    ATTACH = Nabu::Ops::MailDraftAttach
    TOKEN = "fmu1-test-token-never-printed"
    API = "https://api.fastmail.com/jmap/api/"
    UPLOAD = "https://api.fastmail.com/jmap/upload/u1234abcd/"
    OLD = "Mold0001"
    NEW = "Mnew0002"
    PDF = ("%PDF-1.4\n".b + ("x" * 1015).b).freeze # 1024 bytes, the upload fixture's size

    def fixture(name) = JSON.parse(File.read(File.join(Nabu::TestSupport.fixtures("jmap_drafts"), name)))

    def setup
      @dir = Dir.mktmpdir
      @artifacts = File.join(@dir, ".docs", "artifacts")
      FileUtils.mkdir_p(@artifacts)
      @file = File.join(@artifacts, "sign-lists.pdf")
      File.binwrite(@file, PDF)
      @out = StringIO.new
    end

    def teardown
      FileUtils.remove_entry(@dir)
      super
    end

    def json(body) = { status: 200, body: JSON.generate(body), headers: { "Content-Type" => "application/json" } }

    def stub_session(session = fixture("session.json"), status: 200)
      stub_request(:get, ATTACH::SESSION_URL).with(headers: { "Authorization" => "Bearer #{TOKEN}" })
                                             .to_return(status == 200 ? json(session) : { status: status, body: "" })
    end

    def stub_get(response = fixture("email_get.json"))
      stub_request(:post, API).with { |req| req.body.include?("Mailbox/query") }.to_return(json(response))
    end

    def stub_upload(status: 200)
      stub_request(:post, UPLOAD).with(headers: { "Authorization" => "Bearer #{TOKEN}",
                                                  "Content-Type" => "application/pdf" }, body: PDF)
                                 .to_return(status == 200 ? json(fixture("upload.json")) : { status: status, body: "" })
    end

    def stub_set(response = fixture("email_set.json"))
      stub_request(:post, API).with { |req| req.body.include?("Email/set") }.to_return(json(response))
    end

    def happy_path
      stub_session
      stub_get
      stub_upload
      stub_set
    end

    def attach(path = @file, allow_outside: false)
      ATTACH.new(token: TOKEN, artifacts_dir: @artifacts, log: @out).run(OLD, path, allow_outside: allow_outside)
    end

    def set_request
      sets = requests.select { |_m, url, body| url == API && body.include?("Email/set") }
      assert_equal 1, sets.size, "one Email/set request"
      JSON.parse(sets.first[2])
    end

    # Every request WebMock saw, as [method, url, body].
    def requests
      WebMock::RequestRegistry.instance.requested_signatures.hash.keys.map do |sig|
        [sig.method, "https://#{sig.uri.host}#{sig.uri.path}", sig.body.to_s]
      end
    end

    # -- the happy path -------------------------------------------------------

    def test_the_file_is_uploaded_and_the_draft_replaced_in_one_set_call
      happy_path
      result = attach
      assert_equal NEW, result.id
      assert_requested(:post, UPLOAD, times: 1)
      calls = set_request.fetch("methodCalls")
      sets = calls.select { |name, _, _| name == "Email/set" }
      assert_equal 1, sets.size, "create and destroy ride ONE Email/set"
      args = sets.first[1]
      assert_equal [OLD], args["destroy"]
      assert_equal ["draft"], args["create"].keys
    end

    def test_the_copy_keeps_headers_recipients_thread_and_body
      happy_path
      attach
      created = set_request.fetch("methodCalls").first[1]["create"]["draft"]
      original = fixture("email_get.json")["methodResponses"][1][1]["list"].first
      %w[from to cc subject sentAt messageId inReplyTo references mailboxIds keywords receivedAt].each do |key|
        assert_equal original[key], created[key], "#{key} is copied"
      end
      refute created.key?("bcc"), "null headers are left out"
      root = created["bodyStructure"]
      assert_equal "multipart/mixed", root["type"]
      body, file = root["subParts"]
      assert_equal "multipart/alternative", body["type"]
      assert_equal(%w[Gtext0001 Ghtml0001], body["subParts"].map { |part| part["blobId"] })
      body["subParts"].each { |part| refute part.key?("partId"), "a part names its blob, never a partId" }
      assert_equal({ "blobId" => "Gup7f3c2a91", "type" => "application/pdf", "name" => "sign-lists.pdf",
                     "disposition" => "attachment" }, file)
      %w[textBody htmlBody attachments headers].each { |key| refute created.key?(key) }
    end

    def test_a_mixed_root_gains_the_file_as_one_more_part
      happy_path
      response = fixture("email_get.json")
      draft = response["methodResponses"][1][1]["list"].first
      draft["bodyStructure"] = { "type" => "multipart/mixed", "subParts" => [draft["bodyStructure"]] }
      stub_get(response)
      attach
      root = set_request.fetch("methodCalls").first[1]["create"]["draft"]["bodyStructure"]
      assert_equal "multipart/mixed", root["type"]
      assert_equal(["multipart/alternative", "application/pdf"], root["subParts"].map { |part| part["type"] })
    end

    def test_the_read_back_prints_id_recipients_subject_and_attachments
      happy_path
      attach
      out = @out.string
      assert_includes out, "#{OLD} → #{NEW}"
      assert_includes out, "to: A Reader <reader@example.org>"
      assert_includes out, "cc: list@example.org"
      assert_includes out, "subject: Re: sign lists"
      assert_includes out, "attachment: sign-lists.pdf · application/pdf · 1024 bytes"
      refute_includes out, TOKEN
      read_back = set_request.fetch("methodCalls")[1]
      assert_equal "Email/get", read_back[0]
      assert_equal({ "resultOf" => "0", "name" => "Email/set", "path" => "/created/draft/id" }, read_back[1]["#ids"])
    end

    def test_no_request_ever_submits_or_sends
      happy_path
      attach
      seen = requests
      assert_equal 4, seen.size, "session, read, upload, set"
      seen.each do |_method, url, body|
        refute_match(/submission/i, url)
        refute_match(/EmailSubmission|jmap:submission/, body)
      end
      methods = seen.filter_map { |_m, url, body| JSON.parse(body)["methodCalls"] if url == API }.flatten(1)
                    .map(&:first)
      assert_equal %w[Mailbox/query Email/get Email/set Email/get], methods
    end

    # -- refusals before any change -------------------------------------------

    def test_a_message_outside_the_drafts_role_mailbox_is_refused
      stub_session
      response = fixture("email_get.json")
      response["methodResponses"][1][1]["list"].first["mailboxIds"] = { "Minbox01" => true }
      stub_get(response)
      error = assert_raises(ATTACH::Error) { attach }
      assert_match(/not a draft/, error.message)
      assert_not_requested :post, UPLOAD
      assert_equal(0, requests.count { |_m, _u, body| body.include?("Email/set") })
    end

    def test_an_unknown_draft_is_refused
      stub_session
      response = fixture("email_get.json")
      response["methodResponses"][1][1]["list"] = []
      response["methodResponses"][1][1]["notFound"] = [OLD]
      stub_get(response)
      error = assert_raises(ATTACH::Error) { attach }
      assert_match(/not found/, error.message)
      assert_not_requested :post, UPLOAD
    end

    def test_a_file_of_the_same_name_already_attached_is_refused
      stub_session
      response = fixture("email_get.json")
      response["methodResponses"][1][1]["list"].first["attachments"] =
        [{ "blobId" => "Gold", "name" => "sign-lists.pdf", "type" => "application/pdf", "size" => 1024 }]
      stub_get(response)
      error = assert_raises(ATTACH::Error) { attach }
      assert_match(/already carries/, error.message)
      assert_not_requested :post, UPLOAD
    end

    def test_a_path_outside_the_artifacts_folder_is_refused_without_any_request
      outside = File.join(@dir, "elsewhere.pdf")
      File.binwrite(outside, PDF)
      error = assert_raises(ATTACH::Error) { attach(outside) }
      assert_match(%r{\.docs/artifacts}, error.message)
      assert_empty requests
    end

    def test_a_symlink_out_of_the_artifacts_folder_is_refused
      outside = File.join(@dir, "secret.pdf")
      File.binwrite(outside, PDF)
      link = File.join(@artifacts, "innocent.pdf")
      File.symlink(outside, link)
      assert_raises(ATTACH::Error) { attach(link) }
      assert_empty requests
    end

    def test_the_flag_allows_a_path_elsewhere
      outside = File.join(@dir, "sign-lists.pdf")
      File.binwrite(outside, PDF)
      happy_path
      assert_equal NEW, attach(outside, allow_outside: true).id
    end

    def test_a_file_over_twenty_megabytes_is_refused
      File.open(@file, "wb") { |f| f.truncate(ATTACH::MAX_BYTES + 1) }
      error = assert_raises(ATTACH::Error) { attach }
      assert_match(/20 MB/, error.message)
      assert_empty requests
    end

    def test_a_missing_or_empty_file_is_refused
      assert_raises(ATTACH::Error) { attach(File.join(@artifacts, "absent.pdf")) }
      File.binwrite(@file, "")
      assert_raises(ATTACH::Error) { attach }
      assert_empty requests
    end

    # -- token scope: say plainly what is missing ------------------------------

    def assert_scope_message(error)
      assert_match(/Email scope with write access/, error.message)
      assert_match(/sending .*not needed/i, error.message)
      refute_includes error.message + @out.string, TOKEN
    end

    def test_a_read_only_account_names_the_missing_write_scope_before_uploading
      session = fixture("session.json")
      session["accounts"]["u1234abcd"]["isReadOnly"] = true
      stub_session(session)
      assert_scope_message(assert_raises(ATTACH::Error) { attach })
      assert_not_requested :post, UPLOAD
      assert_not_requested :post, API
    end

    def test_a_session_without_the_mail_capability_names_the_scope
      session = fixture("session.json")
      session["capabilities"].delete("urn:ietf:params:jmap:mail")
      session["accounts"]["u1234abcd"]["accountCapabilities"] = {}
      session["primaryAccounts"] = {}
      stub_session(session)
      assert_scope_message(assert_raises(ATTACH::Error) { attach })
    end

    def test_a_forbidden_session_names_the_scope
      stub_session(status: 403)
      assert_scope_message(assert_raises(ATTACH::Error) { attach })
    end

    def test_a_forbidden_upload_names_the_scope_and_changes_nothing
      stub_session
      stub_get
      stub_upload(status: 403)
      assert_scope_message(assert_raises(ATTACH::Error) { attach })
      assert_equal(0, requests.count { |_m, _u, body| body.include?("Email/set") })
    end

    def test_a_read_only_set_answer_names_the_scope
      stub_session
      stub_get
      stub_upload
      stub_set({ "methodResponses" => [["error", { "type" => "accountReadOnly" }, "0"],
                                       ["error", { "type" => "invalidResultReference" }, "1"]] })
      assert_scope_message(assert_raises(ATTACH::Error) { attach })
    end

    # -- partial answers: never lose the draft, never leave a twin ------------

    def test_a_refused_copy_whose_original_was_destroyed_is_restored
      stub_session
      stub_get
      stub_upload
      response = fixture("email_set.json")
      set = response["methodResponses"][0][1]
      set["created"] = nil
      set["notCreated"] = { "draft" => { "type" => "invalidProperties", "properties" => ["bodyStructure"] } }
      response["methodResponses"][1] = ["error", { "type" => "invalidResultReference" }, "1"]
      stub_set(response)
      imported = { "created" => { "restore" => { "id" => "Mback" } } }
      restore = stub_request(:post, API).with { |req| req.body.include?("Email/import") }
                                        .to_return(json({ "methodResponses" => [["Email/import", imported, "0"]] }))
      error = assert_raises(ATTACH::Error) { attach }
      assert_match(/invalidProperties/, error.message)
      assert_match(/restored as Mback/, error.message)
      assert_requested(restore)
      assert_requested(:post, API) do |req|
        next false unless req.body.include?("Email/import")

        args = JSON.parse(req.body)["methodCalls"].first[1]["emails"]["restore"]
        args["blobId"] == "Graw0001" && args["mailboxIds"] == { "Mdrafts01" => true } &&
          args["keywords"] == { "$draft" => true, "$seen" => true }
      end
    end

    def test_an_original_that_would_not_go_takes_the_copy_back_out
      stub_session
      stub_get
      stub_upload
      response = fixture("email_set.json")
      set = response["methodResponses"][0][1]
      set["destroyed"] = nil
      set["notDestroyed"] = { OLD => { "type" => "notFound" } }
      stub_set(response)
      undo = stub_request(:post, API).with { |req| req.body.include?("\"destroy\":[\"#{NEW}\"]") }
                                     .to_return(json({ "methodResponses" => [["Email/set", { "destroyed" => [NEW] },
                                                                              "0"]] }))
      error = assert_raises(ATTACH::Error) { attach }
      assert_match(/nothing changed/, error.message)
      assert_requested(undo)
    end

    # -- the token ------------------------------------------------------------

    def write_settings(email)
      local = File.join(@dir, "local")
      FileUtils.mkdir_p(File.join(local, "config"))
      File.write(File.join(local, "config", "settings.yml"), YAML.dump("email" => email))
      local
    end

    def test_the_drafts_token_is_preferred_over_the_download_token
      local = write_settings("drafts_token" => "rw", "download_token" => "ro")
      assert_equal ["email.drafts_token", "rw"], ATTACH.token!(local_dir: local)
    end

    def test_the_download_token_is_the_fallback
      local = write_settings("download_token" => "ro")
      assert_equal ["email.download_token", "ro"], ATTACH.token!(local_dir: local)
    end

    def test_no_token_names_both_keys_and_the_file
      local = write_settings("other" => "secret")
      error = assert_raises(ATTACH::Error) { ATTACH.token!(local_dir: local) }
      assert_match(/email\.drafts_token/, error.message)
      assert_match(/email\.download_token/, error.message)
      refute_includes error.message, "secret"
    end
  end
end
