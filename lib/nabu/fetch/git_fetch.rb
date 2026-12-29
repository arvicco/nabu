# frozen_string_literal: true

require "fileutils"
require "json"
require "time"
require_relative "git_edit_keeper"

module Nabu
  # Non-destructive git clone/pull — the ONE shared fetch path behind every
  # git-based adapter (P5-2, architecture §3/§8).
  #
  # == Why a plain `git pull` is forbidden here
  #
  # The working tree under canonical/<slug>/ IS the permanent asset, and the
  # derived db is a pure function of it (`nabu rebuild`). A plain pull deletes
  # working-tree files that upstream scrapped, so the next rebuild would
  # silently lose those documents — exactly what the retention contract
  # forbids. The pull is therefore split into two phases:
  #
  #   prepare!     clone (fresh dir) or `git fetch` (objects only — the
  #                working tree is untouched). For pulls, the upstream
  #                deletions are computed from `diff HEAD FETCH_HEAD`.
  #   [guard]      the caller's mass-deletion breaker runs between the
  #                phases: raising here aborts with the canonical tree
  #                byte-unchanged (no merge, no attic writes).
  #   complete!    copy each doomed file into the attic, then
  #                `git merge --ff-only FETCH_HEAD`.
  #
  # Single-repo adapters use the one-shot ::sync!; multi-repo adapters (UD)
  # drive the phases themselves so ALL repos are prepared and guarded before
  # ANY repo merges.
  #
  # == The attic
  #
  # Upstream-deleted files are copied to <attic_dir>/<same relative path>
  # before the merge removes them, so the adapter's own discover sees the
  # same shapes under .attic as under the live tree. First copy wins: an
  # existing attic file is NEVER overwritten (the text as first scrapped is
  # the retained asset; later upstream churn cannot degrade it). Each attic
  # dir carries a `.attic.json` manifest mapping relative path → the upstream
  # sha (FETCH_HEAD) the file vanished at — first record wins too — which is
  # how the loader's "retired" provenance gets its sha even on a rebuild
  # years later (the manifest lives inside canonical/, so db = f(canonical)
  # holds sha and all).
  #
  # Renames are NOT scrapping: the diff runs with --find-renames (explicit,
  # so user git config cannot flip it), and a rename reports as R, never D —
  # the content survives at its new path, nothing is atticked. Adapters whose
  # urns are content-derived rediscover the same document; adapters whose
  # urns are path-derived withdraw the old urn (text kept in the catalog, as
  # ever) while the content lives on under the new urn.
  #
  # When the attic sits inside the repo's working tree (the single-repo
  # layout), it is written to .git/info/exclude so `git status` stays clean
  # and pulls never see it as noise. Upstream corpora do not track ".attic"
  # paths; if one ever did, git itself would refuse the merge loudly
  # ("untracked working tree files would be overwritten") rather than
  # silently corrupt either side — an acceptable failure mode for a
  # theoretical collision.
  #
  # == Attic-and-reset on a diverged upstream (owner ruling 2026-11-12)
  #
  # An upstream history REWRITE (force-push, re-rooted branch, rollback)
  # leaves FETCH_HEAD unreachable from HEAD, so the ff-only merge can never
  # succeed. By default that stays a hard stop (the merge's Shell::Error):
  # an ordinary source never leaves its line unasked. A caller that opts in
  # (+reset_on_divergence+; the kanripo wave, where ~17% of the text repos
  # diverged — almost all rewrite-only with an identical tree) gets the
  # ruled policy instead, decided in prepare! by
  # `merge-base --is-ancestor HEAD FETCH_HEAD`:
  #
  #   zero delta   HEAD^{tree} == FETCH_HEAD^{tree} (one rev-parse of two
  #                tree ids — no diff, no status, no file read): nothing
  #                to attic, nothing for the guard; complete! moves the
  #                branch with `reset --soft` (index and working tree are
  #                already that tree), so the dominant kanripo case costs
  #                three cheap ref-level git calls beyond the fetch
  #                (ancestry, rev-parse, reset --soft), writes only the
  #                event log line and touches no tracked file.
  #   with delta   the tracked tree must be clean (`status --porcelain
  #                --untracked-files=no`; a local edit is refused with
  #                FetchError, never clobbered). The guard sees the same
  #                find-renames deletion list an ff would — the breaker
  #                stays in front of the reset, and a trip leaves tree,
  #                HEAD and attic untouched. complete! then attics every
  #                file the reset deletes OR changes in place (M/T —
  #                the abandoned history is no longer there to recover
  #                old bytes from), same relative path, first copy wins,
  #                `.attic.json` vanished-at sha = FETCH_HEAD exactly as on
  #                the ff path, and only THEN `reset --hard FETCH_HEAD`.
  #                Renames stay non-scrapping, as on the ff path.
  #
  # Either way the event is appended to <attic_dir>/.attic-resets.json
  # (UTC time, abandoned head, new head, zero_delta, atticked count — the
  # abandoned sha lives only here once git gc's the old line) and reported
  # as Result#reset. A modified file's attic copy shares its live path, so
  # live-wins rediscovery supersedes it until upstream ever deletes the path
  # — at which point first-copy-wins keeps the pre-reset bytes, the same
  # ruled semantics as a delete → reappear → delete cycle.
  #
  # == Subtree projection and the declared relocation
  #
  # Two declared reshapes, for an upstream that is not one corpus per
  # repository:
  #
  #   subtree      the canonical working tree is ONE directory of the
  #                upstream repository, held at the root (a release
  #                repository carrying several treebanks side by side,
  #                each the asset of a different source). After the
  #                fetch, FETCH_HEAD:<subtree> is committed locally on top
  #                of HEAD (`commit-tree -p HEAD`, author/committer and
  #                dates fixed from the upstream commit, so the same
  #                subtree always projects to the same commit); the
  #                deletion diff, the guard, the attic and the ff-only
  #                merge then run against that projection exactly as they
  #                run against FETCH_HEAD on an ordinary pull. A subtree
  #                identical to HEAD's tree commits nothing. Fresh clones
  #                project the same way (clone, project, reset into the
  #                staging dir before the atomic rename). The pin a
  #                projected sync reports is the UPSTREAM commit, never the
  #                local projection, so the remote probe compares like
  #                with like.
  #   relocation   a ONE-TIME move of an existing canonical tree from the
  #                upstream it was cloned from (+Relocation#from+) to the
  #                declared repo_url, whose history is unrelated. The
  #                clone's origin decides: origin == repo_url → already
  #                moved, an ordinary (projected) pull; origin == from →
  #                the move is pending: the new upstream is fetched by URL
  #                (objects only, origin untouched), projected on top of
  #                the held HEAD, and the projection's deletion list goes
  #                to the guard like any pull's — files the new tree no
  #                longer has are atticked, byte-identical files are never
  #                rewritten (the merge touches only changed paths), and
  #                only after the merge is origin re-pointed and the event
  #                appended to <attic_dir>/.attic-relocations.json. Any
  #                other origin is refused (FetchError) — never a guess.
  #                A tripped guard leaves the tree byte-unchanged and the
  #                move still pending. Relocated trees always pull through
  #                the projection (the new history never descends from the
  #                held one). The breaker policy for a pending move lives
  #                with the caller (Adapter#guard_mass_deletion!: the
  #                declared allowance replaces the fraction, and the move
  #                is announced, never silent).
  #
  # All git invocations go through Nabu::Shell (argv semantics, Shell::Error
  # on nonzero exit); adapters wrap that in Nabu::FetchError as before.
  class GitFetch
    ATTIC_MANIFEST = ".attic.json"
    # The append-only reset event log beside the manifest (class note).
    RESET_LOG = ".attic-resets.json"
    # The append-only relocation event log beside it (class note).
    RELOCATION_LOG = ".attic-relocations.json"

    # What one completed sync did: the pin (the new HEAD — or, for a
    # projected sync, the upstream commit it was projected from), the
    # relative paths newly copied into the attic this time (empty on fresh
    # clones, up-to-date pulls, zero-delta resets, and re-deletions of
    # already-atticked paths), the Reset event when the sync took the
    # divergence path and the RelocationEvent when it performed a declared
    # relocation (nil otherwise).
    #
    # +kept_edits+: the relative paths of edited files whose OLD version the
    # sync kept in the attic because the edit dropped a document (the
    # EditKeeper, git_edit_keeper.rb).
    Result = Data.define(:sha, :atticked, :reset, :relocation, :kept_edits) do
      def initialize(sha:, atticked:, reset: nil, relocation: nil, kept_edits: [])
        super
      end
    end

    # One attic-and-reset: the abandoned head, the upstream head reset to,
    # how many files were newly atticked, and whether the trees were
    # identical (the fast path).
    Reset = Data.define(:from, :to, :atticked, :zero_delta)

    # A declared one-time move (class note): +from+ is the upstream URL the
    # held clone was made from; +accept_doomed+ the number of ingestible
    # documents the move is declared to remove — the caller's breaker
    # allowance while the move is pending (default none).
    Relocation = Data.define(:from, :accept_doomed) do
      def initialize(from:, accept_doomed: 0)
        super
      end
    end

    # One performed relocation: the old and new upstream, the pinned ref
    # and subtree, the abandoned and new local heads, the upstream commit
    # and how many files were newly atticked.
    RelocationEvent = Data.define(:from, :to, :ref, :subtree, :abandoned, :head, :upstream, :atticked)

    # The fixed identity of a local projection commit (class note): no
    # user or box config may leak into it, so it is reproducible.
    PROJECTION_IDENTITY = { "GIT_AUTHOR_NAME" => "nabu", "GIT_AUTHOR_EMAIL" => "nabu@localhost",
                            "GIT_COMMITTER_NAME" => "nabu", "GIT_COMMITTER_EMAIL" => "nabu@localhost" }.freeze
    private_constant :PROJECTION_IDENTITY

    # Whether +dir+ is a clone whose declared +relocation+ is still to be
    # performed: its origin is the relocation's +from+, not +repo_url+.
    # False with no clone (a fresh clone is no move) or no declaration.
    # Read-only (one `git config` read) — callers decide breaker policy
    # with it before the tree changes.
    def self.relocation_pending?(dir:, repo_url:, relocation:)
      return false unless relocation && Dir.exist?(File.join(dir, ".git"))

      origin = origin_url(dir)
      !same_url?(origin, repo_url) && same_url?(origin, relocation.from)
    end

    # The clone's origin URL ("" when it has none).
    def self.origin_url(dir)
      Shell.run("git", "-C", dir, "config", "--get", "remote.origin.url").strip
    rescue Shell::Error
      ""
    end

    # Two spellings of one repository (a trailing slash or .git aside).
    def self.same_url?(left, right)
      normalize = ->(url) { url.to_s.strip.delete_suffix("/").delete_suffix(".git") }
      normalize.call(left) == normalize.call(right)
    end

    # One-shot clone-or-pull for a single repo. +guard+, when given, is
    # called with the absolute working-tree paths upstream deleted — BEFORE
    # any tree mutation — and may raise (Nabu::SyncAborted) to abort.
    #
    # +ref+ (P17-1) PINS the sync to a tag (or branch) instead of the
    # clone's default branch: fresh clones use `--branch <ref>`, pulls fetch
    # exactly that ref into FETCH_HEAD — so a "versioned" upstream (Coptic
    # Scriptorium's semiannual releases) never tracks its moving master, and
    # an owner re-pin to a later release tag fast-forwards through the same
    # attic/breaker contract as any pull.
    #
    # +sparse+ (P26-0) scopes the checkout to the given path prefixes: the
    # fresh clone runs --filter=blob:none --no-checkout, declares the
    # sparse-checkout cone, then materializes it — so only the cone's blobs
    # transfer (DCS: dcs/data/conllu, 844 MB of a ~1.7 GB research repo).
    # Pulls scope the deletion diff to the cone too — files outside it were
    # never this source's retained assets, so they are neither guarded nor
    # atticked. Local-path clones ignore --filter with a warning (git's
    # local-transport rule) — harmless: the sparse cone still governs the
    # working tree, which is the contract under test.
    #
    # +reset_on_divergence+ (owner ruling 2026-11-12) opts into
    # attic-and-reset when upstream is not fast-forwardable (class note);
    # off, a diverged upstream stays the merge's hard stop.
    #
    # +subtree+ and +relocation+ are the declared reshapes (class note).
    def self.sync!(repo_url:, dir:, attic_dir:, progress: nil, guard: nil, ref: nil, sparse: nil,
                   reset_on_divergence: false, subtree: nil, relocation: nil, edit_keeper: nil)
      pull = new(repo_url: repo_url, dir: dir, attic_dir: attic_dir, progress: progress, ref: ref,
                 sparse: sparse, reset_on_divergence: reset_on_divergence, subtree: subtree,
                 relocation: relocation, edit_keeper: edit_keeper)
      pull.prepare!
      guard&.call(pull.doomed_paths)
      pull.complete!
      Result.new(sha: pull.pin_sha, atticked: pull.atticked, reset: pull.reset, relocation: pull.relocation,
                 kept_edits: pull.kept_edits)
    end

    # +edit_keeper+ (an EditKeeper, or nil) keeps the old version of an
    # edited file whose edit drops a document (git_edit_keeper.rb).
    def initialize(repo_url:, dir:, attic_dir:, progress: nil, ref: nil, sparse: nil,
                   reset_on_divergence: false, subtree: nil, relocation: nil, edit_keeper: nil)
      raise ArgumentError, "a subtree projection and a sparse cone do not combine" if subtree && sparse

      @repo_url = repo_url
      @dir = dir
      @attic_dir = attic_dir
      @progress = progress
      @ref = ref
      @sparse = sparse&.then { |paths| Array(paths) }
      @reset_on_divergence = reset_on_divergence
      @subtree = subtree
      @relocation_declared = relocation
      @doomed_relpaths = []
      @changed_relpaths = []
      @atticked = []
      @edit_keeper = edit_keeper
      @kept_edits = []
      @cloned = false
      @diverged_from = nil
      @reset = nil
      @relocating = false
      @relocation = nil
      @target = nil
      @upstream_sha = nil
    end

    # Relative paths copied into the attic by complete! (first copies only).
    attr_reader :atticked

    # Relative paths of edited files whose old version complete! kept in
    # the attic (EditKeeper; first copies only).
    attr_reader :kept_edits

    # The Reset event complete! performed (nil unless the sync diverged).
    attr_reader :reset

    # The RelocationEvent complete! performed (nil unless a declared
    # relocation was pending and is now done).
    attr_reader :relocation

    # The pin to report: the upstream commit for a projected sync (class
    # note), else the new HEAD.
    def pin_sha
      projected? ? @upstream_sha : head_sha
    end

    # Phase 1 — objects only, working tree untouched. A fresh dir is cloned
    # ATOMICALLY (P44-i1, owner ruling "sync should be atomic": clone +
    # materialize into a sibling .partial staging dir, then one rename —
    # an interrupt leaves only staging debris, swept + announced on the
    # next run, never a half-canonical tree that a resume could mistake
    # for a finished clone; --depth 1 stays the house budget); an existing
    # repo is `git fetch`ed and the upstream deletions recorded for the
    # guard/attic.
    def prepare!
      sweep_stale_staging!
      if Dir.exist?(File.join(@dir, ".git"))
        @relocating = relocation_pending!
        git_fetch
        if projected?
          plan_projection!
        elsif @reset_on_divergence && diverged?
          plan_reset!
        else
          @doomed_relpaths = deleted_relpaths
        end
      else
        atomic_clone!
        @cloned = true
      end
      exclude_attic!
    end

    # Absolute working-tree paths the pending merge would delete. Empty for
    # fresh clones. The caller's breaker predicts from these.
    def doomed_paths
      @doomed_relpaths.map { |rel| File.expand_path(File.join(@dir, rel)) }
    end

    # Phase 2 — attic the doomed files, then ff-merge FETCH_HEAD (or, on a
    # planned divergence, attic-and-reset — class note). A no-op after a
    # fresh clone (already at the remote head).
    def complete!
      return if @cloned

      if projected?
        complete_projection!
      elsif @diverged_from
        complete_reset!
      else
        attic_doomed!
        keep_vanished_edits!("FETCH_HEAD")
        Shell.run("git", "-C", @dir, "merge", "--ff-only", "--quiet", "FETCH_HEAD")
      end
      widen_sparse_cone!
    end

    def head_sha
      Shell.run("git", "-C", @dir, "rev-parse", "HEAD").strip
    end

    private

    # The staging sibling for atomic fresh clones (P44-i1).
    def staging_dir
      "#{@dir}.partial"
    end

    # Debris from an interrupted earlier clone: announced, removed. Safe by
    # construction — the staging dir is ours alone and never canonical.
    def sweep_stale_staging!
      return unless Dir.exist?(staging_dir)

      @progress&.call("removing interrupted clone staging #{staging_dir}…\n")
      FileUtils.remove_entry_secure(staging_dir)
    end

    # Clone + materialize into staging, verify, then ONE rename into place.
    # ANY failure (including the verify) sweeps staging — a failed
    # acquisition leaves neither a canonical tree nor debris.
    def atomic_clone!
      real_dir = @dir
      staging = staging_dir
      @dir = staging
      begin
        git_clone
        project_fresh_clone! if projected?
        verify_materialized!
      rescue StandardError
        FileUtils.rm_rf(staging)
        raise
      ensure
        @dir = real_dir
      end
      File.rename(staging, real_dir)
    end

    # A sparse cone that materialized NOTHING is a failed acquisition, never
    # a silent success (the P44-i1 zero-discovery lie): loud, with the cone
    # named. Non-sparse clones always carry their tree.
    def verify_materialized!
      return unless @sparse

      # Cone entries may be plain paths OR sparse-checkout glob patterns
      # (cards/*/files/*.zip) — a pattern materialized iff it globs to
      # anything, a path iff itself or anything beneath it exists.
      materialized = @sparse.any? do |entry|
        Dir.glob(File.join(@dir, entry)).any? || Dir.glob(File.join(@dir, entry, "**", "*")).any?
      end
      return if materialized

      raise Nabu::FetchError, "sparse clone materialized nothing for cone #{@sparse.join(', ')} in #{@dir}"
    end

    # Canonical means canonical: git on a box with core.autocrlf=true (Git
    # for Windows' default install, the Windows CI runners) rewrites LF to
    # CRLF on checkout, so the "canonical" tree would no longer be
    # upstream's bytes. --config sets the key in the new clone's own config
    # before the first checkout, so every later merge/reset keeps it too.
    # Upstream's own .gitattributes still govern (their declared intent).
    BYTE_EXACT = ["--config", "core.autocrlf=false"].freeze
    private_constant :BYTE_EXACT

    def git_clone
      pin = @ref ? ["--branch", @ref] : []
      return sparse_clone(pin) if @sparse

      unless @progress
        Shell.run("git", "clone", *BYTE_EXACT, "--depth", "1", *pin, @repo_url, @dir)
        return
      end
      @progress.call("Cloning #{@repo_url}…\n")
      Shell.stream("git", "clone", "--progress", *BYTE_EXACT, "--depth", "1", *pin, @repo_url, @dir) do |line|
        @progress.call(line)
      end
    end

    # The sparse recipe (class note): blobless no-checkout clone, declare the
    # cone, materialize it — only the cone's blobs ever transfer.
    def sparse_clone(pin)
      args = ["clone", *BYTE_EXACT, "--depth", "1", "--filter=blob:none", "--no-checkout", *pin, @repo_url, @dir]
      if @progress
        @progress.call("Cloning #{@repo_url} (sparse: #{@sparse.join(', ')})…\n")
        Shell.stream("git", *args.insert(1, "--progress")) { |line| @progress.call(line) }
      else
        Shell.run("git", *args)
      end
      Shell.run("git", "-C", @dir, "sparse-checkout", "set", "--no-cone", *@sparse)
      # The cone materialization fetches every blob it needs on demand —
      # on a corpus-sized cone this is the LONG step (minutes), and it used
      # to run in captured silence that read as a hang (P44-i1). Announce.
      @progress&.call("materializing #{@sparse.join(', ')} (first clone fetches the cone's blobs — " \
                      "this can take minutes)…\n")
      Shell.run("git", "-C", @dir, "checkout", "--quiet")
    end

    # Fetch exactly the pinned ref — or, unpinned, the branch the clone
    # tracks — so FETCH_HEAD is a single unambiguous ref for both the diff
    # and the merge. Submodules are NEVER recursed (--recurse-submodules=no
    # overrides git's on-demand default and any box config): adapters treat
    # a gitlink as an empty dir, and an upstream submodule whose gitlink
    # commit was never pushed failed a whole sync (tamilex, 2026-10-29,
    # "Could not access submodule 'lib'"). Clones need no flag — `git clone`
    # recurses only when asked.
    #
    # A projected sync (class note) fetches shallow — the upstream's own
    # history is never needed, only the commit to project — and, unpinned,
    # the remote's HEAD (a local projection's branch name says nothing
    # about upstream's). A pending relocation fetches the new upstream BY
    # URL, so origin keeps naming the old one until the move completes.
    def git_fetch
      remote = @relocating ? @repo_url : "origin"
      target = @ref || (projected? ? "HEAD" : Shell.run("git", "-C", @dir, "rev-parse", "--abbrev-ref", "HEAD").strip)
      shallow = projected? ? ["--depth", "1"] : []
      unless @progress
        Shell.run("git", "-C", @dir, "fetch", "--quiet", *shallow, NO_SUBMODULES, remote, target)
        return
      end
      @progress.call("Pulling #{@repo_url}…\n")
      Shell.stream("git", "-C", @dir, "fetch", "--progress", *shallow, NO_SUBMODULES, remote, target) do |line|
        @progress.call(line)
      end
    end

    NO_SUBMODULES = "--recurse-submodules=no"
    private_constant :NO_SUBMODULES

    # Files the merge would delete: status D between HEAD and FETCH_HEAD.
    # --find-renames is explicit so a rename always reports as R (not D+A)
    # regardless of the user's diff.renames setting; -z gives raw NUL-split
    # paths (git would otherwise quote non-ASCII names, and corpora have them).
    # A sparse repo scopes the diff to its cone (class note): deletions
    # outside it are not this source's assets.
    def deleted_relpaths(target = "FETCH_HEAD")
      Shell.run("git", "-C", @dir, "diff", "--name-only", "--diff-filter=D",
                "--find-renames", "-z", "HEAD", target, *cone_pathspec).split("\0")
    end

    # The cone as a diff pathspec. Sparse-checkout patterns admit a
    # root-anchoring "/" ("/lexicon.xml" = the file at the repo root); a
    # diff PATHSPEC does not — a leading slash is fatal there. Same cone,
    # two grammars: translate at this boundary (the ONCOJ owner repro,
    # 2026-07-20).
    def cone_pathspec
      @sparse ? ["--", *@sparse.map { |path| path.delete_prefix("/") }] : []
    end

    # A source may GROW its sparse cone across releases (P34-4: tls added
    # notes/doc + notes/swl for the attestation crosswalk), and clone-time
    # `sparse-checkout set` never re-runs on the pull path — so an existing
    # checkout reconciles here, AFTER the merge (the new paths materialize
    # at the merged head). The re-declared cone is the UNION of the current
    # patterns and the declared ones: widening only, never narrowing — an
    # owner-widened checkout keeps its extra paths, and a FULL checkout
    # (sparse-checkout list exits 128) is never sparsified, because hiding
    # materialized canonical files is the destructive-fetch sin (class
    # note). Same no-cone pattern grammar as sparse_clone, so list output
    # and declared paths compare directly.
    def widen_sparse_cone!
      return unless @sparse
      return unless (current = sparse_cone_patterns)

      union = current | @sparse
      return if union == current

      Shell.run("git", "-C", @dir, "sparse-checkout", "set", "--no-cone", *union)
    end

    # The checkout's current sparse patterns, nil for a full (non-sparse)
    # checkout — `sparse-checkout list` exits 128 there.
    def sparse_cone_patterns
      Shell.run("git", "-C", @dir, "sparse-checkout", "list").split("\n").map(&:strip).reject(&:empty?)
    rescue Shell::Error
      nil
    end

    # -- subtree projection and relocation (class note) -----------------------

    # A subtree or a relocation makes every sync of this source projected.
    def projected?
      !@subtree.nil? || !@relocation_declared.nil?
    end

    # The clone's origin against the declaration: true when the move is
    # pending, false when there is none to make (no declaration, or origin
    # already the declared upstream); any other origin is refused.
    def relocation_pending!
      return false unless @relocation_declared

      origin = self.class.origin_url(@dir)
      return false if self.class.same_url?(origin, @repo_url)
      return true if self.class.same_url?(origin, @relocation_declared.from)

      raise Nabu::FetchError, "#{@dir}: origin is #{origin.inspect}, neither the declared upstream " \
                              "#{@repo_url} nor the declared relocation source #{@relocation_declared.from}; " \
                              "refusing to move it"
    end

    # Decide the projection BEFORE the guard: the upstream commit, the tree
    # to hold, and — unless that tree is already HEAD's — the local commit
    # and the deletion list the guard and the attic see.
    def plan_projection!
      @upstream_sha = rev_parse("FETCH_HEAD^{commit}")
      @abandoned_head = rev_parse("HEAD")
      tree = projected_tree("FETCH_HEAD")
      return if tree == rev_parse("HEAD^{tree}")

      @target = commit_projection(tree, parent: @abandoned_head)
      @doomed_relpaths = deleted_relpaths(@target)
    end

    def complete_projection!
      if @target
        attic_doomed!
        keep_vanished_edits!(@target)
        Shell.run("git", "-C", @dir, "merge", "--ff-only", "--quiet", @target)
      end
      finish_relocation! if @relocating
    end

    # A fresh clone (in staging) holds the whole upstream tree: project it
    # and reset the clone onto the projection.
    def project_fresh_clone!
      @upstream_sha = rev_parse("HEAD^{commit}")
      target = commit_projection(projected_tree("HEAD"), parent: @upstream_sha)
      Shell.run("git", "-C", @dir, "reset", "--hard", "--quiet", target)
    end

    # The tree a projected sync holds: <rev>:<subtree>, or the whole tree of
    # a relocated source without one. A missing subtree raises (Shell::Error).
    def projected_tree(rev)
      return rev_parse("#{rev}^{tree}") unless @subtree

      object = rev_parse("#{rev}:#{@subtree}")
      return object if Shell.run("git", "-C", @dir, "cat-file", "-t", object).strip == "tree"

      raise Shell::Error.new("#{rev}:#{@subtree} is not a directory in #{@dir}", status: 1, stderr: "")
    end

    # Commit +tree+ on top of +parent+ with the fixed identity and the
    # upstream commit's own date, so a re-projection reproduces the sha.
    def commit_projection(tree, parent:)
      seconds = Shell.run("git", "-C", @dir, "show", "-s", "--format=%ct", @upstream_sha).strip
      date = "#{seconds} +0000"
      env = PROJECTION_IDENTITY.merge("GIT_AUTHOR_DATE" => date, "GIT_COMMITTER_DATE" => date)
      message = "Project #{@subtree || 'the tree'} of upstream #{@upstream_sha}"
      argv = ["git", "-C", @dir, "commit-tree", "--no-gpg-sign", tree, "-p", parent, "-m", message]
      capture = Shell.capture(*argv, env: env)
      sha = capture.output.lines.last.to_s.strip
      return sha if capture.success? && sha.match?(/\A\h{40,64}\z/)

      raise Shell::Error.new("#{argv.join(' ')} failed: #{capture.output}",
                             status: capture.status, stderr: capture.output)
    end

    # The move is done: origin names the new upstream, and the event is
    # logged (UTC time, both URLs, ref, subtree, heads, upstream commit,
    # atticked count — the abandoned head survives only here once git gc's
    # the old line).
    def finish_relocation!
      Shell.run("git", "-C", @dir, "remote", "set-url", "origin", @repo_url)
      @relocation = RelocationEvent.new(from: @relocation_declared.from, to: @repo_url, ref: @ref,
                                        subtree: @subtree, abandoned: @abandoned_head, head: head_sha,
                                        upstream: @upstream_sha, atticked: @atticked.size)
      record_relocation!
      @progress&.call("relocated #{@relocation.from} -> #{@repo_url}#{" (#{@subtree}/ at #{@ref})" if @subtree}, " \
                      "atticked #{@atticked.size} file(s)\n")
    end

    def record_relocation!
      path = File.join(@attic_dir, RELOCATION_LOG)
      log = File.exist?(path) ? JSON.parse(File.read(path)) : []
      event = @relocation
      log << { "at" => Time.now.utc.iso8601, "from" => event.from, "to" => event.to, "ref" => event.ref,
               "subtree" => event.subtree, "abandoned" => event.abandoned, "head" => event.head,
               "upstream" => event.upstream, "atticked" => event.atticked }
      FileUtils.mkdir_p(@attic_dir)
      File.write(path, JSON.pretty_generate(log))
    end

    def rev_parse(rev)
      Shell.run("git", "-C", @dir, "rev-parse", "--verify", "--quiet", rev).strip.tap do |sha|
        raise Shell::Error.new("git rev-parse: #{rev} names nothing in #{@dir}", status: 1, stderr: "") if sha.empty?
      end
    end

    # -- attic-and-reset (class note) -----------------------------------------

    # HEAD is not an ancestor of FETCH_HEAD: `merge-base --is-ancestor`
    # exits 1 for "no"; any other failure is git's own and propagates.
    def diverged?
      Shell.run("git", "-C", @dir, "merge-base", "--is-ancestor", "HEAD", "FETCH_HEAD")
      false
    rescue Shell::Error => e
      raise unless e.status == 1

      true
    end

    # Decide the reset BEFORE the guard. Identical trees (two tree ids, one
    # call) need no file work at all; otherwise the clean-tree check, the
    # guard's deletion list and the in-place changes the attic must keep.
    def plan_reset!
      head, fetched, head_tree, fetched_tree =
        Shell.run("git", "-C", @dir, "rev-parse", "HEAD", "FETCH_HEAD", "HEAD^{tree}", "FETCH_HEAD^{tree}").split
      @diverged_from = head
      @reset_to = fetched
      @zero_delta = head_tree == fetched_tree
      return if @zero_delta

      refuse_local_modifications!
      @doomed_relpaths = deleted_relpaths
      @changed_relpaths = changed_relpaths
    end

    # A reset --hard would silently discard local edits to tracked files;
    # canonical trees carry none, so any is an anomaly to stop on.
    def refuse_local_modifications!
      dirty = Shell.run("git", "-C", @dir, "status", "--porcelain", "--untracked-files=no")
      return if dirty.strip.empty?

      raise Nabu::FetchError, "#{@dir}: upstream history was rewritten but the tracked tree has local " \
                              "modifications; refusing to reset over them:\n#{dirty}"
    end

    # Files present at HEAD whose bytes (or type) change in place at
    # FETCH_HEAD — scoped to the sparse cone like the deletion diff.
    def changed_relpaths
      Shell.run("git", "-C", @dir, "diff", "--name-only", "--diff-filter=MT", "--no-renames", "-z",
                "HEAD", "FETCH_HEAD", *cone_pathspec).split("\0")
    end

    def complete_reset!
      if @zero_delta
        Shell.run("git", "-C", @dir, "reset", "--soft", "--quiet", "FETCH_HEAD")
      else
        attic_doomed!((@doomed_relpaths | @changed_relpaths).sort)
        Shell.run("git", "-C", @dir, "reset", "--hard", "--quiet", "FETCH_HEAD")
      end
      @reset = Reset.new(from: @diverged_from, to: @reset_to, atticked: @atticked.size, zero_delta: @zero_delta)
      record_reset!
      @progress&.call("upstream history rewritten: reset #{@diverged_from[0, 12]}..#{@reset_to[0, 12]}" \
                      "#{@zero_delta ? ' (identical tree)' : ", atticked #{@atticked.size} file(s)"}\n")
    end

    # Append the event to the attic's reset log (first write creates it).
    def record_reset!
      path = File.join(@attic_dir, RESET_LOG)
      log = File.exist?(path) ? JSON.parse(File.read(path)) : []
      log << { "at" => Time.now.utc.iso8601, "from" => @reset.from, "to" => @reset.to,
               "zero_delta" => @reset.zero_delta, "atticked" => @reset.atticked }
      FileUtils.mkdir_p(@attic_dir)
      File.write(path, JSON.pretty_generate(log))
    end

    # Copy each doomed file into the attic — first copy wins — and record the
    # upstream sha it vanished at in the attic manifest.
    def attic_doomed!(relpaths = @doomed_relpaths)
      relpaths.each do |rel|
        source = File.join(@dir, rel)
        destination = File.join(@attic_dir, rel)
        next unless File.file?(source)
        next if File.exist?(destination) # first copy wins: never overwrite

        FileUtils.mkdir_p(File.dirname(destination))
        FileUtils.cp(source, destination)
        @atticked << rel
      end
      record_manifest! unless @atticked.empty?
    end

    # The EditKeeper's rule over HEAD..+target+, before the merge (the
    # reset path needs none: it attics every file it changes in place).
    def keep_vanished_edits!(target)
      return unless @edit_keeper

      pairs = @edit_keeper.vanished(dir: @dir, from: "HEAD", to: target, pathspec: cone_pathspec)
      return if pairs.empty?

      @kept_edits = self.class.keep_in_attic(@attic_dir, pairs, rev_parse("FETCH_HEAD"))
      @progress&.call("kept #{@kept_edits.size} edited file(s) whose document vanished\n") unless @kept_edits.empty?
    end

    def record_manifest!
      path = File.join(@attic_dir, ATTIC_MANIFEST)
      manifest = File.exist?(path) ? JSON.parse(File.read(path)) : {}
      vanished_at = Shell.run("git", "-C", @dir, "rev-parse", "FETCH_HEAD").strip
      @atticked.each { |rel| manifest[rel] ||= vanished_at } # first record wins
      File.write(path, JSON.pretty_generate(manifest))
    end

    # Keep the attic out of git's sight when it lives inside this repo's
    # working tree (.git/info/exclude is local-only, never pushed). Idempotent.
    def exclude_attic!
      dir = File.expand_path(@dir)
      attic = File.expand_path(@attic_dir)
      return unless attic.start_with?("#{dir}#{File::SEPARATOR}")

      pattern = "/#{attic.delete_prefix("#{dir}#{File::SEPARATOR}")}/"
      exclude = File.join(dir, ".git", "info", "exclude")
      return if File.exist?(exclude) && File.readlines(exclude, chomp: true).include?(pattern)

      FileUtils.mkdir_p(File.dirname(exclude))
      File.open(exclude, "a") { |io| io.puts(pattern) }
    end
  end
end
