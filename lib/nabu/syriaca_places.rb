# frozen_string_literal: true

require_relative "syriaca_tei"
require_relative "pleiades"
require_relative "place_refs"

module Nabu
  # The Syriaca.org place read seam (the cigs gazetteer-module mold): the
  # Syriac Gazetteer's place records (srophe/syriaca-data
  # data/places/tei/<n>.xml) projected into the "syriaca" slice of the
  # namespaced place index, plus the crosswalk rows the records themselves
  # assert. Read-only on canonical.
  #
  # == The records (censused 2026-12-20, upstream HEAD 05d74c29)
  #
  # 3,485 place records, one TEI file each: body/listPlace/place with
  # @type (settlement 1,867, church 424, monastery 319, diocese 286,
  # region 285, river, building, province, mountain …), placeName
  # children in English, Syriac (954 records) and Arabic (801), a
  # location[@type='gps'] point on 926, and idno URIs — the record's own
  # syriaca.org URI, and on 580 records a Pleiades URI.
  #
  # == What a row carries
  #
  # id = the record's number (the file name, = its syriaca.org/place/<n>
  # URI — the `syriaca:` namespace); title = the English headword; name
  # keys = every placeName directly under the place, all scripts, folded
  # through the shared Pleiades key rule (Syriac and Arabic untouched,
  # Latin case-folded) — placeNames inside a description name OTHER
  # places and are never keys; the point = the GPS location marked
  # preferred, else the first; place_types = [@type]; crosswalks = the
  # pleiades/geonames ids the record's live idnos assert (read through
  # Nabu::PlaceRefs), never its own or a deprecated syriaca id.
  #
  # == Honest scope notes
  #
  # * No time_periods: upstream dates places by events and confession
  #   states, not a period vocabulary — not projected (declared).
  # * A record that absorbed another (4027 Joppa ← 4074) keeps the
  #   absorbed id as a deprecated idno; a ref to the deprecated id does
  #   not resolve (one such record on 2026-12-20).
  # * The parent region (relation/@type contained) is not projected.
  #
  # == Held documents citing a syriaca place
  #
  # Measured 2026-12-20 over the held Syriac sources' canonical trees and
  # the live catalogue (read-only): no held document carries a syriaca
  # place id in its metadata or on its place axis. The Digital Syriac
  # Corpus cites three place URIs, all in sourceDesc imprints (pubPlace)
  # or note prose, never as the text's place — so 0 held documents gain a
  # resolved place through this slice today; the slice serves the place
  # card (Syriac and Arabic toponyms, the Pleiades equivalence).
  module SyriacaPlaces
    GAZETTEER = "syriaca"

    Row = Data.define(:id, :title, :lat, :lon, :place_types, :time_periods, :name_keys, :crosswalks)

    module_function

    def present?(workdir)
      !SyriacaTei.records(workdir, SyriacaTei::PLACES_DIR).empty?
    end

    # The derived place rows, id order; [] when no record is on disk.
    def rows(workdir)
      SyriacaTei.records(workdir, SyriacaTei::PLACES_DIR).filter_map do |id, path|
        build_row(id, SyriacaTei.parse(path))
      end
    end

    def build_row(id, doc)
      place = doc.at_xpath("//t:body//t:listPlace/t:place", SyriacaTei::NS)
      return nil if place.nil?

      names = place.xpath("t:placeName", SyriacaTei::NS)
      forms = names.map { |n| SyriacaTei.text_of(n) }.reject(&:empty?).uniq
      lat, lon = point(place)
      Row.new(
        id: id,
        title: SyriacaTei.headword(names, "en") || forms.first,
        lat: lat, lon: lon,
        place_types: [place["type"]].compact,
        time_periods: [],
        name_keys: forms.map { |n| Nabu::Pleiades.name_key(n) }.uniq,
        crosswalks: crosswalks(place)
      )
    end

    # "lat lon" of the preferred GPS location, else the first one.
    def point(place)
      gps = place.xpath("t:location[@type='gps']", SyriacaTei::NS)
      chosen = gps.find { |loc| loc["subtype"] == "preferred" } || gps.first
      text = chosen&.at_xpath("t:geo", SyriacaTei::NS)&.text.to_s
      lat, lon = text.split.map { |value| Float(value, exception: false) }
      lat && lon ? [lat, lon] : [nil, nil]
    end

    def crosswalks(place)
      live = place.xpath("t:idno", SyriacaTei::NS).reject do |idno|
        idno["type"] == "deprecated" || idno["subtype"] == "deprecated"
      end
      Nabu::PlaceRefs.ids(live.map { |idno| idno.text.strip }.join(" "))
                     .reject { |namespace, _id| namespace == GAZETTEER }
    end

    # The sync/rebuild derivation seam: the syriaca place-index slice + this
    # source's crosswalk slice, both wholesale. No records → honest no-op.
    class Producer
      def initialize(catalog:)
        @catalog = catalog
      end

      def run(_slug, workdir:)
        return nil unless SyriacaPlaces.present?(workdir)

        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        rows = SyriacaPlaces.rows(workdir)
        count = Store::PlaceIndex.derive!(@catalog, gazetteer: GAZETTEER, places: rows,
                                                    names_for: :name_keys.to_proc)
        return nil if count.nil?

        derive_crosswalk!(rows)
        Store::PlaceIndex::Producer::Census.new(
          places: count, seconds: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
        )
      end

      private

      def derive_crosswalk!(rows)
        return unless @catalog.table_exists?(:place_crosswalk)

        inserts = rows.flat_map do |row|
          row.crosswalks.map do |gazetteer, id|
            { source: GAZETTEER, gazetteer_a: GAZETTEER, id_a: row.id, gazetteer_b: gazetteer, id_b: id }
          end
        end
        @catalog.transaction do
          @catalog[:place_crosswalk].where(source: GAZETTEER).delete
          inserts.uniq.each_slice(1_000) { |slice| @catalog[:place_crosswalk].multi_insert(slice) }
        end
      end
    end
  end
end
