# frozen_string_literal: true

require "date"
require "json"
require "time"

require_relative "../version"
require_relative "../ops/library_state"

module Nabu
  module Query
    # A source's upstream pins with their retrieval dates, read from the
    # history ledger (pins.fetched_at, ledger migration 016). A pin fetched
    # before that column existed carries no retrieval date; the source's
    # last successful sync stands in for it, labeled as such (basis
    # :synced) — never presented as a retrieval. Shared by `nabu cite` and
    # the `nabu show` upstream line.
    module UpstreamPins
      # +retrieved+ is a Date or nil; +basis+ :fetched (the pin's own
      # retrieval date), :synced (the last sync's date), or nil (neither).
      Pin = Data.define(:repo_url, :sha, :retrieved, :basis)

      module_function

      # The pins of +slug+, repo-url order. Without ledger pins, the
      # catalog's mirrored last_sync_sha (+fallback_sha+) at +upstream_url+
      # stands in; nothing at all yields [].
      def for_source(ledger, slug, upstream_url: nil, fallback_sha: nil)
        rows = pin_rows(ledger, slug)
        if rows.empty?
          return [] if fallback_sha.to_s.empty?

          rows = [{ repo_url: upstream_url, last_sync_sha: fallback_sha, fetched_at: nil }]
        end
        synced = last_sync_date(ledger, slug)
        rows.map do |row|
          fetched = row[:fetched_at] && Time.iso8601(row[:fetched_at].to_s).utc.to_date
          Pin.new(repo_url: row[:repo_url], sha: row[:last_sync_sha], retrieved: fetched || synced,
                  basis: if fetched
                           :fetched
                         else
                           (synced ? :synced : nil)
                         end)
        end
      end

      # #for_source for the catalogued source +slug+: its upstream url and
      # mirrored last_sync_sha read from the catalog's sources row (the
      # show card's upstream line and nabu_show's upstream block share it).
      # +ledger+ may be nil (the catalog's mirrored sha then stands alone).
      def for_catalog_source(catalog, ledger, slug)
        source = catalog[:sources].where(slug: slug).select(:upstream_url, :last_sync_sha).first
        for_source(ledger, slug, upstream_url: source&.dig(:upstream_url), fallback_sha: source&.dig(:last_sync_sha))
      end

      def pin_rows(ledger, slug)
        return [] if ledger.nil? || !ledger.table_exists?(:pins)

        columns = %i[repo_url last_sync_sha]
        columns << :fetched_at if ledger[:pins].columns.include?(:fetched_at)
        ledger[:pins].where(source_slug: slug).exclude(last_sync_sha: nil).order(:repo_url).select(*columns).all
      end

      # The date of the source's latest successful sync (ledger runs store
      # local wall-clock times, read back in the same zone).
      def last_sync_date(ledger, slug)
        return nil if ledger.nil? || !ledger.table_exists?(:runs)

        finished = ledger[:runs].where(source_slug: slug, kind: "sync", status: "succeeded")
                                .exclude(finished_at: nil).max(:finished_at)
        return nil if finished.nil?

        finished.is_a?(Time) ? finished.to_date : Time.parse(finished.to_s).to_date
      end

      # The newest retrieval among +pins+ (nil when none is dated).
      def retrieved(pins) = pins.filter_map(&:retrieved).max

      # One short human phrase: "pin <sha12>, retrieved <date>". With
      # +limit+, a longer list names its first +limit+ pins and counts the
      # rest ("… and 135 more": an Oracc source holds one pin per project
      # archive).
      def phrase(pins, limit: nil)
        return "upstream pin not recorded" if pins.empty?

        shas = if pins.size == 1
                 "upstream pin #{pins.first.sha.to_s[0, 12]}"
               else
                 shown = limit ? pins.first(limit) : pins
                 rest = pins.size - shown.size
                 "upstream pins #{shown.map { |pin| "#{pin.repo_url}@#{pin.sha.to_s[0, 12]}" }.join(', ')}" \
                   "#{" … and #{rest} more" if rest.positive?}"
               end
        "#{shas}, #{date_phrase(pins)}"
      end

      def date_phrase(pins)
        date = retrieved(pins)
        return "retrieval date not recorded" if date.nil?
        return "retrieved #{date.iso8601}" if pins.any? { |pin| pin.basis == :fetched && pin.retrieved == date }

        "last synced #{date.iso8601} (retrieval date not recorded)"
      end
    end

    # `nabu cite URN`: one passage or document resolved to the facts a
    # citation needs — what it is (urn, title, content hash, revision),
    # whose it is (the source's name, its own licence wording and class,
    # its credit line), where and when it came from (upstream url, pins,
    # retrieval date) and which library quoted it (Nabu version, library
    # state with its first-seen date). +authors+: the document's author
    # facet values in facet order, each once (the show card's author line);
    # empty when the document names none. Formatting is CiteFormat's.
    class Cite
      # The printed edition a text was keyed from, as its source's adapter
      # recorded it: the TEI header's editors and biblStruct imprint, or
      # (+description+) the CTS catalogue's prose line for it, verbatim.
      # +translators+: the translation's translators, whom the header lists
      # among its editors; they are named as translators, not editors.
      PrintedEdition = Data.define(:editors, :title, :statement, :volume, :series, :series_volume,
                                   :place, :publisher, :date, :description, :translators) do
        def initialize(translators: [], **)
          super
        end

        # A structured imprint (place or publisher held apart), as opposed
        # to editors and a date alone or a catalogue line.
        def imprint? = !(place.nil? && publisher.nil?)

        # "David B. Monro and Thomas W. Allen, Homeri Opera, Editio Tertia,
        # vol. 1-2 (Scriptorum …). Oxford: Clarendon Press, 1908-1920"; the
        # catalogue line itself when that is all that is held.
        def phrase
          return description.delete_suffix(".") if description && !imprint?

          head = [editor_names, title, translator_words, statement, volume && "vol. #{volume}"].compact.join(", ")
          head = "#{head} (#{[series, series_volume].compact.join(' ')})" if series
          imprint = [place, publisher].compact.join(": ")
          return [head, date].compact.reject(&:empty?).join(", ") if imprint.empty?

          [head, [imprint, date].compact.join(", ")].reject(&:empty?).join(". ")
        end

        def editor_names = names(editors)

        # "translated by Rev. Canon Roberts", nil without a translator.
        def translator_words = (list = names(translators)) && "translated by #{list}"

        def names(people)
          return nil if people.empty?

          people.size == 1 ? people.first : "#{people[0..-2].join(', ')} and #{people.last}"
        end

        # Where the edition line came from, as the text format says it.
        def basis = description && !imprint? ? "as the CTS catalogue describes it" : "as the TEI header names it"
      end

      Citation = Data.define(
        :urn, :grain, :title, :document_urn, :language, :content_sha256, :revision, :withdrawn,
        :source_slug, :source_name, :license, :license_class, :credit, :upstream_url,
        :pins, :nabu_version, :state, :authors, :printed
      ) do
        # printed: the PrintedEdition the text was keyed from, nil when not
        # held (#printed_for).
        def initialize(authors: [], printed: nil, **)
          super
        end

        def retrieved = UpstreamPins.retrieved(pins)

        # The printed edition as one phrase ("David B. Monro and Thomas W.
        # Allen, … Oxford: Clarendon Press, 1908-1920"), nil when not held.
        def edition = printed&.phrase
      end

      def initialize(catalog:, ledger:)
        @catalog = catalog
        @ledger = ledger
      end

      # The Citation for +urn+ (a passage or document urn), nil when the
      # catalog holds neither.
      def run(urn)
        row = passage_row(urn) || document_row(urn)
        return nil if row.nil?

        pins = UpstreamPins.for_source(@ledger, row[:source_slug], upstream_url: row[:upstream_url],
                                                                   fallback_sha: row[:last_sync_sha])
        Citation.new(
          urn: urn, grain: row[:grain], title: row[:title], document_urn: row[:document_urn],
          language: row[:language], content_sha256: row[:content_sha256], revision: row[:revision],
          withdrawn: flag?(row[:withdrawn]) || flag?(row[:document_withdrawn]), source_slug: row[:source_slug],
          source_name: row[:source_name], license: row[:license], license_class: row[:license_class],
          credit: blank_to_nil(row[:credit]), upstream_url: row[:upstream_url], pins: pins,
          nabu_version: Nabu::VERSION, state: Ops::LibraryState.current(catalog: @catalog, ledger: @ledger),
          authors: authors_for(row[:document_id]), printed: printed_for(row)
        )
      end

      # The adapters whose `editors` / `source_date` / `edition_*` metadata
      # are the printed edition's: the Perseus family reads them from the
      # TEI header (titleStmt <editor>, the sourceDesc biblStruct imprint)
      # and the work's __cts__.xml description. Named one by one: other
      # adapters use the same key names for other things (PTA's header is
      # of another shape; perseus-latin-treebank is no Perseus reader).
      # const: the adapters of the Perseus reader family, named one by one
      # (a new family member is added here with its header checked).
      EDITION_ADAPTERS = %w[Perseus PerseusLatin PerseusAnglit PerseusFarsilit First1kGreek Csel]
                         .map { |name| "Nabu::Adapters::#{name}" }.freeze
      # const: the Patristic Text Archive's reader (#pta_printed): a class name
      # matched against the catalogue's adapter_class, never the class
      # itself (a reader boot leaves the adapter tree unloaded).
      PTA_ADAPTER = %w[Pta].map { |name| "Nabu::Adapters::#{name}" }.first.freeze

      private

      # The PrintedEdition from the family's metadata; nil when it names
      # no editor, no imprint and no catalogue line (a date alone names
      # no edition).
      def printed_for(row)
        return pta_printed(row) if row[:adapter_class].to_s == PTA_ADAPTER
        return nil unless EDITION_ADAPTERS.include?(row[:adapter_class].to_s)

        meta = JSON.parse(row[:metadata_json].to_s)
        value = ->(key) { blank_to_nil(meta[key]) }
        translators = Array(meta["translator"]).map { |name| name.to_s.strip }.reject(&:empty?)
        printed = PrintedEdition.new(
          editors: Array(meta["editors"]).map { |name| name.to_s.strip }.reject(&:empty?) - translators,
          translators: translators,
          title: value["edition_title"], statement: value["edition_statement"], volume: value["edition_volume"],
          series: value["edition_series"], series_volume: value["edition_series_volume"],
          place: value["edition_pub_place"], publisher: value["edition_publisher"], date: value["source_date"],
          description: value["edition_description"]
        )
        return nil if printed.editors.empty? && printed.translators.empty? && !printed.imprint? &&
                      printed.description.nil?

        printed
      rescue JSON::ParserError
        nil
      end

      # The Patristic Text Archive's printed edition: its edition's
      # __cts__ description, which the reader keeps verbatim as "edition"
      # ("Jean-Paul Migne (ed.), Patrologia graeca. 48. Paris 1862, …").
      # Its other header keys are of another shape and are not read.
      def pta_printed(row)
        line = blank_to_nil(JSON.parse(row[:metadata_json].to_s)["edition"])
        return nil if line.nil?

        PrintedEdition.new(editors: [], title: nil, statement: nil, volume: nil, series: nil, series_volume: nil,
                           place: nil, publisher: nil, date: nil, description: line)
      rescue JSON::ParserError
        nil
      end

      # The document's author facet values, facet order, each once — the
      # same read as the show card's author line.
      def authors_for(document_id)
        return [] unless @catalog.table_exists?(:document_facets)

        @catalog[:document_facets].where(document_id: document_id, facet: "author")
                                  .order(:id).select_map(:value).uniq
      end

      def passage_row(urn)
        row = joined(@catalog[:passages].join(:documents, id: Sequel[:passages][:document_id]))
              .where(Sequel[:passages][:urn] => urn)
              .select_append(Sequel[:passages][:content_sha256].as(:content_sha256),
                             Sequel[:passages][:revision].as(:revision),
                             Sequel[:passages][:language].as(:language),
                             Sequel[:passages][:withdrawn].as(:withdrawn),
                             Sequel[:documents][:withdrawn].as(:document_withdrawn))
              .first
        row&.merge(grain: :passage)
      end

      def document_row(urn)
        row = joined(@catalog[:documents]).where(Sequel[:documents][:urn] => urn)
                                          .select_append(Sequel[:documents][:content_sha256].as(:content_sha256),
                                                         Sequel[:documents][:revision].as(:revision),
                                                         Sequel[:documents][:language].as(:language),
                                                         Sequel[:documents][:withdrawn].as(:withdrawn))
                                          .first
        row&.merge(grain: :document)
      end

      def joined(dataset)
        dataset.join(:sources, id: Sequel[:documents][:source_id]).select(
          Sequel[:documents][:id].as(:document_id),
          Sequel[:documents][:urn].as(:document_urn), Sequel[:documents][:title].as(:title),
          Sequel[:sources][:slug].as(:source_slug), Sequel[:sources][:name].as(:source_name),
          Sequel[:sources][:license].as(:license), Sequel[:sources][:credit].as(:credit),
          Sequel[:sources][:upstream_url].as(:upstream_url), Sequel[:sources][:last_sync_sha].as(:last_sync_sha),
          Sequel[:sources][:adapter_class].as(:adapter_class), Sequel[:documents][:metadata_json].as(:metadata_json),
          Sequel.function(:coalesce, Sequel[:documents][:license_override], Sequel[:sources][:license_class])
                .as(:license_class)
        )
      end

      def flag?(value) = [true, 1, "t"].include?(value)

      def blank_to_nil(value)
        value.to_s.strip.empty? ? nil : value.to_s.strip
      end
    end

    # The three renderings of a Cite::Citation. Every date is a calendar
    # date (ISO 8601); no rendering carries a time of day.
    module CiteFormat
      # const: the closed set of renderings this module implements — a code
      # enumeration, not a corpus claim
      FORMATS = %w[text bibtex csl-json].freeze

      module_function

      def render(citation, format)
        case format
        when "text" then text(citation)
        when "bibtex" then bibtex(citation)
        when "csl-json" then csl_json(citation)
        else raise ArgumentError, "unknown citation format #{format.inspect} (#{FORMATS.join(', ')})"
        end
      end

      def text(citation)
        lines = []
        lines << "#{author_prefix(citation)}#{title(citation)}. #{citation.urn} (#{grain_phrase(citation)})."
        if (printed = citation.printed)
          lines << "Edition: #{printed.phrase} (the printed edition, #{printed.basis})."
        end
        where = citation.upstream_url ? ", #{citation.upstream_url}" : ""
        lines << "#{citation.source_name} (#{citation.source_slug})#{where} — #{UpstreamPins.phrase(citation.pins)}."
        lines << "Credit: #{citation.credit}" if citation.credit
        lines << "Licence: #{licence_phrase(citation)}"
        lines << "Content sha256: #{citation.content_sha256}"
        lines << "Cited from Nabu #{citation.nabu_version}, library state #{state_label(citation)}."
        "#{lines.join("\n")}\n"
      end

      # @misc for the digital text; with a structured printed imprint the
      # entry is the printed book's (@book, or @incollection when the
      # edition's own title is not the work's): editor, edition, volume,
      # series, address, publisher and year are the print's, and the
      # digital source moves to the note.
      def bibtex(citation)
        printed = imprinted(citation)
        fields = []
        fields << ["author", escape(citation.authors.join(" and "))] unless citation.authors.empty?
        fields << ["title", escape("#{title(citation)}, #{citation.urn}")]
        fields << ["booktitle", escape(printed.title)] if container?(citation, printed)
        fields.concat(printed ? bibtex_print(printed) : [["publisher", escape(citation.source_name)]])
        fields << ["howpublished", "\\url{#{citation.upstream_url}}"] if citation.upstream_url
        fields << ["version", escape(citation.pins.map(&:sha).join(", "))] unless citation.pins.empty?
        if (date = citation.retrieved)
          fields << ["urldate", date.iso8601]
          fields << ["year", date.year.to_s] unless printed&.date
        end
        fields << ["note", escape(note(citation))]
        body = fields.map { |name, value| "  #{name} = {#{value}}," }.join("\n")
        "@#{bibtex_type(citation, printed)}{#{bibtex_key(citation.urn)},\n#{body}\n}\n"
      end

      def bibtex_print(printed)
        [["editor", printed.editors.join(" and ")], ["translator", printed.translators.join(" and ")],
         ["edition", printed.statement], ["volume", printed.volume],
         ["series", printed.series], ["number", printed.series_volume], ["address", printed.place],
         ["publisher", printed.publisher], ["year", printed.date]]
          .reject { |_, value| value.nil? || value.empty? }
          .map { |name, value| [name, escape(value)] }
      end

      def bibtex_type(citation, printed)
        return "misc" unless printed

        container?(citation, printed) ? "incollection" : "book"
      end

      # A dataset for the digital text; with a structured printed imprint
      # the item is the print (a book, or a chapter of the edition when
      # the edition's own title is not the work's), the digital source in
      # "source". A catalogue line alone rides the note.
      def csl_json(citation)
        printed = imprinted(citation)
        item = { "id" => citation.urn, "type" => csl_type(citation, printed), "title" => title(citation) }
        item["author"] = citation.authors.map { |name| { "literal" => name } } unless citation.authors.empty?
        printed ? item.merge!(csl_print(citation, printed)) : item["publisher"] = citation.source_name
        item["URL"] = citation.upstream_url if citation.upstream_url
        item["version"] = citation.pins.map(&:sha).join(", ") unless citation.pins.empty?
        if (date = citation.retrieved)
          item["accessed"] = { "date-parts" => [[date.year, date.month, date.day]] }
        end
        item["note"] = note(citation)
        item["custom"] = custom(citation)
        "#{JSON.pretty_generate([item])}\n"
      end

      def csl_type(citation, printed)
        return "dataset" unless printed

        container?(citation, printed) ? "chapter" : "book"
      end

      def csl_print(citation, printed)
        {
          "container-title" => (printed.title if container?(citation, printed)),
          "editor" => (printed.editors.map { |name| { "literal" => name } } unless printed.editors.empty?),
          "translator" => (printed.translators.map { |name| { "literal" => name } } unless printed.translators.empty?),
          "edition" => printed.statement, "volume" => printed.volume,
          "collection-title" => printed.series, "collection-number" => printed.series_volume,
          "publisher" => printed.publisher, "publisher-place" => printed.place,
          "issued" => printed.date && csl_date(printed.date), "source" => citation.source_name
        }.compact
      end

      # "1908-1920" → [[1908], [1920]]; "1914" → [[1914]]; no year → literal.
      def csl_date(value)
        years = value.scan(/(?<!\d)\d{3,4}(?!\d)/).map(&:to_i)
        return { "literal" => value } if years.empty?

        { "date-parts" => [years.first, years.last].uniq.map { |year| [year] } }
      end

      # The PrintedEdition when it holds a structured imprint, else nil.
      def imprinted(citation) = citation.printed&.imprint? ? citation.printed : nil

      # The edition is a collection holding the work under its own title.
      def container?(citation, printed)
        return false if printed.nil? || printed.title.nil?

        printed.title.casecmp?(title(citation).to_s) == false
      end

      def custom(citation)
        state = citation.state
        {
          "urn" => citation.urn, "grain" => citation.grain.to_s, "document_urn" => citation.document_urn,
          "revision" => citation.revision, "content_sha256" => citation.content_sha256,
          "source" => citation.source_slug, "license" => citation.license,
          "license_class" => citation.license_class, "credit" => citation.credit, "edition" => citation.edition,
          "upstream_pins" => citation.pins.map do |pin|
            { "repo_url" => pin.repo_url, "sha" => pin.sha, "retrieved" => pin.retrieved&.iso8601,
              "retrieved_basis" => pin.basis&.to_s }
          end,
          "nabu_version" => citation.nabu_version,
          "library_state" => state&.id, "library_state_date" => state&.since&.iso8601
        }.compact
      end

      # The one-line note BibTeX and CSL carry: urn, licence, credit, hash,
      # retrieval, version and state.
      def note(citation)
        parts = [citation.urn, "Licence: #{licence_phrase(citation)}"]
        if (printed = citation.printed)
          parts << if printed.imprint?
                     "Digital text: #{citation.source_name} (#{citation.source_slug})"
                   else
                     "Printed edition: #{printed.phrase}"
                   end
        end
        parts << "Credit: #{citation.credit}" if citation.credit
        parts << "content sha256 #{citation.content_sha256}"
        parts << UpstreamPins.date_phrase(citation.pins) unless citation.pins.empty?
        parts << "cited from Nabu #{citation.nabu_version}, library state #{state_label(citation)}"
        parts.join("; ")
      end

      def title(citation) = citation.title.to_s.strip.empty? ? citation.document_urn : citation.title

      # "Homer. " before the title (several joined as the show card joins
      # them); nothing when the document names no author.
      def author_prefix(citation)
        return "" if citation.authors.empty?

        names = citation.authors.join(" · ")
        names.end_with?(".") ? "#{names} " : "#{names}. "
      end

      def grain_phrase(citation)
        phrase = "#{citation.grain}, revision #{citation.revision}"
        citation.withdrawn ? "#{phrase}, withdrawn" : phrase
      end

      def licence_phrase(citation)
        wording = citation.license.to_s.strip
        wording.empty? ? "[#{citation.license_class}]" : "#{wording} [#{citation.license_class}]"
      end

      def state_label(citation) = citation.state ? citation.state.label : "not computed"

      def bibtex_key(urn) = urn.delete_prefix("urn:").gsub(/[^A-Za-z0-9:._-]/, "_")

      BIBTEX_SPECIALS = { "\\" => "\\textbackslash{}", "&" => "\\&", "%" => "\\%", "$" => "\\$", "#" => "\\#",
                          "_" => "\\_", "{" => "\\{", "}" => "\\}", "~" => "\\textasciitilde{}",
                          "^" => "\\textasciicircum{}" }.freeze

      def escape(value) = value.to_s.gsub(/[\\&%$#_{}~^]/) { |char| BIBTEX_SPECIALS.fetch(char) }
    end
  end
end
