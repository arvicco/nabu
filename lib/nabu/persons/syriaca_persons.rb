# frozen_string_literal: true

require "json"

require_relative "../syriaca_tei"
require_relative "../pleiades"

module Nabu
  # The Syriaca.org person read seam: the persons (authors and saints) of
  # srophe/syriaca-data projected into the "syriaca" Store::PersonIndex
  # slice — the PnaPersons mold, driven from the Syriaca adapter's
  # person_index_producer at sync and rebuild — each person carrying, in
  # the texts lane, the WORKS the authority attributes to them: the
  # hagiography catalogue and the New Handbook of Syriac Literature, each
  # work resolved to the held document that holds it. The person card's
  # "texts: N (k held)" line is where a reader sees which of an author's
  # works the library holds and which it does not.
  #
  # == The records (censused 2026-12-20, upstream HEAD 05d74c29)
  #
  # 3,030 person files (2,826 person + 204 personGrp — groups such as the
  # "Greek Doctors"); 2,821 carry an English headword, 2,138 a Syriac one;
  # 1,214 a floruit, 613 a death date, 201 a birth date; 296 a live VIAF
  # URI. 2,824 work files (1,840 + 984), 1,611 naming an author by
  # syriaca.org person URI (121 two or more) — 129 distinct authors.
  #
  # == Projection onto the Person shape
  #
  # person_id = the record's number (= syriaca.org/person/<n>); name = the
  # English headword (else the first name); name_han — the native-form
  # lane — the Syriac headword; birth_year / death_year = the year of the
  # birth / death date (@when, else @notBefore, else @notAfter; signed);
  # female = the gender taxonomy "women"; refs = the live VIAF and
  # Wikidata URIs; attributes: floruit ("300–350", the floruit date's own
  # bounds) and kind "group" for a personGrp. Name keys: every persName
  # the record carries, all languages, through the shared fold.
  #
  # == Texts — the works, resolved against the held documents
  #
  # A person's texts are the authority's works naming them as author, in
  # id order, publication "<English title> [work <n>]"; the urn is the
  # held Digital Syriac Corpus document whose own work is that work, else
  # the first one whose parent-work ladder names it (Aphrahat's
  # Demonstrations resolve to the first Demonstration). A held document
  # whose author_ref names the person but whose own and parent works are
  # none of theirs in the authority rides after them as its own text
  # (publication = the document title) — held, never dropped.
  #
  # == Measured against the live catalogue (read-only, 2026-12-20)
  #
  # The held syriac-corpus documents: 632; 493 carry a syriaca.org author
  # URI (29 persons, every one in the authority) — 493 documents gain a
  # resolved author card; 372 cite an own work the authority holds, 379 a
  # parent work it holds (598 documents resolve at least one of author,
  # work or parent). The dry derivation over upstream HEAD 05d74c29:
  # 3,030 persons, 139 with texts — 1,958 texts, 498 resolved to 491
  # distinct held documents (Aphrahat 25 of 25 held; Ephrem 112 of 245).
  # No other held source carries a syriaca.org person or work URI as an
  # identifier (the HMML catalogue mentions three work URIs
  # in note prose only).
  module SyriacaPersons
    AUTHORITY = "syriaca"
    HELD_SOURCE = "syriac-corpus"

    PERSON_URI = %r{\Ahttps?://syriaca\.org/person/(\d+)\z}
    WORK_URI = %r{\Ahttps?://syriaca\.org/work/(\d+)\z}
    VIAF_OR_WIKIDATA = %r{\Ahttps?://(?:viaf\.org/viaf/\d+|www\.wikidata\.org/(?:wiki|entity)/Q\d+)\z}

    Census = Data.define(:persons, :links, :resolved, :seconds)

    # One authority work: its number, English (else first) title, and the
    # person numbers of its authors.
    Work = Data.define(:id, :title, :authors)

    module_function

    def present?(workdir)
      !SyriacaTei.records(workdir, SyriacaTei::PERSONS_DIR).empty?
    end

    # Every work record of both collections, id order.
    def works(workdir)
      records = SyriacaTei::WORKS_DIRS.flat_map { |dir| SyriacaTei.records(workdir, dir) }
      records.sort_by { |id, _path| id.to_i }.filter_map do |id, path|
        bibl = SyriacaTei.parse(path).at_xpath("//t:body/t:bibl", SyriacaTei::NS)
        next if bibl.nil?

        titles = bibl.xpath("t:title", SyriacaTei::NS)
        authors = bibl.xpath("t:author/@ref", SyriacaTei::NS).filter_map { |ref| ref.value[PERSON_URI, 1] }
        Work.new(id: id, title: SyriacaTei.headword(titles, "en") || titles.map { |t| SyriacaTei.text_of(t) }.first,
                 authors: authors.uniq)
      end
    end

    # Each derived Store::PersonIndex::Person, id order. +held+ resolves
    # works and authors to held documents (Held.empty: nothing held).
    def each_person(workdir, held: Held.empty)
      return enum_for(:each_person, workdir, held: held) unless block_given?

      by_author = Hash.new { |hash, key| hash[key] = [] }
      works(workdir).each { |work| work.authors.each { |author| by_author[author] << work } }
      SyriacaTei.records(workdir, SyriacaTei::PERSONS_DIR).each do |id, path|
        person = build_person(id, SyriacaTei.parse(path), works: by_author.fetch(id, []), held: held)
        yield person if person
      end
    end

    def build_person(id, doc, works:, held:)
      node = doc.at_xpath("//t:body/t:listPerson/t:person | //t:body/t:listPerson/t:personGrp", SyriacaTei::NS)
      return nil if node.nil?

      names = node.xpath("t:persName", SyriacaTei::NS)
      forms = names.map { |n| SyriacaTei.text_of(n) }.reject(&:empty?).uniq
      Store::PersonIndex::Person.new(
        authority: AUTHORITY, person_id: id,
        name: SyriacaTei.headword(names, "en") || forms.first,
        name_han: SyriacaTei.headword(names, "syr"),
        birth_year: year(node.at_xpath("t:birth/t:date", SyriacaTei::NS)),
        death_year: year(node.at_xpath("t:death/t:date", SyriacaTei::NS)),
        index_year: nil, dynasty: nil, dynasty_han: nil,
        female: female(node),
        name_keys: forms.map { |form| Nabu::Pleiades.name_key(form) }.uniq,
        refs: refs(node),
        attributes: attributes(node),
        texts: texts(id, works, held)
      )
    end

    # The year a date element states: @when, else @notBefore, else
    # @notAfter ("0364" → 364, "-0304" → -304); nil without one. A bare
    # month-day ("--04-07", a feast) is no year.
    def year(date)
      return nil if date.nil?

      value = %w[when notBefore notAfter].map { |attr| date[attr] }.compact.find { |v| v.match?(/\A-?\d/) }
      value && Integer(value[/\A-?\d+/], 10)
    end

    def female(node)
      gender = node.xpath("t:gender/@ana", SyriacaTei::NS).map(&:value).join(" ")
      return true if gender.include?("taxonomy/women")
      return false if gender.include?("taxonomy/men")

      nil
    end

    def refs(node)
      live = node.xpath("t:idno", SyriacaTei::NS).reject { |idno| idno["subtype"] == "deprecated" }
      uris = live.map { |idno| idno.text.strip }.grep(VIAF_OR_WIKIDATA).uniq
      uris.empty? ? nil : uris.join(" ")
    end

    def attributes(node)
      attributes = {}
      attributes["kind"] = "group" if node.name == "personGrp"
      floruit = node.at_xpath("t:floruit/t:date", SyriacaTei::NS)
      span = floruit && floruit_span(floruit)
      attributes["floruit"] = span if span
      attributes.empty? ? nil : attributes
    end

    def floruit_span(date)
      from = year_of(date["notBefore"] || date["when"] || date["from"])
      to = year_of(date["notAfter"] || date["to"])
      return nil if from.nil? && to.nil?
      return from.to_s if to.nil? || to == from

      from.nil? ? "–#{to}" : "#{from}–#{to}"
    end

    def year_of(value)
      value.to_s.match?(/\A-?\d/) ? Integer(value[/\A-?\d+/], 10) : nil
    end

    def texts(person_id, works, held)
      own = works.map do |work|
        Store::PersonIndex::Text.new(publication: "#{work.title} [work #{work.id}]", urn: held.urn_for_work(work.id))
      end
      ids = works.map(&:id)
      extra = held.documents_by(person_id).reject { |doc| doc.works.intersect?(ids) }.map do |doc|
        Store::PersonIndex::Text.new(publication: doc.title, urn: doc.urn)
      end
      texts = own + extra
      texts.empty? ? nil : texts
    end

    # The held Digital Syriac Corpus documents, read once per derivation:
    # each one's own work, parent-work ladder and author, by syriaca.org
    # number.
    class Held
      Document = Data.define(:urn, :title, :work, :parents, :author) do
        def works = [work, *parents].compact
      end

      def self.empty = new([])

      def self.from_catalog(db)
        rows = db[:documents].join(:sources, id: :source_id)
                             .where(Sequel[:sources][:slug] => HELD_SOURCE, Sequel[:documents][:withdrawn] => false)
                             .order(Sequel[:documents][:id])
                             .select_map([Sequel[:documents][:urn], Sequel[:documents][:title],
                                          Sequel[:documents][:metadata_json]])
        new(rows.map { |urn, title, json| document(urn, title, json) })
      end

      def self.document(urn, title, json)
        meta = JSON.parse(json.to_s)
        Document.new(urn: urn, title: title,
                     work: meta["work"].to_s[WORK_URI, 1],
                     parents: Array(meta["parent_work_refs"]).filter_map { |ref| ref.to_s[WORK_URI, 1] },
                     author: meta["author_ref"].to_s[PERSON_URI, 1])
      rescue JSON::ParserError
        Document.new(urn: urn, title: title, work: nil, parents: [], author: nil)
      end

      def initialize(documents)
        @documents = documents
        @by_work = {}
        @by_parent = {}
        documents.each do |doc|
          @by_work[doc.work] ||= doc.urn if doc.work
          doc.parents.each { |parent| @by_parent[parent] ||= doc.urn }
        end
        @by_author = documents.select(&:author).group_by(&:author)
      end

      # The held document holding work +id+ itself, else the first whose
      # parent ladder names it; nil when none is held.
      def urn_for_work(id) = @by_work[id] || @by_parent[id]

      def documents_by(person_id) = @by_author.fetch(person_id, [])
    end

    # The sync/rebuild derivation seam: the "syriaca" person-index slice,
    # wholesale, its texts resolved against the catalogue's held
    # syriac-corpus documents. No person records → honest no-op.
    class Producer
      def initialize(catalog:)
        @catalog = catalog
      end

      def authority = AUTHORITY

      # The source whose held documents the texts lane resolves against —
      # a dirty one re-derives this slice in an incremental rebuild.
      def reads_sources = [HELD_SOURCE]

      def run(_slug, workdir:)
        return nil unless SyriacaPersons.present?(workdir) && Store::PersonIndex.available?(@catalog)

        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        held = Held.from_catalog(@catalog)
        persons = SyriacaPersons.each_person(workdir, held: held).to_a
        count = Store::PersonIndex.derive!(@catalog, persons: persons, authority: AUTHORITY)
        return nil if count.nil?

        texts = persons.flat_map { |person| Array(person.texts) }
        Census.new(persons: count, links: texts.size, resolved: texts.count(&:urn),
                   seconds: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)
      end
    end
  end
end
