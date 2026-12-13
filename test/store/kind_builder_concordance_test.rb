# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "json"

module Store
  # Two KindBuilder walkers for sources that carry no genre field of their
  # own. tlg-concordance: a Greek CTS edition takes the genre its TLG
  # author.work id carries in a witness corpus (glaux, then diorisis, then
  # cllg-freed), folded through the WITNESS's own rule, so a perseus-greek
  # Iliad is epic because glaux says "Epic poetry". document-title: the
  # title IS the label (Corpus Corporum's "Epistola ad …", "Vita S. …").
  class KindBuilderConcordanceTest < Minitest::Test
    include StoreTestDB

    CLASSES = <<~YAML
      classes:
        literary: {desc: "d", subs: [narrative, poetry, drama]}
        literary/narrative: {desc: "d", subs: [epic]}
        literary/poetry: {desc: "d", subs: [lyric]}
        literary/drama: {desc: "d"}
        letter: {desc: "d"}
        hagiography: {desc: "d", subs: [vita]}
        historiography: {desc: "d"}
        scripture: {desc: "d"}
    YAML

    MAP = <<~YAML
      sources:
        glaux:
          facet: genre
          map:
            "Epic poetry": literary/narrative/epic
            "Tragedy": literary/drama
        diorisis:
          facet: subgenre
          map:
            "Hymns": literary/poetry
            "History": historiography
        cllg-freed:
          metadata: genre
          map:
            "Hist.": historiography
            "Lyr.": literary/poetry/lyric
        perseus-greek:
          walk: tlg-concordance
        corpus-corporum:
          walk: document-title
          vocabulary: open
          prefix_map:
            "Epistola": letter
            "Vita S.": hagiography/vita
            "Chronicon": historiography
    YAML

    def setup
      @db = store_test_db
      @kinds = Dir.mktmpdir do |dir|
        File.write(File.join(dir, "c.yml"), CLASSES)
        File.write(File.join(dir, "m.yml"), MAP)
        break Nabu::Kinds.load(classes_path: File.join(dir, "c.yml"), map_path: File.join(dir, "m.yml"))
      end
    end

    def doc(slug, urn, metadata: {}, title: "t", language: "grc")
      source = Nabu::Store::Source.where(slug: slug).first ||
               Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "X", license_class: "open")
      Nabu::Store::Document.create(source_id: source.id, urn: urn, language: language, title: title,
                                   canonical_path: urn, content_sha256: Digest::SHA256.hexdigest(urn),
                                   withdrawn: false, metadata_json: JSON.generate(metadata))
    end

    def kinds_of(document)
      @db[:document_facets].where(facet: "kind", document_id: document.id).order(:value).select_map(%i[value raw])
    end

    def rebuild!
      Nabu::Store::KindBuilder.rebuild!(catalog: @db, kinds: @kinds)
    end

    def test_a_greek_edition_takes_the_witness_genre_through_the_witness_fold
      doc("glaux", "urn:nabu:glaux:0012-001", metadata: { "genre" => "Epic poetry" })
      iliad = doc("perseus-greek", "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2")
      translation = doc("perseus-greek", "urn:cts:greekLit:tlg0012.tlg001.perseus-eng4", language: "eng")
      rebuild!
      assert_equal [["literary/narrative/epic", "glaux tlg0012.tlg001: Epic poetry"]], kinds_of(iliad)
      assert_equal kinds_of(iliad), kinds_of(translation), "a translation is the same work, the same kind"
    end

    def test_witnesses_answer_in_precedence_and_an_unmapped_witness_value_falls_through
      doc("glaux", "urn:nabu:glaux:0003-001", metadata: { "genre" => "Polyhistory" }) # glaux maps no rule
      doc("diorisis", "urn:nabu:diorisis:0003:001", metadata: { "subgenre" => "History" })
      doc("cllg-freed", "urn:cts:greekLit:tlg0013.tlg013.cllg-grc1", metadata: { "genre" => "Lyr." })
      doc("diorisis", "urn:nabu:diorisis:0013:013", metadata: { "subgenre" => "Hymns" })
      thucydides = doc("perseus-greek", "urn:cts:greekLit:tlg0003.tlg001.perseus-grc2")
      hymn = doc("perseus-greek", "urn:cts:greekLit:tlg0013.tlg013.perseus-grc2")
      stray = doc("perseus-greek", "urn:cts:greekLit:tlg9999.tlg001.perseus-grc1")
      rebuild!
      assert_equal [["historiography", "diorisis tlg0003.tlg001: History"]], kinds_of(thucydides)
      assert_equal [["literary/poetry", "diorisis tlg0013.tlg013: Hymns"]], kinds_of(hymn),
                   "diorisis outranks the canon's author epithet"
      assert_empty kinds_of(stray), "no witness, no claim — never unmapped noise"
    end

    def test_a_witness_sync_refreshes_the_dependent_target
      doc("glaux", "urn:nabu:glaux:0012-001", metadata: { "genre" => "Epic poetry" })
      iliad = doc("perseus-greek", "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2")
      Nabu::Store::KindBuilder.refresh_source!(catalog: @db, kinds: @kinds, slug: "glaux")
      assert_equal [["literary/narrative/epic", "glaux tlg0012.tlg001: Epic poetry"]], kinds_of(iliad)
      Nabu::Store::KindBuilder.refresh_source!(catalog: @db, kinds: @kinds, slug: "glaux")
      assert_equal 1, kinds_of(iliad).size, "a re-projection never duplicates"
    end

    def test_the_title_walker_folds_titles_and_censuses_the_uncovered
      letter = doc("corpus-corporum", "urn:nabu:corpus-corporum:1", title: "Epistola ad Milonem", language: "lat")
      vita = doc("corpus-corporum", "urn:nabu:corpus-corporum:2", title: "Vita S. Albini", language: "lat")
      odd = doc("corpus-corporum", "urn:nabu:corpus-corporum:3", title: "Dies obitualis", language: "lat")
      rebuild!
      assert_equal [["letter", "Epistola ad Milonem"]], kinds_of(letter)
      assert_equal [["hagiography/vita", "Vita S. Albini"]], kinds_of(vita)
      assert_empty kinds_of(odd), "an open vocabulary mints nothing for an uncovered title"
      cc = @db[:sources].where(slug: "corpus-corporum").get(:id)
      assert_equal 1, @db[:kind_stats].where(source_id: cc, head: "uncovered:Dies obitualis").get(:documents)
    end
  end
end
