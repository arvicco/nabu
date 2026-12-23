# frozen_string_literal: true

require_relative "../errors"

module Nabu
  module Ops
    # The OWNER'S ALARM (architecture §19): rung once when an approved
    # crawl stops for good with pages left — the owner's input is then
    # needed (restart it, widen it, or let it rest), and nothing else wakes
    # anyone (Trickle::Runner#finish!).
    #
    # What rings is the box's own: the settings overlay's `alarm.command`
    # (local/config/settings.yml — an argv list, or one string split on
    # spaces), detached so the crawl's end never waits on it, its output
    # discarded. No command set = no ring, said in the crawl's log. The
    # repository names no box's alarm. Under ops/, outside the derivation
    # fingerprint.
    class OwnerAlarm
      # The settings overlay's key path.
      SETTING = %w[alarm command].freeze

      # A detached spawn of +argv+ (its own process group, reaped by a
      # detach thread); returns the pid. A detach, as DetachedSpawn's.
      SPAWN = lambda do |argv|
        pid = Process.spawn(*argv, in: File::NULL, out: File::NULL, err: File::NULL, pgroup: true)
        Process.detach(pid)
        pid
      end

      # The alarm this box's settings overlay names under +local_dir+.
      def self.for(local_dir, spawner: SPAWN)
        new(command: Nabu::Config.local_settings(local_dir).dig(*SETTING), spawner: spawner)
      rescue Psych::Exception, SystemCallError => e
        new(command: nil, spawner: spawner, unreadable: e.message)
      end

      def initialize(command:, spawner: SPAWN, unreadable: nil)
        @argv = command.is_a?(Array) ? command.map(&:to_s) : command.to_s.split
        @spawner = spawner
        @unreadable = unreadable
      end

      def configured? = !@argv.empty?

      # Ring once. Returns the one line the caller logs: what rang, or
      # why nothing did. Never raises — the run has already ended.
      def ring!
        return "no alarm: the settings overlay is unreadable (#{@unreadable})" if @unreadable
        return "no alarm command set (settings: #{SETTING.join('.')}) — nothing rang" unless configured?

        pid = @spawner.call(@argv)
        "the owner's alarm rang (#{File.basename(@argv.first)}, pid #{pid})"
      rescue SystemCallError => e
        "the owner's alarm could not ring (#{e.class}: #{e.message})"
      end
    end
  end
end
