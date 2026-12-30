# frozen_string_literal: true

module Nabu
  module Adapters
    # The hyangchal posture: how a passage written in hyangchal 鄕札 — Chinese
    # characters used for Korean, partly for their meaning and partly for
    # their sound — is staged as Old Korean inside a text otherwise written
    # in Literary Chinese.
    #
    # Twenty-five hyangga survive, all in hyangchal: fourteen in the Samguk
    # yusa 三國遺事 (Iryŏn, 1280s) and eleven in the Kyunyŏ-jŏn 均如傳
    # (Hyŏngnyŏn Chŏng, 1075). The prose around them is Literary Chinese; the
    # songs are Korean (Lee & Ramsey, A History of the Korean Language, 2011,
    # ch. 3 — the hyangga as the principal record of Old Korean). The
    # registry's Old Korean anchor (nabu-lects `oko`, band 300–935) names
    # exactly this attestation; no new node is needed. The script is Han, as
    # for every Old Korean record: the language code carries no script tag
    # because Old Korean is attested in no other script.
    #
    # == The rule
    #
    # A curated table names, per document, the passages that hold each song:
    # its first and last passage citation (inclusive, in the document's own
    # passage order). Every passage in that span is restaged: language `oko`,
    # annotation `hyangchal` = the song's name. The table is the reader's
    # knowledge of the books (the songs are not marked up as Korean
    # upstream), so it lives here in code, inside the adapter closure of the
    # two readers that use it — an edit re-parses only those sources.
    #
    # == Grain and its coarseness (declared)
    #
    # - CBETA files the Samguk yusa by printed line: a song is a run of
    #   lines. Thirteen songs begin and end on line boundaries. The Sŏdong yo
    #   begins mid-line: line 0979b23 reads 誘群童而唱之云。 before the song's
    #   善化公主主隱 他密只. That one line is staged with the song (it holds the
    #   song's opening words) and carries `hyangchal_shared_line`: its first
    #   words are the narrative's Literary Chinese.
    # - The Kyunyŏ-jŏn reader cuts the page by its own headings, so each of
    #   the eleven songs is exactly one passage.
    # - The document keeps its own language (Literary Chinese); a language
    #   filter that reads the document's language does not yet see a passage
    #   in another language (the passage-grain language facet is an open
    #   design question). The passages' own language is `oko`.
    #
    # == Search
    #
    # `oko` has no language fold of its own; Literary Chinese folds Han
    # variants (Normalize's Han fold). Every held song line is a fixed point
    # of that fold (measured over all 71 Samguk yusa lines and the eleven
    # Kyunyŏ-jŏn songs, 2026-12-30): its search form is byte-identical under
    # either code, so no query that finds a song today stops finding it. The
    # test suite pins that property for every restaged fixture passage; a
    # future hyangchal text with a variant form would need `oko` in the fold.
    module Hyangchal
      LANGUAGE = "oko"
      # The document metadata key naming the parts written in another
      # language than the document ({ language => { kind, names } }): the
      # language card lists them (Query::LanguageInfo#passages_inside).
      INNER_PARTS = "inner_parts"

      # One song: its name and the first and last passage citation holding it.
      # +shared_line+: the first passage also holds prose before the song.
      Song = Data.define(:name, :first, :last, :shared_line) do
        def initialize(name:, first:, last: first, shared_line: false)
          super
        end
      end

      SONGS = {
        # The Samguk yusa, Taishō vol. 49 no. 2039 (CBETA print lines), the
        # fourteen songs in page order; names as the Samguk yusa introduces
        # them or, where it gives none, as the field calls them.
        "urn:nabu:cbeta:T49n2039" => [
          Song.new(name: "慕竹旨郎歌", first: "0973c27", last: "0974a03"),
          Song.new(name: "獻花歌", first: "0974b01", last: "0974b03"),
          Song.new(name: "安民歌", first: "0974b27", last: "0974c04"),
          Song.new(name: "讚耆婆郎歌", first: "0974c06", last: "0974c11"),
          Song.new(name: "處容歌", first: "0976c09", last: "0976c12"),
          Song.new(name: "薯童謠", first: "0979b23", last: "0979b24", shared_line: true),
          Song.new(name: "禱千手觀音歌", first: "0996b21", last: "0996b27"),
          Song.new(name: "風謠", first: "1004a16", last: "1004a17"),
          Song.new(name: "願往生歌", first: "1012c18", last: "1012c23"),
          Song.new(name: "兜率歌", first: "1013b24", last: "1013b26"),
          Song.new(name: "祭亡妹歌", first: "1013c11", last: "1013c16"),
          Song.new(name: "彗星歌", first: "1015a13", last: "1015a19"),
          Song.new(name: "怨歌", first: "1016b02", last: "1016b07"),
          Song.new(name: "遇賊歌", first: "1017a03", last: "1017a08")
        ].freeze,
        # The Kyunyŏ-jŏn, Han'guk Pulgyo chŏnsŏ vol. 4 (the Dongguk archive's
        # heading numbers): Kyunyŏ's eleven songs on Samantabhadra's vows,
        # each under its own heading in the seventh part.
        "urn:nabu:kabc-bj:H0060" => [
          Song.new(name: "禮敬諸佛歌", first: "010T"),
          Song.new(name: "稱讃如來歌", first: "011T"),
          Song.new(name: "廣修供養歌", first: "012T"),
          Song.new(name: "懺悔業障歌", first: "013T"),
          Song.new(name: "隨喜功德歌", first: "014T"),
          Song.new(name: "請轉法輪歌", first: "015T"),
          Song.new(name: "請佛住世歌", first: "016T"),
          Song.new(name: "常隨佛學歌", first: "017T"),
          Song.new(name: "恒順衆生歌", first: "018T"),
          Song.new(name: "普皆廻向歌", first: "019T"),
          Song.new(name: "摠結無盡歌", first: "020T")
        ].freeze
      }.freeze

      module_function

      # The songs the table names for +urn+ (empty for every other document).
      def songs_for(urn)
        SONGS.fetch(urn, [])
      end

      # +document+ with every passage of a listed song restaged as Old
      # Korean; the document itself unchanged when it holds no song. A song
      # whose first or last citation the document lacks is a ParseError: the
      # table no longer matches upstream, and a silent half-staging would
      # hide it.
      def restage(document, songs: songs_for(document.urn))
        return document if songs.empty?

        passages = document.passages
        citations = passages.map { |passage| passage.urn.delete_prefix("#{document.urn}:") }
        staged = staged_spans(document.urn, citations, songs)
        rebuilt = Nabu::Document.new(
          urn: document.urn, language: document.language, title: document.title,
          canonical_path: document.canonical_path, license_override: document.license_override,
          metadata: document.metadata.merge(INNER_PARTS => { LANGUAGE => { "kind" => "song",
                                                                           "names" => songs.map(&:name) } })
        )
        passages.each_with_index { |passage, index| rebuilt << restaged(passage, staged[index]) }
        rebuilt
      end

      # { passage index => [song, shared_line?] } over every listed song.
      def staged_spans(urn, citations, songs)
        songs.each_with_object({}) do |song, spans|
          first = citations.index(song.first)
          last = citations.index(song.last)
          if first.nil? || last.nil? || last < first
            raise Nabu::ParseError, "#{urn}: hyangchal song #{song.name} (#{song.first}–#{song.last}) " \
                                    "is not in the document's passages — the song table no longer matches upstream"
          end

          (first..last).each { |index| spans[index] = [song, song.shared_line && index == first] }
        end
      end

      def restaged(passage, span)
        return passage unless span

        song, shared = span
        annotations = passage.annotations.merge("hyangchal" => song.name)
        annotations["hyangchal_shared_line"] = true if shared
        Nabu::Passage.new(urn: passage.urn, language: LANGUAGE, text: passage.text,
                          annotations: annotations, sequence: passage.sequence)
      end
    end
  end
end
