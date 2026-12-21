# frozen_string_literal: true

require "yaml"

module Nabu
  # The reference table of New Testament manuscript dates by Gregory–Aland
  # number (config/gregory_aland_dates.yml): the Date cell of English
  # Wikipedia's lists of NT papyri, uncials, minuscules and lectionaries
  # (CC BY-SA 4.0, compiled after Aland's Kurzgefasste Liste), held for the
  # manuscripts the library holds, each row naming the list page and the
  # revision it was read from. The dates are a third party's attribution:
  # the timeline lane that reads them (MetadataDates' :gregory_aland shape)
  # mints date class "attributed" and names the list in date_raw. Data, not
  # code — the file's header carries the attribution and the licence.
  class GregoryAlandDates
    class ConfigError < Nabu::Error; end

    Page = Data.define(:key, :title, :revision) do
      def url = "https://en.wikipedia.org/w/index.php?oldid=#{revision}"
    end
    Row = Data.define(:number, :raw, :page)

    ORDINAL = /(\d{1,2})(?:st|nd|rd|th)/
    CENTURY = /\A#{ORDINAL}\z/
    CENTURIES = %r{\A#{ORDINAL}\s*[/-]\s*#{ORDINAL}\z}
    YEAR = /\A(\d{1,4})\z/
    YEARS = /\A(\d{1,4})\s*-\s*(\d{1,4})\z/
    CIRCA = /\A~\s*(\d{1,4})\z/

    attr_reader :retrieved, :license, :credit, :pages

    def self.load(path)
      return nil unless File.file?(path)

      new(YAML.safe_load_file(path) || {})
    end

    # The config-repo table, memoized per process (the WorkEras precedent).
    def self.default
      return @default if defined?(@default)

      @default = load(File.join(Nabu::Config::PROJECT_ROOT, "config", "gregory_aland_dates.yml"))
    end

    def self.reset!
      remove_instance_variable(:@default) if defined?(@default)
    end

    # A list's Date cell → [not_before, not_after, precision] in signed CE
    # years, or nil when the cell is none of the forms the lists use: a
    # century ("10th" → 901–1000), two centuries ("9th/10th",
    # "13th-14th" → their span), a year ("1044"), a range of years
    # ("200-300") or an approximate year ("~250", precision "circa").
    def self.envelope(raw)
      text = raw.to_s.strip
      if (match = CENTURY.match(text))
        century_span(Integer(match[1], 10), Integer(match[1], 10))
      elsif (match = CENTURIES.match(text))
        century_span(Integer(match[1], 10), Integer(match[2], 10))
      elsif (match = YEAR.match(text))
        year = Integer(match[1], 10)
        [year, year, nil]
      elsif (match = YEARS.match(text))
        span(Integer(match[1], 10), Integer(match[2], 10), nil)
      elsif (match = CIRCA.match(text))
        year = Integer(match[1], 10)
        [year, year, "circa"]
      end
    end

    def self.century_span(first, last)
      span(((first - 1) * 100) + 1, last * 100, "century")
    end

    def self.span(low, high, precision)
      low.positive? && low <= high ? [low, high, precision] : nil
    end
    private_class_method :century_span, :span

    def initialize(doc)
      @retrieved = doc["retrieved"].to_s
      @license = doc["license"].to_s
      @credit = doc["credit"].to_s
      @pages = (doc["pages"] || {}).to_h do |key, spec|
        [key.to_s, Page.new(key: key.to_s, title: spec.fetch("title").to_s, revision: Integer(spec.fetch("revision")))]
      end
      @rows = (doc["manuscripts"] || {}).to_h { |number, cells| [number.to_s, parse_row(number.to_s, cells)] }
    end

    def size = @rows.size
    def numbers = @rows.keys

    # The Row for a Gregory–Aland number as the holding sources spell it
    # (P46, 01, 1739, L156), or nil.
    def lookup(number) = number.nil? ? nil : @rows[number.to_s]

    private

    def parse_row(number, cells)
      raw, key = Array(cells)
      page = @pages[key.to_s]
      raise ConfigError, "gregory_aland_dates: #{number} names undeclared page #{key.inspect}" if page.nil?
      raise ConfigError, "gregory_aland_dates: #{number} carries no date" if raw.to_s.strip.empty?

      Row.new(number: number, raw: raw.to_s, page: page)
    end
  end
end
