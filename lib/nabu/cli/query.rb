# frozen_string_literal: true

# Nabu::CLI — corpus query commands: search, concord, show, note, vocab.
# Carved out of lib/nabu/cli.rb, the registry that loads it; the per-command
# partials under cli/query/ are loaded below.
module Nabu
  class CLI < Thor
    # RTL snippet highlight = SGR reverse video (P42-r4, strike 4 — the
    # matrix ruling on the owner's iTerm2). Every CHARACTER-based highlight
    # is at the mercy of the renderer's bidi treatment, and four attempts
    # measured four failure modes; a cell ATTRIBUTE rides the glyph wherever
    # reordering moves it and cannot be broken by any bidi algorithm.
    RTL_HIGHLIGHT_ON = "\e[7m"

    RTL_HIGHLIGHT_OFF = "\e[27m"

    no_commands do
      # Render a SNIPPET — StoredSnippet output with the match marked ⟪so⟫
      # (Query::MatchMark; square brackets until they were confused with the
      # texts' editorial brackets) — for the terminal. Painting in colour,
      # every mark becomes the reverse-video highlight, in every script;
      # piped or colourless output keeps the ⟪marks⟫, which no edition uses.
      # The RTL history (P42-r4, four strikes deep): square brackets inside
      # RTL text are unrenderable-portably: they are a bidi-mirrored pair,
      # and each character-based fix failed a different way on the owner's
      # iTerm2 (mirrorless reversal showed ]word[; brackets cut OUT of the
      # isolate were swept into the reversed segment anyway; the symmetric ‖
      # detached at passage-edge matches; RLM gluing was ignored — invisible
      # bidi controls do not extend that renderer's runs, though a VISIBLE
      # strong-R paseq does, matrix line 8). The ruling fix highlights with
      # a cell ATTRIBUTE instead of characters: SGR reverse video rides the
      # glyph wherever reordering moves it and no bidi algorithm can touch
      # it (matrix line 9 on the owner's screen). Gated by color_output?
      # (mode + NO_COLOR/NABU_COLOR/tty): piped or colorless output keeps
      # the logical marks — no renderer, no bidi, and the grep/tool record
      # stays byte-identical. ANSI escapes are ASCII — untouched by mark
      # strips and NFC round-trips (the painted-tokens precedent). A stored
      # editorial [...] is text, never a highlight.
      #
      # +script+ (an annotation layer's own, Display.text_script) decides the
      # direction when the run is not in its tag's script — see Display.render.
      def display_snippet(text, language, script: nil)
        return display_text(text, language, script: script) unless color_output?

        marked = text.to_s.gsub(Nabu::Query::MatchMark::PATTERN) do
          "#{RTL_HIGHLIGHT_ON}#{Regexp.last_match(1)}#{RTL_HIGHLIGHT_OFF}"
        end
        display_text(marked, language, script: script)
      end

      # An annotation layer's line (search --annotations / --translations):
      # rendered under the passage's +language+ (its mark policies), its
      # direction taken from the layer's OWN script — a Latin transcription
      # under a runiform passage is left to right, an Arabic-script layer
      # under a Latin passage right to left.
      def display_layer(text, language)
        display_snippet(text, language, script: Nabu::Display.text_script(text))
      end

      # Per-token language coloring (P27-2): the single-passage show view —
      # the one render where the stored P7-5 tokens annotation is at hand —
      # colorizes tokens tagged with a language OTHER than the passage's own
      # (corph's Latin glosses in Old Irish, OSHB's Aramaic verses). Gated
      # three ways: the mode's #colors? (mono/full say no), NO_COLOR /
      # NABU_COLOR / tty (Display.color?), and the honest-tagging rule
      # (untagged and base-language tokens stay uncolored). Painting wraps
      # PRISTINE token forms before the display transform — ANSI escapes are
      # ASCII, untouched by mark-class strips and NFC round-trips.
      def painted_passage_text(passage)
        return passage.text unless color_output?

        tokens = passage.annotations["tokens"]
        return passage.text unless tokens.is_a?(Array)

        painted, legend = Nabu::Display::TokenColors.paint(passage.text, tokens: tokens,
                                                                         language: passage.language)
        return passage.text if legend.empty?

        display_applied << "token colors: #{legend.map { |lang, color| "#{lang}=#{color}" }.join(' ')}"
        painted
      end

      def color_output?
        mode = display_mode
        (!mode.respond_to?(:colors?) || mode.colors?) && Nabu::Display.color?(tty: $stdout.tty?)
      end
    end
  end
end

require_relative "query/search"
require_relative "query/tier_lanes"
require_relative "query/concord"
require_relative "query/show"
require_relative "query/note"
require_relative "query/vocab"
require_relative "query/collocates"
require_relative "query/freq"
require_relative "query/keywords"
require_relative "query/cite"
require_relative "query/saved"
