# frozen_string_literal: true

# The silver lemma worker for Classical Tibetan: Nabu::ActibTokenLayer
# behind the lemma-enrich worker protocol (the one
# script/stanza_lemma_worker.py speaks): one ready line, then one JSON
# request per line ({"id", "texts", "urns"}) answered with {"id",
# "results", "unjoined"} — per passage a list of [form, lemma, tag]
# triples (ACTib's tokens and tags, the lookup lemma), or null for a
# passage the anchor join could not take, counted by reason in
# "unjoined". No model, no network: three held trees are read.
#
# Spawned by `nabu lemma-enrich xct` (Nabu::LemmaEnrich.worker_argv):
#   ruby script/actib_lemma_worker.rb --actib-dir canonical/actib \
#     --anchors-dir canonical/nabu-data/xct/actib-anchors/anchors \
#     --lexicon-dir canonical/classical-tibetan

require "json"
require_relative "../lib/nabu/actib_token_layer"

def argument(name)
  index = ARGV.index(name)
  index ? ARGV.fetch(index + 1) : ""
end

$stdout.sync = true
begin
  layer = Nabu::ActibTokenLayer.load(actib_dir: argument("--actib-dir"),
                                     anchors_dir: argument("--anchors-dir"),
                                     lexicon_dir: argument("--lexicon-dir"))
rescue Nabu::Error => e
  puts JSON.generate({ "ready" => false, "error" => e.message })
  exit 1
end

puts JSON.generate({ "ready" => true, "worker" => "actib", "version" => Nabu::ActibTokenLayer::VERSION,
                     "lang" => Nabu::ActibTokenLayer::LANGUAGE, "lemma_model" => "soas-tags+form-tag-lookup",
                     "license_class" => Nabu::ActibTokenLayer::LICENSE_CLASS, "anchors" => layer.anchor_count })

while (line = $stdin.gets)
  request = JSON.parse(line)
  texts = request.fetch("texts")
  urns = request["urns"]
  unless urns.is_a?(Array) && urns.size == texts.size
    puts JSON.generate({ "id" => request["id"], "error" => "the ACTib worker joins by urn: send one urn per text" })
    next
  end
  unjoined = Hash.new(0)
  results = urns.zip(texts).map do |urn, text|
    resolution = layer.resolve(urn, text)
    unjoined[resolution.failure.to_s] += 1 if resolution.failure
    resolution.tokens
  end
  puts JSON.generate({ "id" => request["id"], "results" => results, "unjoined" => unjoined })
end
