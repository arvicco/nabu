# frozen_string_literal: true

# The silver lemma worker for Classical Syriac: Nabu::SedraLemmaResolver
# behind the lemma-enrich worker protocol (the one script/stanza_lemma_
# worker.py speaks): one ready line, then one JSON request per line
# ({"id", "texts"}) answered with {"id", "results"} — per text a list of
# [surface, lemma, tag] triples. No model, no network: an exact match of
# each token's consonantal form against the held SEDRA release.
#
# Spawned by `nabu lemma-enrich syc` (Nabu::LemmaEnrich.worker_argv):
#   ruby script/sedra_lemma_worker.rb --sedra-dir canonical/sedra [--rule all|first]

require "json"
require_relative "../lib/nabu/sedra_lemma_resolver"

def argument(name, default = nil)
  index = ARGV.index(name)
  index ? ARGV.fetch(index + 1) : default
end

$stdout.sync = true
rule = argument("--rule", Nabu::SedraLemmaResolver::DEFAULT_RULE)
begin
  raise ArgumentError, "unknown --rule #{rule.inspect}" unless Nabu::SedraLemmaResolver::RULES.include?(rule)

  resolver = Nabu::SedraLemmaResolver.load(argument("--sedra-dir").to_s)
rescue Nabu::Error, ArgumentError => e
  puts JSON.generate({ "ready" => false, "error" => e.message })
  exit 1
end

puts JSON.generate({ "ready" => true, "worker" => "sedra", "version" => resolver.release,
                     "lang" => Nabu::SedraLemmaResolver::LANGUAGE,
                     "lemma_model" => "consonantal-exact-#{rule}",
                     "license_class" => Nabu::SedraLemmaResolver::LICENSE_CLASS, "forms" => resolver.form_count })

while (line = $stdin.gets)
  request = JSON.parse(line)
  results = request.fetch("texts").map { |text| resolver.resolve(text, rule: rule) }
  puts JSON.generate({ "id" => request["id"], "results" => results })
end
