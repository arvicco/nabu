# frozen_string_literal: true

require_relative "normalize"

module Nabu
  # A pure READ seam over the LiGre Lemma Bank dump — the Ancient Greek
  # lemma bank built on the LiLa model (Ghent University; Swaelens, Mambrini
  # and Passarotti 2026): given a Greek lemma string (folded per the house
  # Greek fold), return the LiGre lemma record(s) — {IRI, citation form,
  # POS, gender, written representations, lemma variants}. The Greek twin
  # of Nabu::Lila: NO catalog table and NO migration; LiGre is registered as
  # a feature module (kind: module) whose canonical asset is the
  # ttl/ligre_lemmabank.ttl Turtle dump, and this resolver reads that dump
  # directly.
  #
  # == The dump shape (read from the v0.8.1 bytes, 2026-12-13)
  #
  # ttl/ligre_lemmabank.ttl (26.7 MB) is rdflib-style Turtle: @prefix
  # lines, then one blank-line-separated block per subject, the subject as
  # a full IRI and the predicates four-space indented, ";"-terminated, the
  # block closed by " .":
  #
  #   <https://w3id.org/ligre/data/id/lemma/15308> a lila:Lemma ;
  #       rdfs:label "αὐτοκράτωρ" ;
  #       lila:hasPOS lila:noun ;
  #       lila:hasGender lila:masculine ;
  #       dcterms:isPartOf <https://w3id.org/ligre/data/id/lemma/LemmaBank> ;
  #       ontolex:writtenRep "αὐτοκράτωρ"@grc .
  #
  # A spelling variant adds a second writtenRep on a continuation line
  # ("ἀπενέπω"@grc,\n        "ἀπεννέπω"@grc .); a related distinct lemma
  # is a lila:lemmaVariant <IRI> (14 at v0.8.1); a retired lemma keeps its
  # IRI with only rdfs:label, dcterms:isReplacedBy <IRI> and owl:deprecated
  # true (3). The dataset description, its creators and licence follow as
  # non-lemma blocks, which the subject pattern skips. Census of the dump:
  # 100,200 lila:Lemma blocks (the VoID class partition's 100,200) + 3
  # retired IRIs; 100,271 writtenReps; 40,940 genders.
  #
  # == Why a line reader, not an RDF parser
  #
  # Nabu::Lila's posture: the dump is machine-emitted with exactly the line
  # shapes above, no new gem, streamed line by line (26 MB), and loaded
  # lazily by a consumer only when it needs it.
  class Ligre
    # One LiGre lemma record. +ligre_id+ is the full IRI; +form+ the
    # rdfs:label (the citation form); +pos+ the bare LiLa POS token
    # (noun/verb/adjective/proper_noun/…); +gender+ the bare gender token or
    # nil; +variants+ every ontolex:writtenRep in file order (the citation
    # form among them); +lemma_variants+ the IRIs of the related lemmas;
    # +replaced_by+ the replacing IRI of a retired lemma (nil when live).
    Record = Data.define(:ligre_id, :form, :pos, :gender, :variants, :lemma_variants, :replaced_by) do
      def initialize(gender: nil, lemma_variants: [], replaced_by: nil, **) = super

      def deprecated? = !replaced_by.nil?
    end

    LEMMA_IRI = "https://w3id.org/ligre/data/id/lemma/"
    LANGUAGE = "grc"
    DUMP = File.join("ttl", "ligre_lemmabank.ttl")

    SUBJECT = /\A<#{Regexp.escape(LEMMA_IRI)}(\d+)>\s+(.*)\z/
    LABEL = /rdfs:label\s+"([^"]*)"/
    POS = /\Alila:hasPOS\s+lila:(\w+)/
    GENDER = /\Alila:hasGender\s+lila:(\w+)/
    LEMMA_VARIANT = /\Alila:lemmaVariant\s+<#{Regexp.escape(LEMMA_IRI)}(\d+)>/
    REPLACED_BY = /dcterms:isReplacedBy\s+<#{Regexp.escape(LEMMA_IRI)}(\d+)>/
    WRITTEN_REP = /"([^"]*)"@grc/
    REP_CONTINUATION = /\A"[^"]*"@grc/

    # Build a resolver from a Turtle dump file, streamed line by line.
    def self.load(ttl_path)
      File.open(ttl_path, "r:UTF-8") { |io| from_lines(io) }
    end

    # The resolver from the canonical tree, or nil when `nabu sync ligre`
    # has not landed the dump (absent-tree behavior is byte-identical).
    def self.load_default(config: Nabu::Config.load)
      path = File.join(config.canonical_dir, "ligre", DUMP)
      File.file?(path) ? load(path) : nil
    end

    # Build a resolver from any line-enumerable of the dump. Indexes every
    # live lemma by the folded form of its label and of each written
    # representation; every record (retired ones included) by its id.
    def self.from_lines(lines)
      by_id = {}
      current = nil
      lines.each do |line|
        stripped = line.strip
        next if stripped.empty? || stripped.start_with?("@prefix")

        if (m = SUBJECT.match(stripped))
          current = { id: m[1], label: nil, pos: nil, gender: nil, reps: [], variants: [], replaced_by: nil }
          collect(current, m[2])
        elsif current
          collect(current, stripped)
        end
        next unless current && stripped.end_with?(".")

        record = build(current)
        by_id[record.ligre_id] = record if record
        current = nil
      end
      new(by_id)
    end

    def self.collect(current, text)
      if (m = LABEL.match(text)) then current[:label] = m[1]
      elsif (m = POS.match(text)) then current[:pos] = m[1]
      elsif (m = GENDER.match(text)) then current[:gender] = m[1]
      elsif (m = LEMMA_VARIANT.match(text)) then current[:variants] << "#{LEMMA_IRI}#{m[1]}"
      elsif text.start_with?("ontolex:writtenRep") || REP_CONTINUATION.match?(text)
        current[:reps].concat(text.scan(WRITTEN_REP).flatten)
      end
      current[:replaced_by] = "#{LEMMA_IRI}#{Regexp.last_match(1)}" if text =~ REPLACED_BY
    end
    private_class_method :collect

    def self.build(current)
      form = current[:label] || current[:reps].first
      return nil if form.nil? || form.empty?

      Record.new(ligre_id: "#{LEMMA_IRI}#{current[:id]}", form: Normalize.nfc(form), pos: current[:pos],
                 gender: current[:gender], variants: current[:reps].map { |rep| Normalize.nfc(rep) }.uniq,
                 lemma_variants: current[:variants], replaced_by: current[:replaced_by])
    end
    private_class_method :build

    # The house Greek fold (Normalize.search_form, language grc: NFC,
    # case, diacritics) — the key the lemma index and define fold to.
    def self.fold(form)
      Nabu::Normalize.search_form(form, language: LANGUAGE)
    end

    def initialize(by_id)
      @by_id = by_id
      @index = Hash.new { |hash, key| hash[key] = [] }
      by_id.each_value do |record|
        next if record.deprecated?

        ([record.form] + record.variants).map { |f| self.class.fold(f) }.uniq.each { |key| @index[key] << record }
      end
    end

    # Every live LiGre lemma whose citation form or any written
    # representation folds to +form+, in a stable order (form, then IRI).
    # Homographs (α the letter and α the numeral) both answer. [] for an
    # unknown form.
    def lookup(form)
      @index.fetch(self.class.fold(form.to_s), []).sort_by { |r| [r.form, r.ligre_id] }
    end

    # The record of one IRI (or bare numeric id), a retired one included;
    # nil when the dump has no such lemma.
    def find(id)
      @by_id[id.to_s.start_with?("http") ? id.to_s : "#{LEMMA_IRI}#{id}"]
    end

    # How many lemma records the dump holds (live + retired).
    def size = @by_id.size

    # How many live lemmas.
    def live_count = @by_id.count { |_id, record| !record.deprecated? }
  end
end
