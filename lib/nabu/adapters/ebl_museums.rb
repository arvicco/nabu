# frozen_string_literal: true

module Nabu
  module Adapters
    # The eBL Fragmentarium's museum codes → the museum's name (the ebl
    # adapter's museum metadata and facet).
    #
    # The 2023 Zenodo snapshot carried the museum as a free name ("The
    # British Museum"); the live API (retrieve-all, read 2026-12-26) carries
    # a code ("THE_BRITISH_MUSEUM") — the Museum enum of eBL's own API
    # (ElectronicBabylonianLiterature/ebl-api,
    # ebl/fragmentarium/domain/museum.py and museum_entries_*.py, read
    # 2026-12-26 at commit 922342bd). A refreshed fragment must keep the
    # facet value its held snapshot copy carries, so:
    #
    #   HELD      the codes whose museums the snapshot names: the name the
    #             snapshot gives most often for that museum (it gave some
    #             two or three spellings — "The Iraq Museum, Baghdad" 1,235
    #             times, "National Museum of Iraq" 18, "The Iraq Museum"
    #             once; the majority spelling is the one kept, so the few
    #             others fold onto it)
    #   UPSTREAM  every other code: the museum name of eBL's enum entry
    #
    # UNKNOWN is upstream's no-museum value (the snapshot's empty string):
    # it names no museum and mints no facet. A code in neither table is
    # kept verbatim (a museum the enum gained after this table was read).
    module EblMuseums
      HELD = {
        "ANCIENT_CULTURES_CHICAGO" => "Oriental Institute, University of Chicago, Chicago, Illinois, USA",
        "ASHMOLEAN_MUSEUM" => "Ashmolean Museum, Oxford",
        "HEARST_MUSEUM" => "Hearst Museum of Anthropology, University of California at Berkeley, Berkeley, " \
                           "California, USA",
        "HILPRECHT_COLLECTION" => "Frau Professor Hilprecht Collection of Babylonian Antiquities, Jena",
        "HYPERURANION" => "Hyperuranion",
        "ISTANBUL_ARKEOLOJI_MUSEUM" => "Arkeoloji Müzeleri, Istanbul",
        "KUNSTHISTORISCHES_MUSEUM" => "Kunsthistorisches Museum Wien",
        "LOUVRE" => "Louvre Museum",
        "MCGILL_UNIVERSITY" => "Ethnological Collections, Redpath Museum, McGill University, Montreal, Quebec " \
                               "Province, Canada",
        "PENN_MUSEUM" => "University of Pennsylvania Museum of Archaeology and Anthropology",
        "PONTIFICAL_BIBLICAL_INSTITUTE" => "Pontifical Biblical Institute",
        "THE_BRITISH_MUSEUM" => "The British Museum",
        "THE_IRAQ_MUSEUM" => "The Iraq Museum, Baghdad",
        "VATICAN_MUSEUMS" => "Vatican Museums",
        "VORDERASIATISCHES_MUSEUM" => "Vorderasiatisches Museum, Berlin",
        "YALE_PEABODY_COLLECTION" => "Yale Babylonian Collection, Peabody Museum"
      }.freeze

      UPSTREAM = {
        "ABBEY_MUSEUM" => "Abbey Museum",
        "ADANA_ARKEOLOJI_MUZESI" => "Adana Arkeoloji Müzesi",
        "ARCHAEOLOGISCHE_STAATSSAMMLUNG" => "Archäologische Staatssammlung",
        "AUSTRALIAN_INSTITUTE_OF_ARCHAEOLOGY" => "Australian Institute of Archaeology",
        "BANQUE_NATIONALE_DE_BELGIQUE" => "Banque Nationale de Belgique",
        "BATMAN_HASANKEYF_MUZESI" => "Batman Hasankeyf Müzesi",
        "BAYERISCHE_STAATSBIBLIOTHEK" => "Bayerische Staatsbibliothek",
        "BIRMINGHAM_MUSEUM_AND_ART_GALLERY" => "Birmingham Museum and Art Gallery",
        "BRYN_MAWR_COLLEGE" => "Bryn Mawr College Special Collections",
        "CHESTER_BEATTY_LIBRARY" => "Chester Beatty Library",
        "COLUMBIA_UNIVERSITY" => "Columbia University Cuneiform Collection",
        "COUVENT_SAINTE_ANNE" => "Couvent Sainte-Anne",
        "COUVENT_SAINT_ETIENNE" => "Couvent Saint-Étienne",
        "DEUTSCHES_MUSEUM" => "Deutsches Museum",
        "DE_LIAGRE_BOEHL_COLLECTION" => "de Liagre Böhl Collection",
        "ECOLE_PRATIQUE_DES_HAUTES_ETUDES" => "École pratique des hautes Études",
        "ERIMTAN_MUSEUM" => "Erimtan Museum",
        "GAZIANTEP_MUSEUM" => "Gaziantep Museum",
        "HARVARD_ART_MUSEUMS" => "Harvard Art Museums",
        "HARVARD_MUSEUM" => "Harvard Museum of the Ancient Near East",
        "HARVEY_CUSHING_WHITNEY_MEDICAL_LIBRARY" => "Harvey Cushing/John Hay Whitney Medical Library, Yale University",
        "HATAY_ARCHAEOLOGY_MUSEUM" => "Hatay Archaeology Museum",
        "HERMITAGE" => "The State Hermitage Museum",
        "INSTITUTE_OF_ORIENTAL_MANUSCRIPTS" => "Institute of Oriental Manuscripts of the Russian Academy of Sciences",
        "IZIKO_MUSEUMS_OF_SOUTH_AFRICA" => "Iziko Museums of South Africa",
        "KAHRAMANMARAS_MUZESI" => "Kahramanmaraş Müzesi",
        "KATZ_CENTER" => "Katz Center for Advanced Judaic Studies",
        "KAYSERI_ARKEOLOJI_MUZESI" => "Kayseri Arkeoloji Müzesi",
        "KELSEY_MUSEUM" => "Kelsey Museum of Archaeology",
        "LMU_IAH" => "LMU Institut für Assyriologie und Hethitologie",
        "MARDIN_MUZESI" => "Mardin Müzesi",
        "MOSUL_MUSEUM" => "Mosul Museum",
        "MUETTER_MUSEUM" => "The Mütter Museum at The College of Physicians of Philadelphia",
        "MUSEES_ROYAUX" => "Musées royaux d’Art et d’Histoire",
        "MUSEE_D_ART" => "Musée d’Art et d’Histoire",
        "MUSEO_NAZIONALE_D_ARTE_ORIENTALE" => "Museo Nazionale d’Arte Orientale “Giuseppe Tucci”",
        "MUSEUM_OF_ANATOLIAN_CIVILIZATIONS" => "Anadolu Medeniyetleri Müzesi",
        "MUSEUM_OF_ARCHAEOLOGY_AND_ANTHROPOLOGY_CAMBRIDGE" => "Museum of Archaeology and Anthropology",
        "MUSEUM_OF_MONTSERRAT" => "Museum of Montserrat",
        "NATIONALMUSEET" => "Nationalmuseet",
        "NATIONAL_MUSEUM_OF_ALEPPO" => "National Museum of Aleppo",
        "NATIONAL_MUSEUM_OF_DAMASCUS" => "National Museum of Damascus",
        "NATIONAL_MUSEUM_OF_WORLD_WRITING_SYSTEMS" => "National Museum of World Writing Systems",
        "OAKLAND_MUSEUM" => "Oakland Museum of California",
        "PIERPONT_MORGAN" => "Pierpont Morgan Library & Museum",
        "PRIVATE_COLLECTION_CHICAGO" => "Private collection in Chicago",
        "PRIVATE_COLLECTION_OF_J_CARRE" => "Private collection of J. Carré",
        "PRIVATE_COLLECTION_OF_M_FOEKEN" => "Private collection of M. Foeken",
        "PRIVATE_COLLECTION_OF_W_LAMPLOUGH" => "Private collection of W. Lamplough",
        "PRIVATE_COLLECTION_OF_Z_YILDIZ" => "Private collection of Zeynel Yıldız",
        "ROSICRUCIAN_EGYPTIAN_MUSEUM" => "Rosicrucian Egyptian Museum",
        "ROYAL_ONTARIO_MUSEUM" => "Royal Ontario Museum",
        "RYLANDS_INSTITUTE" => "John Rylands Research Institute and Library",
        "SANLIURFA_MUSEUM" => "Şanlıurfa Arkeoloji Müzesi",
        "SCHOYEN_COLLECTION" => "Schøyen Collection",
        "SEPHARDIC_MUSEUM_OF_TOLEDO" => "Sephardic Museum of Toledo",
        "SLEMANI_MUSEUM" => "Slemani Museum",
        "SPURLOCK_MUSEUM" => "Spurlock Museum, University of Illinois",
        "STAATLICHES_MUSEUM_AEGYPTISCHER_KUNST" => "Staatliches Museum Ägyptischer Kunst",
        "THE_FIELD_MUSEUM_OF_NATURAL_HISTORY" => "The Field Museum of Natural History",
        "THE_FREE_LIBRARY_OF_PHILADELPHIA" => "The Free Library of Philadelphia",
        "THE_METROPOLITAN_MUSEUM_OF_ART" => "The Metropolitan Museum of Art",
        "THE_WALTERS_ART_MUSEUM" => "The Walters Art Museum",
        "TOPKAPI_SARAYI" => "Topkapı Sarayı Müzesi",
        "TRINITY_COLLEGE_DUBLIN" => "Trinity College Dublin",
        "TURIN_DEPARTMENT_ARCHAEOLOGY" => "Sezione di Archeologia del Dipartimento di Studi Storici, " \
                                          "Università di Torino",
        "URUK_WARKA_SAMMLUNG" => "Uruk-Warka-Sammlung",
        "WORLD_MUSEUM_LIVERPOOL" => "World Museum"
      }.freeze

      # The snapshot's minority spellings of a museum HELD names (census of
      # the held catalogue's museum values, 2026-12-26: 18 "National Museum
      # of Iraq", 1 "The Iraq Museum" beside 1,235 "The Iraq Museum,
      # Baghdad"): read as the majority name, so a snapshot fragment and a
      # refreshed one never carry two facet values for one museum.
      SNAPSHOT_SPELLINGS = {
        "National Museum of Iraq" => "The Iraq Museum, Baghdad",
        "The Iraq Museum" => "The Iraq Museum, Baghdad"
      }.freeze

      # Upstream's no-museum code.
      UNKNOWN = "UNKNOWN"

      # A code-shaped museum value (the live API); a free name (the
      # snapshot) has lower case or spaces.
      CODE = /\A[A-Z][A-Z0-9_]*\z/

      module_function

      # The museum's name for +value+: a snapshot name (its majority spelling), a code
      # through the tables, nil for UNKNOWN or an empty value.
      def name(value)
        text = value.to_s.strip
        return nil if text.empty? || text == UNKNOWN
        return SNAPSHOT_SPELLINGS.fetch(text, text) unless text.match?(CODE)

        HELD[text] || UPSTREAM[text] || text
      end
    end
  end
end
