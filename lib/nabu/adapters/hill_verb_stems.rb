# frozen_string_literal: true

require "nokogiri"
require_relative "../normalize"

module Nabu
  module Adapters
    # Nathan W. Hill's Lexicon of Tibetan Verb Stems as Reported by the
    # Grammatical Tradition (Munich: Bayerische Akademie der Wissenschaften,
    # 2010), in the digital version of the tibetan-nlp project
    # (github.com/tibetan-nlp/lexicon-of-tibetan-verb-stems, tag v1.0 =
    # commit 802ef021; archived as Zenodo 4726991, "Lexicography in Motion",
    # Hill and Garrett): the verb heads in Wylie, each with its present,
    # past, future and imperative stems and the grammars that report them,
    # volition, transitivity, syntax, causation, examples, notes and the
    # English meanings the dictionaries give. The library's first Tibetan
    # dictionary with English glosses; it sits beside tibetan-verbs (the
    # Tibetan-script stem table) and is reached from Tibetan script too,
    # since the Tibetan fold transcodes to Wylie (ཀློག and klog are one key).
    #
    # == Shape (census of dictionary.xml at v1.0, 2026-12-24)
    #
    # 1,909 <entry> elements — 1,838 in the 30 letter <div>s, 71 standing
    # directly under <dictionary> — plus one entry whose elements stand
    # loose in its div without the <entry> wrapper ('dring, "to be
    # distant") — read as the entry it is: 1,910 entries. Copulas lags and
    # mchis were removed upstream (README). 430 headwords carry a homograph
    # number as <sub> (klub₁, klub₂); 19 headwords repeat without one and
    # take a positional id. Two headwords print an optional letter:
    # snyom(s), lug(s).
    #
    # - entry_id: the headword, ":<homograph>" when numbered, ":<n>" on a
    #   repeat; key_raw the same headword.
    # - headword: Hill's Wylie as printed.
    # - gloss: the "Meaning:" element without its label (English meanings
    #   with the dictionaries giving them); nil on the 78 entries without one.
    # - body: one line per element in upstream order (Present: kum DS. …);
    #   <sub> renders as a subscript (digits) or "_X" (KY_T), footnotes in
    #   brackets.
    #
    # == Grains
    #
    # Only dictionary.xml is fetched. The repository's other files are the
    # 2010 source text and three intermediate conversion steps
    # (dictionary-original.txt, dictionary-step-1..3.xml), lexicon files
    # derived from dictionary.xml by stylesheet (lemmas.txt, verbs*.txt,
    # cg3-lemmas.txt, brat-lemmas.txt — Tibetan script made by a converter,
    # √n-numbered lemmas), the stylesheets and the converter jar.
    class HillVerbStems < Nabu::Adapter
      COMMIT = "802ef021b2b6d4fd2219e889e5ca5c9482993042"
      FILENAME = "dictionary.xml"
      FILE_URL = "https://raw.githubusercontent.com/tibetan-nlp/lexicon-of-tibetan-verb-stems/#{COMMIT}/#{FILENAME}".freeze
      DICTIONARY_SLUG = "hill-verb-stems"
      LANGUAGE = "xct"
      TITLE = "Hill, A Lexicon of Tibetan Verb Stems as Reported by the Grammatical Tradition (2010)"
      SUBSCRIPT_DIGITS = "0123456789".chars.zip("₀₁₂₃₄₅₆₇₈₉".chars).to_h.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "hill-verb-stems",
        name: "Hill, Lexicon of Tibetan Verb Stems (tibetan-nlp digital version)",
        license: "Open, credit required: the Zenodo record 4726991 (Hill and Garrett, v1.0, 2021) gives " \
                 "the licence as \"Other (Open)\"; the GitHub repository states none (read 2026-12-24). " \
                 "Credit Nathan W. Hill, A Lexicon of Tibetan Verb Stems as Reported by the Grammatical " \
                 "Tradition (Munich: BAdW, 2010), and the AHRC project Lexicography in Motion",
        license_class: "attribution",
        upstream_url: "https://github.com/tibetan-nlp/lexicon-of-tibetan-verb-stems",
        parser_family: "hill-verb-xml"
      )

      def self.manifest = MANIFEST

      # Entries, not passages (architecture §11).
      def self.content_kind = :dictionary

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: FILENAME, zip_url: FILE_URL, metadata_url: nil,
                                            state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE)]
      end

      def fetch(workdir, progress: nil, force: false)
        result = Nabu::FileFetch.sync!(
          url: FILE_URL, dir: workdir, filename: FILENAME,
          attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress,
          guard: ->(doomed) { guard_mass_deletion!(workdir, doomed, force: force) }
        )
        FetchReport.new(sha: result.sha, fetched_at: Time.now, notes: attic_notes(result.atticked))
      rescue Nabu::FileFetch::Error => e
        raise Nabu::FetchError, "hill-verb-stems fetch failed into #{workdir}: #{e.message}"
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, FILENAME)
        return unless File.file?(path)

        yield Nabu::DocumentRef.new(source_id: manifest.id, id: "#{DICTIONARY_SLUG}:#{FILENAME}",
                                    path: File.expand_path(path), metadata: { "dictionary" => DICTIONARY_SLUG })
      end

      def parse(document_ref)
        xml = Nokogiri::XML(SourceRead.utf8_file(document_ref.path, label: DICTIONARY_SLUG), &:strict)
        document = Nabu::DictionaryDocument.new(slug: DICTIONARY_SLUG, language: LANGUAGE, title: TITLE,
                                                canonical_path: document_ref.path)
        occurrences = Hash.new(0)
        groups(xml).each { |headword, parts| document << entry(headword, parts, occurrences) }
        document
      rescue Nokogiri::XML::SyntaxError, Nabu::ValidationError => e
        raise Nabu::ParseError, "hill-verb-stems: #{document_ref.id}: #{e.message}"
      end

      private

      # [headword element, its sibling parts] per entry — wrapped entries
      # and the loose headword-led runs alike, in document order.
      def groups(xml)
        xml.xpath("/dictionary | //div").flat_map do |div|
          runs = []
          div.element_children.each do |child|
            case child.name
            when "entry"
              runs << [child.at_xpath("headword"), child.element_children.reject { |c| c.name == "headword" }]
            when "headword" then runs << [child, []]
            when "head", "div" then next
            else runs.last&.then { |run| run[1] << child if run[0].parent == div }
            end
          end
          runs
        end
      end

      def entry(headword_node, parts, occurrences)
        printed = render(headword_node, skip: %w[sub])
        homograph = headword_node.at_xpath("sub")&.text&.strip
        base = homograph ? "#{printed}:#{homograph}" : printed
        occurrences[base] += 1
        entry_id = occurrences[base] > 1 ? "#{base}:#{occurrences[base]}" : base
        meaning = parts.find { |part| part.name == "trans" }
        lines = parts.map { |part| render(part) }.reject(&:empty?)

        Nabu::DictionaryEntry.new(
          entry_id: entry_id, key_raw: printed, language: LANGUAGE, headword: printed,
          headword_folded: Normalize.search_form(printed, language: LANGUAGE),
          gloss: meaning && present(render(meaning, skip: %w[label])),
          body: Normalize.nfc(lines.empty? ? printed : lines.join("\n"))
        )
      end

      def present(text) = text.empty? ? nil : text

      def render(node, skip: [])
        Normalize.nfc(inline(node, skip).gsub(/\s+/, " ").strip)
      end

      def inline(node, skip)
        node.children.map do |child|
          next child.text if child.text?
          next "" unless child.element?
          next "" if skip.include?(child.name)

          case child.name
          when "sub" then subscript(child.text.strip)
          when "footnote" then " [footnote: #{inline(child, skip).strip}] "
          when "dash" then " – "
          else inline(child, skip)
          end
        end.join
      end

      def subscript(text)
        text.match?(/\A\d+\z/) ? text.chars.map { |c| SUBSCRIPT_DIGITS[c] }.join : "_#{text}"
      end
    end
  end
end
