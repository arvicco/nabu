# frozen_string_literal: true

require "json"
require "tmpdir"

# The alignment-hub rig the align and collation export tests share: an
# in-memory catalog + fulltext, a proiel-citation registry over seeded
# witness sentences, the ref index built. Real MARK 2.3 / 2.4 texts (the
# collation golden's PROIEL and Vulgate Latin, the PROIEL and SBLGNT Greek)
# with the token shapes the treebanks store: PROIEL positional
# `morphology` + `lemma`, UD `feats`, and a bare form-only token.
# Including classes also include StoreTestDB (support files load
# alphabetically, so this module cannot name it at load time).
module AlignmentExportRig
  GREEK_PROIEL = "καὶ ἔρχονται φέροντες πρὸς αὐτὸν παραλυτικὸν αἰρόμενον ὑπὸ τεσσάρων."
  GREEK_SBLGNT = "καὶ ἔρχονται ⸂φέροντες πρὸς αὐτὸν παραλυτικὸν⸃ αἰρόμενον ὑπὸ τεσσάρων."
  LATIN_PROIEL = "et venerunt ferentes ad eum paralyticum qui a quattuor portabatur"
  LATIN_VULGATE = "Et venerunt ad eum ferentes paralyticum, qui a quatuor portabatur."

  def rig_setup
    @catalog = store_test_db
    @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    @sources = {}
  end

  def rig_teardown
    @fulltext.disconnect
  end

  def rig_source(slug, license_class)
    @sources[slug] ||= Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter",
                                                  license_class: license_class)
  end

  # One witness sentence; +tokens+ default to one form-only token per word.
  def seed_witness(urn, slug:, license:, language:, text:, ref: "MARK 2.3", tokens: nil)
    source = rig_source(slug, license)
    unless @catalog[:documents].where(urn: urn).get(:id)
      @catalog[:documents].insert(source_id: source.id, urn: urn, title: urn.split(":").last, language: language,
                                  content_sha256: "x", revision: 1, withdrawn: false)
    end
    doc_id = @catalog[:documents].where(urn: urn).get(:id)
    seq = @catalog[:passages].where(document_id: doc_id).count
    tokens ||= text.split.map { |form| { "form" => form } }
    tokens = tokens.map { |token| { "citation_part" => ref }.merge(token) }
    @catalog[:passages].insert(document_id: doc_id, urn: "#{urn}:s#{seq}", sequence: seq, language: language,
                               text: text, text_normalized: text, content_sha_raw: "x", revision: 1,
                               withdrawn: false,
                               annotations_json: JSON.generate("citation" => ref, "tokens" => tokens))
  end

  # +path+: where the registry file is written (a CLI rig's
  # config.alignments_path); a temporary file by default.
  def rig_registry(entries, path: nil)
    rows = entries.map { |urn, label| "    - document: #{urn}\n      label: #{label}" }
    yaml = "nt:\n  title: \"New Testament (parallel witnesses)\"\n  witnesses:\n#{rows.join("\n")}\n"
    registry = if path
                 File.write(path, yaml)
                 Nabu::AlignmentRegistry.load(path)
               else
                 Dir.mktmpdir do |dir|
                   File.write(File.join(dir, "alignments.yml"), yaml)
                   Nabu::AlignmentRegistry.load(File.join(dir, "alignments.yml"))
                 end
               end
    Nabu::Store::AlignmentIndexer.rebuild!(catalog: @catalog, fulltext: @fulltext, registry: registry)
    registry
  end

  # The four-witness NT layout: Greek PROIEL (positional morphology), Latin
  # PROIEL (UD feats), SBLGNT and the Vulgate (form-only), MARK 2.3 + a
  # Greek/Latin-PROIEL-only MARK 2.4.
  def seed_nt
    greek = [{ "form" => "καὶ", "lemma" => "καί", "morphology" => "---------n" },
             { "form" => "ἔρχονται", "lemma" => "ἔρχομαι", "morphology" => "3ppimd---i" }]
    latin = [{ "form" => "et", "lemma" => "et", "feats" => "" },
             { "form" => "venerunt", "lemma" => "venio", "feats" => "Mood=Ind|Number=Plur|Person=3|Tense=Past" }]
    seed_witness("urn:nabu:proiel:greek-nt", slug: "proiel", license: "nc", language: "grc", text: GREEK_PROIEL,
                                             tokens: greek)
    seed_witness("urn:nabu:proiel:latin-nt", slug: "proiel", license: "nc", language: "lat", text: LATIN_PROIEL,
                                             tokens: latin)
    seed_witness("urn:nabu:sblgnt:mark", slug: "sblgnt", license: "attribution", language: "grc",
                                         text: GREEK_SBLGNT)
    seed_witness("urn:nabu:vulgate:mark", slug: "vulgate", license: "open", language: "lat", text: LATIN_VULGATE)
    seed_witness("urn:nabu:proiel:greek-nt", slug: "proiel", license: "nc", language: "grc",
                                             text: "καὶ εἰσελθὼν", ref: "MARK 2.4")
    seed_witness("urn:nabu:proiel:latin-nt", slug: "proiel", license: "nc", language: "lat",
                                             text: "et ingressus", ref: "MARK 2.4")
    rig_registry([["urn:nabu:proiel:greek-nt", "greek-nt"], ["urn:nabu:proiel:latin-nt", "latin-nt"],
                  ["urn:nabu:sblgnt:mark", "sblgnt"], ["urn:nabu:vulgate:mark", "vulgate"]])
  end

  # The λόγος verses (`align --renderings`): the stored PROIEL tokens
  # (form|lemma) of Mark 4.14, 4.33, John 6.60 (λόγος in the Greek) and
  # John 6.61 (no λόγος) in the Greek NT, Wulfila's Gothic and the Codex
  # Marianus, as the treebanks give them; beside them a form-only Vulgate
  # verse and an Armenian witness registered but not in the catalogue.
  LOGOS_VERSES = {
    "urn:nabu:proiel:greek-nt" => [
      ["grc", "MARK 4.14", "ὁ|ὁ σπείρων|σπείρω τὸν|ὁ λόγον|λόγος σπείρει|σπείρω"],
      ["grc", "MARK 4.33", "Καὶ|καί τοιαύταις|τοιοῦτος παραβολαῖς|παραβολή πολλαῖς|πολύς ἐλάλει|λαλέω " \
                           "αὐτοῖς|αὐτός τὸν|ὁ λόγον|λόγος καθὼς|καθώς ἠδύναντο|δύναμαι ἀκούειν|ἀκούω"],
      ["grc", "JOHN 6.60", "σκληρός|σκληρός ἐστιν|εἰμί#1 ὁ|ὁ λόγος|λόγος οὗτος|οὗτος"],
      ["grc", "JOHN 6.61", "τοῦτο|οὗτος ὑμᾶς|ὑμεῖς σκανδαλίζει|σκανδαλίζω"]
    ],
    "urn:nabu:proiel:gothic-nt" => [
      ["got", "MARK 4.14", "sa|sa saijands|saian waurd|waurd saijiþ|saian"],
      ["got", "MARK 4.33", "jah|jah swaleikaim|swaleiks managaim|manags gajukom|gajuko rodida|rodjan du|du " \
                           "im|is þata|sa waurd|waurd swaswe|swaswe mahtedun|magan* hausjon|hausjon"],
      ["got", "JOHN 6.60", "hardu|hardus ist|wisan#1 þata|sa waurd|waurd"],
      ["got", "JOHN 6.61", "þata|sa izwis|jūs gamarzeiþ|ga-marzjan"]
    ],
    "urn:nabu:proiel:marianus" => [
      ["chu", "MARK 4.14", "сѣѩи|сѣти слово|слово сѣатъ|сѣти"],
      ["chu", "MARK 4.33", "ꙇ|и тацѣми|такъ притъчами|притъча мъноѕѣми|мъногъ г҃лше|глаголати имъ|и " \
                           "слово|слово ѣкоже|ꙗкоже можаахѫ|мощи слꙑшати|слꙑшати"],
      ["chu", "JOHN 6.60", "жестоко|жестокъ естъ|бꙑти слово|слово се|сь"],
      ["chu", "JOHN 6.61", "селивы|сь блазнитъ|блазнити"]
    ]
  }.freeze

  def seed_logos(path: nil)
    LOGOS_VERSES.each do |urn, verses|
      verses.each do |language, ref, pairs|
        tokens = pairs.split.map { |pair| pair.split("|").then { |form, lemma| { "form" => form, "lemma" => lemma } } }
        seed_witness(urn, slug: "proiel", license: "nc", language: language, ref: ref, tokens: tokens,
                          text: tokens.map { |token| token["form"] }.join(" "))
      end
    end
    seed_witness("urn:nabu:vulgate:mark", slug: "vulgate", license: "open", language: "lat", ref: "MARK 4.14",
                                          text: "Qui seminat, verbum seminat.")
    rig_registry([["urn:nabu:proiel:greek-nt", "greek-nt"], ["urn:nabu:proiel:gothic-nt", "gothic-nt"],
                  ["urn:nabu:proiel:marianus", "marianus"], ["urn:nabu:vulgate:mark", "vulgate"],
                  ["urn:nabu:proiel:armenian-nt", "armenian-nt"]], path: path)
  end

  def table_rows(table)
    collected = []
    table.each_row { |row| collected << [table.columns.map(&:name).zip(row.values).to_h, row.draws] }
    collected
  end
end
