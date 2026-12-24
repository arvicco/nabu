# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require_relative "../normalize"
require_relative "../shell"
require_relative "../fetch/file_fetch"
require_relative "marcion_crum_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # W. E. Crum, A Coptic Dictionary (Oxford: Clarendon Press, 1939) as
    # keyed by Milan Konvička for Marcion, his Coptic study program
    # (marcion.sourceforge.net): every article of Crum with its dialect
    # forms, English senses, Greek equivalents and Crum's page and column,
    # and every derivative and compound Crum files under it. Language cop;
    # the dialect sigla are mined per entry. Parsing lives on
    # MarcionCrumParser (the marcion-msql family).
    #
    # == Upstream and grains
    #
    # Upstream serves ONE file: marcion-1.8.3-2-src+data.tar.bz2 on
    # SourceForge (179,277,641 bytes, 2016-05-30 — the program's last
    # release), the C++ sources together with the program's data. Inside
    # it, the Crum data is held twice:
    #   marcion-data/data/backup/cop-3357-8977-3.msql.bz2 — Marcion's own
    #       backup dump of the two dictionary tables: THE GRAIN (the fetch
    #       extracts it, decompressed, into crum/)
    #   marcion-data/mysql/data/marcion/coptwrd.MYD / coptdrv.MYD — the
    #       same tables as live MyISAM files of the bundled server:
    #       REJECTED, a binary duplicate (every word and meaning field of
    #       the dump's 12,334 rows is found in them, measured 2026-12-24)
    # and beside it, rejected as not Crum's text: the scanned printed
    # Crum (data/djvu/Crum.djvu, page images), crum_index (Marcion's
    # page-image index), the other dictionaries and Bibles in backup/
    # (Hebrew, Greek, Latin, Czech, English, the Coptic text library), the
    # program sources and fonts. Only the dump and the licence text
    # (data/GPLv2.txt) are extracted; the archive stays as the fetched asset.
    #
    # == Reconciliation
    #
    # The dump names its own count: cop-3357-8977 = 3,357 articles
    # (coptwrd) and 8,977 derivative rows (coptdrv). Of the 8,977, 797 are
    # SECTION HEADERS (type 99: "With following preposition:", "as prep"
    # …), carrying no form — skipped by rule and kept as the section label
    # of the rows filed under them. Loaded: 3,357 + 8,180 = 11,537 entries;
    # 11,537 + 797 = 12,334, the dump's every row.
    #
    # == Entry shape (dictionary slug crum, language cop)
    #
    # - entry_id: "w<key>" for an article, "d<key>" for a derivative —
    #   Marcion's own primary keys, stable since the tables were minted.
    # - headword: the first form of the first dialect group, as Crum
    #   prints it in Coptic; a derivative that only repeats the headword
    #   (Crum's dash) takes its article's headword; Crum's abbreviation
    #   of the headword ("ⲉⲣ ⲁ.") is expanded for the lookup key when the
    #   headword begins with the abbreviated letters.
    # - body: the dialect forms (siglum by siglum), word class, the senses
    #   with their Greek, the Greek equivalents, Crum's page and column;
    #   an article lists its derivatives (form and first gloss) after.
    # - gloss: the first sense, Greek and comments dropped.
    # - annotations: entry_kind (article / derivative), crum (page and
    #   column, "480a" — the citation the CCL makes as "CD 480a"), word
    #   class, dialects (the sigla) and lects (their registry nodes), forms
    #   by siglum, greek, gloss_cs (Marcion's Czech), quality (Marcion's
    #   completeness mark, articles), section (a derivative's header), the
    #   parent's id. word_class and dialect ride as entry facets.
    # - crossrefs: a derivative points at its parent (kind subentry-of,
    #   id-keyed): the article, or the derivative it is nested under.
    #
    # == License
    #
    # GPL v2. SourceForge's project page: "GNU General Public License
    # version 2.0 (GPLv2)"; the source files' header: "Marcion Copyright
    # (C) 2009-2016 Milan Konvicka. This program is free software; you can
    # redistribute it and/or modify it under the terms of the GNU General
    # Public License as published by the Free Software Foundation; either
    # version 2 of the License, or (at your option) any later version.";
    # the data ships inside the same archive with data/GPLv2.txt.
    # Crum's own text (1939) is the public-domain substrate. → attribution
    # (the ponomar precedent for GPL data).
    #
    # == Fetch
    #
    # FileFetch of the archive into archive/, streamed and sha256-pinned
    # (verified BEFORE the tree mutates); then the dump and the licence are
    # extracted into crum/ (declared in materialized_paths). The release
    # is the program's last (2016): sync_policy manual, drift is a re-pin.
    class MarcionCrum < Nabu::Adapter
      ARCHIVE_URL = "https://downloads.sourceforge.net/project/marcion/1.8/marcion-1.8.3-2-src%2Bdata.tar.bz2"
      ARCHIVE_NAME = "marcion-1.8.3-2-src+data.tar.bz2"
      ARCHIVE_SHA256 = "f801f501e2b037689e1a8e4a0a67fd899f48b1841ee131fe54310f4754534de2"
      ARCHIVE_DIR = "archive"
      CRUM_DIR = "crum"
      MEMBER_ROOT = "marcion-1.8.3-src/marcion-data/data"
      DUMP_NAME = "cop-3357-8977-3.msql"
      LICENSE_NAME = "GPLv2.txt"
      # Archive member => file under crum/ (the dump is bzip2-compressed inside).
      MEMBERS = {
        "#{MEMBER_ROOT}/backup/#{DUMP_NAME}.bz2" => DUMP_NAME,
        "#{MEMBER_ROOT}/#{LICENSE_NAME}" => LICENSE_NAME
      }.freeze

      DICTIONARY_SLUG = "crum"
      TITLE = "A Coptic Dictionary (Crum)"
      LANGUAGE = MarcionCrumParser::LANGUAGE

      MANIFEST = Nabu::SourceManifest.new(
        id: "marcion-crum",
        name: "Crum's Coptic Dictionary (Marcion data, M. Konvička)",
        license: "GPL v2 — SourceForge project page: \"GNU General Public License version 2.0 (GPLv2)\"; " \
                 "source header: \"This program is free software; you can redistribute it and/or modify " \
                 "it under the terms of the GNU General Public License as published by the Free Software " \
                 "Foundation; either version 2 of the License, or (at your option) any later version.\" " \
                 "Credit: Marcion, Copyright (C) 2009-2016 Milan Konvicka (marcion.sourceforge.net); " \
                 "W. E. Crum, A Coptic Dictionary (Oxford 1939).",
        license_class: "attribution",
        upstream_url: "https://sourceforge.net/projects/marcion/",
        parser_family: "marcion-msql",
        credit: "W. E. Crum, A Coptic Dictionary (Oxford 1939), keyed by Milan Konvička in Marcion " \
                "(marcion.sourceforge.net), GPL v2"
      )

      def self.manifest = MANIFEST

      def self.content_kind = :dictionary

      # The declared-materializations rule: fetch extracts into crum/.
      def self.materialized_paths = [CRUM_DIR]

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: ARCHIVE_NAME, zip_url: ARCHIVE_URL, metadata_url: nil,
          state_subdir: ARCHIVE_DIR, state_file: Nabu::FileFetch::STATE_FILE
        )]
      end

      # +archive_sha256+ exists for the WebMock'd fetch tests; real syncs
      # keep the frozen pin.
      def initialize(archive_sha256: ARCHIVE_SHA256)
        super()
        @archive_sha256 = archive_sha256
        @census = nil
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, CRUM_DIR, DUMP_NAME)
        return unless File.file?(path)

        yield Nabu::DocumentRef.new(source_id: manifest.id, id: "#{manifest.id}:#{DUMP_NAME}",
                                    path: File.expand_path(path), metadata: {})
      end

      # The archive and the licence text are skipped by rule; the section
      # headers of the last parse are counted with them.
      def discovery_skips(workdir)
        notes = []
        strays = []
        files(workdir).each do |rel|
          case rel
          when File.join(CRUM_DIR, DUMP_NAME) then next
          when File.join(CRUM_DIR, LICENSE_NAME) then notes << "#{rel}: the GPL v2 text shipped with the data"
          when File.join(ARCHIVE_DIR, ARCHIVE_NAME)
            notes << "#{rel}: the delivery archive (program + data); its dictionary dump is extracted to #{CRUM_DIR}/"
          else strays << "#{rel}: not a recognized Marcion file"
          end
        end
        skipped = notes.size
        if @census
          skipped += @census[:headers]
          notes << "#{@census[:headers]} section-header rows (type 99) skipped by rule — kept as their " \
                   "derivatives' section label"
          notes << "#{@census[:nh_links]} Marcion link notes into its Nag Hammadi library dropped from forms"
        else
          notes << "row-grain census rides the parse — none ran on this instance"
        end
        DiscoverySkips.new(skipped_by_rule: skipped, unrecognized: strays.size, notes: notes + strays)
      end

      def parse(document_ref)
        parser = MarcionCrumParser.new
        rows = parser.rows(SourceRead.utf8_file(document_ref.path, label: "marcion-crum"))
        document = Nabu::DictionaryDocument.new(slug: DICTIONARY_SLUG, language: LANGUAGE, title: TITLE,
                                                canonical_path: document_ref.path)
        Builder.new(parser, rows).entries.each { |entry| document << entry }
        @census = parser.census.merge(headers: rows.count { |r| header?(r) })
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "marcion-crum: #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        fetch = FileFetch.new(url: ARCHIVE_URL, dir: File.join(workdir, ARCHIVE_DIR), filename: ARCHIVE_NAME,
                              attic_dir: File.join(workdir, ATTIC_DIRNAME, ARCHIVE_DIR), progress: progress,
                              stream: true)
        begin
          fetch.prepare!
          verify_pin!(fetch) unless fetch.not_modified?
          guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
          fetch.complete!
        ensure
          fetch.cleanup!
        end
        extract!(workdir, progress: progress)
        FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: attic_notes(fetch.atticked))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "marcion-crum fetch failed into #{workdir}: #{e.message}"
      end

      def self.fold(form) = MarcionCrumParser.fold(form)

      private

      def header?(row) = row.table == "coptdrv" && row.fields["type"] == MarcionCrumParser::HEADER_TYPE

      # The census covers the two trees fetch writes (the attic and the
      # fetch state file stay outside it).
      def files(workdir)
        [ARCHIVE_DIR, CRUM_DIR].flat_map do |dir|
          Dir.glob("**/*", File::FNM_DOTMATCH, base: File.join(workdir, dir))
             .reject { |rel| File.basename(rel) == Nabu::FileFetch::STATE_FILE }
             .map { |rel| File.join(dir, rel) }
             .select { |rel| File.file?(File.join(workdir, rel)) }
        end.sort
      end

      def verify_pin!(fetch)
        return if fetch.sha == @archive_sha256

        raise Nabu::FetchError,
              "marcion-crum: #{ARCHIVE_NAME} drifted — fetched sha256 #{fetch.sha} != pinned #{@archive_sha256}; " \
              "review upstream and re-pin (owner decision)"
      end

      # The dump and the licence out of the archive, the dump decompressed,
      # into crum/ (rewritten whole on every fetch — the extraction is a
      # pure function of the pinned archive).
      def extract!(workdir, progress: nil)
        archive = File.join(workdir, ARCHIVE_DIR, ARCHIVE_NAME)
        target = File.join(workdir, CRUM_DIR)
        progress&.call("extracting the Crum dump from #{ARCHIVE_NAME} into #{CRUM_DIR}/…\n")
        Dir.mktmpdir("nabu-marcion") do |tmp|
          Shell.run("tar", "-xjf", archive, "-C", tmp, *MEMBERS.keys)
          FileUtils.mkdir_p(target)
          MEMBERS.each do |member, name|
            source = File.join(tmp, member)
            if member.end_with?(".bz2")
              Shell.run("bunzip2", "-f", source)
              source = source.delete_suffix(".bz2")
            end
            FileUtils.mv(source, File.join(target, name))
          end
        end
      rescue Shell::Error => e
        raise Nabu::FetchError, "marcion-crum: extraction from #{ARCHIVE_NAME} failed: #{e.message}"
      end

      # Rows → entries: articles first in dump order, then derivatives in
      # dump order (Marcion's `pos` orders them within their parent).
      class Builder
        def initialize(parser, rows)
          @parser = parser
          @words = rows.select { |r| r.table == "coptwrd" }
          @derivs = rows.select { |r| r.table == "coptdrv" }
          @word_by_key = @words.to_h { |r| [r.fields.fetch("key"), r] }
          @deriv_by_key = @derivs.to_h { |r| [r.fields.fetch("key"), r] }
          @headwords = {}
        end

        def entries
          articles = @words.map { |row| article(row) }
          derivatives = @derivs.reject { |r| header?(r) }.map { |row| derivative(row) }
          articles + derivatives
        end

        private

        def header?(row) = row.fields["type"] == MarcionCrumParser::HEADER_TYPE

        def article(row)
          f = row.fields
          groups = @parser.groups(f.fetch("word"))
          headword = first_form(groups) || "―"
          @headwords[f.fetch("key")] = headword
          children = derivatives_of(f.fetch("key"))
          body = [headword_line(headword, f), forms_line(groups), word_class(f), *senses(f),
                  greek_line(f), *derivative_lines(children)].compact.join("\n")
          Nabu::DictionaryEntry.new(
            entry_id: "w#{f.fetch('key')}", key_raw: f.fetch("word"), language: LANGUAGE,
            headword: headword, headword_folded: MarcionCrumParser.fold(headword) || headword,
            gloss: @parser.gloss(f.fetch("en")), body: Normalize.nfc(body),
            annotations: annotations(f, groups, "article")
                         .merge("quality" => MarcionCrumParser::QUALITY[f["quality"]]).compact
          )
        end

        def derivative(row)
          f = row.fields
          groups = @parser.groups(f.fetch("word"))
          parent = parent_of(f)
          headword, lookup = composed(f, groups, parent)
          section = section_of(f)
          body = [headword_line(headword, f), forms_line(groups), word_class(f), section && "section: #{section}",
                  *senses(f), greek_line(f), "under #{parent_head(parent)} (#{parent})"].compact.join("\n")
          Nabu::DictionaryEntry.new(
            entry_id: "d#{f.fetch('key')}", key_raw: f.fetch("word").empty? ? "^^" : f.fetch("word"),
            language: LANGUAGE, headword: headword,
            headword_folded: MarcionCrumParser.fold(lookup) || MarcionCrumParser.fold(headword) || headword,
            gloss: @parser.gloss(f.fetch("en")), body: Normalize.nfc(body),
            crossrefs: [Nabu::DictionaryCrossref.new(kind: "subentry-of", label: parent_head(parent),
                                                     target: parent_head(parent), target_id: parent)],
            annotations: annotations(f, groups, "derivative")
                         .merge("parent" => parent, "section" => section,
                                "article" => "w#{f.fetch('key_word')}").compact
          )
        end

        def annotations(fields, groups, kind)
          sigla = groups.flat_map(&:sigla).uniq
          lects = sigla.filter_map { |s| MarcionCrumParser::DIALECT_LECTS[s] }.uniq
          forms = groups.reject { |g| g.forms.empty? }.to_h do |g|
            [g.sigla.join(","), g.forms.map { |form| [form.label, form.text].compact.join(" ") }]
          end
          greek = @parser.greek_list(fields["gr"])
          cs = @parser.gloss(fields.fetch("cz", ""))
          {
            "entry_kind" => kind, "crum" => fields.fetch("crum"), "word_class" => word_class_name(fields),
            "dialects" => sigla.empty? ? nil : sigla, "lects" => lects.empty? ? nil : lects,
            "forms" => forms.empty? ? nil : forms, "greek" => greek.empty? ? nil : greek, "gloss_cs" => cs
          }.compact
        end

        def headword_line(headword, fields) = "#{headword}  (Crum #{fields.fetch('crum')})"

        def forms_line(groups)
          parts = groups.filter_map do |g|
            forms = g.forms.map { |form| [form.label, form.text].compact.join(" ") }.join(", ")
            text = [g.sigla.join(", "), g.note && "(#{g.note})", forms].reject { |s| s.nil? || s.empty? }.join(" ")
            text.empty? ? nil : text
          end
          parts.empty? ? nil : parts.join(" · ")
        end

        def word_class(fields)
          name = word_class_name(fields)
          name && "[#{name}]"
        end

        def word_class_name(fields) = MarcionCrumParser::WORD_CLASSES[fields["type"]]

        def senses(fields) = @parser.meaning_lines(fields.fetch("en"))

        def greek_line(fields)
          greek = @parser.greek_list(fields["gr"])
          greek.empty? ? nil : "Greek: #{greek.join(', ')}"
        end

        def derivative_lines(children)
          return [] if children.empty?

          ["Derivatives:"] + children.map do |row, depth|
            f = row.fields
            label = if header?(row)
                      f.fetch("en").strip
                    else
                      form = first_form(@parser.groups(f.fetch("word"))) || "―"
                      [form, @parser.gloss(f.fetch("en"))].compact.join(" — ")
                    end
            Normalize.nfc("#{'  ' * depth}#{label}")
          end
        end

        # The article's derivative rows as a depth-first (row, depth) list
        # in Marcion's `pos` order.
        def derivatives_of(word_key)
          @derivs_by_word ||= @derivs.group_by { |r| r.fields.fetch("key_word") }
          by_parent = @derivs_by_word.fetch(word_key, []).group_by { |r| r.fields.fetch("key_deriv") }
          walk = lambda do |parent, depth|
            ordered = by_parent.fetch(parent, []).sort_by { |r| [r.fields.fetch("pos"), r.fields.fetch("key")] }
            ordered.flat_map { |r| [[r, depth + 1], *walk.call(r.fields.fetch("key"), depth + 1)] }
          end
          walk.call(0, 0)
        end

        def first_form(groups)
          groups.each { |g| g.forms.each { |form| return form.text unless form.text.empty? } }
          nil
        end

        def headword_of(word_key)
          @headwords[word_key] ||= first_form(@parser.groups(@word_by_key.fetch(word_key).fields.fetch("word"))) || "―"
        end

        # The nearest non-header ancestor: a derivative or the article.
        def parent_of(fields)
          key = fields.fetch("key_deriv")
          while key != 0
            row = @deriv_by_key.fetch(key)
            return "d#{key}" unless header?(row)

            key = row.fields.fetch("key_deriv")
          end
          "w#{fields.fetch('key_word')}"
        end

        # The nearest header above a derivative, if any.
        def section_of(fields)
          key = fields.fetch("key_deriv")
          while key != 0
            row = @deriv_by_key.fetch(key)
            return Normalize.nfc(row.fields.fetch("en").strip) if header?(row)

            key = row.fields.fetch("key_deriv")
          end
          nil
        end

        def parent_head(id)
          return headword_of(id.delete_prefix("w").to_i) if id.start_with?("w")

          row = @deriv_by_key.fetch(id.delete_prefix("d").to_i)
          composed(row.fields, @parser.groups(row.fields.fetch("word")), parent_of(row.fields)).first
        end

        # A derivative's [headword, lookup form]. Crum's dash (―) repeats
        # the parent's form and his "c" (with) joins a particle to it: both
        # are composed onto the parent's lookup form ("― ⲉ-" under ϣⲱⲡ →
        # "ϣⲱⲡ ⲉ-"); otherwise the printed form, abbreviation expanded for
        # the lookup.
        def composed(fields, groups, parent)
          (@composed ||= {})[fields.fetch("key")] ||= begin
            article_head = headword_of(fields.fetch("key_word"))
            raw = first_raw(groups)
            printed = first_form(groups)
            if printed.nil? || printed == "―"
              base = lookup_of(parent)
              [base, base]
            elsif (m = raw.match(/\A\^\^\^?\s*/))
              rest = raw[m.end(0)..]
              base = lookup_of(parent)
              ["#{base} #{@parser.coptic(rest)}", "#{base} #{@parser.lookup(rest, article_head)}"]
            else
              [printed, @parser.lookup(raw, article_head)]
            end
          end
        end

        def lookup_of(id)
          return headword_of(id.delete_prefix("w").to_i) if id.start_with?("w")

          row = @deriv_by_key.fetch(id.delete_prefix("d").to_i)
          composed(row.fields, @parser.groups(row.fields.fetch("word")), parent_of(row.fields)).last
        end

        def first_raw(groups)
          groups.each { |g| g.forms.each { |form| return form.raw unless form.text.empty? } }
          ""
        end
      end
    end
  end
end
