# frozen_string_literal: true

require "csv"
require_relative "../normalize"
require_relative "../shell"
require_relative "source_read"

module Nabu
  module Adapters
    # Latin WordNet 2.0, the Exeter export (github.com/ThomasK81/latinwordnet2:
    # "exported data from http://latinwordnet.exeter.ac.uk in various formats,
    # refreshed periodically"; last export 2019-08-05) — the Latin WordNet as
    # the Exeter project carried it forward from Minozzi's original, with its
    # own morphological lemma table. Its synsets are keyed by the Exeter
    # database's own offsets — Princeton-style for the inherited synsets
    # (they are NOT the 3.1 ids the CIRCSE revision uses: "city" is
    # n#06287351 here), N-/L-prefixed for synsets the Latin project added.
    # The second, independent Latin sense shelf beside the CIRCSE revision
    # (latin-wordnet-circse): a different edition, a different licence, a
    # different synset numbering — kept apart, never merged.
    #
    # == The files (csv/, seventeen tables)
    #
    # Upstream names them *.csv.bz2 but serves them as PLAIN CSV (the bytes
    # open on the header row, no bzip2 magic) — read as they are; should a
    # later export really compress them, the "BZh" magic is detected and the
    # file is read through bzcat. Per part of speech (a, n, r, v):
    #
    #   lwn2-<p>-lemmas.csv          LEMMA, MORPHO (a 10-place tag), URI (the
    #                                Exeter lemma id), PRINCIPAL PARTS,
    #                                IRREGULAR FORMS, ALTERNATIVE FORMS,
    #                                PRONUNCIATION (IPA)
    #   lwn2-<p>-lemmas-synsets.csv  URI, LITERAL, METONYMIC, METAPHORIC — the
    #                                lemma's synsets ("n#00001740 …") by kind
    #   lwn2-<p>-synsets.csv         POS, OFFSET, GLOSS (the Princeton gloss),
    #                                SEMFIELD (Dewey-style field codes)
    #   lwn2-<p>-relations.csv       TYPE (a Princeton pointer symbol, or one
    #                                of the export's own), SOURCE, TARGET
    #                                (synsets), W_SOURCE, W_TARGET (lemma URIs
    #                                when the relation holds between WORDS)
    #
    # plus lwn2-semfields.csv (CODE, ENGLISH, HYPERS, HYPONS).
    #
    # The lemma file is the document grain (one DictionaryDocument per part
    # of speech, all four under one dictionary slug); the other tables are
    # read as its companions. Nothing upstream serves is rejected.
    #
    # == Joining a lemma to its synsets
    #
    # The URI is NOT unique: an Exeter id is shared by a word family across
    # parts of speech (a0041: abecedarius adj., abecedaria / abecedarium /
    # abecedarius nouns), 1,392 id values (the empty one counted) repeat
    # inside one part of speech, and 363 lemma rows carry no id. The lemmas and lemmas-synsets tables have the
    # same rows, and in a/n/r the same order; in v, 30 rows sit pairwise
    # swapped. The join therefore pairs the k-th row of a URI in the lemma
    # table with the k-th row of that URI in the synset table — exactly the
    # row alignment where the tables agree, and the swap repaired where they
    # do not. Where one URI repeats within a part of speech and its rows
    # carry different synsets (1,005 ids, 2,494 rows), the pairing rests on
    # the export's own order; nothing else in the files can tell them apart.
    #
    # Entry id: "<pos>:<URI>" ("n:a0003"); "<pos>:-:<lemma>" for a row with
    # no URI; a repeat within the part of speech appends "~<lemma>" (and a
    # counter if that still repeats).
    #
    # == Census (dry parse of the full export, 2026-12-13)
    #
    # 74,787 lemma rows (a 20,093 · n 38,785 · r 4,909 · v 11,000) — every
    # row the four lemma tables hold, accepted 74,787, skipped 0; 36,953
    # carry at least one synset (744,257 lemma–synset pairs: literal
    # 742,883, metonymic 904, metaphoric 470), the other 37,834 are
    # morphology-only rows (lemma, tag, principal parts, pronunciation) and
    # are kept as entries — that IS what this edition publishes for them.
    # 108,009 synsets, 408,753 relation rows (178,306 between words).
    #
    # The body is a reading surface over that graph: each sense line, then
    # one line per relation type naming up to three targets by their Latin
    # lemmas and counting the rest; a target no Latin lemma lexicalizes is
    # counted, not listed. Even so the shelf is large (about 170 MB of entry
    # text, the longest entry accipio at about 270 KB): the export assigns a
    # lemma twenty synsets on average.
    #
    # The export carries NO LiLa identifiers (its numeric URIs are Exeter
    # ids: 36336 is abactius here, "bornewing" in the LiLa lemma bank), so
    # the lemma-bank join is by spelling, at query time (the define LiLa
    # fallback), never stored.
    #
    # == Licence (read first-hand 2026-12-13)
    #
    # README: "All data is made freely available under a Creative Commons
    # Attribution-ShareAlike 4.0 International (CC BY-SA 4.0) license." →
    # class attribution (the house BY-SA posture).
    class LatinWordnetExeter < Nabu::Adapter
      REPO_URL = "https://github.com/ThomasK81/latinwordnet2"

      DICTIONARY_SLUG = "latin-wordnet-exeter"
      LANGUAGE = "lat"
      TITLE = "Latin WordNet 2.0 (Exeter export)"
      CSV_DIR = "csv"
      SPARSE_PATHS = [CSV_DIR, "README.md"].freeze
      PARTS = %w[a n r v].freeze
      POS_NAMES = { "a" => "adjective", "n" => "noun", "r" => "adverb", "v" => "verb" }.freeze
      SENSE_KINDS = { "LITERAL" => "literal", "METONYMIC" => "metonymic", "METAPHORIC" => "metaphoric" }.freeze

      # The Princeton WordNet pointer symbols (wninput(5WN)); a symbol the
      # export uses beyond them renders verbatim, never guessed at.
      POINTERS = {
        "!" => "antonym", "@" => "hypernym", "@i" => "instance hypernym", "~" => "hyponym",
        "~i" => "instance hyponym", "#m" => "member holonym", "#s" => "substance holonym",
        "#p" => "part holonym", "%m" => "member meronym", "%s" => "substance meronym",
        "%p" => "part meronym", "=" => "attribute", "+" => "derivationally related form",
        ";c" => "domain of synset (topic)", "-c" => "member of this domain (topic)",
        ";r" => "domain of synset (region)", "-r" => "member of this domain (region)",
        ";u" => "domain of synset (usage)", "-u" => "member of this domain (usage)",
        "*" => "entailment", ">" => "cause", "^" => "also see", "$" => "verb group",
        "&" => "similar to", "<" => "participle of verb", "\\" => "pertainym / derived from"
      }.freeze

      # How many targets one relation line names before it counts the rest,
      # and how many Latin lemmas name one target synset — the body is a
      # reading surface; the full graph stays in the canonical tables.
      TARGETS_SHOWN = 3
      LEMMAS_PER_TARGET = 3

      MANIFEST = Nabu::SourceManifest.new(
        id: DICTIONARY_SLUG,
        name: "Latin WordNet 2.0 — the Exeter export",
        license: "CC BY-SA 4.0 (README, read 2026-12-13: \"All data is made freely available under a " \
                 "Creative Commons Attribution-ShareAlike 4.0 International (CC BY-SA 4.0) license\")",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "lwn-csv",
        credit: "Latin WordNet 2.0, University of Exeter (latinwordnet.exeter.ac.uk; data export " \
                "github.com/ThomasK81/latinwordnet2), after Minozzi's Latin WordNet."
      )

      def self.manifest
        MANIFEST
      end

      def self.content_kind = :dictionary

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        PARTS.each do |pos|
          path = table_path(workdir, "#{pos}-lemmas")
          next unless File.file?(path)

          yield Nabu::DocumentRef.new(
            source_id: DICTIONARY_SLUG, id: "#{DICTIONARY_SLUG}:#{pos}",
            path: File.expand_path(path), metadata: { "dictionary" => DICTIONARY_SLUG, "pos" => pos }
          )
        end
      end

      def parse(document_ref)
        pos = document_ref.metadata.fetch("pos")
        workdir = File.dirname(document_ref.path, 2)
        shared = shared_tables(workdir)
        rows = shared[:lemmas].fetch(pos)
        raise Nabu::ParseError, "#{document_ref.id}: no lemma rows" if rows.empty?

        relations = read_relations(workdir, pos)
        document = Nabu::DictionaryDocument.new(
          slug: DICTIONARY_SLUG, language: LANGUAGE, title: TITLE, canonical_path: document_ref.path
        )
        rows.each { |row| document << build_entry(row, shared, relations) }
        document
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force,
                   sparse: SPARSE_PATHS)
      end

      private

      def repo_url
        REPO_URL
      end

      def table_path(workdir, name)
        File.join(workdir, CSV_DIR, "lwn2-#{name}.csv.bz2")
      end

      # The tables every part of speech needs (relation targets cross parts
      # of speech), read once per workdir: the joined lemma rows per part of
      # speech, every synset's gloss and fields, synset → Latin lemmas, URI →
      # lemma labels, and the semantic-field names.
      def shared_tables(workdir)
        @shared ||= {}
        @shared[workdir] ||= build_shared(workdir)
      end

      def build_shared(workdir)
        lemmas = PARTS.to_h { |pos| [pos, joined_rows(workdir, pos)] }
        by_synset = Hash.new { |hash, key| hash[key] = [] }
        by_uri = Hash.new { |hash, key| hash[key] = [] }
        lemmas.each_value do |rows|
          rows.each do |row|
            row[:senses].map(&:first).each do |synset|
              list = by_synset[synset]
              list << row[:lemma] if list.size < LEMMAS_PER_TARGET && !list.include?(row[:lemma])
            end
            by_uri[row[:uri]] << row unless row[:uri].empty?
          end
        end
        { lemmas: lemmas, synsets: read_synsets(workdir), by_synset: by_synset, by_uri: by_uri,
          semfields: read_semfields(workdir) }
      end

      def each_row(workdir, name, &)
        path = table_path(workdir, name)
        CSV.parse(read_table(path), headers: true, &)
      rescue CSV::MalformedCSVError => e
        raise Nabu::ParseError, "#{DICTIONARY_SLUG}: #{File.basename(path)} is not valid CSV: #{e.message}"
      end

      def read_table(path)
        unless File.file?(path)
          raise Nabu::ParseError, "#{DICTIONARY_SLUG}: companion table #{File.basename(path)} is missing"
        end

        if SourceRead.binary_file(path) { |io| io.read(3) } == "BZh"
          SourceRead.utf8(Nabu::Shell.run("bzcat", path), label: path)
        else
          SourceRead.utf8_file(path, label: DICTIONARY_SLUG)
        end
      end

      # The k-th lemma row of a URI paired with the k-th synset row of that
      # URI (class note). Entry ids are minted here, in row order.
      def joined_rows(workdir, pos)
        synset_rows = Hash.new { |hash, key| hash[key] = [] }
        each_row(workdir, "#{pos}-lemmas-synsets") do |row|
          senses = SENSE_KINDS.flat_map { |column, kind| row[column].to_s.split.map { |id| [id, kind] } }
          synset_rows[row["URI"].to_s] << senses.uniq(&:first)
        end
        taken = Hash.new(0)
        ids = {}
        rows = []
        each_row(workdir, "#{pos}-lemmas") do |row|
          uri = row["URI"].to_s
          senses = synset_rows[uri][taken[uri]] || []
          taken[uri] += 1
          lemma = Normalize.nfc(row["LEMMA"].to_s.strip)
          next if lemma.empty?

          rows << { pos: pos, lemma: lemma, uri: uri, id: mint_id(ids, pos, uri, lemma),
                    morpho: row["MORPHO"], parts: row["PRINCIPAL PARTS"], irregular: row["IRREGULAR FORMS"],
                    alternative: row["ALTERNATIVE FORMS"], pronunciation: row["PRONUNCIATION"], senses: senses }
        end
        rows
      end

      def mint_id(ids, pos, uri, lemma)
        base = uri.empty? ? "#{pos}:-:#{lemma}" : "#{pos}:#{uri}"
        id = ids.key?(base) ? "#{base}~#{lemma}" : base
        counter = 1
        id = "#{base}~#{lemma}~#{counter += 1}" while ids.key?(id)
        ids[id] = true
        id
      end

      def read_synsets(workdir)
        synsets = {}
        PARTS.each do |pos|
          each_row(workdir, "#{pos}-synsets") do |row|
            gloss = row["GLOSS"].to_s.strip
            synsets["#{row['POS']}##{row['OFFSET']}"] = { gloss: (gloss unless gloss.empty?),
                                                          fields: row["SEMFIELD"].to_s.split }
          end
        end
        synsets
      end

      # code => the first English name the table gives it (the table repeats
      # a code at its class and division levels; the first is the heading).
      def read_semfields(workdir)
        fields = {}
        each_row(workdir, "semfields") { |row| fields[row["CODE"].to_s] ||= row["ENGLISH"] }
        fields
      end

      # {synset: {source synset => [[type, target, w_source, w_target]]},
      #  words: {w_source => [[type, source, target, w_target]]}}
      def read_relations(workdir, pos)
        by_synset = Hash.new { |hash, key| hash[key] = [] }
        by_word = Hash.new { |hash, key| hash[key] = [] }
        each_row(workdir, "#{pos}-relations") do |row|
          relation = [row["TYPE"].to_s, row["SOURCE"].to_s, row["TARGET"].to_s, row["W_SOURCE"].to_s,
                      row["W_TARGET"].to_s]
          if relation[3].empty?
            by_synset[relation[1]] << relation
          else
            by_word[relation[3]] << relation
          end
        end
        { synset: by_synset, word: by_word }
      end

      def build_entry(row, shared, relations)
        lines = [header_line(row)]
        lines << "No synsets assigned in this export." if row[:senses].empty?
        row[:senses].each_with_index do |(synset_id, kind), index|
          lines.concat(sense_lines(index + 1, synset_id, kind, row, shared, relations))
        end
        word_lines = word_relation_lines(row, shared, relations)
        lines << "Relations of the word:" << word_lines unless word_lines.empty?
        first_gloss = row[:senses].map { |id, _| shared[:synsets].dig(id, :gloss) }.compact.first
        Nabu::DictionaryEntry.new(
          entry_id: row[:id], key_raw: row[:lemma], language: LANGUAGE,
          headword: row[:lemma],
          headword_folded: Normalize.search_form(row[:lemma], language: LANGUAGE),
          gloss: first_gloss && Normalize.nfc(first_gloss),
          body: Normalize.nfc(lines.flatten.join("\n")),
          annotations: annotations(row, shared)
        )
      end

      def annotations(row, shared)
        fields = row[:senses].flat_map { |id, _| shared[:synsets].dig(id, :fields) || [] }.uniq
        out = { "pos" => POS_NAMES.fetch(row[:pos]), "synsets" => row[:senses].map(&:first) }
        out["exeter_uri"] = row[:uri] unless row[:uri].empty?
        out["morpho"] = row[:morpho] unless row[:morpho].to_s.empty?
        names = fields.filter_map { |code| shared[:semfields][code] }
        out["semantic_field"] = names.uniq unless names.empty?
        out
      end

      def header_line(row)
        parts = ["Latin WordNet 2.0, Exeter export — #{POS_NAMES.fetch(row[:pos])}"]
        parts << "morphology #{row[:morpho]}" unless row[:morpho].to_s.strip.empty?
        { parts: "principal parts", irregular: "irregular forms", alternative: "alternative forms",
          pronunciation: "pronunciation" }.each do |key, label|
          value = row[key].to_s.strip
          parts << "#{label} #{value}" unless value.empty?
        end
        "#{parts.join('; ')}."
      end

      def sense_lines(number, synset_id, kind, row, shared, relations)
        synset = shared[:synsets][synset_id]
        gloss = if synset
                  synset[:gloss] || "(no gloss in the export)"
                else
                  "(synset not in the export's synset table)"
                end
        fields = (synset ? synset[:fields] : []).map { |code| [code, shared[:semfields][code]].compact.join(" ") }
        head = "#{number}. #{synset_id}#{" (#{kind})" unless kind == 'literal'}: #{gloss}"
        head += " [semantic field: #{fields.join('; ')}]" unless fields.empty?
        rels = relations[:synset].fetch(synset_id, []).map { |type, _, target, _, _| [type, target] }
        rels += word_relations_for(row, relations).select { |rel| rel[1] == synset_id }
                                                  .map { |type, _, target, _, w_target| [type, [target, w_target]] }
        [head, *relation_lines(rels, shared)]
      end

      # Word-level rows whose source synset is not one of this lemma's (or
      # names none — the export's lemma-to-lemma rows).
      def word_relation_lines(row, shared, relations)
        own = row[:senses].map(&:first)
        rels = word_relations_for(row, relations).reject { |rel| own.include?(rel[1]) }
                                                 .map { |type, _, target, _, w_target| [type, [target, w_target]] }
        relation_lines(rels, shared)
      end

      def word_relations_for(row, relations)
        return [] if row[:uri].empty?

        relations[:word].fetch(row[:uri], [])
      end

      # One line per relation type: the targets a Latin lemma names (up to
      # TARGETS_SHOWN), then a count of the rest — targets no Latin lemma
      # names are counted, not listed (a bare offset tells a reader nothing,
      # and listing them would multiply the shelf several times over).
      def relation_lines(rels, shared)
        rels.group_by(&:first).filter_map do |type, pairs|
          targets = pairs.map(&:last).uniq
          shown = targets.filter_map { |target| target_text(target, shared) }.first(TARGETS_SHOWN)
          next if shown.empty?

          rest = targets.size - shown.size
          "   #{pointer_name(type)}: #{shown.join('; ')}#{"; … #{rest} more" if rest.positive?}"
        end
      end

      # A synset target names its Latin lemmas; a word target ([synset,
      # uri]) names the lemma(s) carrying that URI. nil when nothing Latin
      # names it.
      def target_text(target, shared)
        synset, uri = target.is_a?(Array) ? target : [target, nil]
        if uri && !uri.empty?
          words = shared[:by_uri].fetch(uri, []).map { |r| "#{r[:lemma]} (#{r[:pos]})" }.uniq
          return words.empty? ? nil : words.first(LEMMAS_PER_TARGET).join(", ")
        end
        lemmas = shared[:by_synset].fetch(synset, [])
        lemmas.empty? ? nil : "#{synset} (#{lemmas.join(', ')})"
      end

      def pointer_name(type)
        name = POINTERS[type]
        name ? "#{name} (#{type})" : "relation #{type}"
      end
    end
  end
end
