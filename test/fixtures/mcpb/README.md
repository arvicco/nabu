# MCP Bundle manifest schema (vendored)

`mcpb-manifest-v0.3.schema.json` is the JSON Schema (draft-07) of the MCP
Bundle (`.mcpb`) manifest, version 0.3, copied verbatim from the format's
official repository:

- URL: https://raw.githubusercontent.com/modelcontextprotocol/mcpb/main/schemas/mcpb-manifest-v0.3.schema.json
- Retrieved: 2026-12-13 (repository `main` at commit 70fe3b34cd6dff1b3bba046638edc72a6467a4fb)
- Byte-identical, that day, to `schemas/mcpb-manifest-latest.schema.json`
  in the same repository and to `dist/mcpb-manifest-v0.3.schema.json` in
  the published CLI package `@anthropic-ai/mcpb` 2.1.2.
- Licence: the repository's MIT licence.

Version 0.3 is the one the specification (`MANIFEST.md`, "Current version:
`0.3`") names as current and the one the CLI writes by default; 0.4 only
adds the `uv` server type, which the demo bundle does not use.

`test/ops/demo_bundle_test.rb` validates `mcpb/manifest.json` against this
file offline. The upstream schema carries one rule outside JSON Schema
(a Zod refinement in `src/schemas/0.3.ts`): either `manifest_version` or
the deprecated `dxt_version` must be present; the test checks that too.
