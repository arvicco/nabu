# frozen_string_literal: true

require "date"
require "digest"
require "fileutils"
require "json"
require "tmpdir"

require_relative "../fetch/zip_fetch"
require_relative "../fetch/wiki_fetch"
require_relative "../redirect_follow"
require_relative "../normalize"
require_relative "../shell"
require_relative "ntvmr_tei_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # igntp: the International Greek New Testament Project's transcriptions
    # of the Greek manuscripts of the Epistle to the Ephesians — made for the
    # Editio Critica Maior by IGNTP volunteers and the ERC CATENA project
    # (2017–2022), each file two independent transcriptions reconciled
    # against the images and proofread, deposited by H. A. G. Houghton,
    # A. Myshrall and C. J. Smith in the University of Birmingham's eData
    # repository (record 1109, DOI 10.25500/edata.bham.00001109, 2024-05-16):
    # papyri, majuscules, minuscules (commentary manuscripts among them) and
    # lectionaries, each verse as the scribe wrote it, with the correctors'
    # readings beside it.
    #
    # == License (read first-hand 2026-12-20)
    #
    # The record states "Licence: Creative Commons Attribution 4.0" (link
    # creativecommons.org/licenses/by/4.0) on the zip, the synopsis and every
    # one of the 163 manuscript files (DC.rights cc_by_4). The file headers
    # say so in words: 151 "Attribution 4.0 International (CC BY 4.0) …" /
    # "Licensed under a Creative Commons Attribution 4.0 International
    # License (CC BY 4.0) …", 6 "This work is licensed under a Creative
    # Commons Attribution 4.0 Unported License" (INTF transcriptions,
    # "(C) … Institut für Neutestamentliche Textforschung"). Credit the IGNTP
    # and the transcribers each header names (metadata "credits").
    # 6 headers (GA 1, 33, 665, 0320, 1240, 1837) still read "Available for
    # noncommercial re-use provided attribution is made to the original
    # creators and the subsequent derivative is licensed as ShareAlike
    # (Creative Commons by-nc-sa)". The record licenses the same files CC
    # BY; the stricter statement is carried honestly: those six documents
    # take license_override "nc" (the hrcak-marulana per-record precedent),
    # the other 157 the source class (attribution).
    # REJECTED by rule (specimen under local/fixtures): NT_GRC_basetext_Eph.xml,
    # the ECM's base text — an edition, not a manuscript, and its header
    # reserves the Novum Testamentum Graece text to the German Bible Society.
    #
    # == Delivery grains (enumerated 2026-12-20)
    #
    # - the ZIP (record file 7, Ephesians-transcriptions.zip, 23,289,211 B,
    #   md5 80c47de724556640c5a61656b47ce1c8 as the record states) — TAKEN:
    #   ecm_ephesians/ holds the 163 manuscript files + the base text
    #   (NT_GRC_<GA>_Eph.xml, one per witness, the Gregory-Aland number in
    #   the name and the title), beside the depositor's .git/ repository
    #   (22 MB), a .DS_Store and __MACOSX/ AppleDouble forks. Only the 164
    #   NT_GRC_*_Eph.xml members are unpacked: the rest is never text, and a
    #   .git/ under canonical/ would turn the tree into an embedded repo for
    #   the identity walk.
    # - the 163 individual manuscript files (record files 10…172) — the
    #   same transcriptions one by one; subsumed by the zip, never fetched.
    # - the synopsis (Ephesians-synopsis.xml / .html, every manuscript's
    #   reading verse by verse) — derived from these files; not fetched.
    # - the IGNTP encoding guidelines (ePapers 4301) — documentation.
    #
    # == Reconciliation (the whole zip, 2026-12-20)
    #
    # The record's description: "XML transcriptions of 163 manuscripts of
    # Ephesians"; it lists 163 manuscript files, and the zip's 164 members
    # are exactly those 163 + the base text. Accepted 163 (157 attribution
    # + 6 nc) + skipped by rule 1 (the base text) = 164. Dry parse of the
    # 163: 22,820 passages, 356,729 tokens (0 errors) — the verse passages,
    # the books' titles and colophons, and the further occurrences (a verse
    # read in a second lection, a dittography, a catena's repeated lemma);
    # letterless verses mint nothing.
    #
    # == Documents and passages
    #
    # Document = one manuscript's Ephesians, urn urn:nabu:igntp:eph:<GA
    # slug> (the file's GA token downcased: p46, 01, 075s — a supplement
    # written by a later hand into GA 075 —, 1739, l156); passage = verse
    # (…:eph.1.1), the title and colophon (…:eph.inscriptio /
    # eph.subscriptio), a further occurrence lettered (…:eph.4.16.b).
    # Text and annotations: NtvmrTeiParser (the ntvmr-tei family — this is
    # the same IGNTP encoding the INTF's NTVMR serves): the first hand's
    # reading, restorations read through, nomina sacra as written;
    # corrections, the extant reading, Leiden counts, margins and per-word
    # tokens with the nt hub's citation_part ride annotations. Every
    # witness is registered in the nt alignment hub (config/alignments.yml).
    #
    # == Axes (aggressive mining)
    #
    # - date — none in the deposit: the headers date the transcription and
    #   its archiving only. The manuscripts' dates come at the timeline from
    #   the Gregory–Aland reference table (config/gregory_aland_dates.yml,
    #   Wikipedia's lists of NT manuscripts after Aland's Liste) keyed on
    #   metadata "ga" — class attributed, never the deposit's claim; a
    #   supplement (supplement_of) stays undated.
    # - place — none: msIdentifier (and msFrag for a manuscript in several
    #   libraries) is the PRESENT holding, metadata only.
    # - category — papyrus / majuscule / minuscule / lectionary from the
    #   title's key (the INTF Liste docID: 1xxxx … 4xxxx), metadata + facet.
    class Igntp < Nabu::Adapter
      SLUG = "igntp"
      RECORD_URL = "https://edata.bham.ac.uk/1109/"
      DOI = "10.25500/edata.bham.00001109"
      ZIP_URL = "https://edata.bham.ac.uk/1109/7/Ephesians-transcriptions.zip"
      # sha256 of the zip downloaded 2026-12-20 (23,289,211 B; its md5
      # matched the record's stated checksum).
      ZIP_SHA256 = "e631ea6a649579f3bb584d623938bee88f56862a908fa35b0907781cfd41dce9"
      ZIP_TOP = "ecm_ephesians"
      MEMBER_GLOB = "NT_GRC_*_Eph.xml"
      MEMBERS = 164
      BOOK_DIR = "eph"
      STATE_FILE = ".igntp-fetch.json"
      FILE_NAME = /\ANT_GRC_(.+)_Eph\.xml\z/
      BASE_TEXT = "basetext"
      URN_PREFIX = "urn:nabu:igntp:eph:"
      LANGUAGE = "grc"
      CATEGORIES = { "1" => "papyrus", "2" => "majuscule", "3" => "minuscule", "4" => "lectionary" }.freeze
      LISTE_KEY = /\A[1-4]\d{4}\z/
      SUPPLEMENT = /\A(.+)S\z/
      # The class a NonCommercial header carries per document (see License).
      NONCOMMERCIAL_CLASS = "nc"

      CREDIT = "The International Greek New Testament Project (IGNTP) and the transcribers each file names; " \
               "deposited by H. A. G. Houghton, A. Myshrall and C. J. Smith, University of Birmingham eData " \
               "(doi:#{DOI})".freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "IGNTP — transcriptions of the Greek manuscripts of Ephesians (Editio Critica Maior)",
        license: "Creative Commons Attribution 4.0 (the eData record, on every file: \"Licence: Creative " \
                 "Commons Attribution 4.0\", https://creativecommons.org/licenses/by/4.0; the headers: " \
                 "\"Attribution 4.0 International (CC BY 4.0) Available for re-use under a creative commons " \
                 "license provided attribution is made to the original creators\"). Credit the IGNTP and the " \
                 "named transcribers. 157 files are CC BY 4.0; six (GA 1, 33, 665, 0320, 1240, 1837) whose " \
                 "headers read \"Creative Commons by-nc-sa\" carry that stricter licence per document " \
                 "(class nc). The ECM base text is not used",
        license_class: "attribution",
        upstream_url: RECORD_URL,
        parser_family: "ntvmr-tei",
        credit: CREDIT
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      # Liveness on the zip itself (the deposit is fixed; the pin is the
      # identity, so no state-file drift reading applies).
      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: "Ephesians-transcriptions.zip", zip_url: ZIP_URL,
                                            metadata_url: nil, state_subdir: "", liveness_only: true)]
      end

      # The urn slug of a GA token: downcased, whitespace removed.
      def self.ga_slug(token) = token.downcase.gsub(/[[:space:]]+/, "")

      # +pin+ and +members+ override the zip sha and member count (tests; a
      # re-pin drill).
      def initialize(http: Nabu::ZipFetch.default_http, pin: ZIP_SHA256, members: MEMBERS, clock: -> { Time.now })
        super()
        @http = http
        @pin = pin
        @members = members
        @clock = clock
      end

      # -- fetch -------------------------------------------------------------

      # The deposit is fixed (a DOI'd record): a held tree whose state file
      # carries the pin and whose 164 members are all present is reused with
      # no request. Otherwise ONE GET of the zip, the sha256 pin checked
      # before anything is written, the NT_GRC_*_Eph.xml members unpacked
      # into eph/. A held member whose bytes differ is copied into the attic
      # before it is replaced; nothing is ever deleted.
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        return held_report(workdir) if held?(workdir)

        progress&.call("igntp: GET #{ZIP_URL}\n")
        body = download
        Dir.mktmpdir("igntp-") do |stage|
          members = unpack!(body, stage)
          atticked = install!(workdir, members)
          write_state!(workdir, body)
          notes = "zip sha256 pin verified; #{members.size} transcriptions unpacked into #{BOOK_DIR}/ " \
                  "(.git/, .DS_Store and __MACOSX/ not unpacked)"
          Nabu::FetchReport.new(sha: @pin, fetched_at: @clock.call,
                                notes: [notes, attic_notes(atticked)].compact.join("; "))
        end
      rescue Nabu::Shell::Error => e
        raise Nabu::FetchError, "igntp: unzip failed: #{e.message}"
      end

      # -- discover ----------------------------------------------------------

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        scan(workdir).fetch(:refs).each(&block)
      end

      def discovery_skips(workdir)
        result = scan(workdir)
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: result.fetch(:skipped).size,
                                          unrecognized: result.fetch(:unrecognized).size,
                                          notes: result.fetch(:skipped) + result.fetch(:unrecognized))
      end

      # -- parse -------------------------------------------------------------

      def parse(document_ref)
        result = NtvmrTeiParser.parse(read(document_ref.path), label: document_ref.path)
        header = result.header
        admit!(document_ref, header)
        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
                                      title: title_for(header), metadata: metadata_for(header, result),
                                      license_override: header.noncommercial ? NONCOMMERCIAL_CLASS : nil)
        result.verses.each do |verse|
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{verse.urn_tail}", language: LANGUAGE,
                                        text: verse.text, sequence: document.size + 1,
                                        annotations: verse.annotations)
        end
        raise ParseError, "#{document_ref.path}: the transcription carries no lettered verse" if document.empty?

        document
      end

      private

      # -- fetch internals ---------------------------------------------------

      def held?(workdir)
        state = read_state(workdir)
        state && state["sha256"] == @pin && member_paths(workdir).size == @members
      end

      def held_report(workdir)
        Nabu::FetchReport.new(sha: @pin, fetched_at: @clock.call,
                              notes: "held deposit reused (#{member_paths(workdir).size} transcriptions, " \
                                     "sha256 pin #{@pin[0, 12]}) — nothing fetched")
      end

      def download
        response, = Nabu::RedirectFollow.get(ZIP_URL, http: @http, error: Nabu::FetchError,
                                                      headers: { "User-Agent" => Nabu::WikiFetch::USER_AGENT })
        body = response.body.to_s.b
        sha = Digest::SHA256.hexdigest(body)
        return body if sha == @pin

        raise Nabu::FetchError, "igntp: the downloaded zip misses the sha256 pin (expected #{@pin}, got #{sha}, " \
                                "#{body.bytesize} B) — the record is a fixed deposit; read #{RECORD_URL} before " \
                                "re-pinning ZIP_SHA256"
      end

      # The zip's NT_GRC_*_Eph.xml members, unpacked under +stage+ → their
      # paths. The member count is the deposit's own (163 + the base text).
      def unpack!(body, stage)
        zip = File.join(stage, "deposit.zip")
        File.binwrite(zip, body)
        Nabu::Shell.run("unzip", "-q", "-o", zip, "#{ZIP_TOP}/#{MEMBER_GLOB}", "-d", stage)
        members = Dir.glob(File.join(stage, ZIP_TOP, MEMBER_GLOB))
        return members if members.size == @members

        raise Nabu::FetchError, "igntp: the zip holds #{members.size} #{MEMBER_GLOB} member(s), the deposit " \
                                "#{@members} — nothing installed"
      end

      # Copies each member into eph/ (tmp+rename); a held file with other
      # bytes goes to the attic first. Returns the atticked relative paths.
      def install!(workdir, members)
        dir = File.join(workdir, BOOK_DIR)
        FileUtils.mkdir_p(dir)
        members.sort.filter_map do |member|
          target = File.join(dir, File.basename(member))
          bytes = SourceRead.binary_file(member, &:read)
          next if File.file?(target) && SourceRead.binary_file(target, &:read) == bytes

          atticked = attic!(workdir, target) if File.file?(target)
          write_atomic!(target, bytes)
          atticked
        end
      end

      def attic!(workdir, target)
        rel = target.delete_prefix("#{workdir}/")
        copy = File.join(workdir, ATTIC_DIRNAME, rel)
        return rel if File.file?(copy) # first copy wins

        write_atomic!(copy, SourceRead.binary_file(target, &:read))
        rel
      end

      def write_state!(workdir, body)
        state = { "url" => ZIP_URL, "record" => RECORD_URL, "doi" => DOI, "sha256" => @pin,
                  "md5" => Digest::MD5.hexdigest(body), "bytes" => body.bytesize, "members" => @members,
                  "fetched_on" => @clock.call.utc.to_date.iso8601 }
        write_atomic!(File.join(workdir, STATE_FILE), "#{JSON.pretty_generate(state)}\n")
      end

      def read_state(workdir)
        path = File.join(workdir, STATE_FILE)
        File.file?(path) ? JSON.parse(SourceRead.utf8_file(path, label: "igntp state")) : nil
      rescue JSON::ParserError
        nil
      end

      def write_atomic!(target, body)
        FileUtils.mkdir_p(File.dirname(target))
        File.binwrite("#{target}.tmp", body)
        File.rename("#{target}.tmp", target)
      end

      def member_paths(workdir) = Dir.glob(File.join(workdir, BOOK_DIR, MEMBER_GLOB))

      # -- discovery internals -----------------------------------------------

      def scan(workdir)
        refs = []
        skipped = []
        unrecognized = []
        Dir.glob(File.join(workdir, BOOK_DIR, "*")).each do |path|
          next unless File.file?(path)

          classify(path, refs, skipped, unrecognized)
        end
        { refs: refs, skipped: skipped, unrecognized: unrecognized + stray_files(workdir) }
      end

      def classify(path, refs, skipped, unrecognized)
        name = File.basename(path)
        rel = "#{BOOK_DIR}/#{name}"
        token = name[FILE_NAME, 1]
        if token.nil?
          unrecognized << "#{rel}: not an NT_GRC_<GA>_Eph.xml transcription"
        elsif token == BASE_TEXT
          skipped << "#{rel}: the ECM base text — an edition, not a manuscript (its header reserves the " \
                     "Novum Testamentum Graece text to the German Bible Society) — skipped by rule"
        else
          refs << Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{self.class.ga_slug(token)}",
                                        path: File.expand_path(path), metadata: { "ga" => token })
        end
      end

      # Files outside eph/ (dotfiles — the state file — and the attic
      # excepted; the fixture tree's README/manifest too).
      def stray_files(workdir)
        Dir.glob(File.join(workdir, "**", "*"))
           .select { |path| File.file?(path) }
           .reject { |path| path.include?("/#{ATTIC_DIRNAME}/") || File.basename(path).start_with?(".") }
           .reject { |path| path.start_with?(File.join(workdir, BOOK_DIR, "")) }
           .map { |path| path.delete_prefix("#{workdir}/") }
           .reject { |rel| %w[README.md manifest.yml].include?(rel) }
           .map { |rel| "#{rel}: non-corpus file" }
      end

      # -- parse internals ---------------------------------------------------

      def read(path)
        SourceRead.utf8_file(path, label: "igntp transcription")
      rescue Errno::ENOENT => e
        raise ParseError, "#{path}: unreadable transcription: #{e.message}"
      end

      # The defenses: the header names the file's own manuscript and states
      # its licence (CC BY, or the NonCommercial statement → class nc).
      def admit!(document_ref, header)
        ga = document_ref.metadata.fetch("ga")
        unless header.ga == ga
          raise ParseError, "#{document_ref.path}: the header names GA #{header.ga.inspect}, the file name #{ga}"
        end
        return if header.license_statement

        raise ParseError, "#{document_ref.path}: no licence statement in the TEI header — not admitted"
      end

      def title_for(header)
        holding = [header.settlement, header.repository, header.idno].compact.join(", ")
        Normalize.nfc(holding.empty? ? "GA #{header.ga}, Ephesians" : "GA #{header.ga}, Ephesians (#{holding})")
      end

      def metadata_for(header, result)
        category = header.key&.match?(LISTE_KEY) ? CATEGORIES.fetch(header.key[0]) : nil
        verses = result.verses.select { |verse| verse.key&.size == 3 && !verse.annotations["occurrence"] }
        {
          "ga" => header.ga, "liste_doc_id" => header.key, "category" => category,
          "supplement_of" => header.ga[SUPPLEMENT, 1], "book" => "eph",
          "country" => header.country, "settlement" => header.settlement, "repository" => header.repository,
          "idno" => header.idno, "fragments" => header.fragments.empty? ? nil : header.fragments,
          "hands" => header.hands.empty? ? nil : header.hands,
          "credits" => header.credits.empty? ? nil : header.credits, "edition" => header.edition,
          "verses" => verses.size,
          "occurrences" => count_or_nil(result.verses.count { |verse| verse.annotations["occurrence"] }),
          "verses_letterless" => count_or_nil(result.letterless),
          "copyright" => header.copyright, "license_statement" => header.license_statement,
          "record" => RECORD_URL, "doi" => DOI,
          "facets" => category ? { "category" => { "values" => [category] } } : nil
        }.compact
      end

      def count_or_nil(count) = count.zero? ? nil : count
    end
  end
end
