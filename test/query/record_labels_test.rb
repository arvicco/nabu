# frozen_string_literal: true

require "test_helper"

module Query
  # Query::RecordLabels — the label facts of a text or an entry, read once
  # for a page: names from the lect registry (else the library's own
  # language names), the family as the top anchor of the line of descent,
  # and the document's date, lect, kind and place. Absent facts are absent.
  class RecordLabelsTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      source = Nabu::Store::Source.create(slug: "oracc", name: "Oracc", adapter_class: "TestAdapter",
                                          license_class: "open", enabled: true)
      @letter = document(source, "urn:nabu:oracc:letter", "akk")
      @bare = document(source, "urn:nabu:oracc:bare", "xyz")
      @catalog[:document_facets].insert(document_id: @letter.id, facet: "lect", value: "akk:ob", raw: "rule:akk-period")
      @catalog[:document_facets].insert(document_id: @letter.id, facet: "kind", value: "letter")
      @catalog[:document_axes].insert(document_id: @letter.id, not_before: -1800, not_after: -1750,
                                      date_class: "artifact", axis_source: "test", place_name: "Sippar")
      @labels = Nabu::Query::RecordLabels.new(catalog: @catalog, lects: LabelRegistry.lects)
    end

    def document(source, urn, language)
      doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: language,
                                         content_sha256: "x", revision: 1)
      Nabu::Store::Passage.create(document_id: doc.id, urn: "#{urn}:1", sequence: 1, language: language,
                                  text: "a", text_normalized: "a", annotations_json: "{}",
                                  content_sha_raw: "x", revision: 1)
      doc
    end

    def test_names_come_from_the_registry_with_the_family_at_the_root_of_descent
      assert_equal({ language_name: "Latin", family: "ine" }, @labels.names("lat"))
      assert_equal({ language_name: "Akkadian", lect_name: "Old Babylonian Akkadian", family: "afa" },
                   @labels.names("akk", lect: "akk:ob"))
      assert_equal({ language_name: "Sumerian", family: "sux" }, @labels.names("sux"), "an isolate is its own root")
    end

    def test_a_large_family_gives_the_first_level_branch_below_its_root
      labels = Nabu::Query::RecordLabels.new(catalog: @catalog, lects: LabelRegistry.lects, branching_family_size: 4)

      assert_equal "itc", labels.names("lat").fetch(:branch), "Latin descends through Proto-Italic to Italic"
      assert_equal "grk", labels.names("grc", lect: "grc:koi").fetch(:branch)
      assert_equal "sem", labels.names("akk", lect: "akk:ob").fetch(:branch)
      assert_equal "egy", labels.names("egy").fetch(:branch), "a language straight under the root is its own branch"
      refute labels.names("ine", lect: "ine:pro").key?(:branch), "the root itself has no branch"
      refute labels.names("sux").key?(:branch), "an isolate has none"
      refute @labels.names("lat").key?(:branch), "a family below the size threshold keeps one colour"
    end

    # The stage names are the real registry's (test/support/label_registry.rb).
    def test_a_stage_named_by_period_and_dialect_alone_takes_its_languages_name
      {
        "akk:ob" => "Old Babylonian Akkadian", "akk:na" => "Neo-Assyrian Akkadian",
        "egy:mid" => "Middle Egyptian", "egy:dem" => "Demotic", "grc:koi" => "Koine Greek",
        "grc:hom" => "Epic (Homeric) Greek", "nb:riks" => "Riksmål", "sem:pro" => "Proto-Semitic",
        "lat:cla" => "Classical Latin"
      }.each do |lect, name|
        assert_equal name, @labels.names(lect.split(":").first, lect: lect).fetch(:lect_name), lect
      end
    end

    def test_a_codemap_spelling_takes_its_anchors_name_and_family
      assert_equal({ language_name: "Latin", family: "ine" }, @labels.names("la"))
      assert_equal "Proto-Semitic", @labels.names("sem-pro", lect: "sem:pro").fetch(:lect_name)
    end

    def test_a_code_nobody_names_carries_no_label_keys
      assert_equal({}, @labels.names("xyz"))
      assert_equal({}, Nabu::Query::RecordLabels.new(catalog: @catalog).names("lat"), "no registry, no census")
    end

    def test_the_librarys_own_language_name_stands_in_where_the_registry_has_none
      @catalog[:language_records].insert(lang_code: "xyz", kind: "name", body: "Xyzian", source: "dossier")
      assert_equal({ language_name: "Xyzian" }, @labels.names("xyz"))
    end

    def test_a_passage_carries_its_documents_date_lect_kind_and_place
      facts = @labels.passages(["urn:nabu:oracc:letter:1", "urn:nabu:oracc:bare:1"])

      letter = facts.fetch("urn:nabu:oracc:letter:1")
      assert_equal "akk:ob", letter.fetch(:lect)
      assert_equal "rule:akk-period", letter.fetch(:lect_basis)
      assert_equal "letter", letter.fetch(:kind)
      assert_equal "Sippar", letter.fetch(:place)
      assert_equal "artifact", letter.dig(:date, :basis)
      refute_nil letter.dig(:date, :span)
      assert_equal({}, facts.fetch("urn:nabu:oracc:bare:1"), "an undated, unplaced, unclassed document: nothing")
    end

    # A role place (the SAA letters' sender place) never stands in for the
    # main place, whatever the insert order; alone, it carries its role.
    def test_a_role_place_is_labelled_and_never_leads_the_main_place
      source = Nabu::Store::Source.first(slug: "oracc")
      both = document(source, "urn:nabu:oracc:both", "akk")
      @catalog[:document_axes].insert(document_id: both.id, place_name: "Kalhu", axis_source: "oracc-sender")
      @catalog[:document_axes].insert(document_id: both.id, place_name: "Nineveh", axis_source: "oracc")
      @catalog[:document_axes].insert(document_id: @bare.id, place_name: "Kalhu", axis_source: "oracc-sender")

      facts = @labels.passages(["urn:nabu:oracc:both:1", "urn:nabu:oracc:bare:1"])
      assert_equal "Nineveh", facts.fetch("urn:nabu:oracc:both:1").fetch(:place)
      assert_equal "Kalhu (the sender's place)", facts.fetch("urn:nabu:oracc:bare:1").fetch(:place)
    end

    def test_the_hit_line_prints_the_parts_held_in_order
      facts = @labels.passages(["urn:nabu:oracc:letter:1"]).fetch("urn:nabu:oracc:letter:1")
      line = Nabu::Query::RecordLabels.line(names: @labels.names("akk", lect: facts[:lect]),
                                            facts: facts, license_class: "open")
      assert_match(/\AOld Babylonian Akkadian · .+ \(artifact\) · letter · Sippar · open\z/, line)
      assert_equal "open", Nabu::Query::RecordLabels.line(names: {}, facts: {}, license_class: "open"),
                   "a language nobody names adds no part; the line prints its code already"
    end

    # An author's life span is its own class and is shown as the author's
    # lifetime, never as the work's composition; an edition's year says it
    # is the print's.
    def test_a_lifetime_reads_as_the_authors_lifetime_and_a_print_as_the_editions
      source = Nabu::Store::Source.create(slug: "perseus-latin", name: "Perseus", adapter_class: "T",
                                          license_class: "attribution", enabled: true)
      ausonius = document(source, "urn:cts:latinLit:stoa0045.stoa021.perseus-lat2", "lat")
      quintilian = document(source, "urn:cts:latinLit:phi1002.phi001.perseus-lat2", "lat")
      @catalog[:document_axes].insert(document_id: ausonius.id, not_before: 310, not_after: 394,
                                      date_class: "lifetime", axis_source: "phi-concordance")
      @catalog[:document_axes].insert(document_id: quintilian.id, not_before: 1920, not_after: 1922,
                                      date_class: "edition", axis_source: "perseus-latin")
      facts = @labels.passages(["#{ausonius.urn}:1", "#{quintilian.urn}:1"])
      life = facts.fetch("#{ausonius.urn}:1").fetch(:date)
      assert_equal ["310–394 CE", "lifetime", "author's lifetime"], life.values_at(:span, :basis, :basis_label)
      line = Nabu::Query::RecordLabels.line(names: {}, facts: facts.fetch("#{ausonius.urn}:1"))
      assert_equal "310–394 CE (author's lifetime)", line
      refute_match(/composition/, line)
      print = Nabu::Query::RecordLabels.line(names: {}, facts: facts.fetch("#{quintilian.urn}:1"))
      assert_equal "1920–1922 CE (edition's print year)", print
    end

    # A date its source gives as approximate ("Around 1362" — the circa
    # precision the timeline keeps) reads as approximate on the hit line,
    # in the house's "ca." form; an exact date stays bare.
    def test_a_circa_date_reads_as_approximate_on_the_hit_line
      source = Nabu::Store::Source.create(slug: "middle-turkic", name: "Makhzan", adapter_class: "T",
                                          license_class: "attribution", enabled: true)
      book = document(source, "urn:nabu:middle-turkic:K1057", "zkh")
      @catalog[:document_axes].insert(document_id: book.id, not_before: 1362, not_after: 1362, precision: "circa",
                                      date_raw: "Around 1362", axis_source: "middle-turkic")
      date = @labels.passages(["#{book.urn}:1"]).fetch("#{book.urn}:1").fetch(:date)

      assert_equal "ca. 1362 CE", date.fetch(:span)
      assert date.fetch(:circa)
      assert_equal "ca. 1362 CE (artifact)", Nabu::Query::RecordLabels.line(names: {}, facts: { date: date })
      exact = @labels.passages(["urn:nabu:oracc:letter:1"]).fetch("urn:nabu:oracc:letter:1").fetch(:date)
      refute exact.key?(:circa)
      refute_match(/ca\./, exact.fetch(:span))
    end

    # A treebank's or a second edition's document dated only by its print
    # (or not at all) takes its work's own date from another edition of the
    # same work (the work registry) — the print year stays beside it as the
    # edition's; a translation keeps its own.
    def test_an_edition_dated_only_by_its_print_shows_its_works_date
      source = Nabu::Store::Source.create(slug: "perseus-latin", name: "Perseus", adapter_class: "T",
                                          license_class: "attribution", enabled: true)
      dated = document(source, "urn:cts:latinLit:phi0474.phi013.perseus-lat2", "lat")
      treebank = document(source, "urn:cts:latinLit:phi0474.phi013.perseus-lat1.tb", "lat")
      bare = document(source, "urn:cts:latinLit:phi0474.phi013.perseus-lat3", "lat")
      english = document(source, "urn:cts:latinLit:phi0474.phi013.perseus-eng2", "eng")
      @catalog[:document_axes].insert(document_id: dated.id, not_before: -63, not_after: -63,
                                      date_class: "composition", axis_source: "work-dates")
      @catalog[:document_axes].insert(document_id: dated.id, not_before: -106, not_after: -43,
                                      date_class: "lifetime", axis_source: "phi-concordance")
      [treebank, english].each do |doc|
        @catalog[:document_axes].insert(document_id: doc.id, not_before: 1908, not_after: 1908,
                                        date_class: "edition", axis_source: "perseus-latin")
      end
      Nabu::Store::WorkRegistry.rebuild!(catalog: @catalog,
                                         declared: Nabu::Store::WorkRegistry::Declared.new(holders: []))
      facts = @labels.passages([treebank, bare, english].map { |doc| "#{doc.urn}:1" })

      tb = facts.fetch("#{treebank.urn}:1").fetch(:date)
      assert_equal ["63 BCE", "composition", -63, -63, "1908 CE", true],
                   tb.values_at(:span, :basis, :not_before, :not_after, :edition, :by_work)
      assert_equal "63 BCE", facts.fetch("#{bare.urn}:1").dig(:date, :span), "an undated edition too"
      assert_equal ["1908 CE", "edition"], facts.fetch("#{english.urn}:1").fetch(:date).values_at(:span, :basis),
                   "a translation is never dated by the work"
    end

    def test_a_shelf_lect_is_its_census_lect_when_it_says_more_than_the_code
      source = Nabu::Store::Source.create(slug: "lexica", name: "Lexica", adapter_class: "TestAdapter",
                                          license_class: "open", enabled: true)
      %w[sem-pro-lex grc-lex].zip(%w[sem-pro grc], %w[sem:pro grc]).each do |slug, language, lect|
        shelf = Nabu::Store::Dictionary.create(source_id: source.id, slug: slug, title: slug, language: language)
        @catalog[:dictionary_stats].insert(dictionary_id: shelf.id, slug: slug, source_id: source.id,
                                           language: language, lect: lect, entries: 1)
      end
      assert_equal({ "sem-pro-lex" => "sem:pro" }, @labels.shelf_lects(%w[sem-pro-lex grc-lex]))
    end

    # The placement rule's documents are read once for a page of many
    # dated documents — one set-wise read, never one per row — and a
    # document dated over six centuries is labelled as placed nowhere.
    def test_a_page_of_dates_reads_the_placement_set_once
      source = Nabu::Store::Source.create(slug: "p", name: "P", adapter_class: "T", license_class: "open")
      ids = Array.new(40) do |i|
        doc = document(source, "urn:p:#{i}", "grc")
        @catalog[:document_axes].insert(document_id: doc.id, not_before: i.even? ? 350 : 1,
                                        not_after: i.even? ? 360 : 600, date_class: "artifact", axis_source: "t")
        doc.id
      end
      placement = Nabu::Store::CenturyPlacement
      reads = []
      placement.singleton_class.alias_method(:counted_unplaced_ids, :unplaced_ids)
      placement.define_singleton_method(:unplaced_ids) do |*args, **kw|
        reads << args.first
        counted_unplaced_ids(*args, **kw)
      end
      labels = Nabu::Query::RecordLabels.new(catalog: @catalog, lects: LabelRegistry.lects)
      facts = labels.documents(ids.first(20))
      labels.documents(ids.last(20))
      assert_equal 1, reads.size
      assert_equal "4th c. CE", facts.fetch(ids[0]).fetch(:date).fetch(:century)
      assert_equal "not placed in a century", facts.fetch(ids[1]).fetch(:date).fetch(:century)
    ensure
      placement.singleton_class.alias_method(:unplaced_ids, :counted_unplaced_ids)
      placement.singleton_class.remove_method(:counted_unplaced_ids)
    end

    # The placement rule lives outside the files the prepared strata and
    # the link stamps are stamped with: editing it never sends `export
    # passages --stratum` to its slow path or stales the links.
    def test_the_placement_rule_stays_out_of_the_stamped_code
      root = File.expand_path("../../lib/nabu", __dir__)
      stamped = Nabu::Store::PassageStrata::CODE_FILES + %w[query/date_basis.rb]
      stamped.each do |file|
        refute_match(/CenturyPlacement|LineCentury|century_placement|line_century/,
                     File.read(File.join(root, file)), "#{file} is stamped code")
      end
    end
  end
end
