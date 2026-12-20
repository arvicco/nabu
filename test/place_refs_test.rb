# frozen_string_literal: true

require "test_helper"

# Nabu::PlaceRefs (P63-4) — the one place_ref reader: verbatim upstream URL
# spellings and the Dp-b namespaced mints parse through ONE seam; measured
# malformations (multi-URL fields, scheme variants, the text-URL stray)
# behave honestly.
class PlaceRefsTest < Minitest::Test
  def test_a_single_pleiades_url_in_either_scheme
    %w[https://pleiades.stoa.org/places/462281 http://pleiades.stoa.org/places/462281/].each do |ref|
      assert_equal [%w[pleiades 462281]], Nabu::PlaceRefs.ids(ref)
    end
  end

  def test_the_measured_multi_url_field_splits_into_every_claim
    ref = "https://pleiades.stoa.org/places/727105 https://www.trismegistos.org/place/2711"
    assert_equal [%w[pleiades 727105], %w[tm 2711]], Nabu::PlaceRefs.ids(ref)
  end

  def test_namespaced_mints_parse_as_their_own_tokens
    assert_equal [%w[tm 2788]], Nabu::PlaceRefs.ids("tm:2788")
    assert_equal [%w[pleiades 433078]], Nabu::PlaceRefs.ids("pleiades:433078")
    assert_equal [%w[cigs GIR], %w[pleiades 912855]], Nabu::PlaceRefs.ids("cigs:GIR pleiades:912855"),
                 "cigs mints parse despite having no URL spelling"
    assert_equal [%w[chgis hvd_167661]], Nabu::PlaceRefs.ids("chgis:hvd_167661"),
                 "chgis joined the mint namespaces when nabu-places minted it (2026-09-11)"
    assert_equal [%w[nrct 010000040000]], Nabu::PlaceRefs.ids("nrct:010000040000"),
                 "nrct joined the mint namespaces with its nabu-places mint (2026-09-29)"
    assert_equal [%w[thurayya BAGHDAD_443E333N_S]], Nabu::PlaceRefs.ids("thurayya:BAGHDAD_443E333N_S"),
                 "thurayya joined with its nabu-places mint (2026-10-10)"
    assert_equal [%w[wikidata Q84]], Nabu::PlaceRefs.ids("wikidata:Q84"),
                 "wikidata joined with the eebo imprint-towns mint (2026-10-20)"
    assert_equal [%w[tgn 7011781]], Nabu::PlaceRefs.ids("tgn:7011781"),
                 "tgn joined with the eebo imprint-towns mint (2026-10-20)"
  end

  def test_an_unknown_mint_namespace_yields_nothing_never_guessed
    assert_empty Nabu::PlaceRefs.ids("riig:153")
  end

  def test_the_text_url_stray_yields_nothing_for_its_token
    ref = "https://www.trismegistos.org/place/34 https://www.trismegistos.org/text/392592"
    assert_equal [%w[tm 34]], Nabu::PlaceRefs.ids(ref)
  end

  def test_geonames_urls_parse_with_and_without_sws_host
    assert_equal [%w[geonames 3180985]], Nabu::PlaceRefs.ids("https://sws.geonames.org/3180985")
    assert_equal [%w[geonames 6543607]], Nabu::PlaceRefs.ids("https://www.geonames.org/6543607")
  end

  def test_the_measured_doubled_geonames_malformation_still_yields_the_id_once
    ref = "https://sws.geonames.org/https://sws.geonames.org/6543607"
    assert_equal [%w[geonames 6543607]], Nabu::PlaceRefs.ids(ref)
  end

  def test_nil_and_junk_are_empty
    assert_empty Nabu::PlaceRefs.ids(nil)
    assert_empty Nabu::PlaceRefs.ids("Segesta")
  end

  def test_ids_in_filters_one_namespace
    ref = "https://pleiades.stoa.org/places/991398 https://www.trismegistos.org/place/2983 " \
          "https://www.trismegistos.org/place/1281"
    assert_equal %w[2983 1281], Nabu::PlaceRefs.ids_in(ref, "tm")
    assert_equal %w[991398], Nabu::PlaceRefs.ids_in(ref, "pleiades")
  end

  # -- ref_globs (P75 C-1): the SQL-side spelling lane ---------------------
  # The globs are matched by SQLite against the SPACE-PADDED ref
  # (' ' || place_ref || ' '); pin the boundary semantics against the real
  # glob() engine, never a Ruby approximation.

  def glob_match?(ref, namespace, id)
    db = Sequel.sqlite
    Nabu::PlaceRefs.ref_globs(namespace, id).any? do |pattern|
      db.get(Sequel.function(:glob, pattern, " #{ref} ")) == 1
    end
  ensure
    db&.disconnect
  end

  def test_ref_globs_match_every_url_spelling_ids_accepts
    assert glob_match?("https://pleiades.stoa.org/places/462281", "pleiades", "462281")
    assert glob_match?("http://pleiades.stoa.org/places/462281/", "pleiades", "462281")
    assert glob_match?("https://www.trismegistos.org/place/2711", "tm", "2711")
    assert glob_match?("https://www.trismegistos.org/geo/detail/2711", "tm", "2711")
    assert glob_match?("https://sws.geonames.org/3180985", "geonames", "3180985")
  end

  def test_ref_globs_match_the_mint_spelling_as_its_own_token
    assert glob_match?("cigs:GIR pleiades:912855", "cigs", "GIR")
    assert glob_match?("tm:2788", "tm", "2788")
  end

  def test_ref_globs_never_substring_match_a_longer_id
    refute glob_match?("https://www.trismegistos.org/place/28100", "tm", "2810"),
           "a URL id must end at a non-digit boundary"
    refute glob_match?("tm:28100", "tm", "2810"), "a mint is its own whole token"
    refute glob_match?("cigs:GIRSU", "cigs", "GIR")
  end

  # -- syriaca: the Syriac Gazetteer's place URIs and mints --------------------

  def test_syriaca_place_uris_parse_in_every_spelling
    %w[http://syriaca.org/place/78 https://syriaca.org/place/78 http://syriaca.org/place/78/tei
       syriaca:78].each do |ref|
      assert_equal [%w[syriaca 78]], Nabu::PlaceRefs.ids(ref), ref
    end
  end

  def test_syriaca_person_and_work_uris_are_not_places
    assert_empty Nabu::PlaceRefs.ids("http://syriaca.org/person/10 http://syriaca.org/work/8503")
  end

  def test_ref_globs_match_syriaca_urls_and_never_a_longer_id
    assert glob_match?("http://syriaca.org/place/78", "syriaca", "78")
    assert glob_match?("syriaca:78", "syriaca", "78")
    refute glob_match?("http://syriaca.org/place/781", "syriaca", "78")
  end
end
