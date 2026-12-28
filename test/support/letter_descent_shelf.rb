# frozen_string_literal: true

require "tmpdir"
require "fileutils"

# The Wiktionary shelves cut for the letter-descent reading — the
# Translingual entries (test/fixtures/wiktionary-mul/descent-lines.jsonl)
# and the Phoenician and Ancient Greek letter entries (the descent-lines
# cut of wiktionary-phn and wiktionary-grc), real records of the held
# extraction: each placed under its shelf's file name in a temporary
# canonical tree and loaded into +db+, and the sign search index built
# from them.
module LetterDescentShelf
  DESCENT_LINES = "descent-lines.jsonl"
  SHELVES = [
    ["wiktionary-mul", "Nabu::Adapters::WiktionaryMul"],
    ["wiktionary-phn", "Nabu::Adapters::WiktionaryPhn"],
    ["wiktionary-grc", "Nabu::Adapters::WiktionaryGrc"]
  ].freeze

  # Yields the canonical folder after loading the shelves into +db+ and
  # building the sign search index; returns the builder's summary.
  def with_letter_descent_library(db, only: nil)
    Dir.mktmpdir do |dir|
      SHELVES.each do |slug, klass|
        next if only && !only.include?(slug)

        adapter = Object.const_get(klass)
        shelf_dir = File.join(dir, slug)
        FileUtils.mkdir_p(shelf_dir)
        FileUtils.cp(File.join(Nabu::TestSupport.fixtures(slug), DESCENT_LINES),
                     File.join(shelf_dir, adapter::FILENAME))
        load_letter_descent_shelf(db, slug, adapter, shelf_dir)
      end
      summary = Nabu::Store::SignSearch.rebuild!(catalog: db, canonical_dir: dir)
      yield dir, summary if block_given?
      summary
    end
  end

  def load_letter_descent_shelf(db, slug, adapter, workdir)
    source = Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: adapter.name,
                                        license: adapter.manifest.license, license_class: "attribution")
    Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(adapter.new, workdir: workdir)
  end
end
