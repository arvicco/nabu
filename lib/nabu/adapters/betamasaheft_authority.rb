# frozen_string_literal: true

require "nokogiri"

require_relative "source_read"

module Nabu
  module Adapters
    # The Beta maṣāḥǝft place authorities a manuscript record points into:
    # the Places records (LOC… — towns, regions, monasteries as places,
    # 6,765 files) and the Institutions records (INS… — churches,
    # monasteries and libraries, ~925 files), each one TEI file named by
    # its id under thousand-range directories. A manuscript names its
    # origin (`<origPlace ref="INS0330DDQ"/>`, `<placeName ref="LOC…"/>`)
    # and its repository (`<repository ref="INS00001BL"/>`) by id alone —
    # the name, coordinates and settlement live here.
    #
    # The index is a filename map built once per instance (one directory
    # walk, no reads); a record is read only when an id is first asked for
    # and memoized, so a parse touches only the ~1,000 authorities the
    # manuscripts actually cite.
    #
    # == What one record yields
    #
    # name      the transliterated form (`<placeName type="normalized">`,
    #           "Dabra Ḍaḥay Qʷǝsqʷām"), else the English form, else the
    #           first non-empty placeName — upstream's own spelling
    # native    the first untyped Ethiopic-script placeName (ደብረ፡ ፀሐይ፡ ቍስቋም፡)
    # geo       "lat, lon" from the record's OWN `<geo>` ("12.6000 37.4666"
    #           upstream, space-separated), its @cert beside it; never
    #           borrowed from a settlement (the institution record states
    #           when it reused a town's point — that note rides upstream)
    # settlement/country  the first ref each names (LOC id or wd:Q…), the
    #           settlement's resolved name beside it
    # type      the place's @type ("church monastery", "warada", "city")
    class BetamasaheftAuthority
      Record = Data.define(:id, :name, :native, :geo, :geo_cert, :type, :settlement, :country)

      # +dirs+: the authority clones to index (missing dirs index nothing).
      def initialize(dirs)
        @paths = {}
        Array(dirs).each do |dir|
          Dir.glob(File.join(dir, "**", "*.xml")).each do |path|
            @paths[File.basename(path, ".xml")] ||= path
          end
        end
        @records = {}
      end

      def size = @paths.size

      # The record for +id+ ("LOC3577Gondar", "INS0330DDQ"), or nil when
      # no authority file carries it (a dangling ref upstream).
      def [](id)
        return nil if id.nil? || id.empty?
        return @records[id] if @records.key?(id)

        @records[id] = (path = @paths[id]) && read(id, path)
      end

      # The display name for +id+, or nil.
      def name(id) = self[id]&.name

      private

      def read(id, path)
        doc = Nokogiri::XML(SourceRead.utf8_file(path, label: "betamasaheft authority"))
        doc.remove_namespaces!
        place = doc.at_xpath("//listPlace/place") or return nil

        geo = place.at_xpath(".//location/geo")
        Record.new(
          id: id, name: display_name(place), native: native_name(place),
          geo: geo && geo_pair(geo.text), geo_cert: geo && presence(geo["cert"]),
          type: presence(place["type"]),
          settlement: ref_of(place.at_xpath("./settlement[@ref]")),
          country: ref_of(place.at_xpath("./country[@ref]"))
        )
      rescue Nokogiri::XML::SyntaxError
        nil
      end

      def display_name(place)
        names = place.xpath("./placeName")
        chosen = names.find { |n| n["type"] == "normalized" && text(n) } ||
                 names.find { |n| n["lang"] == "en" && text(n) } ||
                 names.find { |n| text(n) }
        chosen && text(chosen)
      end

      def native_name(place)
        form = place.xpath("./placeName").find { |n| n["type"].nil? && text(n)&.match?(/\p{Ethiopic}/) }
        form && text(form)
      end

      # Upstream writes "lat lon"; the house place lane reads "lat, lon".
      GEO = /\A(-?\d+(?:\.\d+)?)[\s,]+(-?\d+(?:\.\d+)?)\z/
      private_constant :GEO

      def geo_pair(raw)
        match = GEO.match(raw.to_s.strip) or return nil
        "#{match[1]}, #{match[2]}"
      end

      def ref_of(node)
        node && presence(node["ref"])
      end

      def text(node)
        presence(Normalize.nfc(node.text.gsub(/[[:space:]]+/, " ").strip))
      end

      def presence(value)
        value if value && !value.empty?
      end
    end
  end
end
