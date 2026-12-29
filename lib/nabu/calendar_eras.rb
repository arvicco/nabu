# frozen_string_literal: true

module Nabu
  # Era years that are not a fixed offset from the Julian year, converted
  # to the signed-year envelope of every Julian year the era year touches
  # (catalog convention: negative = BCE, no year zero). The table-shaped
  # eras (a constant offset and width) live in config/eras.yml
  # (Nabu::Eras); this module holds the ones whose year length or epoch
  # needs arithmetic.
  #
  # - Hijri (the lunar Islamic year): the tabular civil calendar — year Y
  #   opens on 1 Muḥarram, Julian day 1948439.5 + 354·(Y−1) +
  #   ⌊(3 + 11·Y)/30⌋ (AH 1 opens 16 July 622 Julian), and runs to the
  #   day before AH Y+1 opens. A lunar year of 354 or 355 days touches one
  #   Julian year or two; the envelope names both. The observed calendar
  #   can differ from the tabular by a day or two, which moves a bound only
  #   for a year opening at the turn of a Julian year — the residual the
  #   envelope accepts.
  # - The Alexandrian world era (Annianus; the Coptic and Greek colophons'
  #   "year of the world", "of Adam"): its year opens on 1 Thoth (29
  #   August) of Julian year Y − 5493, so year Y is the pair
  #   (Y − 5493, Y − 5492). The Byzantine era (epoch 5509 BCE, years
  #   opening 1 September) is a different count and is not read here.
  # - The Era of Diocletian (of the Martyrs): its year opens on 1 Thoth
  #   (29 August) of Julian year 283 + Y, so year Y is (283 + Y, 284 + Y).
  #
  # Julian years throughout: every era read here dates material older
  # than the Gregorian reform.
  module CalendarEras
    HIJRI_EPOCH = 1_948_439.5

    module_function

    # [first, last] Julian years of Hijri year +year+ (1-based), or nil.
    def hijri(year)
      return nil unless year.is_a?(Integer) && year.positive?

      first = julian_year(hijri_start(year))
      last = julian_year(hijri_start(year + 1) - 1)
      [first, last]
    end

    def alexandrian_world(year)
      return nil unless year.is_a?(Integer) && year > 5493

      [year - 5493, year - 5492]
    end

    def diocletian(year)
      return nil unless year.is_a?(Integer) && year.positive?

      [283 + year, 284 + year]
    end

    # The Julian day at which 1 Muḥarram of +year+ opens.
    def hijri_start(year)
      HIJRI_EPOCH + (354 * (year - 1)) + ((3 + (11 * year)) / 30)
    end

    # The Julian-calendar year of +julian_day+ (astronomical years
    # mapped to the catalog's signed years: 0 → -1).
    def julian_year(julian_day)
      c = (julian_day + 0.5).floor + 1524
      d = ((c - 122.1) / 365.25).floor
      e = (365.25 * d).floor
      month = ((c - e) / 30.6001).floor
      month = month < 14 ? month - 1 : month - 13
      year = month > 2 ? d - 4716 : d - 4715
      year <= 0 ? year - 1 : year
    end
  end
end
