# frozen_string_literal: true

require_relative "source_read"

module Nabu
  module Adapters
    # The relANNIS 3.3 reader — the tab-separated table export of the ANNIS
    # corpus search system (corpus-tools.org/annis; the format the LAUDATIO
    # repository and the Salt/Pepper converters write). One relANNIS
    # CORPUS is one directory of .annis tables; this class reads the ones
    # that carry a corpus's text and annotation and yields one Graph per
    # ANNIS DOCUMENT. First registrant: the Referenzkorpus Altdeutsch (rea).
    #
    # == The tables read (relANNIS 3.3 column layouts)
    #
    #   annis.version          the format version — "3.3" is required
    #   corpus.annis           id, name, type (CORPUS|DOCUMENT), version,
    #                          pre, post, top_level
    #   corpus_annotation.annis  corpus_ref, namespace, name, value — the
    #                          metadata of the corpus or of one document
    #   node.annis             id, text_ref, corpus_ref, layer, name, left,
    #                          right, token_index, left_token, right_token,
    #                          seg_index, seg_name, span, root
    #   node_annotation.annis  node_ref, namespace, name, value
    #
    # A node is one of three things, told apart by its columns:
    # - a TIMELINE token (token_index set) — the positions everything else
    #   covers; ReA's are virtual (whitespace text), so only their count is
    #   kept;
    # - a SEGMENT (seg_name set) — one unit of a named segmentation (ReA:
    #   "edition", "text"), its value in the span column, its place in the
    #   segmentation's own order in seg_index;
    # - a SPAN (neither) — an annotation carrier over left_token..
    #   right_token, its annotations from node_annotation.annis.
    # Coverage is read from the node table's own token columns, so the
    # graph-structure tables (component.annis, rank.annis,
    # edge_annotation.annis) and text.annis are not read: for a span corpus
    # they restate what left_token/right_token already say. A corpus that
    # carries real edges (dominance or pointing relations) needs them, and
    # this reader refuses nothing on that account — a later registrant
    # with edges extends the reader rather than assuming them away.
    #
    # == Escapes and nulls
    #
    # Table values escape the backslash, tab, newline, carriage return and
    # apostrophe (\\ \t \n \r \'); the literal NULL is the null. Any other
    # backslash sequence stays verbatim (never guessed).
    #
    # == Streaming
    #
    # Tables are read line by line through SourceRead.utf8_lines (never
    # slurped — a corpus's node table runs to 100+ MB); values are interned
    # (String#-@) because a few thousand distinct tags repeat over a
    # million spans. The tables are not grouped by document (node_annotation
    # is ordered by annotation name), so a corpus is read whole once and
    # every document's graph is then yielded from memory.
    class RelannisParser
      VERSION = "3.3"
      NULL = "NULL"

      ESCAPES = { "\\\\" => "\\", "\\t" => "\t", "\\n" => "\n", "\\r" => "\r", "\\'" => "'" }.freeze
      ESCAPE = /\\[\\tnr']/

      # The corpus row and its documents (corpus.annis order — the pre
      # column), with each one's metadata (corpus_annotation.annis).
      Corpus = Data.define(:name, :metadata, :documents)
      Entry = Data.define(:id, :name, :metadata)
      # One segment of a named segmentation: timeline extent, segmentation
      # order, value.
      Segment = Data.define(:left, :right, :index, :value)
      # One span: its node id, timeline extent and annotations (name =>
      # value; a namespace is not part of the key).
      Span = Data.define(:node, :left, :right, :annotations)
      # One ANNIS document: its entry, its segmentations (name => segments
      # in seg_index order), its spans (left, right, node order) and its
      # timeline length.
      Graph = Data.define(:entry, :segmentations, :spans, :timeline)

      def self.unescape(value)
        value.include?("\\") ? value.gsub(ESCAPE, ESCAPES) : value
      end

      # A table field: NULL → nil, else the unescaped value.
      def self.field(value)
        value == NULL ? nil : unescape(value)
      end

      def self.integer(value, what)
        Integer(value, 10)
      rescue ArgumentError, TypeError
        raise Nabu::ParseError, "#{what}: #{value.inspect} is not an integer"
      end

      attr_reader :dir

      # +dir+ the corpus directory; +label+ prefixes every error.
      def initialize(dir, label:)
        @dir = dir
        @label = label
      end

      # Is +dir+ a relANNIS corpus directory (its two text tables present)?
      def self.corpus_dir?(dir)
        %w[corpus.annis node.annis node_annotation.annis].all? { |t| File.file?(File.join(dir, t)) }
      end

      def corpus
        @corpus ||= read_corpus
      end

      # Yield one Graph per document, in corpus.annis order; +only+ (a set
      # of document names) restricts which graphs are built.
      def each_graph(only: nil, &block)
        return enum_for(:each_graph, only: only) unless block

        wanted = corpus.documents.select { |d| only.nil? || only.include?(d.name) }
        ids = wanted.to_h { |d| [d.id, d] }
        nodes = read_nodes(ids)
        read_annotations(nodes[:spans])
        by_document = spans_by_document(nodes.delete(:spans))
        wanted.each do |entry|
          block.call(graph(entry, nodes, by_document.delete(entry.id) || []))
        end
        nil
      end

      private

      def table(name) = File.join(@dir, name)

      def lines(name, &)
        SourceRead.utf8_lines(table(name), label: @label) do |line|
          line = line.chomp
          yield line.split("\t", -1) unless line.empty?
        end
      end

      def read_corpus
        check_version!
        rows = []
        lines("corpus.annis") do |f|
          raise Nabu::ParseError, "#{@label}: corpus.annis row has #{f.size} columns, not 7" unless f.size == 7

          rows << f
        end
        metadata = read_metadata
        top = rows.select { |f| f[2] == "CORPUS" }
        raise Nabu::ParseError, "#{@label}: corpus.annis holds #{top.size} CORPUS rows, not 1" unless top.size == 1

        documents = rows.select { |f| f[2] == "DOCUMENT" }
                        .sort_by { |f| self.class.integer(f[4], "#{@label}: corpus.annis pre") }
                        .map do |f|
          Entry.new(id: f[0], name: Normalize.nfc(self.class.unescape(f[1])), metadata: metadata.fetch(f[0], {}))
        end
        Corpus.new(name: self.class.unescape(top.first[1]), metadata: metadata.fetch(top.first[0], {}),
                   documents: documents)
      end

      def check_version!
        path = table("annis.version")
        version = File.file?(path) ? SourceRead.utf8_file(path, label: @label).strip : nil
        return if version == VERSION

        raise Nabu::ParseError, "#{@label}: annis.version is #{version.inspect}, this reader reads #{VERSION}"
      end

      # corpus_ref => { name => value }.
      def read_metadata
        out = Hash.new { |h, k| h[k] = {} }
        return out unless File.file?(table("corpus_annotation.annis"))

        lines("corpus_annotation.annis") do |f|
          next unless f.size == 4

          out[f[0]][-self.class.unescape(f[2])] = Normalize.nfc(self.class.unescape(f[3]))
        end
        out
      end

      # One pass over node.annis: segments and spans of the wanted
      # documents, and each document's timeline length.
      def read_nodes(ids)
        segments = Hash.new { |h, doc| h[doc] = Hash.new { |s, name| s[name] = [] } }
        spans = {}
        timeline = Hash.new(0)
        lines("node.annis") do |f|
          raise Nabu::ParseError, "#{@label}: node.annis row has #{f.size} columns, not 14" unless f.size == 14

          doc = f[2]
          next unless ids.key?(doc)

          left = self.class.integer(f[8], "#{@label}: node #{f[0]} left_token")
          right = self.class.integer(f[9], "#{@label}: node #{f[0]} right_token")
          if f[7] != NULL
            timeline[doc] = right + 1 if right >= timeline[doc]
          elsif f[11] != NULL
            index = self.class.integer(f[10], "#{@label}: node #{f[0]} seg_index")
            segments[doc][-f[11]] << Segment.new(left: left, right: right, index: index,
                                                 value: Normalize.nfc(self.class.unescape(f[12])))
          else
            spans[f[0]] = [doc, left, right, {}]
          end
        end
        { segments: segments, spans: spans, timeline: timeline }
      end

      def read_annotations(spans)
        lines("node_annotation.annis") do |f|
          next unless f.size == 4

          span = spans[f[0]] or next
          span[3][-self.class.unescape(f[2])] = -Normalize.nfc(self.class.unescape(f[3]))
        end
      end

      def spans_by_document(spans)
        out = Hash.new { |h, doc| h[doc] = [] }
        spans.each do |node, (doc, left, right, annotations)|
          out[doc] << Span.new(node: node, left: left, right: right, annotations: annotations)
        end
        out
      end

      def graph(entry, nodes, spans)
        segmentations = nodes[:segments].delete(entry.id).to_h.transform_values { |segs| segs.sort_by(&:index) }
        Graph.new(entry: entry, segmentations: segmentations,
                  spans: spans.sort_by { |s| [s.left, s.right, s.node.to_i] },
                  timeline: nodes[:timeline][entry.id])
      end
    end
  end
end
