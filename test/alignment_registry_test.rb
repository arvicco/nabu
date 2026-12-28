# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::AlignmentRegistry (P11-3, architecture §10): the declarative side of
# the alignment hub. Conformance-quality by design brief: every malformed
# registry shape must fail LOUDLY (ValidationError naming the offending
# work/witness), because a silently mis-parsed registry is a silently empty
# alignment index.
class AlignmentRegistryTest < Minitest::Test
  VALID = <<~YAML
    nt:
      title: "New Testament (parallel witnesses)"
      witnesses:
        - document: urn:nabu:proiel:greek-nt
        - document: urn:nabu:proiel:marianus
          label: ocs
          books:
            MK: MARK
  YAML

  def load_registry(yaml)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "alignments.yml")
      File.write(path, yaml)
      return Nabu::AlignmentRegistry.load(path)
    end
  end

  # -- loading ---------------------------------------------------------------

  def test_missing_file_is_a_valid_empty_registry
    registry = Nabu::AlignmentRegistry.load("/nonexistent/alignments.yml")
    assert_empty registry.works
  end

  def test_empty_file_is_a_valid_empty_registry
    registry = load_registry("")
    assert_empty registry.works
  end

  def test_loads_works_and_witnesses_in_order
    registry = load_registry(VALID)
    work = registry.work("nt")
    assert_equal "New Testament (parallel witnesses)", work.title
    assert_equal %w[urn:nabu:proiel:greek-nt urn:nabu:proiel:marianus],
                 work.witnesses.map(&:document_urn)
  end

  def test_label_defaults_to_the_urn_tail_and_override_wins
    work = load_registry(VALID).work("nt")
    assert_equal %w[greek-nt ocs], work.witnesses.map(&:label)
  end

  def test_extractor_defaults_to_proiel_citation
    work = load_registry(VALID).work("nt")
    assert(work.witnesses.all? { |witness| witness.extractor == "proiel-citation" })
  end

  def test_unknown_work_returns_nil
    assert_nil load_registry(VALID).work("iliad")
  end

  def test_witness_lookup_by_document_urn
    work = load_registry(VALID).work("nt")
    assert_equal "ocs", work.witness_for("urn:nabu:proiel:marianus").label
    assert_nil work.witness_for("urn:nabu:proiel:latin-nt")
  end

  # -- loud failure on malformed registries -----------------------------------

  def test_non_mapping_registry_fails
    error = assert_raises(Nabu::ValidationError) { load_registry("- nope") }
    assert_match(/mapping/, error.message)
  end

  def test_bad_work_id_fails
    error = assert_raises(Nabu::ValidationError) { load_registry("NT!:\n  witnesses: []\n") }
    assert_match(/NT!/, error.message)
  end

  def test_work_without_witnesses_fails
    error = assert_raises(Nabu::ValidationError) { load_registry("nt:\n  title: x\n") }
    assert_match(/nt/, error.message)
    assert_match(/witnesses/, error.message)
  end

  def test_empty_witness_list_fails
    error = assert_raises(Nabu::ValidationError) { load_registry("nt:\n  witnesses: []\n") }
    assert_match(/witnesses/, error.message)
  end

  def test_witness_without_document_fails
    error = assert_raises(Nabu::ValidationError) do
      load_registry("nt:\n  witnesses:\n    - label: x\n")
    end
    assert_match(/document/, error.message)
  end

  def test_witness_document_must_be_a_urn
    error = assert_raises(Nabu::ValidationError) do
      load_registry("nt:\n  witnesses:\n    - document: greek-nt\n")
    end
    assert_match(/urn/, error.message)
  end

  def test_duplicate_witness_documents_fail
    yaml = <<~YAML
      nt:
        witnesses:
          - document: urn:nabu:proiel:greek-nt
          - document: urn:nabu:proiel:greek-nt
    YAML
    error = assert_raises(Nabu::ValidationError) { load_registry(yaml) }
    assert_match(/duplicate/, error.message)
  end

  def test_unknown_extractor_fails_naming_the_known_set
    yaml = <<~YAML
      nt:
        witnesses:
          - document: urn:nabu:proiel:greek-nt
            extractor: telepathy
    YAML
    error = assert_raises(Nabu::ValidationError) { load_registry(yaml) }
    assert_match(/telepathy/, error.message)
    assert_match(/proiel-citation/, error.message)
  end

  def test_books_must_be_a_string_to_string_mapping
    yaml = <<~YAML
      nt:
        witnesses:
          - document: urn:nabu:proiel:greek-nt
            books: [MK, MARK]
    YAML
    error = assert_raises(Nabu::ValidationError) { load_registry(yaml) }
    assert_match(/books/, error.message)
  end

  # -- multi-document witnesses (P11-5: the cts-verse extractor) ---------------

  MULTI = <<~YAML
    ot:
      title: "Old Testament"
      witnesses:
        - label: lxx
          extractor: cts-verse
          documents:
            gen: urn:cts:greekLit:tlg0527.tlg001.1st1K-grc1
            EXO: urn:cts:greekLit:tlg0527.tlg002.1st1K-grc1
  YAML

  def test_documents_form_loads_urns_in_order_with_normalized_book_tokens
    witness = load_registry(MULTI).work("ot").witnesses.first
    assert_equal %w[urn:cts:greekLit:tlg0527.tlg001.1st1K-grc1
                    urn:cts:greekLit:tlg0527.tlg002.1st1K-grc1],
                 witness.document_urns
    assert_equal "GEN", witness.book_for("urn:cts:greekLit:tlg0527.tlg001.1st1K-grc1")
    assert_equal "EXO", witness.book_for("urn:cts:greekLit:tlg0527.tlg002.1st1K-grc1")
    assert_equal "lxx", witness.label
  end

  def test_single_document_form_still_answers_the_multi_document_readers
    witness = load_registry(VALID).work("nt").witnesses.first
    assert_equal %w[urn:nabu:proiel:greek-nt], witness.document_urns
    assert_nil witness.book_for("urn:nabu:proiel:greek-nt")
  end

  def test_witness_lookup_finds_a_documents_form_witness_by_any_of_its_urns
    work = load_registry(MULTI).work("ot")
    assert_equal "lxx", work.witness_for("urn:cts:greekLit:tlg0527.tlg002.1st1K-grc1").label
  end

  def test_documents_form_requires_a_label
    yaml = MULTI.sub(/- label: lxx\n\s+extractor/, "- extractor")
    error = assert_raises(Nabu::ValidationError) { load_registry(yaml) }
    assert_match(/label/, error.message)
  end

  def test_documents_form_refuses_the_proiel_citation_extractor
    yaml = MULTI.sub("extractor: cts-verse", "extractor: proiel-citation")
    error = assert_raises(Nabu::ValidationError) { load_registry(yaml) }
    assert_match(/proiel-citation/, error.message)
  end

  # The geldner-stanza extractor reads the passage's own annotations, so it
  # takes either form: a documents: map (its keys only label the books)
  # or a single document:.
  def test_geldner_stanza_takes_the_documents_form_and_the_single_form
    yaml = <<~YAML
      avesta:
        witnesses:
          - label: TITUS
            extractor: geldner-stanza
            documents:
              avest001: urn:nabu:titus-avestan:avest001
          - document: urn:nabu:cab-corpus:Y
            extractor: geldner-stanza
            books:
              V: VD
    YAML
    titus, cab = load_registry(yaml).work("avesta").witnesses
    assert_equal ["urn:nabu:titus-avestan:avest001"], titus.document_urns
    assert_equal "geldner-stanza", titus.extractor
    assert_equal "geldner-stanza", cab.extractor
    assert_equal "VD 1.1", cab.normalize_ref("V 1.1")
  end

  def test_cts_verse_requires_the_documents_form
    yaml = <<~YAML
      nt:
        witnesses:
          - document: urn:nabu:proiel:greek-nt
            extractor: cts-verse
    YAML
    error = assert_raises(Nabu::ValidationError) { load_registry(yaml) }
    assert_match(/cts-verse/, error.message)
    assert_match(/documents/, error.message)
  end

  def test_witness_with_both_document_and_documents_fails
    yaml = <<~YAML
      ot:
        witnesses:
          - document: urn:nabu:proiel:greek-nt
            label: x
            extractor: cts-verse
            documents:
              GEN: urn:cts:greekLit:tlg0527.tlg001.1st1K-grc1
    YAML
    error = assert_raises(Nabu::ValidationError) { load_registry(yaml) }
    assert_match(/document/, error.message)
  end

  def test_empty_documents_map_fails
    yaml = MULTI.sub(/documents:.*\z/m, "documents: {}\n")
    error = assert_raises(Nabu::ValidationError) { load_registry(yaml) }
    assert_match(/documents/, error.message)
  end

  def test_documents_values_must_be_urns
    yaml = MULTI.sub("urn:cts:greekLit:tlg0527.tlg002.1st1K-grc1", "not-a-urn")
    error = assert_raises(Nabu::ValidationError) { load_registry(yaml) }
    assert_match(/urn/, error.message)
  end

  def test_duplicate_urn_across_witness_forms_fails
    yaml = <<~YAML
      ot:
        witnesses:
          - document: urn:cts:greekLit:tlg0527.tlg001.1st1K-grc1
          - label: lxx
            extractor: cts-verse
            documents:
              GEN: urn:cts:greekLit:tlg0527.tlg001.1st1K-grc1
    YAML
    error = assert_raises(Nabu::ValidationError) { load_registry(yaml) }
    assert_match(/duplicate/, error.message)
  end

  # -- the shipped registry -----------------------------------------------------

  def test_shipped_registry_loads_the_five_way_nt_plus_oe_mark_and_the_biblical_trio
    path = File.join(Nabu::Config::PROJECT_ROOT, "config", "alignments.yml")
    registry = Nabu::AlignmentRegistry.load(path)
    work = registry.work("nt")
    refute_nil work, "config/alignments.yml must register the nt work"
    assert_equal %w[urn:nabu:proiel:greek-nt urn:nabu:proiel:latin-nt urn:nabu:proiel:gothic-nt
                    urn:nabu:proiel:armenian-nt urn:nabu:proiel:marianus],
                 work.witnesses.take(5).map(&:document_urn),
                 "the five-way NT flagship (P11-3) is the shipped proof"
    assert_equal ["wscp", "sblgnt", "vulgate (Clementine)", "WEB (English)",
                  "CCMH Assemanianus", "CCMH Marianus", "CCMH Savvina", "CCMH Zographensis",
                  "sahidica NT (Sahidic Coptic)", "bohairic NT (Bohairic Coptic)",
                  "Elizabeth Bible (Church Slavonic)", "TAGNT (amalgamated)"],
                 work.witnesses.drop(5).take(12).map(&:label),
                 "P12-1 adds the OE Mark witness (ISWOC wscp); P11-5 the SBLGNT and " \
                 "Vulgate NT witnesses; P11-8 the WEB English witness; P14-2 the four " \
                 "CCMH Old Church Slavonic gospel manuscripts; P17-1 the two Coptic " \
                 "NT witnesses (#14 sahidica nc, #15 bohairic attribution); P152 the " \
                 "Synodal Church Slavonic NT; then the TAGNT cross-edition Greek amalgam"
    assert_equal "urn:nabu:proiel:wscp", work.witnesses[5].document_urn,
                 "the P12-1 OE Gospel of Mark rides the shared urn:nabu:proiel: namespace"
    assert_includes work.witnesses[6].document_urns, "urn:nabu:sblgnt:mark"
    assert_equal "MARK", work.witnesses[6].book_for("urn:nabu:sblgnt:mark")
    assert_includes work.witnesses[7].document_urns, "urn:nabu:vulgate:mrk"
    assert_equal "MARK", work.witnesses[7].book_for("urn:nabu:vulgate:mrk")
    assert_includes work.witnesses[8].document_urns, "urn:nabu:eng-web:mrk"
    assert_equal "MARK", work.witnesses[8].book_for("urn:nabu:eng-web:mrk")
    # P14-2: CCMH Marianus (the alt-edition showcase — labelled apart from the
    # PROIEL "marianus" witness at index 4) maps the PROIEL book vocabulary
    # (MARK) onto the CCMH per-gospel urn (…:mar), one document per gospel.
    ccmh_marianus = work.witnesses[10]
    assert_equal "CCMH Marianus", ccmh_marianus.label
    assert_equal "cts-verse", ccmh_marianus.extractor
    assert_equal "MARK", ccmh_marianus.book_for("urn:nabu:ccmh:marianus:mar")
    assert_equal %w[urn:nabu:ccmh:marianus:mat urn:nabu:ccmh:marianus:mar
                    urn:nabu:ccmh:marianus:luk urn:nabu:ccmh:marianus:joh],
                 ccmh_marianus.document_urns, "all four gospels present in the manuscript"
    # P17-1: the two Coptic NT witnesses — work vocabulary onto the adapter's
    # per-book urns (chapter files merged to books), 27 books each.
    sahidica = work.witnesses[13]
    assert_equal "sahidica NT (Sahidic Coptic)", sahidica.label
    assert_equal "MARK", sahidica.book_for("urn:nabu:coptic-scriptorium:nt.mark.sahidica")
    assert_equal 27, sahidica.document_urns.size
    bohairic = work.witnesses[14]
    assert_equal "MARK", bohairic.book_for("urn:nabu:coptic-scriptorium:nt.mark.bohairic")
    assert_equal 27, bohairic.document_urns.size
  end

  # The Robinson–Pierpont Byzantine text and Tischendorf's eighth edition
  # follow the TAGNT amalgam: per-book Greek editions on the sblgnt stems.
  def test_shipped_nt_work_carries_the_byzantine_and_tischendorf_editions
    path = File.join(Nabu::Config::PROJECT_ROOT, "config", "alignments.yml")
    witnesses = Nabu::AlignmentRegistry.load(path).work("nt").witnesses
    byz = witnesses[17]
    tisch = witnesses[18]
    assert_equal ["RP Byzantine (2018)", "Tischendorf 8th"], [byz.label, tisch.label]
    assert_equal [27, 27], [byz.document_urns.size, tisch.document_urns.size]
    assert_equal "JOHN", byz.book_for("urn:nabu:rp-byzantine:john")
    assert_equal "PHILEM", tisch.book_for("urn:nabu:tischendorf:phlm")
  end

  # The CNTR witness layer: after the TAGNT amalgam, the Byzantine and
  # Tischendorf editions, the Syriac SyrNT and the Wulfila Gothic edition,
  # one single-document witness per CNTR manuscript (130 class 1 + 47
  # class 2 + 12 class 3), all on the default proiel-citation extractor
  # (per-word citation_part tokens).
  def test_shipped_nt_work_carries_the_cntr_witnesses
    path = File.join(Nabu::Config::PROJECT_ROOT, "config", "alignments.yml")
    witnesses = Nabu::AlignmentRegistry.load(path).work("nt").witnesses
    assert_equal "SyrNT (Syriac, SEDRA)", witnesses[19].label
    assert_equal "Wulfila (Gothic, Streitberg)", witnesses[20].label, "the last edition witness before the CNTR layer"
    cntr = witnesses.drop(21).first(189)
    assert_equal(["Biblia Medieval "] * 2, witnesses.drop(21 + 189).first(2).map { |w| w.label[0, 16] },
                 "the medieval Castilian manuscripts follow the CNTR layer")
    assert(witnesses.drop(21 + 189 + 2).all? { |w| w.label.start_with?("IGNTP ", "COMPAUL ") },
           "the eData deposit layers (IGNTP Greek and Coptic, COMPAUL Latin) close the work")
    assert(cntr.all? { |w| w.document_urn.start_with?("urn:nabu:cntr:") && w.extractor == "proiel-citation" })
    assert_equal ["CNTR P1", "urn:nabu:cntr:p1"], [cntr.first.label, cntr.first.document_urn]
    assert_equal "urn:nabu:cntr:p52", cntr.find { |w| w.label == "CNTR P52" }.document_urn
    assert_equal "urn:nabu:cntr:61709", cntr.find { |w| w.label == "CNTR TM 61709" }.document_urn
    assert_equal "urn:nabu:cntr:orig", cntr.find { |w| w.label == "CNTR Orig" }.document_urn
  end

  # The IGNTP Ephesians layer: one single-document witness per manuscript
  # of the deposit's 163 (six of them class nc per document), Liste order,
  # on the default proiel-citation extractor.
  def test_shipped_nt_work_carries_the_igntp_ephesians_witnesses
    path = File.join(Nabu::Config::PROJECT_ROOT, "config", "alignments.yml")
    igntp = Nabu::AlignmentRegistry.load(path).work("nt").witnesses.select { |w| w.label.start_with?("IGNTP Eph ") }
    assert_equal 163, igntp.size
    assert(igntp.all? { |w| w.document_urn.start_with?("urn:nabu:igntp:eph:") && w.extractor == "proiel-citation" })
    assert_equal ["IGNTP Eph P46", "urn:nabu:igntp:eph:p46"], [igntp.first.label, igntp.first.document_urn]
    assert_equal "urn:nabu:igntp:eph:075s", igntp.find { |w| w.label == "IGNTP Eph 075S" }.document_urn
    assert_equal "urn:nabu:igntp:eph:l2058", igntp.last.document_urn
    assert_equal %w[0320 1 33 665 1240 1837],
                 igntp.map { |w| w.label.delete_prefix("IGNTP Eph ") } & %w[1 33 665 0320 1240 1837],
                 "the six CC BY-NC-SA manuscripts are witnesses too, in Liste order"
  end

  # The IGNTP Galatians (227 — the zip's, GA 177 and 2892 among them),
  # Romans (166) and GA 655 (one witness per gospel) layers.
  def test_shipped_nt_work_carries_the_igntp_galatians_romans_and_ga655_witnesses
    path = File.join(Nabu::Config::PROJECT_ROOT, "config", "alignments.yml")
    witnesses = Nabu::AlignmentRegistry.load(path).work("nt").witnesses
    gal = witnesses.select { |w| w.label.start_with?("IGNTP Gal ") }
    rom = witnesses.select { |w| w.label.start_with?("IGNTP Rom ") }
    assert_equal [227, 166], [gal.size, rom.size]
    assert(gal.all? { |w| w.document_urn.start_with?("urn:nabu:igntp:gal:") && w.extractor == "proiel-citation" })
    assert_equal %w[urn:nabu:igntp:gal:p46 urn:nabu:igntp:rom:p10], [gal.first.document_urn, rom.first.document_urn]
    assert_equal %w[1523 1523S1 1523S2],
                 gal.map { |w| w.label.delete_prefix("IGNTP Gal ") }.grep(/\A1523/), "a supplement after its manuscript"
    gospels = %w[Matt Mark Luke John].map { |book| "IGNTP #{book} 655" }
    assert_equal %w[urn:nabu:igntp:matt:655 urn:nabu:igntp:mark:655 urn:nabu:igntp:luke:655 urn:nabu:igntp:john:655],
                 witnesses.select { |w| gospels.include?(w.label) }.map(&:document_urn)
  end

  # The COMPAUL Old Latin layer: 112 witnesses of four letters (1
  # Corinthians' malformed VL 77 left out), manuscripts first by VL number.
  def test_shipped_nt_work_carries_the_compaul_old_latin_witnesses
    path = File.join(Nabu::Config::PROJECT_ROOT, "config", "alignments.yml")
    compaul = Nabu::AlignmentRegistry.load(path).work("nt").witnesses.select { |w| w.label.start_with?("COMPAUL ") }
    assert_equal 112, compaul.size
    assert(compaul.all? { |w| w.document_urn.start_with?("urn:nabu:compaul:") && w.extractor == "proiel-citation" })
    assert_equal ["COMPAUL Rom VL 31", "urn:nabu:compaul:rom:vl31"], [compaul.first.label, compaul.first.document_urn]
    refute(compaul.any? { |w| w.document_urn == "urn:nabu:compaul:1cor:vl77" })
    assert_equal "urn:nabu:compaul:gal:amst", compaul.find { |w| w.label == "COMPAUL Gal AMst" }.document_urn
  end

  # The Coptic layer: 149 Sahidic John manuscripts (sa296's file, with a
  # copied header, left out) and 53 Pauline manuscript × book witnesses.
  def test_shipped_nt_work_carries_the_coptic_witnesses
    path = File.join(Nabu::Config::PROJECT_ROOT, "config", "alignments.yml")
    coptic = Nabu::AlignmentRegistry.load(path).work("nt").witnesses.select { |w| w.label.start_with?("IGNTP Coptic ") }
    assert_equal [202, 149], [coptic.size, coptic.count { |w| w.label.start_with?("IGNTP Coptic John ") }]
    assert(coptic.all? { |w| w.document_urn.start_with?("urn:nabu:igntp-coptic:") && w.extractor == "proiel-citation" })
    assert_equal "urn:nabu:igntp-coptic:gal:ly3", coptic.find { |w| w.label == "IGNTP Coptic Gal ly 3" }.document_urn
    refute(coptic.any? { |w| w.document_urn == "urn:nabu:igntp-coptic:john:sa296" })
  end

  def test_shipped_registry_loads_the_ot_work
    path = File.join(Nabu::Config::PROJECT_ROOT, "config", "alignments.yml")
    work = Nabu::AlignmentRegistry.load(path).work("ot")
    refute_nil work, "config/alignments.yml must register the ot work (P11-5)"
    labels = work.witnesses.map(&:label)
    # The medieval Castilian manuscripts (biblia-medieval) form one block,
    # one witness per manuscript, between the Bohairic and Slavonic legs.
    castilian, labels = labels.partition { |label| label.start_with?("Biblia Medieval ") }
    assert_equal 23, castilian.size
    assert_equal castilian, work.witnesses.map(&:label)[-24..-2]
    assert_equal ["LXX (Swete, First1K)", "vulgate (Clementine)", "OSHB (WLC, Masoretic)",
                  "BHSA (ETCBC, Masoretic)", "MAM (Miqra according to the Masorah)",
                  "TAHOT (STEPBible, Masoretic)", "WEB (English)",
                  "Targum (Onkelos/Jonathan/Writings)", "Peshitta (Syriac, ETCBC)",
                  "Bohairic OT (Coptic Scriptorium)", "Field's Hexapla (Greek versions, Masoretic numbering)",
                  "Elizabeth Bible (Church Slavonic)"], labels,
                 "P26-3 adds the Masoretic witness, P30-4 the second MT leg (BHSA), P30-3 " \
                 "the Aramaic Targum leg, P31-4 the Syriac Peshitta leg, P145 the Bohairic " \
                 "Coptic leg, P152 the Church Slavonic leg — align GEN 1.1 spans MT/MT2/LXX/" \
                 "Vulgate/English/Targum/Peshitta/Bohairic/Slavonic"
    lxx = work.witnesses.first
    assert_equal "GEN", lxx.book_for("urn:cts:greekLit:tlg0527.tlg001.1st1K-grc1")
    assert_equal "PSA", lxx.book_for("urn:cts:greekLit:tlg0527.tlg027.1st1K-grc1")
    vulgate = work.witnesses[1]
    assert_equal "GEN", vulgate.book_for("urn:nabu:vulgate:gen")
    assert_equal "JER", lxx.book_for("urn:cts:greekLit:tlg0527.tlg049.1st1K-grc1"), "the Swete JER stays"
    web = work.witnesses[6] # BHSA, MAM and TAHOT sit between OSHB and WEB
    mam = work.witnesses[4]
    assert_equal "GEN", mam.book_for("urn:nabu:mam:gen"), "the MAM leg carries oshb's book map"
    assert_equal work.witnesses[2].documents.values.sort, mam.documents.values.sort,
                 "same conservative holdouts as OSHB"
    assert_equal "TAHOT (STEPBible, Masoretic)", work.witnesses[5].label
    assert_equal "JON", web.book_for("urn:nabu:eng-web:jon"), "P11-8 adds the WEB English OT witness"
  end

  # The Clementine Vulgate numbers Jeremiah in the HEBREW chapter order;
  # the ot work's JER token speaks Swete's GREEK order (the oracles against
  # the nations sit at LXX 25-31, MT 46-51), so from chapter 25 on the same
  # number names a different text — measured: Vulgate ch. 27 = 22 verses vs
  # Swete 46, ch. 46 = 28 vs 8. The Vulgate's Jeremias is held out (the
  # registry's numbering remap is witness-global, so no chapter-scoped fix
  # exists); JER aligns only where a Greek-order witness stands.
  def test_shipped_ot_vulgate_holds_out_hebrew_ordered_jeremiah
    path = File.join(Nabu::Config::PROJECT_ROOT, "config", "alignments.yml")
    work = Nabu::AlignmentRegistry.load(path).work("ot")
    vulgate = work.witnesses.find { |witness| witness.label == "vulgate (Clementine)" }
    assert_nil vulgate.book_for("urn:nabu:vulgate:jer"), "the Hebrew-order Jeremias must not ride the JER token"
    refute_includes vulgate.documents.values, "JER"
    assert_equal "LAM", vulgate.book_for("urn:nabu:vulgate:lam"), "only Jeremiah holds out"
    assert_nil work.witness_for("urn:nabu:vulgate:jer")
  end

  def test_shipped_ot_targum_witness_mirrors_the_oshb_holdouts
    path = File.join(Nabu::Config::PROJECT_ROOT, "config", "alignments.yml")
    work = Nabu::AlignmentRegistry.load(path).work("ot")
    targum = work.witnesses.find { |witness| witness.label == "Targum (Onkelos/Jonathan/Writings)" }
    refute_nil targum, "P30-3: the ot hub's Aramaic leg"
    assert_equal "cts-verse", targum.extractor
    assert_equal "GEN", targum.book_for("urn:nabu:sefaria:onkelos-genesis:onkelos-genesis"),
                 "Torah = Onkelos (the PD plain edition; the Taj vocalization stays per-witness)"
    assert_equal "OBA", targum.book_for("urn:nabu:sefaria:targum-jonathan-on-obadiah:mikraot-gedolot")
    assert_equal "RUT", targum.book_for("urn:nabu:sefaria:aramaic-targum-to-ruth:mikraot-gedolot")
    oshb = work.witnesses.find { |witness| witness.label == "OSHB (WLC, Masoretic)" }
    assert_equal oshb.documents.values.sort, targum.documents.values.sort,
                 "the Targums carry the Masoretic versification (Joel 4ch/Malachi 3ch verified), " \
                 "so the token map mirrors the OSHB witness's conservative holdouts EXACTLY"
    assert_nil targum.numbering, "no remap — the map only holds MT-stable books"
  end

  def test_shipped_ot_oshb_witness_maps_conservatively_with_the_holdouts_absent
    path = File.join(Nabu::Config::PROJECT_ROOT, "config", "alignments.yml")
    work = Nabu::AlignmentRegistry.load(path).work("ot")
    oshb = work.witnesses.find { |witness| witness.label == "OSHB (WLC, Masoretic)" }
    refute_nil oshb
    assert_equal "cts-verse", oshb.extractor
    assert_equal "GEN", oshb.book_for("urn:nabu:oshb:gen"), "align GEN 1.1 goes three-legged"
    assert_equal "2KI", oshb.book_for("urn:nabu:oshb:2kgs")
    assert_equal 29, oshb.document_urns.size, "29 of 39 books map; the rest attest per-witness"
    tokens = oshb.documents.values
    # The survey's conservative holdouts (LXX reorderings): JER, DAN (the
    # DAN-3 additions — numbering: is witness-global, so the whole book
    # holds out), 1KI. Measured at packet time: PRO/JOL/MAL chapter grids
    # diverge (MT 31/4/3 vs Swete 29/3/4). No work token: EZR/NEH/ECC.
    %w[JER DAN 1KI PRO JOL MAL PSA ECC EZR NEH].each do |token|
      refute_includes tokens, token, "#{token} must not be mapped (holdout / no-token / psalms work)"
    end
    assert_nil oshb.numbering, "the ot witness carries NO numbering remap — chapters are native"
  end

  def test_shipped_ot_bhsa_witness_reuses_the_oshb_conservative_map_verbatim
    path = File.join(Nabu::Config::PROJECT_ROOT, "config", "alignments.yml")
    work = Nabu::AlignmentRegistry.load(path).work("ot")
    oshb = work.witnesses.find { |witness| witness.label == "OSHB (WLC, Masoretic)" }
    bhsa = work.witnesses.find { |witness| witness.label == "BHSA (ETCBC, Masoretic)" }
    refute_nil bhsa, "P30-4 registers the second MT leg"
    assert_equal "cts-verse", bhsa.extractor
    # Same WLC text, same Masoretic versification: the book map must be
    # oshb's — same 29 tokens, same holdouts — with bhsa urns.
    assert_equal oshb.documents.values.sort, bhsa.documents.values.sort
    assert_equal "GEN", bhsa.book_for("urn:nabu:bhsa:gen"), "align GEN 1.1 goes four-legged"
    assert_nil bhsa.numbering
  end

  def test_shipped_ot_peshitta_witness_mirrors_the_oshb_holdouts
    path = File.join(Nabu::Config::PROJECT_ROOT, "config", "alignments.yml")
    work = Nabu::AlignmentRegistry.load(path).work("ot")
    peshitta = work.witnesses.find { |witness| witness.label == "Peshitta (Syriac, ETCBC)" }
    refute_nil peshitta, "P31-4: the ot hub's Syriac leg — the seventh"
    assert_equal "cts-verse", peshitta.extractor
    assert_equal "GEN", peshitta.book_for("urn:nabu:peshitta:gn"), "align GEN 1.1 goes seven-legged"
    assert_equal "2KI", peshitta.book_for("urn:nabu:peshitta:rg2")
    assert_equal "LAM", peshitta.book_for("urn:nabu:peshitta:thr"), "upstream's Threni siglum"
    oshb = work.witnesses.find { |witness| witness.label == "OSHB (WLC, Masoretic)" }
    assert_equal oshb.documents.values.sort, peshitta.documents.values.sort,
                 "the Peshitta carries the Masoretic versification (MEASURED at packet time: " \
                 "chapter census over all 39 protocanonical books, Joel 4ch/Malachi 3ch/Jonah " \
                 "1:16+2:11), so the token map mirrors the OSHB conservative holdouts EXACTLY"
    assert_nil peshitta.numbering, "no remap — the map only holds MT-stable books"
    tahot = work.witnesses.find { |witness| witness.label == "TAHOT (STEPBible, Masoretic)" }
    assert_equal(oshb.documents.transform_keys { |urn| urn.sub(":oshb:", ":stepbible-tahot:") },
                 tahot.documents, "TAHOT is keyed on the Hebrew refs, so it takes OSHB's map verbatim")
  end

  def test_shipped_registry_loads_the_psalms_work_with_the_web_numbering_remap
    path = File.join(Nabu::Config::PROJECT_ROOT, "config", "alignments.yml")
    work = Nabu::AlignmentRegistry.load(path).work("psalms")
    refute_nil work, "config/alignments.yml must register the psalms work (P13-5)"
    assert_equal ["LXX (Swete, First1K)", "vulgate (Clementine)", "WEB (English)",
                  "OSHB (WLC, Masoretic)", "BHSA (ETCBC, Masoretic)",
                  "MAM (Miqra according to the Masorah)", "TAHOT (STEPBible, Masoretic)",
                  "Targum (Psalms)",
                  "Peshitta (Syriac, ETCBC)", "Sahidic psalter (CoptOT, Coptic Scriptorium)",
                  "Elizabeth Bible (Church Slavonic)"],
                 work.witnesses.map(&:label).take(11),
                 "P26-3 adds the MT psalter, P30-4 the BHSA psalter (same remap), P30-3 the " \
                 "Psalms Targum, P31-4 the Peshitta psalter (same remap again); the OE Paris " \
                 "Psalter stays deferred (line grain)"
    castilian = work.witnesses.drop(11)
    assert_equal "Field's Hexapla (Greek versions, Masoretic numbering)", castilian.pop.label,
                 "Field's Hexapla psalter closes the list, on the Masoretic remap"
    assert_equal 8, castilian.size, "then the eight medieval Castilian psalters"
    assert(castilian.all? { |w| w.label.start_with?("Biblia Medieval ") && w.numbering.system == "Hebrew (Masoretic)" })
    lxx, vulgate, web, oshb, bhsa, mam, tahot, targum, peshitta = work.witnesses
    assert_equal "PSA", lxx.book_for("urn:cts:greekLit:tlg0527.tlg027.1st1K-grc1")
    assert_nil lxx.numbering, "the LXX Greek numbering IS the work vocabulary"
    assert_equal "PSA", vulgate.book_for("urn:nabu:vulgate:psa")
    assert_nil vulgate.numbering, "the Gallican Vulgate is Greek-numbered too"
    assert_equal "Hebrew (Masoretic)", web.numbering.system, "the WEB psalter is remapped from Hebrew"
    assert_equal "PSA 22.1", web.normalize_ref("PSA 23.1"), "Hebrew 23 = Greek 22 (the shepherd psalm)"
    assert_nil web.normalize_ref("PSA 116.1"), "an LXX split-psalm is dropped, never false-aligned"
    # P26-3: the MT psalter rides the SAME P13-5 concordance verbatim — the
    # WEB witness's "Hebrew numbering" IS the Masoretic scheme.
    assert_equal "PSA", oshb.book_for("urn:nabu:oshb:ps")
    assert_equal "Hebrew (Masoretic)", oshb.numbering.system
    assert_equal web.numbering, oshb.numbering, "the P13-5 table is reused VERBATIM"
    assert_equal "PSA 22.1", oshb.normalize_ref("PSA 23.1"), "the shepherd psalm aligns MT-beside-LXX"
    assert_nil oshb.normalize_ref("PSA 9.1"), "an LXX join-psalm is dropped, never false-aligned"
    # P30-4: the BHSA psalter — the second MT leg, same Masoretic scheme,
    # same P13-5 concordance verbatim.
    assert_equal "PSA", bhsa.book_for("urn:nabu:bhsa:ps")
    assert_equal oshb.numbering, bhsa.numbering, "the P13-5 table is reused VERBATIM for BHSA too"
    # The MAM psalter (BHS numbering) — the same concordance once more.
    assert_equal "PSA", mam.book_for("urn:nabu:mam:ps")
    assert_equal oshb.numbering, mam.numbering, "the table is reused VERBATIM for MAM"
    assert_equal "PSA", tahot.book_for("urn:nabu:stepbible-tahot:ps")
    assert_equal oshb.numbering, tahot.numbering, "TAHOT's psalter is Hebrew-keyed: the same remap"
    # P30-3: the Psalms Targum translates the MT psalter — the same table again.
    assert_equal "PSA", targum.book_for("urn:nabu:sefaria:aramaic-targum-to-psalms:mikraot-gedolot")
    assert_equal web.numbering, targum.numbering, "the P13-5 table is reused VERBATIM again"
    assert_equal "PSA 22.1", targum.normalize_ref("PSA 23.1")
    # P31-4: the Peshitta psalter — measured Hebrew-numbered (150 psalms,
    # Ps 22 opens at verse 2 with "my God, my God") — the same table, fifth reuse.
    assert_equal "PSA", peshitta.book_for("urn:nabu:peshitta:ps")
    assert_equal web.numbering, peshitta.numbering, "the P13-5 table is reused VERBATIM for the Peshitta"
    assert_equal "PSA 22.1", peshitta.normalize_ref("PSA 23.1"), "the shepherd psalm aligns Syriac-beside-LXX"
  end

  # The Sahidic psalter is GREEK-numbered (measured against the held
  # catalog: 137 of 151 psalms carry Swete's exact verse set, Ps 22.1 is
  # the shepherd verse, Ps 9 and 113 are the LXX joins) — so it aligns
  # directly, no remap. The Bohairic psalter (0 of 151 exact: a title
  # verse 0 and drifting verse divisions) and both Coptic Jeremiahs stay
  # out of the hub.
  def test_shipped_psalms_work_carries_the_sahidic_psalter_greek_numbered
    path = File.join(Nabu::Config::PROJECT_ROOT, "config", "alignments.yml")
    registry = Nabu::AlignmentRegistry.load(path)
    sahidic = registry.work("psalms").witness_for("urn:nabu:coptic-scriptorium:ot.pss.coptot")
    refute_nil sahidic
    assert_equal "cts-verse", sahidic.extractor
    assert_equal "PSA", sahidic.book_for("urn:nabu:coptic-scriptorium:ot.pss.coptot")
    assert_nil sahidic.numbering, "Greek numbering IS the work vocabulary"
    assert_equal "PSA 22.1", sahidic.normalize_ref("PSA 22.1")
    %w[ot.pss.bohairic_ed ot.jer.coptot ot.jer.bohairic_ed].each do |tail|
      urn = "urn:nabu:coptic-scriptorium:#{tail}"
      assert_nil(registry.works.find { |work| work.witness_for(urn) }, "#{tail} stays out of the hub")
    end
  end

  # The Bohairic OT (Coptic Scriptorium's bohairic.ot, attribution class)
  # joins the ot work for the 20 books its versification spot-check passed
  # (2026-10-27, read-only against the held catalog). It cites the
  # Greek/Vulgate scheme where the MT splits (Jonah 2.1 is the fish
  # verse; Joel 3 and Malachi 4 chapters), so it aligns directly beside
  # Swete, no remap. Held out with evidence beside the entry: LAM (its
  # ch. 3 acrostic drifts against every witness), DAN (its own 19-chapter
  # sectioning), plus the P144 holdouts (JER here, the psalter in the
  # psalms work). The standalone gold Jonah (ot.Jonah.bohairic_ed)
  # stays out under the one-witness-per-edition rule.
  BOHAIRIC_OT_BOOKS = {
    "GEN" => "gen", "EXO" => "exod", "LEV" => "lev", "NUM" => "num", "DEU" => "deut",
    "JOB" => "job", "HOS" => "hos", "AMO" => "amos", "MIC" => "mic", "JOL" => "joel",
    "OBA" => "obad", "JON" => "jonah", "NAM" => "nah", "HAB" => "hab", "ZEP" => "zeph",
    "HAG" => "hag", "ZEC" => "zach", "MAL" => "mal", "ISA" => "isa", "EZK" => "ezek"
  }.freeze

  def test_shipped_ot_work_carries_the_bohairic_ot_on_the_spot_checked_books
    path = File.join(Nabu::Config::PROJECT_ROOT, "config", "alignments.yml")
    registry = Nabu::AlignmentRegistry.load(path)
    work = registry.work("ot")
    bohairic = work.witnesses.find { |witness| witness.label == "Bohairic OT (Coptic Scriptorium)" }
    refute_nil bohairic, "the Bohairic OT is an ot-work witness"
    assert_equal "cts-verse", bohairic.extractor
    assert_nil bohairic.numbering, "Greek/Vulgate-scheme numbering IS the work vocabulary"
    expected = BOHAIRIC_OT_BOOKS.to_h { |token, tail| ["urn:nabu:coptic-scriptorium:ot.#{tail}.bohairic_ed", token] }
    assert_equal expected, bohairic.documents
    labels = work.witnesses.map(&:label)
    bohairic_at = labels.index("Bohairic OT (Coptic Scriptorium)")
    assert_equal "Peshitta (Syriac, ETCBC)", labels[bohairic_at - 1], "the Bohairic column follows the Peshitta"
    assert_equal "Field's Hexapla (Greek versions, Masoretic numbering)", labels[bohairic_at + 1],
                 "Field's Hexapla follows the Bohairic"
    assert labels[bohairic_at + 2].start_with?("Biblia Medieval "), "then the Castilian block"
  end

  # The Elizabeth Bible (P152, getBible csielizabeth) joins all three works.
  # Synodal versification cites the Greek/Vulgate scheme where the MT
  # splits (Jonah 2.1 the fish verse, Joel 3 and Malachi 4 chapters, Greek
  # psalm numbering), so no witness carries a remap. The spot-check
  # (2026-11-02, read-only against the held catalog) held out the MT-order
  # books (1KI, JER, PRO), DAN (Bel opens a verse early), 1ES and SIR
  # (verse drift), LJE (Swete's flat refs); PrMan/Ezra/Neh/Eccl carry no token.
  ELIZABETH_OT_TOKENS = %w[GEN EXO LEV NUM DEU JOS JDG RUT 1SA 2SA 2KI 1CH 2CH EST TOB JDT JOB SNG
                           WIS ISA LAM BAR EZK HOS JOL AMO OBA JON MIC NAM HAB ZEP HAG ZEC MAL 1MA 2MA].freeze

  def test_shipped_registry_carries_the_elizabeth_bible_in_all_three_works
    path = File.join(Nabu::Config::PROJECT_ROOT, "config", "alignments.yml")
    registry = Nabu::AlignmentRegistry.load(path)
    label = "Elizabeth Bible (Church Slavonic)"
    nt, ot, psalms = %w[nt ot psalms].map { |id| registry.work(id).witnesses.find { |w| w.label == label } }
    [nt, ot, psalms].each do |witness|
      refute_nil witness
      assert_equal "cts-verse", witness.extractor
      assert_nil witness.numbering, "Greek/Vulgate-scheme numbering IS the work vocabulary"
    end
    assert_equal 27, nt.document_urns.size
    assert_equal "ROM", nt.book_for("urn:nabu:elizabeth-bible:rom")
    assert_equal ELIZABETH_OT_TOKENS.sort, ot.documents.values.sort
    assert_equal "JON", ot.book_for("urn:nabu:elizabeth-bible:jonah")
    assert_equal "PSA", psalms.book_for("urn:nabu:elizabeth-bible:ps")
    assert_equal label, registry.work("ot").witnesses.last.label, "the Slavonic column closes the ot work"
  end

  def test_elizabeth_bible_holdouts_stay_out_of_the_hub
    path = File.join(Nabu::Config::PROJECT_ROOT, "config", "alignments.yml")
    registry = Nabu::AlignmentRegistry.load(path)
    %w[1kgs jer prov dan 1esd sir epjer prman ezra neh eccl].each do |tail|
      urn = "urn:nabu:elizabeth-bible:#{tail}"
      assert_nil(registry.works.find { |work| work.witness_for(urn) }, "#{tail} stays out of the hub")
    end
  end

  def test_bohairic_ot_holdouts_stay_out_of_the_hub
    path = File.join(Nabu::Config::PROJECT_ROOT, "config", "alignments.yml")
    registry = Nabu::AlignmentRegistry.load(path)
    %w[ot.lam.bohairic_ed ot.dan.bohairic_ed ot.jer.bohairic_ed ot.pss.bohairic_ed
       ot.Jonah.bohairic_ed].each do |tail|
      urn = "urn:nabu:coptic-scriptorium:#{tail}"
      assert_nil(registry.works.find { |work| work.witness_for(urn) }, "#{tail} stays out of the hub")
    end
  end

  # -- ref normalization (the fold-both-sides contract, §10) -------------------

  def test_normalize_ref_folds_case_whitespace_and_colon
    assert_equal "MARK 2.3", Nabu::AlignmentRegistry.normalize_ref("Mark 2:3")
    assert_equal "MARK 2.3", Nabu::AlignmentRegistry.normalize_ref("  mark   2.3 ")
    assert_equal "1COR 13.4", Nabu::AlignmentRegistry.normalize_ref("1Cor 13:4")
  end

  def test_normalize_ref_passes_non_verse_refs_through_folded
    # Gothic reality: "MARK Incipit.0" — non-numeric refs stay addressable.
    assert_equal "MARK INCIPIT.0", Nabu::AlignmentRegistry.normalize_ref("Mark Incipit.0")
    assert_equal "1.1", Nabu::AlignmentRegistry.normalize_ref("1.1")
  end

  def test_normalize_ref_of_blank_is_nil
    assert_nil Nabu::AlignmentRegistry.normalize_ref("  ")
    assert_nil Nabu::AlignmentRegistry.normalize_ref(nil)
  end

  def test_witness_ref_applies_book_aliases_after_the_fold
    work = load_registry(VALID).work("nt")
    witness = work.witness_for("urn:nabu:proiel:marianus")
    assert_equal "MARK 2.3", witness.normalize_ref("Mk 2:3")
    # Unaliased books pass through the plain fold.
    assert_equal "MATT 1.1", witness.normalize_ref("MATT 1.1")
  end

  # -- numbering remap (P13-5): the Psalms versification divergence ------------

  NUMBERING = <<~YAML
    psalms:
      witnesses:
        - label: WEB (English)
          extractor: cts-verse
          numbering:
            system: "Hebrew (Masoretic)"
            ranges:
              - { from: 1, to: 8, shift: 0 }
              - { from: 11, to: 113, shift: -1 }
              - { from: 117, to: 146, shift: -1 }
              - { from: 148, to: 150, shift: 0 }
          documents:
            PSA: urn:nabu:eng-web:psa
  YAML

  def test_numbering_remaps_the_leading_psalm_number_into_the_work_vocabulary
    witness = load_registry(NUMBERING).work("psalms").witnesses.first
    assert_equal "Hebrew (Masoretic)", witness.numbering.system
    # Hebrew 23.1 = Greek 22.1 (the shepherd verse); the verse tail rides along.
    assert_equal "PSA 22.1", witness.normalize_ref("PSA 23.1")
    assert_equal "PSA 116.5", witness.normalize_ref("PSA 117.5")
    # Identity spans pass through.
    assert_equal "PSA 1.1", witness.normalize_ref("PSA 1.1")
    assert_equal "PSA 150.6", witness.normalize_ref("PSA 150.6")
  end

  def test_numbering_drops_a_psalm_no_range_covers
    witness = load_registry(NUMBERING).work("psalms").witnesses.first
    # The LXX join/split psalms (Hebrew 9, 10, 114, 115, 116, 147) map onto no
    # single Greek number — dropped (nil), so the indexer never indexes them.
    assert_nil witness.normalize_ref("PSA 9.2")
    assert_nil witness.normalize_ref("PSA 116.1")
    assert_nil witness.normalize_ref("PSA 147.3")
  end

  def test_witness_without_numbering_has_a_nil_numbering
    assert_nil load_registry(VALID).work("nt").witnesses.first.numbering
  end

  # -- cite_prefix: a witness citing its numbers behind a letter ---------------

  def test_cite_prefix_is_read_and_absent_means_none
    yaml = <<~YAML
      kokinshu:
        witnesses:
          - label: kokubunken
            extractor: cts-verse
            cite_prefix: "n"
            documents:
              KOKIN: urn:nabu:kokubunken:kokin
    YAML
    assert_equal "n", load_registry(yaml).work("kokinshu").witnesses.first.cite_prefix
    assert_nil load_registry(VALID).work("nt").witnesses.first.cite_prefix
  end

  def test_cite_prefix_must_be_a_non_empty_string
    yaml = <<~YAML
      kokinshu:
        witnesses:
          - label: kokubunken
            extractor: cts-verse
            cite_prefix: 7
            documents:
              KOKIN: urn:nabu:kokubunken:kokin
    YAML
    error = assert_raises(Nabu::ValidationError) { load_registry(yaml) }
    assert_match(/cite_prefix/, error.message)
  end

  def test_shipped_registry_aligns_the_two_kokinshu_witnesses_by_poem_number
    path = File.join(Nabu::Config::PROJECT_ROOT, "config", "alignments.yml")
    work = Nabu::AlignmentRegistry.load(path).work("kokinshu")
    refute_nil work
    assert_equal [%w[urn:nabu:hachidaishu:kokinshu], %w[urn:nabu:kokubunken:kokin]],
                 work.witnesses.map(&:document_urns)
    assert_equal [nil, "n"], work.witnesses.map(&:cite_prefix)
  end

  def test_numbering_needs_a_system_label_and_ranges
    yaml = <<~YAML
      psalms:
        witnesses:
          - label: web
            extractor: cts-verse
            numbering:
              ranges:
                - { from: 1, to: 8, shift: 0 }
            documents:
              PSA: urn:nabu:eng-web:psa
    YAML
    error = assert_raises(Nabu::ValidationError) { load_registry(yaml) }
    assert_match(/numbering must be a mapping/, error.message)
  end

  def test_numbering_range_needs_integer_bounds
    yaml = <<~YAML
      psalms:
        witnesses:
          - label: web
            extractor: cts-verse
            numbering:
              system: Hebrew
              ranges:
                - { from: 1, to: eight, shift: 0 }
            documents:
              PSA: urn:nabu:eng-web:psa
    YAML
    error = assert_raises(Nabu::ValidationError) { load_registry(yaml) }
    assert_match(/numbering range/, error.message)
  end
end
