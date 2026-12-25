# frozen_string_literal: true

require "rbconfig"

require_relative "../errors"
require_relative "../mcp/http_transport"

module Nabu
  module UI
    # The decisions `nabu server` takes before it listens: where to bind,
    # which Host names to admit, what to say first when the bind reaches
    # other machines, and how each system opens a browser. Pure functions,
    # so the suite proves them without a port or a browser.
    module Launch
      DEFAULT_HOST = "127.0.0.1"
      # const: a fixed default so a bookmarked passage survives a restart;
      # when it is taken the command falls back to any free port.
      DEFAULT_PORT = 8790
      LOOPBACK_BINDS = %w[127.0.0.1 localhost ::1 [::1]].freeze

      module_function

      # The address to bind. Loopback unless +bind+ names another address
      # AND +open_to_network+ is set — NABU_MCP_HOST is deliberately not
      # read: the assistants' container setting must never open the pages.
      def bind_address(bind:, open_to_network:)
        host = bind.to_s.strip
        return DEFAULT_HOST if host.empty?
        return host if loopback?(host) || open_to_network

        raise Nabu::Error, "--bind #{host} would let other machines read this library; " \
                           "add --open-to-network if that is what you want"
      end

      def loopback?(host)
        LOOPBACK_BINDS.include?(host.to_s.strip.downcase)
      end

      # The Host names the pages answer: the loopback names on a loopback
      # bind (the DNS-rebinding guard), no check on an open bind, which is
      # reached under names the server cannot know.
      def allowed_hosts(host)
        loopback?(host) ? MCP::HttpTransport::LOOPBACK_HOSTS : nil
      end

      # The first line an open bind prints; nil on loopback.
      def risk_line(host)
        return nil if loopback?(host)

        "WARNING: listening on #{host} — other machines on this network can read every open " \
          "text in this library through these pages (restricted texts stay withheld)."
      end

      # The address a browser on this machine opens.
      def address(host, port)
        name = loopback?(host) ? host.to_s.delete("[]") : DEFAULT_HOST
        name = "[#{name}]" if name.include?(":")
        "http://#{name}:#{port}/"
      end

      # The system's own "open this address" command.
      def browser_command(url, host_os: RbConfig::CONFIG["host_os"])
        case host_os
        when /darwin/ then ["open", url]
        when /mswin|mingw|cygwin/ then ["cmd", "/c", "start", "", url]
        else ["xdg-open", url]
        end
      end
    end
  end
end
