# frozen_string_literal: true

module Nabu
  # A robots file read by code (RFC 9309), for the one question the fetch
  # layer asks: may the library's own fetcher read this path?
  #
  # Groups open with one or more `User-agent:` lines; the rules that follow
  # (`Allow:` / `Disallow:`) belong to every agent the group names. The
  # group that binds the library's fetcher is the one naming its own
  # product token (AGENT_TOKEN, "nabu") if the file has one, else the `*`
  # group (several groups for one agent merge, as the RFC says). A group
  # that names only AI crawlers (AI_CRAWLERS — ClaudeBot, anthropic-ai,
  # GPTBot and the like) never binds: the owner's ruling of 2026-12-21
  # ("specific bot-focused prohibition, nothing to do with the Ruby program
  # we develop") — such a group names other programs, never this one; a
  # rule for all agents does bind.
  #
  # Matching is the RFC's: a rule's path is a prefix of the request's path
  # and query, `*` matches any run of characters, a final `$` anchors the
  # end; the LONGEST matching rule decides, and on a tie Allow wins. An
  # empty `Disallow:` is no rule. Percent-escapes are compared with their
  # hex digits upper-cased, so `%3a` and `%3A` are one path.
  #
  # `Crawl-delay:` (no part of the RFC, but stated by many hosts) is read
  # from the same binding groups: the seconds the host asks between two
  # requests (#crawl_delay; the largest when the binding groups state
  # several, nil when none states a readable number). Honouring it is the
  # fetch layer's (Nabu::RobotsGate).
  class RobotsTxt
    # The product token of the library's fetcher (its User-Agent opens
    # "nabu/<version>").
    AGENT_TOKEN = "nabu"

    # const: the AI crawlers' agent names (lower-cased) whose groups do not
    # bind the library's fetcher, by the owner's ruling of 2026-12-21
    AI_CRAWLERS = %w[
      claudebot claude-user claude-searchbot claude-web anthropic-ai
      gptbot chatgpt-user oai-searchbot ccbot google-extended
      perplexitybot perplexity-user bytespider applebot-extended
      meta-externalagent meta-externalfetcher facebookbot cohere-ai
      cohere-training-data-crawler diffbot amazonbot youbot ai2bot
      imagesiftbot omgili omgilibot timpibot duckassistbot mistralai-user
    ].freeze

    # One Allow/Disallow line: its verb, its path pattern, its line number
    # in the file (1-based) and the line as written.
    Rule = Data.define(:allow, :path, :line_number, :text) do
      def allow? = allow
      def length = path.length
    end

    # A group: the agents it names, its rules and its Crawl-delay in
    # seconds (nil when it states none).
    Group = Data.define(:agents, :rules, :crawl_delay) do
      def wildcard? = agents.include?("*")
      def ai_only? = !agents.empty? && agents.all? { |agent| AI_CRAWLERS.include?(agent) }
    end

    # The answer for one path: allowed or not, and the rule that decided
    # (nil when no rule matched).
    Verdict = Data.define(:allowed, :rule) do
      def allowed? = allowed
    end

    attr_reader :groups

    def self.parse(text) = new(text)

    # A file with no rules at all (a 4xx answer: RFC 9309 §2.3.1.3).
    def self.unrestricted = new("")

    def initialize(text)
      @groups = read_groups(text.to_s)
    end

    # The rules that bind the library's fetcher.
    def binding_rules
      @binding_rules ||= binding_groups.flat_map(&:rules)
    end

    # The Crawl-delay the binding groups state, in seconds (nil: none).
    def crawl_delay
      binding_groups.filter_map(&:crawl_delay).max
    end

    # The verdict for +path+ (the path and query of a request, "/" when
    # empty).
    def verdict(path)
      target = normalize(path.to_s.empty? ? "/" : path.to_s)
      matching = binding_rules.select { |rule| matches?(rule.path, target) }
      return Verdict.new(allowed: true, rule: nil) if matching.empty?

      rule = matching.max_by { |candidate| [candidate.length, candidate.allow? ? 1 : 0] }
      Verdict.new(allowed: rule.allow?, rule: rule)
    end

    def allowed?(path) = verdict(path).allowed?

    private

    def binding_groups
      @binding_groups ||= begin
        named = @groups.select { |group| group.agents.include?(AGENT_TOKEN) }
        chosen = named.empty? ? @groups.select(&:wildcard?) : named
        chosen.reject(&:ai_only?)
      end
    end

    def read_groups(text)
      groups = []
      agents = []
      rules = []
      delay = nil
      in_rules = false
      text.delete_prefix("\uFEFF").each_line.with_index(1) do |raw, number|
        line = raw.sub(/#.*/, "").strip
        key, value = line.split(":", 2).map(&:strip)
        next if value.nil?

        case key.downcase
        when "user-agent"
          if in_rules
            groups << Group.new(agents: agents, rules: rules, crawl_delay: delay)
            agents = []
            rules = []
            delay = nil
            in_rules = false
          end
          agents << value.downcase
        when "allow", "disallow"
          in_rules = true
          next if agents.empty? || value.empty?

          rules << Rule.new(allow: key.casecmp?("allow"), path: normalize(value), line_number: number,
                            text: raw.strip)
        when "sitemap" then nil # a file-wide line, no group's
        when "crawl-delay"
          in_rules = true # closes the agent lines, like a rule
          seconds = seconds(value)
          delay = [delay, seconds].compact.max if seconds && !agents.empty?
        else in_rules = true # any other group line closes the agent lines too
        end
      end
      groups << Group.new(agents: agents, rules: rules, crawl_delay: delay) unless agents.empty?
      groups
    end

    # A Crawl-delay value as seconds: a non-negative number, else nil.
    def seconds(value)
      return nil unless value.match?(/\A\d+(?:\.\d+)?\z/)

      Float(value)
    end

    def normalize(path) = path.gsub(/%[0-9a-fA-F]{2}/, &:upcase)

    def matches?(pattern, target)
      anchored = pattern.end_with?("$")
      body = anchored ? pattern.delete_suffix("$") : pattern
      regex = body.split("*", -1).map { |part| Regexp.escape(part) }.join(".*")
      Regexp.new("\\A#{regex}#{'\z' if anchored}").match?(target)
    end
  end
end
