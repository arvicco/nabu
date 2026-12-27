# frozen_string_literal: true

module Nabu
  # Declared id mappings from a links-journal endpoint in a FOREIGN id space
  # onto the held document that answers for it — read at query time by
  # Query::Links, so a mapping is live the moment the target is held, and
  # the journal keeps the producer's own spelling (no re-mine).
  #
  # The SuttaCentral parallels graph names every text by SuttaCentral's uid
  # (SuttacentralParallels mints urn:nabu:suttacentral:<uid> for each), and
  # several uid families are texts the library holds under ANOTHER source:
  #
  # - d<N>   — the Derge Kangyur by Tōhoku number (d337 = Toh 337, The
  #            Sūtra of the Wheel of Dharma) → urn:nabu:derge-kangyur:toh<N>.
  # - t<N>   — the Taishō canon by Taishō number, with its letter suffix
  #            (t109, t132a) → CBETA's urn:nabu:cbeta:T<vol>n<NNNN><x>; the
  #            Taishō volume is not in the uid, so each volume 01–85 is
  #            tried (CBETA spells the suffix in either case: T02n0128a,
  #            T02n0150A).
  # - t<N>.<k> — a section of a Taishō text (t1450.6): the whole CBETA
  #            text WITHIN which it stands.
  # - ma<N>, da<N>, sa<N>, sa-2.<N>, sa-3.<N>, ea<N> — one sūtra of the
  #            Chinese Āgamas (Madhyama T 26, Dīrgha T 1, Saṃyukta T 99,
  #            the other Saṃyukta T 100, the third partial Saṃyukta T 101,
  #            Ekottarika T 125): the whole CBETA text within which it
  #            stands. Only an endpoint the catalog does NOT hold under its
  #            own urn is mapped — SuttaCentral's own published sūtras
  #            (sa379) keep their own document.
  #
  # Not mapped (no held target or no deterministic rule, census 2026-12-26):
  # sf<N> (Sanskrit fragments, SuttaCentral's own numbering), san-*/
  # lzh-*/xct-* Vinaya and Mahāvastu uids (SuttaCentral's own division of
  # texts held elsewhere, if at all, without a stated concordance), ea-2.<N>.
  #
  # An identity mapping also runs backwards: `links` of the held document
  # reads the edges kept under the foreign uid (toh337 ← d337). A
  # within-mapping does not — a whole Āgama would gather every sūtra's
  # parallels.
  module LinkAliases
    SUTTACENTRAL = "urn:nabu:suttacentral:"
    DERGE = "urn:nabu:derge-kangyur:toh"
    CBETA = "urn:nabu:cbeta:"
    # const: the Taishō canon's volume range (T 1–85).
    TAISHO_VOLUMES = (1..85)

    # const: the Chinese Āgama collections by SuttaCentral uid family →
    # Taishō number (the standard concordance; class note).
    AGAMAS = { "ma" => 26, "da" => 1, "sa" => 99, "sa-2." => 100, "sa-3." => 101, "ea" => 125 }.freeze
    AGAMA_UID = /\A(ma|da|sa|ea|sa-2\.|sa-3\.)\d/

    # One candidate reading of a foreign endpoint: the target urns to try
    # in order (the first the catalog holds wins) and the relation —
    # :same (the same text) or :within (a part of the target).
    Candidate = Data.define(:urns, :relation)

    module_function

    # The candidate held documents for +urn+, or nil when no rule applies.
    def candidate(urn)
      return nil unless urn.start_with?(SUTTACENTRAL)

      uid = urn.delete_prefix(SUTTACENTRAL)
      case uid
      when /\Ad(\d+)\z/ then Candidate.new(urns: ["#{DERGE}#{Regexp.last_match(1)}"], relation: :same)
      when /\At(\d+)([a-z]?)\z/ then Candidate.new(urns: taisho(Regexp.last_match(1), Regexp.last_match(2)),
                                                   relation: :same)
      when /\At(\d+)([a-z]?)\.\S+\z/
        Candidate.new(urns: taisho(Regexp.last_match(1), Regexp.last_match(2)), relation: :within)
      when AGAMA_UID then Candidate.new(urns: taisho(AGAMAS.fetch(Regexp.last_match(1)).to_s, ""),
                                        relation: :within)
      end
    end

    # The foreign urns whose edges a held document also answers for
    # (identity mappings only; class note).
    def reverse(urn)
      case urn
      when /\A#{Regexp.escape(DERGE)}(\d+)\z/ then ["#{SUTTACENTRAL}d#{Regexp.last_match(1)}"]
      when /\A#{Regexp.escape(CBETA)}T\d\dn0*(\d+)([a-zA-Z]?)\z/
        ["#{SUTTACENTRAL}t#{Regexp.last_match(1)}#{Regexp.last_match(2).downcase}"]
      else []
      end
    end

    # The CBETA urns a Taishō number may stand under, one per volume (and
    # both spellings of a letter suffix).
    def taisho(number, suffix)
      digits = format("%04d", Integer(number, 10))
      suffixes = suffix.empty? ? [""] : [suffix, suffix.upcase]
      TAISHO_VOLUMES.flat_map do |volume|
        suffixes.map { |letter| "#{CBETA}T#{format('%02d', volume)}n#{digits}#{letter}" }
      end
    end
  end
end
