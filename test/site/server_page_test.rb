# frozen_string_literal: true

require "test_helper"
require "yaml"

module Site
  # Nabu Server (`nabu server`) is documented where a newcomer looks: its own
  # site page, the manual page, the README, the home and Quickstart pages and
  # the llms.txt map. The screen list is read from the code — the navigation
  # of the pages the server serves — so a screen added without documentation
  # fails here.
  class ServerPageTest < Minitest::Test
    ROOT = Nabu::Config::PROJECT_ROOT
    SITE = File.join(ROOT, "site")
    INDEX_HTML = File.join(ROOT, "lib/nabu/ui/public/index.html")
    SITE_PAGE = "server.md"
    MANUAL = File.join(ROOT, "docs/manual/nabu-server.md")
    # const: GitHub and the site both show these files; a screenshot over
    # this size is cropped or re-encoded, never committed as is.
    IMAGE_BYTES_MAX = 300 * 1024

    def config = YAML.safe_load_file(File.join(SITE, "_config.yml"))
    def read(name) = File.read(File.join(SITE, name))
    def body(name) = read(name).sub(/\A---\n.*?\n---\n/m, "")

    def front_matter(name)
      YAML.safe_load(read(name)[/\A---\n(.*?)\n---\n/m, 1])
    end

    # The screens, as the pages' own navigation names them.
    def screens
      File.read(INDEX_HTML).scan(%r{<a href="#[^"]+" data-screen="[^"]+">([^<]+)</a>}).flatten
    end

    def headings(text) = text.scan(/^\#{2,4} (.+)$/).flatten.map(&:strip)

    def test_the_screen_list_is_read_from_the_code
      assert_operator screens.size, :>=, 5, "the navigation of index.html names the screens"
      assert_includes screens, "Search"
    end

    def test_every_screen_has_a_heading_on_the_site_page
      missing = screens.reject { |screen| headings(body(SITE_PAGE)).include?(screen) }
      assert_empty missing, "site/#{SITE_PAGE} has no heading for the screen(s) #{missing.inspect}"
    end

    def test_every_screen_has_a_heading_in_the_manual
      missing = screens.reject { |screen| headings(File.read(MANUAL)).include?(screen) }
      assert_empty missing, "docs/manual/nabu-server.md has no heading for the screen(s) #{missing.inspect}"
    end

    # The page and its navigation entry are titled "Server" (the site is
    # Nabu's own: the product's name is not repeated in its menu); the text
    # of the page still calls the product Nabu Server.
    def test_the_page_is_titled_server_and_sits_in_the_navigation
      assert_equal "Server", front_matter(SITE_PAGE).fetch("title")
      assert_equal "/server/", front_matter(SITE_PAGE).fetch("permalink")
      entry = config.fetch("nav").find { |item| item.fetch("url") == "/server/" }
      refute_nil entry, "the Nabu Server page is in the navigation"
      assert_equal "Server", entry.fetch("title")
      assert_includes body("server.md"), "Nabu Server", "the page's text names the product"
    end

    def test_home_and_quickstart_link_the_page_for_readers_who_prefer_a_browser
      %w[index.md quickstart.md].each do |page|
        assert_includes body(page), "'/server/' | relative_url", "#{page} links the Nabu Server page"
        assert_match(/prefer a browser\?/i, body(page), "#{page} offers it as the browser route")
      end
    end

    def test_the_readme_and_the_agent_map_name_it
      readme = File.read(File.join(ROOT, "README.md"))
      assert_includes readme, "bin/nabu server"
      assert_includes headings(readme).join("\n"), "Nabu Server"
      assert_includes File.read(File.join(ROOT, "lib/nabu/ops/llms_txt.rb")), "page('/server/')"
      assert_includes read("llms.txt"), "https://arvicco.github.io/nabu/server/"
    end

    def test_the_examples_give_the_browser_route_beside_the_commands
      routes = body("examples.md").scan("In Nabu Server:").size
      assert_operator routes, :>=, 4, "each of the four rendered answers names its screen"
      assert_includes body("examples.md"), "'/server/' | relative_url"
    end

    def test_screenshots_exist_are_small_and_are_shared_with_the_readme
      images = body(SITE_PAGE).scan(%r{'/(assets/img/server/[^']+\.png)' \| relative_url}).flatten
      refute_empty images, "the page shows the screens"
      images.each do |path|
        file = File.join(SITE, path)
        assert File.file?(file), "#{path} exists"
        assert_operator File.size(file), :<=, IMAGE_BYTES_MAX, "#{path} is at most 300 KB"
      end
      readme_images = File.read(File.join(ROOT, "README.md")).scan(%r{\]\((site/assets/img/server/[^)]+)\)}).flatten
      assert_includes 1..2, readme_images.size, "the README shows one or two screenshots"
      readme_images.each { |path| assert File.file?(File.join(ROOT, path)), "#{path} exists" }
    end
  end
end
