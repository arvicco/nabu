# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::SenseAttestations: each sense of a dictionary entry with
  # the held passages its own citations reach, dated and oldest first, and
  # the entry's coverage with the reasons the rest did not resolve. The
  # LSJ and Lewis & Short entries are the real lexica fixtures; the texts
  # they cite are store rows dated on the timeline.
  class SenseAttestationsTest < Minitest::Test
    include StoreTestDB

    HDT = "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2"
    ILIAD = "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2"
    LYSIAS = "urn:cts:greekLit:tlg0540.tlg024.perseus-grc2"

    def setup
      @catalog = class_template_db do |db|
        source = Nabu::Store::Source.create(
          slug: "lexica", name: "Perseus Lexica", adapter_class: "Nabu::Adapters::Lexica",
          license: "CC BY-SA 4.0", license_class: "attribution"
        )
        Nabu::Store::DictionaryLoader.new(db: db, source: source)
                                     .load_from(Nabu::Adapters::Lexica.new,
                                                workdir: Nabu::TestSupport.fixtures("lexica"))
        Nabu::Store::Source.create(slug: "texts", name: "Texts", adapter_class: "TestAdapter",
                                   license_class: "attribution")
      end
      @texts = Nabu::Store::Source.first!(slug: "texts")
      @lexica = Nabu::Store::Source.first!(slug: "lexica")
    end

    def document(urn, from: nil, to: nil, date_class: "composition")
      doc = Nabu::Store::Document.create(source_id: @texts.id, urn: urn, title: urn, language: "grc",
                                         content_sha256: "x", revision: 1, withdrawn: false)
      if from
        @catalog[:document_axes].insert(document_id: doc.id, not_before: from, not_after: to || from,
                                        date_class: date_class, axis_source: "test")
      end
      doc
    end

    def passage(doc, citation, text)
      Nabu::Store::Passage.create(document_id: doc.id, urn: "#{doc.urn}:#{citation}", sequence: 0, language: "grc",
                                  text: text, text_normalized: Nabu::Normalize.search_form(text, language: "grc"),
                                  content_sha_raw: "x", revision: 1)
    end

    def seed_texts
      lysias = document(LYSIAS)
      passage(lysias, "26", "καὶ τὸν λόγον ἀποδοῦναι τῆς ἀρχῆς")
      hdt = document(HDT, from: -430)
      passage(hdt, "3.142", "ἀλλὰ τῶν χρημάτων λόγον ὑμῖν δώσω, ἔφη ὁ Μαιάνδριος, πρὸς τοὺς ἀστούς")
      iliad = document(ILIAD, from: -750, to: -700)
      passage(iliad, "15.393", "τόφρ᾽ ὅ γ᾽ ἐνὶ κλισίῃ ἀγαπήνορος Εὐρυπύλοιο ἧστό τε καὶ τὸν ἔτερπε λόγοις")
    end

    def lookup(word, **)
      Nabu::Query::Define.new(catalog: @catalog, lects: nil).run(word, **).first
    end

    def report(word, **)
      Nabu::Query::SenseAttestations.new(catalog: @catalog).report(lookup(word), **)
    end

    def test_each_sense_carries_its_own_held_passages_dated_and_oldest_first
      seed_texts
      result = report("λόγος")
      assert result.sensed
      money = result.groups.find { |group| group.path == "I.1" }
      assert_equal "account of money handled", money.gloss
      assert_equal lookup("λόγος").senses.find { |sense| sense.path == "I.1" }.citations.size, money.cited
      assert_equal 2, money.resolved
      assert_equal ["Hdt. 3.142", "Lys. 24.26"], money.attestations.map(&:label),
                   "the dated passage leads, the undated one follows"
      assert_equal "Hdt. 3.142", money.earliest.label
      assert_equal "430 BCE", money.earliest.date.fetch(:span)
      assert_includes money.earliest.snippet, "⟪λόγον⟫"
      talk = result.groups.find { |group| group.path == "VI.a" }
      assert_equal ["Il. 15.393"], talk.attestations.map(&:label)
      assert_equal "750–700 BCE", talk.earliest.date.fetch(:span)
      assert_includes talk.earliest.snippet, "⟪λόγοις⟫"
    end

    def test_the_coverage_counts_every_citation_and_names_why_the_rest_missed
      seed_texts
      result = report("λόγος")
      cited = lookup("λόγος").citations
      assert_equal cited.size, result.total
      assert_equal 3, result.resolved
      assert_equal result.total - result.resolved, result.unresolved_count
      assert_operator result.unresolved.fetch(:work_not_held), :>, 0
      assert_operator result.unresolved.fetch(:passage_not_found), :>, 0,
                      "a Herodotus or Iliad place the held edition lacks is not a missing work"
      assert_equal result.groups.sum(&:cited), result.total, "every citation stands in exactly one group"
    end

    def test_a_dictionary_that_numbers_no_sense_is_one_list_under_the_entry
      seed_texts
      entry = flat_entry
      result = Nabu::Query::SenseAttestations.new(catalog: @catalog).report(entry)
      refute result.sensed
      assert_equal 1, result.groups.size
      group = result.groups.first
      assert_nil group.path
      assert_equal [2, 1], [group.cited, group.resolved]
      assert_equal({ unparsed: 1 }, result.unresolved)
    end

    def test_an_edition_year_is_shown_but_never_orders_a_passage
      lysias = document(LYSIAS, from: 1920, date_class: "edition")
      passage(lysias, "26", "λόγον")
      hdt = document(HDT, from: -430)
      passage(hdt, "3.142", "λόγον")
      money = report("λόγος").groups.find { |group| group.path == "I.1" }
      assert_equal ["Hdt. 3.142", "Lys. 24.26"], money.attestations.map(&:label)
      assert_equal "edition", money.attestations.last.date.fetch(:basis)
      assert_nil money.attestations.last.year
    end

    # The live order once read Lysias (dated 500–301 BCE, a century's
    # envelope) before Herodotus (430–424 BCE): a span is placed by its
    # midpoint, not by where it opens.
    def test_a_broad_span_is_placed_by_its_midpoint
      lysias = document(LYSIAS, from: -500, to: -301)
      passage(lysias, "26", "λόγον")
      hdt = document(HDT, from: -430, to: -424)
      passage(hdt, "3.142", "λόγον")
      money = report("λόγος").groups.find { |group| group.path == "I.1" }
      assert_equal ["Hdt. 3.142", "Lys. 24.26"], money.attestations.map(&:label)
      assert_equal "Hdt. 3.142", money.earliest.label
    end

    def test_only_the_shown_attestations_carry_a_snippet
      seed_texts
      money = report("λόγος", shown: 1).groups.find { |group| group.path == "I.1" }
      assert money.attestations.first.snippet
      assert_nil money.attestations.last.snippet
    end

    def test_a_passage_without_the_word_shows_its_opening
      lysias = document(LYSIAS)
      passage(lysias, "26", "οὐδὲν τοιοῦτον ἐνταῦθα")
      money = report("λόγος").groups.find { |group| group.path == "I.1" }
      assert_equal "οὐδὲν τοιοῦτον ἐνταῦθα", money.attestations.first.snippet
      assert_nil money.earliest, "an undated passage is no earliest"
    end

    private

    # A shelf entry whose dictionary numbers no sense: one citation of a
    # held place, one whose reference names no work.
    def flat_entry
      dict = @catalog[:dictionaries].insert(source_id: @lexica.id, slug: "flat", title: "Flat", language: "grc")
      id = @catalog[:dictionary_entries].insert(
        dictionary_id: dict, urn: "urn:nabu:dict:flat:1", entry_id: "1", key_raw: "λόγος", headword: "λόγος",
        headword_folded: "λογοσ", gloss: "word", body: "λόγος word", content_sha256: "x", revision: 1, withdrawn: false
      )
      rows = [["urn:cts:greekLit:tlg0016.tlg001", "3.142", "Hdt. 3.142"], [nil, nil, "Hdt."]]
      rows.each_with_index do |(work, citation, label), seq|
        @catalog[:dictionary_citations].insert(dictionary_entry_id: id, seq: seq, urn_raw: label, cts_work: work,
                                               citation: citation, label: label)
      end
      Nabu::Query::Define.new(catalog: @catalog, lects: nil).run("λόγος", dictionary: "flat").first
    end
  end
end
