# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# PaasonenMw adapter tests: Paasonen's Mordwinisches Wörterbuch in the
# EMERALD XML, one file read as two shelves (Erzya, Moksha). Dictionary
# sources skip the passage conformance suite (the baxter-sagart
# precedent); the fixture is nine real macro articles cut verbatim from
# the upstream file (test/fixtures/paasonen-mw/README.md).
class PaasonenMwTest < Minitest::Test
  FIXTURES = Nabu::TestSupport.fixtures("paasonen-mw")
  KLASS = Nabu::Adapters::PaasonenMw

  def adapter = KLASS.new

  def shelf(slug)
    @shelves ||= adapter.discover(FIXTURES).to_h { |ref| [ref.metadata["dictionary"], adapter.parse(ref)] }
    @shelves.fetch(slug)
  end

  def entry(slug, id) = shelf(slug).entries.find { |e| e.entry_id == id } || flunk("#{slug} #{id} missing")

  def test_manifest_quotes_the_societys_open_access_statement
    manifest = KLASS.manifest
    assert_equal "paasonen-mw", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(/provides open access to the raw version/, manifest.license)
    assert_match(/Paasonen/, manifest.license)
    assert_equal :dictionary, KLASS.content_kind
  end

  def test_one_file_two_shelves_by_language
    refs = adapter.discover(FIXTURES).to_a
    assert_equal ["paasonen-mw-myv:mordwinisches_woerterbuch_all.xml",
                  "paasonen-mw-mdf:mordwinisches_woerterbuch_all.xml"], refs.map(&:id)
    assert_equal "myv", shelf("paasonen-mw-myv").language
    assert_equal "mdf", shelf("paasonen-mw-mdf").language
    assert_equal 0, adapter.discovery_skips(FIXTURES).unrecognized
  end

  def test_entry_counts_skip_blocks_that_record_no_form
    assert_equal 55, shelf("paasonen-mw-myv").count
    assert_equal 28, shelf("paasonen-mw-mdf").count
    # ацяндомс: the Erzya block names a part of speech but no lemma and
    # no form ("Э:1:V:") — Moksha only.
    assert_equal "ацяндомс", entry("paasonen-mw-mdf", "a3.1").headword
    refute(shelf("paasonen-mw-myv").entries.any? { |e| e.entry_id == "a3.1" })
    # A lemma-less block that lists a dialect form falls back to the form.
    assert_equal "aćᴉŋgadᴉ͐ms", entry("paasonen-mw-myv", "a3.3").headword
  end

  def test_the_head_entry_carries_lemma_gloss_forms_and_examples
    a = entry("paasonen-mw-myv", "a1.1")
    assert_equal "Э:1:Pcle:а", a.key_raw
    assert_equal "а", a.headword
    assert_equal "nicht", a.gloss, "Paasonen's German, not the editors' Russian"
    assert_match(/^myv а \(Pcle\): a E:allg\.; at E:Kal; at E:Kažl$/, a.body)
    assert_match(/^mdf af \(Pcle\): af M:allg\.$/, a.body)
    assert_match(/^rus: не deu: nicht$/, a.body)
    assert_match(/vaj, si͔ŕe nogaj, a jutko E:Mar \[src 1 p\. 74\] — O, alter Nogajer/, a.body)
    assert_equal({ "pos" => "Pcle", "locale" => ["E:allg.", "E:Kal", "E:Kažl"], "dialect" => ["myv:Mixed"] },
                 a.annotations)
    assert_equal "af", entry("paasonen-mw-mdf", "a1.1").headword
  end

  def test_the_etymology_rides_the_head_sub_article_and_cognates_name_their_language
    abapol = entry("paasonen-mw-mdf", "a2.1")
    assert_equal "абапол", abapol.headword
    assert_equal "vergebens, umsonst, unnützerweise", abapol.gloss
    assert_match(/^etymology: rus оба́пол$/, abapol.body)
    assert_match(/^\(M:P auch:\) rus: очень deu: sehr$/, abapol.body)
  end

  def test_derivatives_are_their_own_entries_and_skip_the_etymology
    head = entry("paasonen-mw-myv", "a4.1")
    child = entry("paasonen-mw-myv", "a4.2")
    assert_equal "аф", head.headword
    assert_equal "аф тейнемс", child.headword
    assert_equal "heulen, winseln, wimmernd bellen", child.gloss
    assert_match(/^etymology: — \[Vgl\. kaf\]\.$/, head.body)
    refute_match(/etymology/, child.body)
    refute_match(/heulen/, head.body, "a nested sub-article never leaks into its parent")
  end

  def test_a_malformed_macro_article_is_read_alone_and_keeps_its_text
    chekar = shelf("paasonen-mw-myv").entries.find { |e| e.headword == "чекарь" } || flunk("чекарь missing")
    assert_equal "Rost, Grünspan", chekar.gloss
    assert_match(/če͔kaŕ \(~ čekaŕ, Gen\. -iń\) E:Mar/, chekar.body)
    assert_match(/Schimmel/, chekar.body, "text after the stray closing tags survives")
    # The article after the malformed one still parses (the whole-file
    # parse would lose it).
    assert(shelf("paasonen-mw-mdf").entries.any? { |e| e.entry_id.start_with?("ž") })
  end

  def test_the_mini_paradigm_renders_inline
    cha = shelf("paasonen-mw-mdf").entries.find { |e| e.headword == "шапа" } || flunk("шапа missing")
    assert_match(/šapă \(SP\.Gen šapə̑ń, Pl\.Nom šapt\) M:P/, cha.body)
  end

  def test_headwords_fold_to_the_language_search_form
    a = entry("paasonen-mw-myv", "a4.1")
    assert_equal Nabu::Normalize.search_form("аф", language: "myv"), a.headword_folded
  end

  def test_fetch_clones_only_the_dictionaries_cone
    Dir.mktmpdir do |root|
      upstream = File.join(root, "upstream")
      make_repo(upstream)
      workdir = File.join(root, "canonical")
      a = adapter
      a.define_singleton_method(:repo_url) { upstream }
      a.fetch(workdir)
      assert File.file?(File.join(workdir, "emerald", "dictionaries", "mordwinisches_woerterbuch_all.xml"))
      refute File.exist?(File.join(workdir, "emerald", "shoks_kolkhoznikinj-valjgij-1932-33"))
      assert_equal 2, a.discover(workdir).count
    end
  end

  private

  def make_repo(dir)
    run = ->(*argv) { Nabu::Shell.run("git", "-C", dir, *argv) }
    Nabu::Shell.run("git", "init", "--quiet", dir)
    run.call("config", "user.email", "test@example.invalid")
    run.call("config", "user.name", "Test")
    FileUtils.mkdir_p(File.join(dir, "emerald"))
    FileUtils.cp_r(File.join(FIXTURES, "emerald", "dictionaries"), File.join(dir, "emerald"))
    FileUtils.mkdir_p(File.join(dir, "emerald", "shoks_kolkhoznikinj-valjgij-1932-33"))
    File.write(File.join(dir, "emerald", "shoks_kolkhoznikinj-valjgij-1932-33", "scan.txt"), "x\n")
    run.call("add", ".")
    run.call("commit", "--quiet", "-m", "init")
  end
end
