# frozen_string_literal: true

# The probe behind Nabu::Ops::StampDiff (`rake stamps:rebless_by_diff`): a
# STANDALONE script, never required by Nabu, run in a process of its own
# against a tree extracted from git (`git archive`), so the code it loads is
# that tree's and never the running library's.
#
#   ruby stamp_diff_probe.rb TREE < input.json > output.json
#
# Input:  {"sources": {slug => {"canonical_identity": String, "languages": [..] | null}}}
# Output: {"lib_dir": .., "index": <index_core_digest>, "builders": <builders_digest> | null,
#          "sources": {slug => {"parser_digest", "fold_digest", "migration_level",
#                               "config_json", "combined"} | {"error": String}}}
#
# Every value is computed by TREE's own DerivationFingerprint over TREE's own
# lib/, db/migrate/ and config/ (the registry rows, the alignment table, the
# config data files the parsers read); "combined" by TREE's own
# Fingerprint#combined over the canonical identity the caller supplies (the
# canonical bytes are the library's, not the tree's). Reads nothing else,
# writes nothing.
require "json"

tree = File.expand_path(ARGV.fetch(0))
lib = File.join(tree, "lib")
$LOAD_PATH.unshift(lib)
require File.join(lib, "nabu")

fingerprint_class = Nabu::DerivationFingerprint
unless File.realpath(fingerprint_class::LIB_DIR) == File.realpath(File.join(lib, "nabu"))
  abort "stamp_diff_probe: loaded #{fingerprint_class::LIB_DIR}, not #{tree}'s code"
end

registry = Nabu::SourceRegistry.load(File.join(tree, "config", "sources"))
probe_config = Struct.new(:alignments_path).new(File.join(tree, "config", "alignments.yml"))
computer = fingerprint_class.new(config: probe_config)
input = JSON.parse($stdin.read)

# The stamp's migration level: code before the builder-table carve
# stamped the latest migration of all.
stamp_level = if fingerprint_class.respond_to?(:stamp_migration_level)
                fingerprint_class.stamp_migration_level
              else
                fingerprint_class.migration_level
              end

sources = input.fetch("sources").to_h do |slug, facts|
  entry = registry[slug] or next [slug, { "error" => "no registry row at this tree" }]

  fingerprint = fingerprint_class::Fingerprint.new(
    canonical_identity: facts.fetch("canonical_identity"),
    parser_digest: computer.send(:parser_digest, entry),
    fold_digest: fingerprint_class.fold_digest(facts["languages"]),
    migration_level: stamp_level,
    config_json: fingerprint_class.config_json(entry, data: computer.config_data(entry))
  )
  [slug, { "parser_digest" => fingerprint.parser_digest, "fold_digest" => fingerprint.fold_digest,
           "migration_level" => fingerprint.migration_level, "config_json" => fingerprint.config_json,
           "combined" => fingerprint.combined }]
rescue Nabu::Error, NameError, KeyError, SystemCallError => e
  [slug, { "error" => "#{e.class}: #{e.message}" }]
end

builders = fingerprint_class.builders_digest if fingerprint_class.respond_to?(:builders_digest)
$stdout.write(JSON.generate("lib_dir" => fingerprint_class::LIB_DIR, "index" => fingerprint_class.index_core_digest,
                            "builders" => builders, "sources" => sources))
