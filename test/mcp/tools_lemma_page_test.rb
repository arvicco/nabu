# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module MCP
  # nabu_lemma's record for the lemma page of the local web front end:
  # beside the card, the lemma's spellings (the lemma index's surface-form
  # table), the dictionaries that hold it (named, with their licence
  # class; held-out classes left out), the language names, a typed form
  # resolved to its lemma(s), and — only when asked — the N earliest
  # attesting passages, oldest first, never one of a held-out class.
  # Every key is additive: the card's keys are unchanged.
  class ToolsLemmaPageTest < Minitest::Test
    def test_the_record_lists_the_lemmas_spellings_with_their_counts
      with_corpus do |tools|
        body = payload(tools.call("nabu_lemma", { "lemma" => "fero", "language" => "lat" }))
        assert_equal "ok", body.fetch("status")
        forms = body.fetch("forms")
        assert_equal(%w[fert tulit], forms.map { |row| row.fetch("form") }.sort)
        fert = forms.find { |row| row["form"] == "fert" }
        assert_equal 3, fert.fetch("passages"), "counts are aggregates of every source"
        assert_equal 2, body.fetch("forms_total")
      end
    end

    # A lemmatizer's spellings (silver) can outnumber the verified ones —
    # its errors among them (feruet is ferveo's, ferit ferio's). The
    # spellings verified annotation attests come first, with their verified
    # passages, then the others by their passages.
    def test_the_verified_spellings_come_before_the_lemmatizers
      with_corpus(seeder: :seed_tiers, tiers: { "auto" => "silver" }) do |tools|
        body = payload(tools.call("nabu_lemma", { "lemma" => "fero", "language" => "lat" }))
        forms = body.fetch("forms")
        assert_equal(%w[tulit latum feruet ferit], forms.map { |row| row.fetch("form") })
        assert_equal([2, 1, nil, nil], forms.map { |row| row["gold_passages"] })
        assert_equal [3, 1, 4, 3], forms.map { |row| row.fetch("passages") }, "every tier counted"
        assert_match(/verified annotation/, body.fetch("forms_note"))
      end
    end

    # A suppletive verb's stems all stand on the first page, whatever
    # their rank among the commonest stem's endings: each stem the
    # verified passages attest (by the spellings' first three letters)
    # leads with its commonest spelling, the stems by their verified
    # passages; then every verified spelling by its verified passages;
    # then the lemmatizer's alone. A stem of a single verified passage
    # does not lead.
    def test_each_verified_stem_leads_with_its_commonest_spelling
      with_corpus(seeder: :seed_paradigm, tiers: { "auto" => "silver" }) do |tools|
        body = payload(tools.call("nabu_lemma", { "lemma" => "fero", "language" => "lat" }))
        forms = body.fetch("forms")
        assert_equal(%w[fert latum tulit ferunt ferre ferat fx feruet], forms.map { |row| row.fetch("form") })
        assert_equal([6, 2, 2, 5, 4, 3, 1, nil], forms.map { |row| row["gold_passages"] })
        assert_equal([16, 2, 2, 5, 4, 3, 1, 7], forms.map { |row| row.fetch("passages") })
        assert_equal [8, 7, 3], body.values_at("forms_total", "forms_gold", "forms_stems")
        assert_match(/stem/, body.fetch("forms_note"))
      end
    end

    def test_the_dictionaries_holding_it_are_named_and_held_out_shelves_left_out
      with_corpus do |tools|
        body = payload(tools.call("nabu_lemma", { "lemma" => "fero", "language" => "lat" }))
        shelves = body.fetch("dictionaries")
        assert_equal(["lewis-short"], shelves.map { |row| row.fetch("dictionary") })
        shelf = shelves.first
        assert_equal "Lewis and Short", shelf.fetch("title")
        assert_equal "open", shelf.fetch("license_class")
        assert_equal "fero", shelf.fetch("headword")
        assert_equal "lat", shelf.fetch("language")
        assert_equal "to bear", shelf.fetch("gloss")
        assert_equal 2, shelf.fetch("entries"), "one row per dictionary, its entries under the form counted"
        refute_includes JSON.generate(body), "secret-lexicon", "a held-out shelf is never named"
      end
    end

    def test_the_languages_carry_their_names
      with_corpus do |tools|
        body = payload(tools.call("nabu_lemma", { "lemma" => "fero", "language" => "lat" }))
        assert_equal "Latin", body.dig("language_names", "lat")
        assert_equal([-5, -1, 1], body.fetch("curve").map { |row| row.fetch("index") },
                     "each century carries its signed index, so a page can draw the empty ones between")
      end
    end

    def test_the_earliest_passages_come_only_when_asked_oldest_first_and_never_held_out
      with_corpus do |tools|
        plain = payload(tools.call("nabu_lemma", { "lemma" => "fero", "language" => "lat" }))
        refute plain.key?("earliest"), "the card alone stays as fast as it was"

        body = payload(tools.call("nabu_lemma", { "lemma" => "fero", "language" => "lat", "earliest" => 2 }))
        rows = body.fetch("earliest")
        assert_equal(%w[urn:t:early:1 urn:t:lat:1], rows.map { |row| row.fetch("urn") })
        first = rows.first
        assert_equal "1st c. BCE", first.dig("date", "century")
        assert_equal "composition", first.dig("date", "basis")
        assert_equal "proiel", first.fetch("source")
        assert_equal "Latin", first.fetch("language_name")
        assert_match(/⟪tulit⟫/, first.fetch("snippet"))
        refute_includes JSON.generate(body), "urn:r:", "a held-out passage is never among the earliest"
        assert body.key?("earliest_undated"), "the undated count is said"
      end
    end

    # The curve's undated row is counted when the lemma tables are built;
    # the earliest passages read the documents' dates as they stand. When
    # a document's dating changed since, the two counts differ, and the
    # record says what each counts instead of leaving the reader with two
    # numbers for one thing.
    def test_an_undated_count_that_differs_from_the_tables_says_what_each_counts
      with_corpus do |tools, catalog|
        same = payload(tools.call("nabu_lemma", { "lemma" => "fero", "language" => "lat", "earliest" => 2 }))
        refute same.key?("earliest_undated_note"), "the counts agree: nothing to say"

        early = catalog[:documents].where(urn: "urn:t:early").get(:id)
        catalog[:document_axes].where(document_id: early).delete
        body = payload(tools.call("nabu_lemma", { "lemma" => "fero", "language" => "lat", "earliest" => 2 }))
        assert_equal 1, body.fetch("earliest_undated")
        assert_match(/the table's undated row counts 0 .*last built.* reads the documents' dates as they stand now/,
                     body.fetch("earliest_undated_note"))
      end
    end

    def test_earliest_is_bounded
      with_corpus do |tools|
        [0, 21, "3"].each do |bad|
          assert_raises(Nabu::MCP::Tools::InvalidArguments, bad.inspect) do
            tools.call("nabu_lemma", { "lemma" => "fero", "earliest" => bad })
          end
        end
      end
    end

    # A form that is no lemma: the record names the lemma(s) it is a form
    # of, most attested first, so a page can open the lemma.
    def test_a_form_is_resolved_to_its_lemmas
      with_corpus do |tools|
        body = payload(tools.call("nabu_lemma", { "lemma" => "tulit", "language" => "lat" }))
        assert_equal "unattested", body.fetch("status")
        lemmas = body.fetch("form_of")
        assert_equal(%w[fero tollo], lemmas.map { |row| row.fetch("lemma") })
        assert_equal 2, lemmas.first.fetch("passages")
        assert_equal %w[lat], lemmas.first.fetch("languages")
      end
    end

    def test_the_record_carries_the_command_line
      with_corpus do |tools|
        body = payload(tools.call("nabu_lemma", { "lemma" => "fero", "language" => "lat" }))
        assert_equal "nabu lemma fero --lang lat", body.fetch("command")
        refute body.key?("command_note")
        early = payload(tools.call("nabu_lemma", { "lemma" => "fero", "language" => "lat", "earliest" => 3 }))
        assert_equal "nabu lemma fero --lang lat --earliest 3", early.fetch("command")
        assert_match(/instead of the curve/, early.fetch("command_note"))
      end
    end

    private

    def payload(result) = JSON.parse(result[:content].fetch(0).fetch(:text))

    def with_corpus(seeder: :seed, tiers: {})
      Dir.mktmpdir("nabu-lemma-page") do |root|
        catalog_path = File.join(root, "catalog.sqlite3")
        fulltext_path = File.join(root, "fulltext.sqlite3")
        catalog = Nabu::Store.connect(catalog_path)
        Nabu::Store.migrate!(catalog)
        Nabu::Store.setup!(catalog)
        send(seeder, catalog)
        fulltext = Nabu::Store.connect_fulltext(fulltext_path)
        Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext, lemma_tiers: tiers)
        Nabu::Query::LemmaFormIndex.ensure!(fulltext)
        Nabu::Store::LemmaRollup.rebuild!(catalog: catalog, fulltext_path: fulltext_path)
        yield Nabu::MCP::Tools.new(catalog: catalog, fulltext: fulltext, lects: LabelRegistry.lects), catalog
      ensure
        fulltext&.disconnect
        catalog&.disconnect
      end
    end

    # fero: spelled tulit in an early (1st c. BCE) and a later (1st c. CE)
    # document, fert twice in the later one; tollo spelled tulit once; a
    # held-out source holds the oldest fero of all.
    def seed(catalog)
      open = Nabu::Store::Source.create(slug: "proiel", name: "PROIEL", adapter_class: "X", license_class: "open")
      closed = Nabu::Store::Source.create(slug: "closed", name: "C", adapter_class: "X", license_class: "restricted")
      early = document(open, "urn:t:early", catalog: catalog, from: -60, to: -40)
      passage(early, 1, [%w[fero tulit]])
      later = document(open, "urn:t:lat", catalog: catalog, from: 50, to: 90)
      passage(later, 1, [%w[fero tulit]])
      passage(later, 2, [%w[fero fert], %w[tollo tulit]])
      passage(later, 3, [%w[fero fert]])
      passage(document(closed, "urn:r:old", catalog: catalog, from: -500, to: -480), 1, [%w[fero fert]])
      shelf = Nabu::Store::Dictionary.create(source_id: open.id, slug: "lewis-short", title: "Lewis and Short",
                                             language: "lat")
      entry(shelf, "fero", "to bear")
      entry(shelf, "fero", "to carry", id: "fero2")
      secret = Nabu::Store::Dictionary.create(source_id: closed.id, slug: "secret-lexicon", title: "Secret",
                                              language: "lat")
      entry(secret, "fero", "hidden")
    end

    # fero verified (gold) as tulit in three passages and latum in one, and
    # proposed by a lemmatizer (silver) for feruet in four, ferit in three
    # and tulit in one.
    def seed_tiers(catalog)
      open = Nabu::Store::Source.create(slug: "proiel", name: "PROIEL", adapter_class: "X", license_class: "open")
      auto = Nabu::Store::Source.create(slug: "auto", name: "Auto", adapter_class: "X", license_class: "open")
      verified = document(open, "urn:t:verified", catalog: catalog, from: 50, to: 90)
      [%w[fero tulit], %w[fero tulit], %w[fero latum]].each_with_index { |pair, i| passage(verified, i + 1, [pair]) }
      proposed = document(auto, "urn:a:proposed", catalog: catalog, from: 900, to: 950)
      pairs = ([%w[fero feruet]] * 4) + ([%w[fero ferit]] * 3)
      pairs.each_with_index { |pair, i| passage(proposed, i + 1, [pair]) }
      passage(proposed, 8, [%w[fero tulit]])
    end

    # fero verified as fert, ferunt, ferre, ferat (the present stem),
    # tulit and latum (the suppletive perfect and supine) and once as a
    # stray fx; a lemmatizer adds feruet and ten more fert.
    def seed_paradigm(catalog)
      open = Nabu::Store::Source.create(slug: "proiel", name: "PROIEL", adapter_class: "X", license_class: "open")
      auto = Nabu::Store::Source.create(slug: "auto", name: "Auto", adapter_class: "X", license_class: "open")
      verified = document(open, "urn:t:verified", catalog: catalog, from: 50, to: 90)
      counts = { "fert" => 6, "ferunt" => 5, "ferre" => 4, "ferat" => 3, "tulit" => 2, "latum" => 2, "fx" => 1 }
      forms = counts.flat_map { |form, n| [form] * n }
      forms.each_with_index { |form, i| passage(verified, i + 1, [["fero", form]]) }
      proposed = document(auto, "urn:a:proposed", catalog: catalog, from: 900, to: 950)
      (([%w[fero feruet]] * 7) + ([%w[fero fert]] * 10)).each_with_index { |pair, i| passage(proposed, i + 1, [pair]) }
    end

    def document(source, urn, catalog:, from:, to:)
      doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: "lat",
                                         content_sha256: "x", revision: 1)
      catalog[:document_axes].insert(document_id: doc.id, not_before: from, not_after: to,
                                     date_class: "composition", axis_source: "test")
      doc
    end

    def passage(doc, sequence, pairs)
      tokens = pairs.map { |lemma, form| { "lemma" => lemma, "form" => form } }
      text = pairs.map(&:last).join(" ")
      Nabu::Store::Passage.create(document_id: doc.id, urn: "#{doc.urn}:#{sequence}", sequence: sequence,
                                  language: "lat", text: text, text_normalized: text,
                                  annotations_json: JSON.generate({ "tokens" => tokens }),
                                  content_sha_raw: "x", revision: 1)
    end

    def entry(shelf, headword, gloss, id: headword)
      Nabu::Store::DictionaryEntry.create(
        dictionary_id: shelf.id, urn: "urn:nabu:dict:#{shelf.slug}:#{id}", entry_id: id,
        key_raw: headword, headword: headword, headword_folded: headword, gloss: gloss,
        body: "#{headword}, #{gloss}", content_sha256: "x", revision: 1, withdrawn: false
      )
    end
  end
end
