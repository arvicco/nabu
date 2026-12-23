# frozen_string_literal: true

require "test_helper"
require "nabu"

# The Quickstart's list of hosts a first Windows install reaches (site/
# quickstart.md, "Hosts a first install reaches") is a reader's tool for a
# network that blocks some of them, so it must be complete and nothing more.
# The sync half is derived here from the code: the URL constants of every
# adapter the first sync runs (the core set, cv-sardinian, and everything
# they require). The install half (the download pages, GitHub's download
# hosts, rubygems.org's index) is not in the code and is named below.
class WindowsHostsTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  FIRST_SOURCE = "cv-sardinian"

  # Hosts the install reaches that no adapter or Gemfile names: the two
  # installers' download pages, GitHub's code-zip and release-file hosts,
  # and the index host Bundler asks rubygems.org's gem list from.
  INSTALL_HOSTS = %w[
    rubyinstaller.org git-scm.com github.com codeload.github.com
    release-assets.githubusercontent.com index.rubygems.org
  ].freeze

  def listed_hosts
    page = File.read(File.join(ROOT, "site/quickstart.md"))
    section = page[/^### Hosts a first install reaches\n(.*?)(?=^#|\*\*Known limits)/m, 1]
    refute_nil section, "the Quickstart's hosts section is missing"
    block = section[/^```text\n(.*?)^```/m, 1]
    refute_nil block, "the hosts section carries a ```text block"
    block.lines.map { |line| line.split.first }.compact
  end

  def first_sync_hosts
    registry = Nabu::SourceRegistry.load(File.join(ROOT, "config/sources"))
    slugs = registry.requires_closure(registry.core_members + [FIRST_SOURCE])
    slugs.flat_map do |slug|
      adapter = registry[slug].adapter_class
      adapter.constants(false).map { |c| adapter.const_get(c) }.grep(String)
             .grep(%r{\Ahttps?://}).map { |url| URI(url).host }
    end
  end

  def gemfile_hosts
    File.read(File.join(ROOT, "Gemfile")).scan(/^source "([^"]+)"/).flatten.map { |url| URI(url).host }
  end

  def test_the_list_names_every_host_and_only_those
    expected = (first_sync_hosts + gemfile_hosts + INSTALL_HOSTS).uniq.sort

    assert_equal expected, listed_hosts.sort
  end

  # The derivation must have teeth: the first sync really reaches the
  # gazetteer and the cv-sardinian text host.
  def test_the_first_sync_hosts_are_derived_from_the_adapters
    hosts = first_sync_hosts

    assert_includes hosts, "atlantides.org"
    assert_includes hosts, "raw.githubusercontent.com"
  end

  def test_each_host_is_listed_once
    assert_equal listed_hosts.uniq, listed_hosts
  end
end
