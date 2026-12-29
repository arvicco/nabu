# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "csv"

# Every dataset ships languages.csv (P50-W1): CLDF columns, ID = Nabu's
# language code, statics straight from the Feature's Language value.
class DataBuildLanguagesTableTest < Minitest::Test
  def test_writes_the_cldf_language_table
    Dir.mktmpdir("nabu-languages") do |dir|
      count = Nabu::DataBuild::LanguagesTable.write(
        dir: dir, languages: [Nabu::DataBuild::LANGUAGES.fetch("san")]
      )
      table = CSV.read(File.join(dir, "languages.csv"), encoding: Encoding::UTF_8)
      assert_equal 1, count
      assert_equal %w[ID Name Glottocode ISO639P3code], table.first
      assert_equal %w[san Sanskrit sans1269 san], table[1]
    end
  end

  # A multilingual dataset's languages.csv names every code its tables
  # use, not only "mul": the codes are read back from the written data
  # (plain and gzipped), named from the static declarations, else the
  # lect registry's anchors (the verbatim fixture registry here); a code
  # the registry does not know keeps its row with the name empty.
  def test_every_language_code_used_gets_a_row
    table = Nabu::DataBuild::LanguagesTable
    Dir.mktmpdir("nabu-languages") do |dir|
      Nabu::DataBuild::CsvWriter.write(path: File.join(dir, "a.csv"), columns: %w[ID Language_ID],
                                       rows: [{ "ID" => "x1", "Language_ID" => "lat" },
                                              { "ID" => "x2", "Language_ID" => "en" },
                                              { "ID" => "x3", "Language_ID" => "lat" }])
      Zlib::GzipWriter.open(File.join(dir, "b.csv.gz")) { |gz| gz.write("ID,Language_ID\ny1,qqq\ny2,\n") }
      resources = [resource("a", "a.csv"), resource("b", "b.csv.gz"), resource("c", "c.csv", language: false)]
      codes = table.codes_used(dir: dir, resources: resources)
      assert_equal %w[en lat qqq], codes

      anchors = table.registry_anchors(File.expand_path("../fixtures", __dir__))
      languages = table.languages_for(codes, anchors: anchors)
      rows = languages.map { |language| language.to_h.values_at(:id, :name, :glottocode, :iso639p3) }
      assert_equal [["en", "English", anchors.dig("en", "glottocode"), "eng"],
                    %w[lat Latin lati1261 lat],
                    ["qqq", nil, nil, nil]], rows,
                   "the two-letter registry code carries its ISO 639-3 twin; an unknown code is not guessed"
    end
  end

  def resource(name, path, language: true)
    columns = language ? %w[ID Language_ID] : %w[ID]
    Nabu::DataBuild::Resource.new(name: name, path: path, rows: 0,
                                  fields: columns.map { |column| { name: column, type: "string" } },
                                  primary_key: ["ID"])
  end

  def test_resource_entry_is_tabular_with_id_primary_key
    resource = Nabu::DataBuild::LanguagesTable.resource(count: 2)
    assert_equal "languages", resource.name
    assert_equal "languages.csv", resource.path
    assert_equal 2, resource.rows
    assert_equal ["ID"], resource.primary_key
    assert_equal(%w[ID Name Glottocode ISO639P3code], resource.fields.map { |field| field[:name] })
  end
end
