# frozen_string_literal: true

require "test_helper"
require "csv"

module Query
  # Nabu::Query::ConcordExport — the concordance taken away: CSV/JSONL rows
  # and the manifest that says what the file is.
  class ConcordExportTest < Minitest::Test
    Concord = Nabu::Query::Concord
    Export = Nabu::Query::ConcordExport

    def rows
      [Concord::Row.new(urn: "urn:d:lat:2", language: "lat", license_class: "open", left: "      ",
                        keyword: "in principio erat", right: " uerbum, et…", source: "open",
                        date_from: 382, date_to: 405),
       Concord::Row.new(urn: "urn:d:grc:1", language: "grc", license_class: "nc", left: "…ἄλγεα, ",
                        keyword: "μῆνιν", right: " ἄειδε  ", tier: "silver", source: "other")]
    end

    def page(bounded: false)
      Concord::Page.new(rows: rows, total: 2, bounded: bounded, read: 2, complete: !bounded, cut: false,
                        seed: nil, sort: "right1", notes: [])
    end

    def test_csv_carries_a_header_and_one_line_per_row_without_alignment_padding
      parsed = CSV.parse(Export.csv(rows), headers: true)
      assert_equal Export::COLUMNS, parsed.headers
      assert_equal 2, parsed.size
      assert_equal ["", "in principio erat", " uerbum, et…"], parsed[0].values_at("left", "keyword", "right")
      assert_equal %w[382 405], parsed[0].values_at("date_from", "date_to")
      assert_equal ["…ἄλγεα, ", " ἄειδε", "silver"], parsed[1].values_at("left", "right", "tier")
    end

    def test_jsonl_is_one_object_per_line
      lines = Export.jsonl(rows).lines
      assert_equal 2, lines.size
      record = JSON.parse(lines.first)
      assert_equal Export::COLUMNS, record.keys
      assert_equal "in principio erat", record["keyword"]
      assert_nil record["tier"]
    end

    def test_the_manifest_names_query_filters_state_total_date_and_licences
      state = Nabu::Ops::LibraryState::State.new(id: "0123456789abcdef", since: Date.new(2026, 12, 21),
                                                 trigger: "rebuild")
      manifest = Export.manifest(page: page, library_state: state, format: "csv", file: "/tmp/x/lines.csv",
                                 request: { query: "in", filters: { lang: "lat", source: nil }, width: 40 },
                                 date: Date.new(2026, 12, 23))
      assert_equal "in", manifest["query"]
      assert_equal({ "lang" => "lat" }, manifest["filters"], "an unset filter is left out")
      assert_equal({ "id" => "0123456789abcdef", "recorded" => "2026-12-21" }, manifest["library_state"])
      assert_equal 2, manifest["total"]
      assert_equal 2, manifest["rows"], "the file's row count"
      refute manifest["total_bounded"]
      assert_equal "2026-12-23", manifest["date"], "a date, never a time"
      assert_equal({ "nc" => 1, "open" => 1 }, manifest["licences"])
      assert_equal({ "open" => 1, "other" => 1 }, manifest["sources"])
      assert_equal "right1", manifest["sort"]
      assert_equal "lines.csv", manifest["file"], "the file's name, never the reader's path"
    end

    def test_a_bounded_total_says_so_in_the_manifest
      manifest = Export.manifest(page: page(bounded: true), library_state: nil, format: "jsonl",
                                 request: { query: "in" })
      assert manifest["total_bounded"]
      refute manifest.key?("library_state"), "no state recorded: the key is absent, never invented"
    end

    def test_the_format_is_named_or_read_off_the_extension
      assert_equal "jsonl", Export.format_for(nil, "lines.jsonl")
      assert_equal "csv", Export.format_for(nil, "lines.csv")
      assert_equal "csv", Export.format_for(nil, "lines")
      assert_equal "jsonl", Export.format_for("JSONL", "lines.csv")
      error = assert_raises(Nabu::Error) { Export.format_for("xlsx", "lines.xlsx") }
      assert_match(/csv, jsonl/, error.message)
    end
  end
end
