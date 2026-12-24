# frozen_string_literal: true

require_relative "epidoc_inscription_parser"
require_relative "open_etruscan"

module Nabu
  module Adapters
    # The EtruLab header dialect of the epidoc-inscription family: the
    # EtruLab Pilot Corpus's EpiDoc editions of Carl Pauli's Corpus
    # Inscriptionum Etruscarum, Vol. I, nos. 1–474 (Zenodo 25460388).
    #
    # == Identity
    #
    # The FILE name is the id (urn:nabu:etrulab:<basename, downcased>:
    # CIE_88.xml → cie_88, CIE_52a.xml → cie_52a); it matches each record's
    # own TEI/@xml:id and its idno[@type="filename"]. The CIE number
    # (msIdentifier idno[@type="CIE"]: "88", "52a") rides metadata "cie".
    #
    # == Text and language
    #
    # The shared walk reads the edition as printed: interpuncts are
    # text-bearing <g> (kept), ligatures <hi rend="ligature"> read through,
    # Pauli's face breaks are <milestone unit="face"> inside a line (no
    # text; break="no" joins a word split at the corner), the alternative
    # readings sit in div[@type="apparatus"] outside the edition. Language
    # from the edition's xml:lang: ett (401 of 425), la → lat (20), the
    # three bilinguals tagged ett with textLang otherLangs="la" (their
    # Latin half is not separately tagged — declared coarse), and one
    # forgery Pauli printed with no language, und.
    #
    # == Header → metadata
    #
    # - facets: object_type and material (physDesc; the EtruLab English
    #   rendering of Pauli's Latin, machine-extracted).
    # - place: origin/origPlace, the find region as the record states it
    #   (prose, e.g. "Volterra (Volaterrae)"), with its cert when low;
    #   repository = the holding collection Pauli records.
    # - authenticity: the commentary's note[@type="authenticity"] subtype
    #   (forged / suspect) — Pauli's own verdict, kept on the record.
    # - open_etruscan + related: the held OpenEtruscan row for the same CIE
    #   number (see OPEN_ETRUSCAN_CIE), a reference edge.
    #
    # Nothing date-shaped ships: every record's date is "Not specified"
    # (the structured JSON), and provenance/date is the find year, never
    # the inscription's.
    class EtrulabEpidocParser < EpidocInscriptionParser
      # The CIE numbers of this release that the held open-etruscan source
      # (Zenodo 20075836 v1.0.0, a pinned immutable release: md5
      # f9cfce78fcafe48edbfc12888380c90c) also carries, as the row id
      # "CIE <n>" — 313 of the 425 editions, counted 2026-12-24. The two
      # are distinct editions of one inscription, never twins: 274 of the
      # 313 read differently letter for letter, the open-etruscan rows
      # being machine extraction (67 tagged ocr_failed upstream; its
      # "CIE 88" reads "in operculo a.pecni.ril.LIIII.leine in arca",
      # Pauli's Latin apparatus run into the text). Both stay; each EtruLab
      # record names its counterpart.
      OPEN_ETRUSCAN_CIE = %w[
        19 20 21 22 23 24 26 27 28 29 30 31 32 33 34 35 41 42 43 44 45 46 48 49 50 51 53 54 55 56 57 58
        59 60 61 62 63 64 65 66 67 68 69 70 71 72 80 81 82 83 84 85 86 87 88 89 90 91 92 93 94 95 96 97
        98 99 100 110 111 112 113 114 115 116 117 118 119 120 121 122 123 125 126 128 129 130 131 132
        133 134 135 136 137 138 139 140 141 142 144 145 147 148 149 150 151 152 153 154 155 156 157 159
        160 161 162 165 166 167 168 169 173 174 175 176b 176c 177 178 179 180 181 182 183 184 185 186
        187 188 189 190 191 192 193 194 195 196 197 198 199 200 202 203 204 205 206 207 208 209 210 211
        212 213 220 221 222 224 225 226 227 229 230 231 232 233 234 235 236 237 238 239 240 241 242 243
        244 245 246 247 248 249 261 262 263 264 269 270 271 272 273 274 275 276 277 278 279 280 281 282
        283 284 285 286 287 289 290 291 292 293 294 295 296 297 312 313 314 315 316 317 318 319 333 334
        335 336 337 338 339 340 341 342 343 344 345 346 347 348 349 350 351 352 353 354 355 356 357 358
        359 360 361 362 363 364 365 366 367 368 369 370 382 393 394 395 425 426 427 428 429 430 431 432
        433 435 436 437 438 439 440 441 442 443 444 445 446 447 448 449 450 451 452 457 460 461 462 464
        465 466 467 468 469 470 471 472 473 474
      ].to_set.freeze

      private

      def header_metadata(doc)
        result = {}
        facets = build_facets(doc)
        result["facets"] = facets unless facets.empty?
        place = place(doc)
        result["place"] = place unless place.empty?
        repository = presence(doc.at_xpath("//msIdentifier/repository")&.text)
        result["repository"] = repository if repository
        authenticity = presence(doc.at_xpath("//div[@type='commentary']/note[@type='authenticity']")&.[]("subtype"))
        result["authenticity"] = authenticity if authenticity
        counterpart(doc, result)
        result
      end

      def build_facets(doc)
        { "object_type" => "//physDesc//objectType", "material" => "//physDesc//material" }
          .each_with_object({}) do |(key, xpath), facets|
            entry = facet(doc.at_xpath(xpath))
            facets[key] = entry if entry
          end
      end

      def place(doc)
        node = doc.at_xpath("//origin/origPlace")
        name = presence(node&.text)
        return {} if name.nil?

        result = { "ancient" => name }
        cert = presence(node["cert"])
        result["cert"] = cert if cert
        result
      end

      def counterpart(doc, result)
        cie = presence(doc.at_xpath("//msIdentifier/idno[@type='CIE']")&.text)
        return if cie.nil?

        result["cie"] = cie
        return unless OPEN_ETRUSCAN_CIE.include?(cie)

        urn = OpenEtruscan.urn_for("CIE #{cie}")
        result["open_etruscan"] = urn
        result["related"] = [urn]
      end
    end
  end
end
