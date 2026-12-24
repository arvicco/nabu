# frozen_string_literal: true

require "test_helper"
require "open3"

# Public-surface hygiene (owner rule 2026-08-30): every git-tracked file is
# a PUBLIC surface. It may carry technical content and license-provenance
# facts (grantor, date, terms) — NEVER internal workflow state: outreach
# thread identifiers, correspondence status (drafts, sends, nudges,
# mailbox mechanics), owner-action lists, or the private register paths.
# The cleanup of 2026-08-30 converted every legacy thread id to
# grantor+date provenance; this guard keeps the tree that way. PR bodies
# and commit messages are the other half of the surface — checked at
# authoring time, not testable here.
#
# Internal identifiers are workflow state too, wherever they sit — a
# runtime string, a code comment, a config note, a doc. No tolerance:
# rewrite the id into the content it stood for (a date, "owner ruling",
# the grantor and date of a reply, or one plain clause).
class PublicHygieneTest < Minitest::Test
  # Each entry: [pattern, plain-language reason]. Scanned over every
  # tracked file except SELF, GRANDFATHERED, ALLOWLIST and upstream
  # fixture bytes (see #scanned?).
  FORBIDDEN = [
    [/№/, "the numero sign only ever marks an internal register/thread id — " \
          "use the ruling date or grantor+date provenance instead"],
    # Short Wikidata QIDs collide with the queue-id shape (London IS
    # Q84, live in the tree since the imprint-towns mint) — a Q-token
    # in an explicit wikidata context is an identifier, not workflow.
    [/(?<!wikidata:)(?<!wikidata )\bQ\d{2,3}\b/,
     "internal work-queue ids — state the content (or the date) instead"],
    [/\bT-\d+\b/, "internal thread ids — use grantor+date provenance instead"],
    [/OWNER\s+ACTIONS/, "owner-action lists live in chat and untracked docs only"],
    [/email-register/, "the correspondence register is private machinery"],
    [/external-communications\.md/, "the correspondence protocol is private machinery"],
    [/\b(?:your|the)\s+Drafts\b|Drafts folder|thank-you draft|mailbox draft/i,
     "correspondence workflow state never appears on a public surface"],
    # The ogham manifest leak (found 2026-10-20): a pending-ask note had
    # been phrased as our workflow ("clarification email drafted, unlock
    # registry #14"). State the FACT (unresolved, pending upstream
    # clarification), never the machinery.
    [/unlock registry/i, "internal unlock-registry ids are workflow state"],
    [/\b(?:email|ask|letter)\s+(?:already\s+)?drafted\b/i,
     "correspondence workflow state never appears on a public surface"],
    # Time-of-day narrative reveals the clock behind the work (owner rule
    # 2026-11-03, minted on a live leak: "wired in one night" on the news
    # page): public surfaces carry DATES — never day-parts, never the
    # hour. The same rule pins news-post times to midnight UTC
    # (news_posts_test) and commit timestamps to UTC (the pre-commit
    # hook).
    [/\bovernight\b/i,
     "time-of-day narrative — public surfaces carry dates, never day-parts"],
    [/\b(?:this|same|that|by|one|a single) (?:morning|evening|afternoon|night)\b/i,
     "time-of-day narrative — public surfaces carry dates, never day-parts"],
    [/\btonight\b|\blast night\b/i,
     "time-of-day narrative — public surfaces carry dates, never day-parts"]
  ].freeze

  # The WHOLE tracked tree carries NO personal-grant information. Minted
  # for the showcase surfaces (README.md, site/, then all of docs/, owner
  # rulings 2026-11-12) on a live leak — the README narrated the TITUS
  # members-gate grants, the public sources table named grantors with
  # email dates, a news post described the credentials seam — and
  # widened the same day to every tracked file once the machine-read
  # carriers were excised: config/sources/'s grant blocks keep only
  # the public half (terms + request_hint; grantor/date/thread live in
  # the untracked local/config/grants-provenance.yml and fail the
  # registry load if re-added), and adapter LICENSE strings state terms +
  # credit. A personal grant is the owner's private arrangement, not a
  # library fact: tracked files say what a source's license CLASS is (nc,
  # research-private, never redistributed), direct a reader to "contact
  # the source for a license grant", and credit whom the terms require —
  # never who granted it, when, or how the gate is walked. Same file
  # exclusions as the workflow-marker scan (#scanned?).
  #
  # The component NAME "credentials seam" stays legal in docs/ and lib/ —
  # the architecture doc and the code name their own public mechanism;
  # what they may not do is narrate whose gate the seam walks.
  COMPONENT_NAME_SCOPE = %r{\A(?:docs|lib)/}
  COMPONENT_NAME_LEGAL = [/credentials\s+seam/i].freeze
  # Separators are [\s-] (whitespace INCLUDING newline, or hyphen):
  # prose wraps mid-phrase, and the first sweep missed a leak exactly
  # because "personal research\ngrants" straddled a line break.
  SHOWCASE_FORBIDDEN = [
    [/personal(?:ly)?[\s-](?:research[\s-])?grant(?:ed|s)?/i,
     "a personal grant is a private arrangement — state the license class instead"],
    [/\bmembers[-']?\s*(?:only|area|gate)\b/i,
     "the members gate is the owner's private access — never showcase narrative"],
    [/credentials\s+seam/i,
     "access machinery for granted sources is private"],
    [/granted\s+password/i,
     "access machinery for granted sources is private"],
    [/grant\s+estate/i,
     "a personal grant is a private arrangement — state the license class instead"],
    [/owner's\s+personal/i,
     "the owner's private arrangements never appear on the showcase"]
  ].freeze

  # Pre-rule files exempted while awaiting an owner call — EMPTY since
  # 2026-11-03 (the two early history files untracked into the private
  # boards by owner ruling; every tracked file now meets the full rule).
  # NOT license to add entries.
  GRANDFATHERED = %w[].freeze

  # Per-path exemptions, each with its reason. NOT license to add more:
  # a new entry needs a file that genuinely cannot be rewritten.
  ALLOWLIST = {
    # The owner-authored agent instructions: their wording is the owner's
    # to change, never a sweep's.
    "CLAUDE.md" => "owner-authored agent instructions"
  }.freeze

  # Under test/fixtures/ only our own provenance notes are prose we
  # write (each set's README.md and manifest.yml); every other fixture
  # file is upstream bytes kept verbatim, whatever they contain.
  FIXTURE_PROSE = %r{\Atest/fixtures/(?:.+/)?(?:README\.md|manifest\.yml)\z}

  # This guard names its own patterns; the untracked-import pointer in
  # CLAUDE.md names this file.
  SELF = "test/public_hygiene_test.rb"

  # A grant-gated source whose license class forbids redistribution
  # (the personal TITUS / ACLT grants) must ship NO fixture bytes in the
  # public tree — its samples live in the gitignored local/fixtures/<slug>/
  # and its tests skip-when-absent. Grant-gated sources under an open class
  # (starling: attribution, any use) may keep public fixtures.
  RESTRICTED_GRANT_CLASSES = %w[nc research_private].freeze

  # Pre-rule public fixture sets still awaiting the same migration — NOT
  # license to add more. The guard asserts this list EXACTLY, so a
  # migration must also strike its entry here. Empty since 2026-10-10
  # (aclt, the last pre-rule set, migrated): every restricted source now
  # keeps its samples in local/fixtures/ only.
  LEGACY_PUBLIC_GRANT_FIXTURES = %w[].freeze

  ROOT = File.expand_path("..", __dir__)

  # Every file tracked at the repository root, by name. The root is the
  # first thing a visitor reads, and a scratch file saved there rides
  # `git add -A` into the public tree unnoticed (a saved third-party web
  # page did, 2026-11). A new root file is a deliberate act: add its name
  # here in the same change.
  ROOT_FILES = %w[
    .dockerignore .gitattributes .gitignore .mcp.json .rubocop.yml AGENTS.md CITATION.cff
    CLAUDE.md CONTRIBUTING.md Dockerfile Gemfile Gemfile.lock LICENSE
    README.md Rakefile SECURITY.md glama.json llms-install.md render.yaml
    server.json
  ].freeze

  def test_the_repository_root_carries_only_its_named_files
    at_root = tracked_files.reject { |rel| rel.include?("/") }

    assert_empty at_root - ROOT_FILES,
                 "a file is tracked at the repository root that is not named in ROOT_FILES " \
                 "(a scratch file? move it, or name it there deliberately)"
    assert_empty ROOT_FILES - at_root, "ROOT_FILES names a file that is no longer tracked"
  end

  def test_tracked_files_carry_no_internal_workflow_markers
    offenders = []
    tracked_files.each do |rel|
      next unless scanned?(rel)

      path = File.join(ROOT, rel)
      next unless File.file?(path)

      content = File.read(path, encoding: Encoding::UTF_8)
      next unless content.valid_encoding? # binary fixtures are not prose

      FORBIDDEN.each do |pattern, reason|
        content.scan(pattern).first(1).each do |hit|
          offenders << "#{rel}: #{Array(hit).first.to_s.strip[0, 40].inspect} — #{reason}"
        end
      end
    end

    assert_empty offenders,
                 "internal workflow leaked into the public tree:\n  #{offenders.join("\n  ")}"
  end

  def test_tracked_files_carry_no_personal_grant_information
    offenders = []
    tracked_files.each do |rel|
      next unless scanned?(rel)

      path = File.join(ROOT, rel)
      next unless File.file?(path)

      content = File.read(path, encoding: Encoding::UTF_8)
      next unless content.valid_encoding?

      component_scope = rel.match?(COMPONENT_NAME_SCOPE)
      SHOWCASE_FORBIDDEN.each do |pattern, reason|
        next if component_scope && COMPONENT_NAME_LEGAL.any? { |legal| legal.source == pattern.source }

        content.scan(pattern).first(1).each do |hit|
          offenders << "#{rel}: #{Array(hit).first.to_s.strip[0, 40].inspect} — #{reason}"
        end
      end
    end

    assert_empty offenders,
                 "personal-grant information leaked into the public tree:\n  #{offenders.join("\n  ")}"
  end

  def test_no_redistribution_grant_sources_ship_no_public_fixture_bytes
    registry = Nabu::SourceRegistry.load(File.join(ROOT, "config", "sources"))
    restricted = []
    registry.each_source do |entry|
      next unless entry.grant_required?
      next unless RESTRICTED_GRANT_CLASSES.include?(entry.manifest&.license_class)

      restricted << entry.slug
    end
    assert_includes restricted, "titus-pahlavi", "the guard must see the grant-gated nc sources"

    fixture_slugs = tracked_files.filter_map { |rel| rel[%r{\Atest/fixtures/([^/]+)/}, 1] }.uniq
    shipping = (restricted & fixture_slugs).sort
    assert_equal LEGACY_PUBLIC_GRANT_FIXTURES.sort, shipping,
                 "no-redistribution grant bytes belong in gitignored local/fixtures/<slug>/ " \
                 "(README recipe + skip-when-absent tests), never in the public test/fixtures/"
  end

  # The exemptions stay honest: every allowlisted or grandfathered path
  # must still be tracked (a stale entry would silently exempt a future
  # file of the same name), and the id patterns must bite on the shapes
  # they exist for.
  def test_exemptions_name_tracked_files_and_the_patterns_bite
    tracked = tracked_files
    (ALLOWLIST.keys + GRANDFATHERED).each do |rel|
      assert_includes tracked, rel, "stale hygiene exemption: #{rel} is no longer tracked"
    end
    ["(№R-51-B, 2026-08-29)", "grant №23", "the Q83 drain", "(P104-1, Q77)", "thread T-12",
     "wired in one night", "an overnight window", "merged by evening", "granted this morning"].each do |leak|
      assert FORBIDDEN.any? { |pattern, _| leak.match?(pattern) }, "the guard must catch #{leak.inspect}"
    end
    ["landed the same day", "within hours of the ask", "the Night Office hours",
     "One Thousand and One Nights"].each do |fine|
      refute FORBIDDEN.any? { |pattern, _| fine.match?(pattern) },
             "date-grain language and quoted content must pass: #{fine.inspect}"
    end
    ["fetched under the owner's personal grant", "a personal research\ngrant", "TITUS members-only",
     "the members area", "the credentials seam"].each do |leak|
      assert SHOWCASE_FORBIDDEN.any? { |pattern, _| leak.match?(pattern) }, "the guard must catch #{leak.inspect}"
    end
    assert "lib/nabu/credentials.rb".match?(COMPONENT_NAME_SCOPE), "the component name is legal in lib/"
    refute "config/sources/".match?(COMPONENT_NAME_SCOPE), "…but nowhere outside docs/ and lib/"
    refute scanned?("test/fixtures/perseus/data/tlg0012.xml"), "upstream fixture bytes stay verbatim"
    assert scanned?("test/fixtures/perseus/README.md"), "our fixture provenance notes are prose"
  end

  # -- traces of the machine (Nabu::Ops::MachineTraces) ----------------------
  #
  # No tracked file names the machine it was written on: its home
  # directory, its account name as a path segment, its host name, the
  # committer's private address — read from the RUNNING machine, never
  # listed here (a list would be the leak). Nor anyone's home directory,
  # except a placeholder (MachineTraces::PLACEHOLDER_HOMES) or upstream's
  # own bytes, listed below file by file with the reason. Every tracked
  # file is read, fixtures included: upstream bytes may carry their
  # authors' paths, never ours.
  UPSTREAM_HOME_PATHS = {
    "test/fixtures/giellalt-dicts/dict-olo-rus/src/Num_olorus.xml" =>
      "upstream's schema location: the dictionary author's working path, as GiellaLT ships it",
    "test/fixtures/giellalt-dicts/dict-deu-myv/src/CS_deumyv.xml" =>
      "upstream's schema location: the dictionary author's working path, as GiellaLT ships it",
    "test/fixtures/giellalt-dicts/dict-hun-udm/src/Num_hunudm.xml" =>
      "upstream's schema location: the dictionary author's working path, as GiellaLT ships it",
    "test/fixtures/giellalt-dicts/dict-kpv-koi/src/Num_kpvkoi.xml" =>
      "upstream's schema location: the dictionary author's working path, as GiellaLT ships it",
    "test/fixtures/giellalt-dicts/dict-kpv-udm/src/CS_kpvudm.xml" =>
      "upstream's schema location: the dictionary author's working path, as GiellaLT ships it",
    "test/fixtures/giellalt-dicts/dict-mdf-myv/src/CC_mdfmyv.xml" =>
      "upstream's schema location: the dictionary author's working path, as GiellaLT ships it",
    "test/fixtures/giellalt-dicts/dict-mrj-mhr/src/N_Prop_mrjmhr.xml" =>
      "upstream's schema location: the dictionary author's working path, as GiellaLT ships it",
    "test/fixtures/giellalt-dicts/dict-nob-sms/src/V_Copula_nobsms.xml" =>
      "upstream's schema location: the dictionary author's working path, as GiellaLT ships it",
    "test/fixtures/giellalt-corpus/corpus-fit/converted/news/haparandabladet/tyst_protest_mot_bomber_6.5.pdf.xml" =>
      "upstream's origFileName header: the converter's working path, as GiellaLT ships it",
    "test/fixtures/oracc/html-en/rimanum/P405134.html" => "Oracc's server config path, in every rendered page",
    "test/fixtures/oracc/html-en/rimanum/P405432.html" => "Oracc's server config path, in every rendered page",
    "test/fixtures/oracc/html-en/saao-saa01/P224395.html" => "Oracc's server config path, in every rendered page",
    "test/fixtures/oracc_p14_9/html-en/saao-saa08/P336145.html" => "Oracc's server config path, in every rendered page",
    "test/fixtures/oracc_p14_13/html-en/blms/X000003.html" => "Oracc's server config path, in every rendered page"
  }.freeze

  def test_tracked_files_carry_no_trace_of_this_machine
    machine = Nabu::Ops::MachineTraces.patterns(**Nabu::Ops::MachineTraces.local)
    refute_empty machine, "the guard must know the running machine"
    offenders = []
    tracked_files.each do |rel|
      text = tracked_text(rel) or next
      Nabu::Ops::MachineTraces.offenses(text, machine).each do |line_no, reason|
        offenders << "#{rel}:#{line_no}: #{reason}"
      end
      foreign = Nabu::Ops::MachineTraces.foreign_homes(text)
      unless foreign.empty? || UPSTREAM_HOME_PATHS.key?(rel)
        offenders << "#{rel}: a home directory (#{foreign.join(', ')})"
      end
      if scanned?(rel) && text.match?(Nabu::Ops::MachineTraces::LOCAL_TIMESTAMP)
        offenders << "#{rel}: a timestamp with a local time-zone offset (public text stamps UTC)"
      end
    end

    assert_empty offenders, "the tracked tree names a machine:\n  #{offenders.first(40).join("\n  ")}"
  end

  def test_the_upstream_home_path_exemptions_are_tracked_and_still_needed
    tracked = tracked_files
    UPSTREAM_HOME_PATHS.each_key do |rel|
      assert_includes tracked, rel, "stale exemption: #{rel} is no longer tracked"
      refute_empty Nabu::Ops::MachineTraces.foreign_homes(tracked_text(rel)), "stale exemption: #{rel}"
    end
  end

  def test_the_machine_guard_bites_on_planted_traces
    machine = Nabu::Ops::MachineTraces.patterns(**Nabu::Ops::MachineTraces.local)
    planted = "bundle exec #{File.join(Dir.home, 'Dev', 'nabu', 'bin', 'nabu')} mcp\n"
    refute_empty Nabu::Ops::MachineTraces.offenses(planted, machine), "a planted home path must be caught"
    users = "/Users" # assembled, so this file never carries the specimen
    assert_equal ["someone"], Nabu::Ops::MachineTraces.foreign_homes("#{users}/someone/notes.txt")
    assert "2026-12-24T09:30:00-05:00".match?(Nabu::Ops::MachineTraces::LOCAL_TIMESTAMP)
  end

  # -- db/ tracks only its migration folders ----------------------------------
  #
  # Everything else under db/ is derived (the derivability law) — and two
  # derived caches once rode into the tree keyed by absolute path. The
  # ignore rule keeps a NEW derived file out by default; this pins it.
  MIGRATION_DIRS = Nabu::Ops::GitHooks::MIGRATION_DIRS

  def test_db_tracks_only_the_migration_folders
    under_db = tracked_files.select { |rel| rel.start_with?("db/") }
    assert(under_db.any? { |rel| rel.start_with?("db/migrate/") }, "the guard must see the migrations")
    assert_empty under_db.grep_v(MIGRATION_DIRS), "derived data is tracked under db/"
  end

  def test_gitignore_keeps_new_derived_files_under_db_out
    %w[db/a_new_cache.json db/canonical_identities.json db/git_identities.json db/catalog.sqlite3].each do |rel|
      assert ignored?(rel), "#{rel} must be ignored"
    end
    %w[db/migrate/999_example.rb db/ledger_migrate/999_example.rb db/links_migrate/999_example.rb].each do |rel|
      refute ignored?(rel), "#{rel} must stay trackable"
    end
  end

  private

  def ignored?(rel)
    _out, status = Open3.capture2e("git", "-C", ROOT, "check-ignore", "-q", "--no-index", rel)
    status.success?
  end

  # A tracked file's bytes as scrubbed UTF-8 (binary fixtures included —
  # a path in a SQLite fixture is still a path), or nil when absent.
  def tracked_text(rel)
    path = File.join(ROOT, rel)
    return nil unless File.file?(path)

    File.binread(path).force_encoding(Encoding::UTF_8).scrub("?")
  end

  def scanned?(rel)
    return false if rel == SELF || GRANDFATHERED.include?(rel) || ALLOWLIST.key?(rel)
    return rel.match?(FIXTURE_PROSE) if rel.start_with?("test/fixtures/")

    true
  end

  def tracked_files
    Nabu::Shell.run("git", "-C", ROOT, "ls-files").split("\n")
  rescue Nabu::Shell::Error
    skip "no git checkout — the guard runs where the tree is tracked"
  end
end
