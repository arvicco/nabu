# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Adapters
  # arukh: Nathan of Rome's Sefer he-Arukh (Open Seforim), a dictionary
  # shelf, one entry per headword paragraph. Trimmed-real fixture: two
  # parts cut by paragraph (README).
  class ArukhTest < Minitest::Test
    FIXTURES = Nabu::TestSupport.fixtures("arukh")

    def adapter = Nabu::Adapters::Arukh.new
    def document = @document ||= adapter.parse(adapter.discover(FIXTURES).first)
    def entry(id) = document.entries.find { |e| e.entry_id == id } || flunk("no #{id}")

    def test_manifest_and_routing
      manifest = Nabu::Adapters::Arukh.manifest
      assert_equal "arukh", manifest.id
      assert_equal "attribution", manifest.license_class
      assert_match(/Texts and translation: CC BY-SA 4\.0\./, manifest.license)
      assert_equal :dictionary, Nabu::Adapters::Arukh.content_kind
    end

    def test_discover_yields_one_ref_and_nothing_before_a_fetch
      assert_equal ["arukh:data/he"], adapter.discover(FIXTURES).map(&:id)
      Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
    end

    def test_one_entry_per_headword_paragraph_headings_and_rhymes_skip
      assert_equal %w[001:ואלי 001:ואני 001:וה 027:חתר], document.entries.map(&:entry_id)
      skips = adapter.discovery_skips(FIXTURES)
      assert_equal [2, 0], [skips.skipped_by_rule, skips.unrecognized]
    end

    def test_the_headword_keeps_its_pointing_and_the_id_drops_it
      valei = entry("001:ואלי")
      assert_equal "וָאלֵי", valei.headword
      assert_equal "heb", valei.language
      assert_nil valei.gloss
      assert_equal({ "part" => "1", "paragraph" => "2", "leaves" => "1086" }, valei.annotations)
    end

    def test_the_body_carries_hebrew_english_and_the_cited_notes
      body = entry("001:ואלי").body
      assert body.start_with?("<<וָאלֵי>> בפ\"ק דנדרים"), "the scan-leaf mark drops from the text"
      assert_includes body, "English (a language-model translation, directed and reviewed by Ezra Brand):\n*Valei*:"
      assert_includes body, "⚠1 פי' לא אריך: Kohut prints אריך"
      assert_includes body, "⚠2 בל\"ר: Mussafia (17th c.)"
    end

    def test_misaligned_parts_fail_loudly
      Dir.mktmpdir do |dir|
        FileUtils.cp_r(File.join(FIXTURES, "data"), dir)
        File.write(File.join(dir, "data", "en", "part-27.en.txt"), "only one paragraph\n")
        error = assert_raises(Nabu::ParseError) { adapter.parse(adapter.discover(dir).first) }
        assert_match(/part 27: 2 Hebrew paragraphs, 1 English/, error.message)
      end
    end

    def test_entry_ids_are_stable_and_output_is_nfc
      assert_equal document.entries.map(&:entry_id),
                   adapter.parse(adapter.discover(FIXTURES).first).entries.map(&:entry_id)
      document.entries.each do |e|
        assert e.headword.unicode_normalized?(:nfc)
        assert e.body.unicode_normalized?(:nfc)
      end
    end

    def test_the_registry_row_waits_unwired
      registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
      entry = registry["arukh"]
      assert_equal Nabu::Adapters::Arukh, entry.adapter_class
      assert entry.wired, "wired after the verified first sync of 2026-12-26"
    end
  end
end
