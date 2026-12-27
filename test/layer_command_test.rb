# frozen_string_literal: true

require_relative "test_helper"

# `nabu layer` — the core-layers front door. The dates command reports its
# elapsed time through the shared DurationFormat helper; the subcommand
# class once lacked the mixin, so the summary line raised AFTER the
# re-projection ran — and Sequel's paged_each transaction rolled the whole
# refresh back with it. The pin here is the mixin, not the formatting.
class LayerCommandTest < Minitest::Test
  def test_layer_cli_formats_durations_for_its_summary_lines
    cli = Nabu::LayerCLI.new
    assert_respond_to cli, :format_duration
    assert_equal "1m01s", cli.format_duration(61)
  end

  # `nabu layer work-dates` re-mints the cited work-date lane on a loaded
  # catalog without a re-parse (the live step after a table edit).
  def test_work_dates_re_derives_the_lane_on_a_loaded_catalog
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p([File.join(root, "config"), File.join(root, "db")])
      saved = ENV.to_h.slice("NABU_ROOT", "NABU_CONFIG")
      ENV["NABU_ROOT"] = root
      ENV["NABU_CONFIG"] = File.join(root, "config", "nabu.yml")
      catalog_path = Nabu::Config.load.catalog_path
      db = Nabu::Store.migrate!(Nabu::Store.connect(catalog_path))
      source_id = db[:sources].insert(slug: "perseus-latin", name: "P", adapter_class: "T",
                                      license_class: "attribution")
      urn = "urn:cts:latinLit:phi0474.phi013.perseus-lat2"
      db[:documents].insert(source_id: source_id, urn: urn, title: "In Catilinam", language: "lat",
                            content_sha256: "x", revision: 1, withdrawn: false, metadata_json: "{}")
      db.disconnect
      out, = capture_io { Nabu::LayerCLI.new.work_dates }
      assert_match(/\Awork-date lane: 1 rows \(perseus-latin 1\)/, out)
      db = Nabu::Store.connect(catalog_path, readonly: true)
      rows = db[:document_axes].where(axis_source: "work-dates").select_map(%i[not_before not_after])
      assert_equal [[-63, -63]], rows
      db.disconnect
    ensure
      %w[NABU_ROOT NABU_CONFIG].each { |key| saved&.key?(key) ? ENV[key] = saved[key] : ENV.delete(key) }
    end
  end
end
