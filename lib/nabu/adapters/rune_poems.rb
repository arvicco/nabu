# frozen_string_literal: true

require_relative "../fetch/file_fetch"
require_relative "source_read"

module Nabu
  module Adapters
    # rune-poems: the Norwegian and the Icelandic Rune Poems as English
    # Wikisource's "Rune poems" page gives them (en.wikisource.org/wiki/
    # Rune_poems) — the text of Bruce Dickins, Runic and Heroic Poems of the
    # Old Teutonic Peoples (Cambridge 1915), with Dickins' translations.
    # Each poem names the sixteen runes of the younger futhark one stanza at
    # a time, opening the stanza with the rune itself (ᚠ Fé vældr frænda
    # róge): the Norwegian poem in rhymed couplets (composed in the late
    # twelfth or the thirteenth century, known from a seventeenth-century
    # transcript of a lost manuscript), the Icelandic in three-line stanzas
    # with a Latin gloss and a word for "king" closing each (its manuscripts
    # are of the fifteenth century). The page is marked PD-US (Dickins
    # 1915); the Wikisource transcription is under CC BY-SA. Keyed by hand;
    # the page carries the wiki's cleanup notice.
    #
    # == Delivery and grains (probed 2026-12-28)
    #
    # ONE page, fetched raw (GET …/wiki/Rune_poems?action=raw — the /wiki/
    # path, which the site's robots file leaves open; /w/ and the API are
    # disallowed for all agents and never used). The page holds four poems,
    # each a level-2 section, three with a translation subsection:
    #
    #   The Norwegian Rune Poem (16 stanzas) + its translation — TAKEN
    #   The Icelandic Rune Poem (16 stanzas) + its translation — TAKEN
    #   The Anglo-Saxon Rune Poem + Dickins' translation — skipped by rule:
    #     held from its standard edition (aspr, ASPR VI, urn:nabu:aspr:A12)
    #   The Abecedarium Nordmannicum — skipped by rule: the transcription
    #     drops its runes (the rune names stand alone) and its language is
    #     a mix of Old Saxon and Old High German, so it is no stanza-per-rune
    #     poem of this source.
    #
    # Reconciliation: four poems on the page = two documents + two skipped
    # by rule (discovery_skips names them).
    #
    # == Documents and passages
    #
    # urn:nabu:rune-poems:norwegian and …:icelandic; one passage per stanza
    # (…:norwegian:1 is the stanza of ᚠ), its verse lines joined with " / ",
    # the rune kept at its head as the edition prints it, the Icelandic
    # stanza's italic Latin gloss as plain text. Annotations: the rune, the
    # rune's name as the stanza opens with it, and Dickins' translation of
    # the stanza (the translation subsection's blocks, in the same order;
    # the Icelandic translation's heading "Fé - Wealth" gives the name's
    # meaning, kept as "name_meaning"). Languages: the Norwegian poem Old
    # Norwegian (nor), the Icelandic Icelandic (isl); their stages ride
    # config/lect_overrides.yml.
    class RunePoems < Nabu::Adapter
      PAGE_URL = "https://en.wikisource.org/wiki/Rune_poems?action=raw"
      FILENAME = "Rune_poems.wiki"
      URN_PREFIX = "urn:nabu:rune-poems:"
      TRANSLATOR = "Bruce Dickins, Runic and Heroic Poems of the Old Teutonic Peoples (Cambridge 1915)"

      MANIFEST = Nabu::SourceManifest.new(
        id: "rune-poems",
        name: "The Norwegian and Icelandic Rune Poems (Dickins 1915, English Wikisource)",
        license: "The page's tag, verbatim: \"{{PD-US}}\" (Bruce Dickins, Runic and Heroic Poems of the Old " \
                 "Teutonic Peoples, Cambridge 1915 — public domain); the transcription layer: \"Text is " \
                 "available under the Creative Commons Attribution-ShareAlike License; additional terms may " \
                 "apply.\" (en.wikisource.org footer, verbatim, read 2026-12-28; CC BY-SA 4.0) → " \
                 "attribution, credit the Wikisource contributors",
        license_class: "attribution",
        upstream_url: "https://en.wikisource.org/wiki/Rune_poems",
        parser_family: "wikitext"
      )

      # The poems taken: section heading → [slug, title, language].
      POEMS = {
        "The Norwegian Rune Poem" => ["norwegian", "The Norwegian Rune Poem", "nor"],
        "The Icelandic Rune Poem" => ["icelandic", "The Icelandic Rune Poem", "isl"]
      }.freeze
      # The poems on the page not taken, with the reason.
      SKIPPED = {
        "The Anglo-Saxon Rune Poem" => "held from its standard edition (aspr: urn:nabu:aspr:A12)",
        "The Abecedarium Nordmannicum" => "its runes are not transcribed and its language mixes Old Saxon " \
                                          "and Old High German: no stanza-per-rune poem"
      }.freeze

      SECTION = /^==([^=].*?)==\s*$/
      SUBSECTION = /^===([^=].*?)===\s*$/
      RUNE = /\A[ᚠ-᛿]/

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: FILENAME, zip_url: PAGE_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE
        )]
      end

      def fetch(workdir, progress: nil, force: false)
        result = Nabu::FileFetch.sync!(
          url: PAGE_URL, dir: workdir, filename: FILENAME,
          attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress,
          guard: ->(doomed) { guard_mass_deletion!(workdir, doomed, force: force) }
        )
        FetchReport.new(sha: result.sha, fetched_at: Time.now,
                        notes: result.not_modified ? "already up to date" : nil)
      rescue Nabu::FileFetch::Error => e
        raise Nabu::FetchError, "rune-poems fetch failed into #{workdir}: #{e.message}"
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = page_path(workdir) or return
        sections(path).each_key do |heading|
          poem = POEMS[heading] or next
          slug = poem.first
          yield Nabu::DocumentRef.new(source_id: MANIFEST.id, id: "#{URN_PREFIX}#{slug}",
                                      path: File.expand_path(path), metadata: { "section" => heading })
        end
      end

      def discovery_skips(workdir)
        path = page_path(workdir) or return Nabu::Adapter::DiscoverySkips.new
        headings = sections(path).keys
        skipped = headings.select { |heading| SKIPPED.key?(heading) }
        strays = headings.reject { |heading| POEMS.key?(heading) || SKIPPED.key?(heading) }
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: skipped.size, unrecognized: strays.size,
          notes: skipped.map { |heading| "#{heading}: #{SKIPPED.fetch(heading)}" } +
                 strays.map { |heading| "unrecognized section: #{heading}" }
        )
      end

      def parse(document_ref)
        heading = document_ref.metadata.fetch("section")
        slug, title, language = POEMS.fetch(heading)
        section = sections(document_ref.path).fetch(heading) do
          raise Nabu::ParseError, "#{document_ref.path}: no section #{heading.inspect}"
        end
        stanzas = stanza_blocks(section[:body])
        raise Nabu::ParseError, "#{document_ref.path}: #{heading} has no stanza" if stanzas.empty?

        translations = translation_blocks(section[:translation])
        document = Nabu::Document.new(
          urn: document_ref.id, language: language, canonical_path: document_ref.path,
          title: title, metadata: metadata(slug, stanzas.size)
        )
        stanzas.each_with_index do |lines, index|
          document << passage(document_ref.id, lines, translations[index], index, language)
        end
        document
      end

      private

      def page_path(workdir)
        path = File.join(workdir, FILENAME)
        File.file?(path) ? path : nil
      end

      # {heading => {body:, translation:}} for every level-2 section; the
      # first level-3 subsection under it is its translation.
      def sections(path)
        text = SourceRead.utf8_file(path, label: "rune-poems page")
        out = {}
        current = nil
        target = nil
        text.each_line(chomp: true) do |line|
          if (match = line.match(SECTION))
            current = out[match[1].strip] = { body: [], translation: [] }
            target = :body
          elsif line.match?(SUBSECTION)
            target = :translation
          elsif current
            current[target] << line
          end
        end
        out
      end

      # The stanzas of a poem: blank-line-separated blocks opening with a
      # rune; each a list of verse lines, wiki markup gone.
      def stanza_blocks(lines)
        blocks(lines).select { |block| block.first.match?(RUNE) }
      end

      def translation_blocks(lines)
        blocks(lines).reject { |block| block.first.start_with?("<poem>", "From ") }
      end

      def blocks(lines)
        lines.map { |line| clean(line) }.chunk_while { |_, line| !line.empty? }
                                        .map { |block| block.reject(&:empty?) }.reject(&:empty?)
      end

      def clean(line)
        line.gsub(%r{<br\s*/?>}, "").gsub("''", "").gsub(/\[\[(?:[^\]|]*\|)?([^\]]*)\]\]/, '\1').strip
      end

      def passage(doc_urn, lines, translation, index, language)
        rune = lines.first[RUNE]
        name = lines.first.delete_prefix(rune).strip.split(/\s+/).first
        annotations = { "rune" => rune, "name" => name&.delete(";,.") }
        if translation
          # The block's first line names the rune ("ᚠ Fe", "Fé - Wealth",
          # "Tyr"); the stanza's translation follows it.
          head, *body = translation
          annotations["name_meaning"] = head[/\A\S+\s+-\s+(.+)\z/, 1]
          annotations["translation"] = body.join(" ") unless body.empty?
          annotations["translation_by"] = TRANSLATOR
        end
        Nabu::Passage.new(
          urn: "#{doc_urn}:#{index + 1}", language: language, sequence: index + 1,
          text: SourceRead.nfc(lines.join(" / "), language: language),
          annotations: annotations.compact.transform_values { |value| nfc(value, language) }
        )
      end

      def nfc(value, language) = value.is_a?(String) ? SourceRead.nfc(value, language: language) : value

      def metadata(slug, stanzas)
        { "edition" => TRANSLATOR, "page" => "https://en.wikisource.org/wiki/Rune_poems",
          "poem" => slug, "stanzas" => stanzas, "translation" => "English, by Bruce Dickins (1915)" }
      end
    end
  end
end
