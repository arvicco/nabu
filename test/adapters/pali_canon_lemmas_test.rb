# frozen_string_literal: true

require "test_helper"

module Adapters
  # Nabu::Adapters::PaliCanonLemmas — the lemmatized Pāli canon registered
  # as a FEATURE MODULE: discover yields nothing, parse unreachable; the
  # data is the Nabu::Adapters::PaliLemmaLayer read seam (test/adapters/pali_lemma_layer_test.rb).
  # Here: the module row, the licence quoted verbatim, the module contract,
  # and the sparse fetch against a local upstream repo (no network).
  class PaliCanonLemmasTest < Minitest::Test
    FIXTURES = Nabu::TestSupport.fixtures("pali-canon-lemmas")

    def registry
      Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    end

    def test_registry_carries_an_unwired_module_row_on_suttacentral
      entry = registry["pali-canon-lemmas"]
      refute_nil entry, "pali-canon-lemmas must be registered in config/sources/"
      assert entry.feature_module?, "an annotation layer mints no documents: kind module"
      refute entry.wired, "not wired until the first fetch is verified"
      assert_equal "manual", entry.sync_policy
      assert_equal %w[suttacentral], entry.requires, "every row joins a held suttacentral segment"
      assert_equal %w[indic buddhist], entry.axes
    end

    def test_manifest_quotes_the_data_licence_and_is_noncommercial
      manifest = Nabu::Adapters::PaliCanonLemmas.manifest
      assert_equal "pali-canon-lemmas", manifest.id
      assert_equal "nc", manifest.license_class, "CC BY-NC-SA 4.0 → nc, like the held dpd"
      assert_includes manifest.license, "Derived from the Digital Pāli Dictionary (DPD), licensed CC BY-NC-SA 4.0"
      assert_includes File.read(File.join(FIXTURES, "LICENSE-DATA.md")),
                      "| Lemma and part-of-speech annotations | `data/lemmatized/`, `data/lemmatizer/` | " \
                      "CC BY-NC-SA 4.0 |",
                      "the quoted line is upstream's own"
      assert_match(/Zigmond/, manifest.credit)
      assert_match(/Bodhirasa/, manifest.credit)
    end

    def test_discover_yields_no_documents_and_parse_is_unreachable
      adapter = Nabu::Adapters::PaliCanonLemmas.new
      assert_empty adapter.discover(FIXTURES).to_a, "annotation only: no documents"
      ref = Nabu::DocumentRef.new(source_id: "pali-canon-lemmas", id: "urn:nabu:pali-canon-lemmas:x",
                                  path: FIXTURES, metadata: {})
      error = assert_raises(Nabu::ParseError) { adapter.parse(ref) }
      assert_match(/annotation layer/, error.message)
    end

    def test_registry_builds_the_adapter
      assert_instance_of Nabu::Adapters::PaliCanonLemmas, registry["pali-canon-lemmas"].build_adapter
    end

    def test_fetch_sparse_clones_only_the_lemma_cone_and_notes_provenance
      Dir.mktmpdir("nabu-pali-lemmas-fetch") do |root|
        upstream = File.join(root, "upstream")
        build_upstream_repo(upstream)
        work = File.join(root, "canonical")

        adapter = Nabu::Adapters::PaliCanonLemmas.new
        adapter.define_singleton_method(:repo_url) { upstream }
        report = adapter.fetch(work)

        assert_match(/\A[0-9a-f]{40}\z/, report.sha)
        assert File.file?(File.join(work, "data", "lemmatized", "kn", "dhp.json"))
        assert File.file?(File.join(work, "evaluation", "heldout-dpd", "gold_items.jsonl.gz"))
        assert File.file?(File.join(work, "LICENSE-DATA.md"))
        refute File.exist?(File.join(work, "data", "critical")), "the apparatus is outside the cone"
        refute File.exist?(File.join(work, "evaluation", "random-sample")), "other evaluation folders stay out"
        assert_match(/lemmatizer 2\.5, DPD v0\.4\.20261026, 2847446 words/, report.notes)
        assert_match(/upstream moved past census c85ba36f/, report.notes,
                     "a local seed commit is not the census commit — reported, not refused")
        assert_equal 5, Nabu::Adapters::PaliLemmaLayer.new(work).files.size, "the fetched tree reads through the seam"
      end
    end

    private

    # A local upstream repo with the real layout: the cone (fixture bytes)
    # plus outside-cone ballast the sparse fetch must not materialize.
    def build_upstream_repo(upstream)
      FileUtils.mkdir_p(upstream)
      git = ->(*args) { Nabu::Shell.run("git", "-C", upstream, *args) }
      Nabu::Shell.run("git", "init", "-q", upstream)
      FileUtils.cp_r(File.join(FIXTURES, "data"), upstream)
      FileUtils.cp_r(File.join(FIXTURES, "evaluation"), upstream)
      FileUtils.cp(File.join(FIXTURES, "LICENSE-DATA.md"), upstream)
      FileUtils.mkdir_p(File.join(upstream, "data", "critical"))
      File.write(File.join(upstream, "data", "critical", "dn1.json"), "{}")
      FileUtils.mkdir_p(File.join(upstream, "evaluation", "random-sample"))
      File.write(File.join(upstream, "evaluation", "random-sample", "sample.json"), "{}")
      git.call("add", ".")
      git.call("-c", "user.email=test@test", "-c", "user.name=test", "commit", "-q", "-m", "seed")
    end
  end
end
