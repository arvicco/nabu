# frozen_string_literal: true

require "test_helper"
require "nabu/ops/reconstruction/scope"

# The scope of a partial transfer: slugs, desks and path classes, parsed
# against the registry, and the two questions every instrument asks of it.
class ReconstructionScopeTest < Minitest::Test
  Scope = Nabu::Ops::Reconstruction::Scope

  def entry(slug, axes: [])
    Nabu::SourceRegistry::Entry.new(slug: slug, adapter_class_name: "TestAdapter", wired: true,
                                    sync_policy: "manual", axes: axes)
  end

  def registry
    Nabu::SourceRegistry.new([entry("e-rara", axes: ["germanic"]), entry("wellcome"),
                              entry("ud", axes: ["germanic"])])
  end

  def test_slugs_desks_and_path_classes_parse
    scope = Scope.parse("e-rara, crawls,germanic", registry: registry)

    assert_equal %w[e-rara ud], scope.slugs.sort
    assert_equal %w[crawls], scope.classes.to_a
    assert_equal "e-rara,crawls,germanic", scope.to_s
  end

  def test_an_unknown_token_or_an_empty_scope_is_refused
    error = assert_raises(Nabu::ValidationError) { Scope.parse("e-rara,nope", registry: registry) }
    assert_match(/"nope" is not a source, a desk or a path class \(instance, crawls/, error.message)
    assert_raises(Nabu::ValidationError) { Scope.parse(" , ", registry: registry) }
  end

  def test_trees_are_taken_by_class_or_by_their_source
    scope = Scope.parse("e-rara,instance", registry: registry)

    assert scope.tree?(kind: "crawls", source: "e-rara")
    assert scope.tree?(kind: "instance")
    refute scope.tree?(kind: "crawls", source: "wellcome")
    refute scope.tree?(kind: "notes")
  end

  # The vectors are part of the instance: an older record's separate
  # vectors tree (tagged "vectors", or untagged) reads as the instance's,
  # so a scope taking the instance takes it and a source scope never does.
  def test_an_old_records_vectors_tree_is_the_instances
    instance = { kind: "instance", source: nil }
    assert_equal instance, Scope.tree_tag({ "path" => "db/vectors.sqlite3", "kind" => "vectors" })
    assert_equal instance, Scope.tree_tag({ "path" => "db/vectors.sqlite3" })
    assert_raises(Nabu::ValidationError) { Scope.parse("vectors", registry: registry) }
  end

  def test_sources_are_taken_by_slug_or_by_the_class_of_their_carried_paths
    scope = Scope.parse("crawls", registry: registry)

    assert scope.source?("wellcome", ["crawls"])
    refute scope.source?("ud", ["attics"])
    refute scope.source?("ud")
  end
end
