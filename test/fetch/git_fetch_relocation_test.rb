# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"

# Nabu::GitFetch's two declared reshapes of a held clone:
#
# - +subtree+: the canonical working tree is ONE subdirectory of the
#   upstream repository, projected to the root (a repository holding
#   several corpora side by side, each a source of its own);
# - +relocation+: a one-time move of an existing canonical tree from the
#   upstream it was cloned from to a NEW upstream whose history is
#   unrelated — the files the new tree no longer has are atticked, files
#   with identical bytes stay in place untouched, the guard sees the
#   deletions before anything changes, and a second run is a no-op.
#
# No network: every upstream is a local BARE repository built here.
class GitFetchRelocationTest < Minitest::Test
  def setup
    @root = Dir.mktmpdir("nabu-relocate")
    @dir = File.join(@root, "canonical", "proiel")
    @attic = File.join(@dir, ".attic")
    @old = bare_repo("old", { "cic-off.xml" => "<cic-off/>\n", "hdt.xml" => "<hdt v1/>\n",
                              "proiel.xsd" => "<schema/>\n", "README.md" => "old readme\n" })
    @new = bare_repo("new", { "proiel/cic-off.xml" => "<cic-off/>\n", "proiel/hdt.xml" => "<hdt v2/>\n",
                              "proiel/README.md" => "new readme\n", "torot/peter.xml" => "<peter/>\n",
                              "proiel.xsd" => "<schema/>\n" }, tag: "20230428")
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def relocation = Nabu::GitFetch::Relocation.new(from: @old)

  # --- subtree projection -------------------------------------------------

  def test_a_fresh_subtree_clone_holds_the_subtree_at_the_root
    result = sync!(repo_url: @new)

    assert_equal %w[README.md cic-off.xml hdt.xml], tracked_files
    assert_equal "<hdt v2/>\n", File.read(File.join(@dir, "hdt.xml"))
    refute Dir.exist?(File.join(@dir, "torot")), "sibling subtrees are never materialized"
    assert_equal tag_commit(@new), result.sha, "the pin is the upstream commit, not the local projection"
    assert_nil result.relocation
  end

  def test_a_missing_subtree_fails_loudly_and_leaves_nothing
    assert_raises(Nabu::Shell::Error) { sync!(repo_url: @new, subtree: "menotec") }
    refute Dir.exist?(@dir), "a failed acquisition leaves neither a tree nor staging debris"
  end

  def test_a_projected_pull_with_nothing_new_is_a_quiet_no_op
    sync!(repo_url: @new)
    head = git(@dir, "rev-parse", "HEAD")

    result = sync!(repo_url: @new)

    assert_equal head, git(@dir, "rev-parse", "HEAD"), "the same subtree projects to the same commit"
    assert_empty result.atticked
  end

  # --- relocation -----------------------------------------------------------

  def test_relocation_moves_the_held_tree_to_the_new_upstream
    hold_from_old
    identical = File.join(@dir, "cic-off.xml")
    File.utime(Time.at(1_000_000_000), Time.at(1_000_000_000), identical)

    result = sync!(repo_url: @new, relocation: relocation)

    assert_equal %w[README.md cic-off.xml hdt.xml], tracked_files
    assert_equal "<hdt v2/>\n", File.read(File.join(@dir, "hdt.xml")), "changed files take the new bytes"
    assert_equal Time.at(1_000_000_000), File.mtime(identical), "byte-identical files are never rewritten"
    assert_equal ["proiel.xsd"], result.atticked, "what the new tree no longer has goes to the attic"
    assert_equal "<schema/>\n", File.read(File.join(@attic, "proiel.xsd"))
    manifest = JSON.parse(File.read(File.join(@attic, Nabu::GitFetch::ATTIC_MANIFEST)))
    assert_equal tag_commit(@new), manifest.fetch("proiel.xsd"), "vanished at the new upstream's commit"
    assert_equal @new, git(@dir, "config", "--get", "remote.origin.url"), "the clone now follows the new upstream"
    assert_equal tag_commit(@new), result.sha
    event = result.relocation
    assert_equal [@old, @new, "20230428", "proiel", 1], [event.from, event.to, event.ref, event.subtree, event.atticked]
  end

  def test_relocation_is_logged_once_and_a_second_run_is_a_no_op
    hold_from_old
    sync!(repo_url: @new, relocation: relocation)
    head = git(@dir, "rev-parse", "HEAD")

    again = sync!(repo_url: @new, relocation: relocation)

    assert_nil again.relocation, "the clone already follows the new upstream"
    assert_empty again.atticked
    assert_equal head, git(@dir, "rev-parse", "HEAD")
    log = JSON.parse(File.read(File.join(@attic, Nabu::GitFetch::RELOCATION_LOG)))
    assert_equal 1, log.size
    assert_equal [@old, @new, "20230428", "proiel"], log.first.values_at("from", "to", "ref", "subtree")
    assert_equal tag_commit(@new), log.first.fetch("upstream")
  end

  def test_the_guard_sees_the_deletions_before_anything_changes
    hold_from_old
    before = tree_snapshot(@dir)
    seen = nil

    assert_raises(Nabu::SyncAborted) do
      sync!(repo_url: @new, relocation: relocation, guard: lambda { |doomed|
        seen = doomed
        raise Nabu::SyncAborted.new(existing_count: 2, would_withdraw_count: 1, threshold: 0.2)
      })
    end

    assert_equal [File.join(File.expand_path(@dir), "proiel.xsd")], seen
    assert_equal before, tree_snapshot(@dir), "a tripped guard leaves the canonical tree byte-unchanged"
    assert_equal @old, git(@dir, "config", "--get", "remote.origin.url"), "and the relocation still pending"
    assert Nabu::GitFetch.relocation_pending?(dir: @dir, repo_url: @new, relocation: relocation)
  end

  def test_a_clone_of_an_undeclared_upstream_is_refused
    hold_from_old
    stranger = Nabu::GitFetch::Relocation.new(from: File.join(@root, "elsewhere"))

    error = assert_raises(Nabu::FetchError) { sync!(repo_url: @new, relocation: stranger) }

    assert_includes error.message, @old
    assert_equal "<hdt v1/>\n", File.read(File.join(@dir, "hdt.xml"))
  end

  def test_after_the_move_a_later_release_pulls_through_the_ordinary_attic
    hold_from_old
    sync!(repo_url: @new, relocation: relocation)
    publish(@new, { "proiel/hdt.xml" => "<hdt v3/>\n" }, delete: ["proiel/README.md"], tag: "20250101")

    result = sync!(repo_url: @new, relocation: relocation, ref: "20250101")

    assert_nil result.relocation
    assert_equal ["README.md"], result.atticked
    assert_equal "<hdt v3/>\n", File.read(File.join(@dir, "hdt.xml"))
    assert_equal "new readme\n", File.read(File.join(@attic, "README.md"))
  end

  def test_relocation_pending_reads_only_the_origin
    refute Nabu::GitFetch.relocation_pending?(dir: @dir, repo_url: @new, relocation: relocation),
           "no clone yet: a fresh clone is not a relocation"
    hold_from_old
    assert Nabu::GitFetch.relocation_pending?(dir: @dir, repo_url: @new, relocation: relocation)
    refute Nabu::GitFetch.relocation_pending?(dir: @dir, repo_url: @new, relocation: nil)
  end

  private

  def sync!(repo_url:, relocation: nil, guard: nil, ref: "20230428", subtree: "proiel")
    Nabu::GitFetch.sync!(repo_url: repo_url, dir: @dir, attic_dir: @attic, guard: guard, ref: ref,
                         subtree: subtree, relocation: relocation)
  end

  # The held state: a plain clone of the OLD upstream (no subtree).
  def hold_from_old
    Nabu::GitFetch.sync!(repo_url: @old, dir: @dir, attic_dir: @attic)
  end

  # A bare repository named +name+ whose one commit carries +files+.
  def bare_repo(name, files, tag: nil)
    work = File.join(@root, "#{name}-work")
    FileUtils.mkdir_p(work)
    git(work, "init", "-q")
    write_files(work, files)
    git(work, "add", ".")
    commit(work, "seed")
    git(work, "tag", tag) if tag
    bare = File.join(@root, "#{name}.git")
    Nabu::Shell.run("git", "clone", "-q", "--bare", work, bare)
    bare
  end

  # A later upstream release: commit to the working repo behind +bare+,
  # tag it and push branch and tag.
  def publish(bare, files, delete: [], tag: nil)
    work = File.join(@root, "#{File.basename(bare, '.git')}-work")
    write_files(work, files)
    delete.each { |rel| git(work, "rm", "-q", rel) }
    git(work, "add", ".")
    commit(work, "release")
    git(work, "tag", tag) if tag
    git(work, "push", "-q", bare, "HEAD", *(tag ? ["refs/tags/#{tag}"] : []))
  end

  def tag_commit(bare, tag = "20230428") = git(bare, "rev-parse", "#{tag}^{commit}")

  def tracked_files = git(@dir, "ls-files").split("\n").sort

  def write_files(dir, files)
    files.each do |rel, content|
      path = File.join(dir, rel)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, content)
    end
  end

  def commit(dir, message)
    git(dir, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", message)
  end

  def git(dir, *)
    Nabu::Shell.run("git", "-C", dir, *).strip
  end

  def tree_snapshot(dir)
    Dir.glob("**/*", File::FNM_DOTMATCH, base: dir)
       .reject { |rel| rel == ".git" || rel.start_with?(".git/") || rel.end_with?("/.", "/..") }
       .sort
       .map { |rel| [rel, File.file?(File.join(dir, rel)) ? File.binread(File.join(dir, rel)) : :dir] }
  end
end
