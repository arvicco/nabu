# frozen_string_literal: true

require "json"

module Nabu
  module Adapters
    # liv4ever — the Livonian parallel corpus (tartuNLP, University of Tartu
    # with the Livonian Institute of the University of Latvia; Rikters,
    # Tomingas, Tuisk, Ernštreits and Fishel, "Machine Translation for
    # Livonian: Catering to 20 Speakers", ACL 2022): every digital
    # Livonian text the authors could find in 2021, normalized to one
    # orthography and sentence-aligned with Latvian, Estonian and English
    # (a few songs with French). The library's first Livonian running
    # text: the example sentences of the Livonian–Latvian–Estonian
    # dictionary, Kōrli Stalte's alphabet book, the poetry collection
    # "Ma akūb sīnda vizzõ, tūrska", Eduard Vääri's book on Livonian
    # language and culture, the Latvian Constitution in Livonian, the
    # Livonian Institute's posts, journal abstracts, the Trilium poetry
    # book, song lyrics and livones.net.
    #
    # == Delivery grains (dataset revision 2973fa03, read 2026-12-23)
    #
    # Three JSON files, train/dev/test, each a list of blocks
    # {source, sentences: [{liv, lv, et, en, fr}…]}. A block is the
    # document (urn:nabu:liv4ever:<split>:<source>, a repeated source in
    # one split — train's two jeful blocks, one with English and one
    # with Estonian — taking "-2"); a sentence pair is the passage, its
    # Livonian the text and the other languages the passage's
    # translations (annotation "translations", the house nested shape).
    # Passage numbers are the pair's 1-based place in its block, so a
    # pair WITHOUT Livonian (24 upstream: jeful 20, luule 3, stalte 1 —
    # the other side of an unaligned line) mints nothing and is counted
    # in discovery_skips. Not taken: the loader script liv4ever.py and
    # dataset_infos.json (Hugging Face machinery); README.md is fetched
    # for the record.
    #
    # == Reconciliation
    #
    # The card lists sentence counts per source and pair for the 2021
    # collection (dictionary liv-lv 10,388 · Stalte 842 · poetry 770 ·
    # Vääri 592 · Satversme 414 …); the files hold 22 blocks and 57,740
    # pairs (train 56,488 · dev 503 · test 749): 57,716 with Livonian,
    # 24 without. The train dictionary block (51,907 pairs) is five
    # times the card's 10,388 — the files carry more than the card
    # describes; the census is the files'. 294 Livonian sentences of
    # test and 95 of dev recur in train (the benchmark is drawn from the
    # same texts); they are kept, as upstream ships them.
    #
    # == License
    #
    # The dataset card: "license: cc-by-nc-sa-4.0"; the loader script:
    # _LICENSE = "CC BY-NC-SA 4.0". Class nc. Cite the ACL 2022 paper.
    #
    # == Axes
    #
    # Modern Livonian (written 20th–21st c.; collected 2021): the asset
    # carries no per-text date or place. Kind from the block's source
    # label (genre facet, folded in config/kind_map.yml).
    class Liv4ever < Nabu::Adapter
      SLUG = "liv4ever"
      REPO = "tartuNLP/liv4ever"
      REVISION = "2973fa03b73b7e70730dc8905c93c5ea540ed529"
      DATASET_URL = "https://huggingface.co/datasets/#{REPO}".freeze
      RESOLVE_URL = "#{DATASET_URL}/resolve/#{REVISION}/%s".freeze
      SPLITS = %w[train dev test].freeze
      CARD = "card"
      TRANSLATION_LANGUAGES = %w[lv et en fr].freeze

      # The block labels as upstream writes them → a readable title.
      SOURCE_TITLES = {
        "dictionary" => "example sentences of the Livonian–Latvian–Estonian dictionary",
        "stalte" => "Kōrli Stalte's alphabet book",
        "luule" => "the poetry collection Ma akūb sīnda vizzõ, tūrska",
        "vaari" => "Eduard Vääri's book on Livonian language and culture",
        "satversme" => "the Constitution of Latvia (Satversme) in Livonian",
        "facebook" => "posts of the Livonian Institute and Livonian Days",
        "jeful" => "abstracts of the Journal of Estonian and Finno-Ugric Linguistics",
        "esuka" => "abstracts of the Journal of Estonian and Finno-Ugric Linguistics (ESUKA)",
        "trilium" => "the poetry book Trilium",
        "songs" => "song lyrics",
        "livones.net" => "the livones.net portal"
      }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "liv4ever — the Livonian parallel corpus (tartuNLP)",
        license: "CC BY-NC-SA 4.0 (the dataset card's license field \"cc-by-nc-sa-4.0\" and the " \
                 "loader script's _LICENSE, revision #{REVISION[0, 8]}, read 2026-12-23)",
        license_class: "nc",
        upstream_url: DATASET_URL,
        parser_family: "liv4ever-json",
        credit: "Matīss Rikters, Marili Tomingas, Tuuli Tuisk, Valts Ernštreits and Mark Fishel, " \
                "\"Machine Translation for Livonian: Catering to 20 Speakers\", ACL 2022 " \
                "(doi:10.18653/v1/2022.acl-short.55); the University of Tartu and the Livonian " \
                "Institute of the University of Latvia."
      )

      def self.manifest = MANIFEST

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        blocks(workdir).each do |entry|
          yield Nabu::DocumentRef.new(
            source_id: SLUG, id: entry[:urn], path: File.expand_path(entry[:path]),
            metadata: { "split" => entry[:split], "index" => entry[:index], "source" => entry[:source] }
          )
        end
      end

      def discovery_skips(workdir)
        notes = blocks(workdir).filter_map do |entry|
          count = entry[:sentences].count { |pair| livonian(pair).empty? }
          "#{entry[:urn]}: #{count} sentence pair(s) without Livonian" if count.positive?
        end
        skipped = blocks(workdir).sum { |entry| entry[:sentences].count { |pair| livonian(pair).empty? } }
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: skipped, unrecognized: 0, notes: notes)
      end

      def parse(document_ref)
        split = document_ref.metadata.fetch("split")
        block = load_split(document_ref.path).fetch(document_ref.metadata.fetch("index"))
        source = block.fetch("source")
        document = Nabu::Document.new(
          urn: document_ref.id, language: "liv",
          title: "liv4ever #{split} — #{SOURCE_TITLES.fetch(source, source)}",
          canonical_path: document_ref.path,
          metadata: { "split" => split, "genre" => source,
                      "languages" => (["liv"] + block_languages(block)).uniq }
        )
        add_passages(document, block.fetch("sentences"))
        raise Nabu::ParseError, "#{document_ref.id}: no Livonian sentence" if document.empty?

        document
      rescue JSON::ParserError, KeyError, Nabu::ValidationError => e
        raise Nabu::ParseError, "#{document_ref.id}: #{e.message}"
      end

      # Plain-file fetches at a pinned revision, not git: one probe target
      # per fetched file, each against the FileFetch state of its directory.
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        fetch_targets.map do |subdir, filename|
          Nabu::Adapter::HttpProbeTarget.new(
            label: "#{subdir}/#{filename}", zip_url: format(RESOLVE_URL, filename), metadata_url: nil,
            state_subdir: subdir, state_file: Nabu::FileFetch::STATE_FILE
          )
        end
      end

      # subdir → the file fetched into it: the three splits and the card.
      def self.fetch_targets = SPLITS.to_h { |split| [split, "#{split}.json"] }.merge(CARD => "README.md")

      def fetch(workdir, progress: nil, force: false)
        fetches = file_fetches(workdir, progress)
        fetches.each_value(&:prepare!)
        guard_mass_deletion!(workdir, fetches.values.flat_map(&:doomed_paths), force: force)
        fetches.each_value(&:complete!)
        notes = ["revision #{REVISION[0, 8]}", attic_notes(fetches.values.flat_map(&:atticked))].compact
        Nabu::FetchReport.new(sha: REVISION, fetched_at: Time.now, notes: notes.join("; "))
      rescue Nabu::FileFetch::Error => e
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      private

      def add_passages(document, sentences)
        sequence = 0
        sentences.each_with_index do |pair, index|
          text = livonian(pair)
          next if text.empty?

          translations = TRANSLATION_LANGUAGES.each_with_object({}) do |lang, out|
            value = Normalize.nfc(pair[lang].to_s.strip)
            out[lang] = value unless value.empty?
          end
          annotations = translations.empty? ? {} : { "translations" => translations }
          document << Nabu::Passage.new(urn: "#{document.urn}:#{index + 1}", language: "liv",
                                        text: text, sequence: sequence, annotations: annotations)
          sequence += 1
        end
      end

      def livonian(pair) = Normalize.nfc(pair["liv"].to_s.strip)

      def block_languages(block)
        block.fetch("sentences").flat_map(&:keys).uniq.reject { |key| key == "liv" }.sort
      end

      def split_path(workdir, split) = File.join(workdir, split, "#{split}.json")

      def load_split(path)
        @splits ||= {}
        @splits[[path, File.mtime(path)]] ||= JSON.parse(SourceRead.utf8_file(path, label: SLUG))
      end

      # Every block of every present split, in split order, with its urn.
      def blocks(workdir)
        SPLITS.flat_map do |split|
          path = split_path(workdir, split)
          next [] unless File.file?(path)

          seen = Hash.new(0)
          load_split(path).each_with_index.map do |block, index|
            source = block.fetch("source")
            seen[source] += 1
            suffix = seen[source] > 1 ? "-#{seen[source]}" : ""
            { urn: "urn:nabu:#{SLUG}:#{split}:#{source}#{suffix}", path: path, split: split,
              index: index, source: source, sentences: block.fetch("sentences") }
          end
        end
      end

      def file_fetches(workdir, progress)
        self.class.fetch_targets.to_h do |subdir, filename|
          [subdir, Nabu::FileFetch.new(
            url: format(RESOLVE_URL, filename), dir: File.join(workdir, subdir), filename: filename,
            attic_dir: File.join(workdir, ATTIC_DIRNAME, subdir), progress: progress
          )]
        end
      end
    end
  end
end
