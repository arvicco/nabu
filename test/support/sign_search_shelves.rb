# frozen_string_literal: true

require "tmpdir"
require "fileutils"

# The held sign data the sign search index files, loaded from the
# repository's own fixtures: the Han shelves into a test catalogue, and
# the Oracc Sign List and Unikemet into a temporary canonical tree.
module SignSearchShelves
  HAN_SHELVES = [
    ["unihan", "Nabu::Adapters::Unihan", "unihan"],
    ["babelstone-ids", "Nabu::Adapters::BabelstoneIds", "babelstone-ids"],
    ["kradfile", "Nabu::Adapters::Kradfile", "kradfile"],
    ["edrdg", "Nabu::Adapters::Edrdg", "edrdg"],
    ["baxter-sagart", "Nabu::Adapters::BaxterSagart", "baxter-sagart"],
    ["wiktionary-sux", "Nabu::Adapters::WiktionarySux", "wiktionary-sux"]
  ].freeze

  def load_sign_shelves(db, only: nil)
    HAN_SHELVES.each do |slug, klass, fixture|
      next if only && !only.include?(slug)

      source = Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: klass, license: "test licence",
                                          license_class: "open")
      Nabu::Store::DictionaryLoader.new(db: db, source: source)
                                   .load_from(Object.const_get(klass).new, workdir: Nabu::TestSupport.fixtures(fixture))
    end
    db
  end

  # A canonical tree holding the fixture sign list (with its CDLI
  # readings) and the fixture Unikemet file.
  def with_sign_canonical
    Dir.mktmpdir do |dir|
      osl = Nabu::TestSupport.fixtures("osl")
      FileUtils.mkdir_p(File.join(dir, "osl", "00lib"))
      FileUtils.cp(File.join(osl, "osl.asl"), File.join(dir, "osl", "00lib", "osl.asl"))
      FileUtils.cp_r(File.join(osl, "00etc"), File.join(dir, "osl"))
      FileUtils.mkdir_p(File.join(dir, "unihan"))
      FileUtils.cp(File.join(Nabu::TestSupport.fixtures("unihan"), "Unihan_Readings.txt"),
                   File.join(dir, "unihan", "Unihan_Readings.txt"))
      FileUtils.mkdir_p(File.join(dir, "unikemet"))
      FileUtils.cp(File.join(Nabu::TestSupport.fixtures("unikemet"), "Unikemet.txt"),
                   File.join(dir, "unikemet", "Unikemet.txt"))
      Nabu::SignList.reset!
      Nabu::CdliSignReadings.reset!
      Nabu::Hieroglyphs.reset!
      yield dir
    end
  end
end
