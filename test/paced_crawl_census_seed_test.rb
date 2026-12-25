# frozen_string_literal: true

require "test_helper"

# Every paced source can start its crawl on a never-synced tree: its
# adapter declares the crawl-list hook (PacedCrawl.seeds_census?), so a
# crawl start fetches the list itself instead of needing a sync first. The
# only exemptions are sources whose list no request can fetch, each named
# here with why.
class PacedCrawlCensusSeedTest < Minitest::Test
  UNSEEDABLE = {
    "Nabu::Adapters::ERara" => "its list is the owner's manual drop, which no request fetches"
  }.freeze

  def paced_adapter_classes
    Dir[File.join(Nabu::Config::PROJECT_ROOT, "lib", "nabu", "adapters", "*.rb")].each { |path| require path }
    Nabu::Adapters.constants.filter_map do |name|
      klass = Nabu::Adapters.const_get(name)
      klass if klass.is_a?(Class) && klass < Nabu::Adapter && klass.method_defined?(:paced_crawls)
    end
  end

  def test_every_paced_source_fetches_its_own_crawl_list_or_says_why_not
    classes = paced_adapter_classes
    assert_operator classes.size, :>=, 16, "the paced sources were found"
    listless = classes.reject { |klass| klass.method_defined?(:ensure_crawl_census!) }.map(&:name).sort
    assert_equal UNSEEDABLE.keys.sort, listless,
                 "a paced source whose crawl cannot start before a sync: declare ensure_crawl_census!"
  end
end
