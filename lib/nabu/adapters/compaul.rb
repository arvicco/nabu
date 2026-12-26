# frozen_string_literal: true

require_relative "igntp_deposits"

module Nabu
  module Adapters
    # compaul: the Old Latin witnesses of the principal Pauline letters —
    # Romans, 1 and 2 Corinthians, Galatians — transcribed by the ERC-funded
    # COMPAUL project at the University of Birmingham (H. A. G. Houghton,
    # 2011–16) and deposited in its eData repository: the Vetus Latina
    # manuscripts (VL 51 Gigas, 54, 58 Wernigerodensis, 61 Book of Armagh,
    # 64 Freising fragments, 67 León palimpsest, 75–78 and 89 the Greek-Latin
    # bilinguals, 135 the Bobbio Bible, lectionaries 251, 262, 271 …) and the
    # Latin text of the letters as the Latin commentators and florilegia read
    # it (Ambrosiaster, Augustine, Jerome, Pelagius, Marius Victorinus,
    # Rufinus' Origen, the Latin Theodore of Mopsuestia, Cassiodorus,
    # Cyprian's Ad Quirinum, the two Specula). Transcribed on a Vulgate base
    # from images (the manuscripts) or from the critical editions (the
    # commentaries, their apparatus kept as variant readings), proofread.
    #
    # == Deposits (read first-hand 2026-12-26)
    #
    # Records 209 (Romans: "XML transcriptions of 23 manuscripts and 9
    # commentaries or florilegia"), 210 (1 Corinthians: 20 + 7), 211
    # (2 Corinthians: 20 + 7), 212 (Galatians: 17 + 10), each 2018-08-13,
    # doi:10.25500/edata.bham.00000209 … 212. "A collation of these files is
    # to be published as H.A.G. Houghton et al., The Principal Pauline
    # Epistles: A Collation of Old Latin Witnesses (Leiden, Brill)."
    #
    # == License (read first-hand)
    #
    # Every record: "Licence: Creative Commons: Attribution 4.0"
    # (creativecommons.org/licenses/by/4.0) on the zip and every file
    # (DC.rights cc_by_4). Every header: "Licensed under a Creative Commons
    # Attribution 4.0 International License (CC BY 4.0): available for re-use
    # provided attribution is made to the original creators and an
    # indication is given of any changes made." → attribution. Credit the
    # COMPAUL project and the transcribers each header names.
    #
    # == Delivery grains
    #
    # - each record's ZIP (Romans.zip 633,935 B, 1Corinthians.zip 565,483 B,
    #   2Corinthians.zip 405,077 B, Galatians.zip 281,139 B; md5 = the
    #   records') — TAKEN: the <NN>_<siglum>.xml files at the zip's root
    #   (NN the INTF book number: 06 Romans, 07 1 Corinthians, 08 2
    #   Corinthians, 09 Galatians), beside __MACOSX/ forks (never unpacked).
    # - <NN>_basetext.xml in every zip — REJECTED by rule (specimen
    #   gal/09_basetext.xml): the Stuttgart Vulgate (fifth edition), the
    #   base the transcriptions were made on — an edition, not a witness;
    #   the Vulgate is held (vulgate).
    # - the same files one by one — subsumed by the zips, never fetched.
    #
    # == Reconciliation (the four zips, 2026-12-26)
    #
    # Romans: 23 + 9 described, the zip's 33 = 32 + the base text; 1
    # Corinthians 27 + 1; 2 Corinthians 27 + 1; Galatians 27 + 1 (the record
    # lists the same files one by one, 33/28/28/28 + the zip). Accepted 113
    # (one per witness and letter) + 4 skipped by rule. ONE upstream file is
    # malformed: 1 Corinthians' 07_VL77.xml (VL 77, Codex Boernerianus) —
    # line 259 opens <hi rend="alt"> inside a w and never closes it; the
    # parser refuses it (ParseError, quarantined), so 112 documents load.
    # Dry parse: 112 documents / 19,208 passages / 280,495 tokens (Romans 32 /
    # 7,040, 1 Corinthians 26 / 5,684, 2 Corinthians 27 / 3,654, Galatians
    # 27 / 2,830).
    #
    # == Documents and passages
    #
    # Document = one witness's letter, urn urn:nabu:compaul:<book>:<siglum>
    # (the file's siglum downcased: vl75, amst, spe); passage = verse
    # (…:gal.1.1), the incipit (…:gal.incipit — the div n="B09incipit" around
    # an ab with no n), a further occurrence lettered. Text: the first hand
    # (manuscripts) or the edition's reading (commentaries: rdg type
    # "editorial", the apparatus variants ride "corrections"). Every witness
    # joins the nt alignment hub.
    #
    # == Axes
    #
    # - date — none in the deposit (the headers date the transcription);
    #   the bilinguals' Gregory–Aland partner rides metadata "ga_partner".
    # - place — none: msIdentifier is the PRESENT holding, metadata only.
    # - category — manuscript (a VL number) / commentary (an author siglum,
    #   the commentaries and florilegia), metadata + facet.
    class Compaul < IgntpDeposits
      SLUG = "compaul"
      LANGUAGE = "lat"
      BOOK_NUMBERS = { "06" => "rom", "07" => "1cor", "08" => "2cor", "09" => "gal" }.freeze
      FILE_NAME = /\A(0[6-9])_(.+)\.xml\z/
      BASE_TEXT = "basetext"
      VL_TOKEN = /\AVL(\d+[A-Z]?)\z/
      URN_PREFIX = "urn:nabu:compaul:"

      def self.zip_deposit(record:, file:, book:, members:, sha256:)
        Deposit.new(id: book, record: "https://edata.bham.ac.uk/#{record}/",
                    doi: format("10.25500/edata.bham.%08d", record),
                    zip_url: "https://edata.bham.ac.uk/#{record}/1/#{file}", zip_sha256: sha256,
                    member_glob: "[0-9][0-9]_*.xml", member_count: members, dir: book)
      end

      # sha256 of the zips downloaded 2026-12-26 (each md5 = the record's).
      DEPOSITS = [
        zip_deposit(record: 209, file: "Romans.zip", book: "rom", members: 33,
                    sha256: "44b6bfb3069ce3a36459b130b6f7a78f3e55e8eac37f9741f1487e3cc489b07a"),
        zip_deposit(record: 210, file: "1Corinthians.zip", book: "1cor", members: 28,
                    sha256: "516da0a5dc3839ab732695e177ee32c4ebbc33ecc03b1d1f3f19610942e3ad19"),
        zip_deposit(record: 211, file: "2Corinthians.zip", book: "2cor", members: 28,
                    sha256: "242871c3a4b9c7977af2192a802ffc89a490492456f3dc20a64e2d83e0be451a"),
        zip_deposit(record: 212, file: "Galatians.zip", book: "gal", members: 28,
                    sha256: "8974c7d6f1a9bc3794bc8788af83ecc4771a6d18df0039c529c54274f19416fc")
      ].freeze

      CREDIT = "The COMPAUL project (ERC grant 283302, University of Birmingham, PI H. A. G. Houghton) and the " \
               "transcribers each file names; University of Birmingham eData " \
               "(doi:10.25500/edata.bham.00000209, doi:10.25500/edata.bham.00000210, " \
               "doi:10.25500/edata.bham.00000211, doi:10.25500/edata.bham.00000212)"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "COMPAUL — the Old Latin witnesses of Romans, 1–2 Corinthians and Galatians",
        license: "Creative Commons Attribution 4.0 (each eData record, on every file: \"Licence: Creative " \
                 "Commons: Attribution 4.0\", https://creativecommons.org/licenses/by/4.0; every header: " \
                 "\"Licensed under a Creative Commons Attribution 4.0 International License (CC BY 4.0): " \
                 "available for re-use provided attribution is made to the original creators and an " \
                 "indication is given of any changes made\"). Credit the COMPAUL project and the named " \
                 "transcribers. The Stuttgart Vulgate base texts are not used",
        license_class: "attribution",
        upstream_url: DEPOSITS.last.record,
        parser_family: "ntvmr-tei",
        credit: CREDIT
      )

      def self.manifest = MANIFEST

      def parse(document_ref)
        result = transcription(document_ref, "compaul transcription")
        header = result.header
        admit!(document_ref, header)
        build(document_ref, result, language: LANGUAGE, title: title_for(header, document_ref),
                                    metadata: metadata_for(header, result, document_ref), license_override: nil)
      end

      private

      def classify(rel, path)
        dir, name = rel.split("/", 2)
        return [:unknown, "#{rel}: non-corpus file"] unless name && BOOK_NUMBERS.value?(dir) && !name.include?("/")

        number, token = name.match(FILE_NAME)&.captures
        if number.nil? || BOOK_NUMBERS[number] != dir
          [:unknown, "#{rel}: not an <NN>_<siglum>.xml transcription of #{dir}/"]
        elsif token == BASE_TEXT
          [:skip, "#{rel}: the Stuttgart Vulgate base text — an edition, not a witness (the Vulgate is held " \
                  "as its own source) — skipped by rule"]
        else
          [:ref, Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{dir}:#{self.class.siglum_slug(token)}",
                                       path: path, metadata: { "siglum" => token, "book" => dir })]
        end
      end

      # The header names the file's own witness ("75" for VL75, "AMst") and
      # states its licence.
      def admit!(document_ref, header)
        token = document_ref.metadata.fetch("siglum")
        unless [token, token[VL_TOKEN, 1]].include?(header.ga)
          raise ParseError, "#{document_ref.path}: the header names #{header.ga.inspect}, the file name #{token}"
        end

        admit_license!(document_ref, header)
      end

      # "A Transcription of Galatians in VL 75 (Codex Claromontanus)" →
      # "Galatians in VL 75 (Codex Claromontanus)", the holding after it.
      def title_for(header, document_ref)
        name = header.title.to_s.sub(/\AA transcription of /i, "")
        name = "#{BOOK_NAMES.fetch(document_ref.metadata.fetch('book'))}, #{header.ga}" if name.empty?
        place = holding(header)
        place.empty? ? name : "#{name} (#{place})"
      end

      def metadata_for(header, result, document_ref)
        token = document_ref.metadata.fetch("siglum")
        category = token.match?(VL_TOKEN) ? "manuscript" : "commentary"
        alt = header.alt_identifiers || {}
        partner = alt["Gregory-Aland"] || alt["GA"]
        deposit = DEPOSITS.find { |d| d.id == document_ref.metadata.fetch("book") }
        {
          "siglum" => token, "vl" => token[VL_TOKEN, 1], "category" => category,
          "witness_title" => header.title, "book" => document_ref.metadata.fetch("book"),
          "ga_partner" => partner&.match?(/\A0?\d+\z/) ? partner : nil,
          "apparatus_siglum" => partner && !partner.match?(/\A0?\d+\z/) ? partner : nil,
          **header_metadata(header), **verse_counts(result),
          "record" => deposit.record, "doi" => deposit.doi,
          "facets" => { "category" => { "values" => [category] } }
        }.compact
      end
    end
  end
end
