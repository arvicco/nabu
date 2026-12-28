---
title: Assistant
permalink: /mcp/
description: >-
  What an AI assistant can answer from the Nabu library, the demo server in
  one command or one click, connecting your own full library, and the
  published skill.
---

{% assign mcp = site.data.mcp %}
An AI assistant can work with the library through Nabu's MCP server (the
Model Context Protocol, which assistants such as Claude, and editors such
as VS Code and Cursor, use to call outside tools). The server is
read-only: the assistant can search, read, align and look things up, quote
what it finds and cite it, but nothing it does can change the collection.
Every passage it receives carries its [URN]({{ '/glossary/' | relative_url }}#urn), its language and the
[licence class]({{ '/glossary/' | relative_url }}#licence-class) of the text.

## What it answers

Five questions, asked of the full library on 25 December 2026. Each answer
is what the named tool returned, shortened; the assistant puts it into
prose and keeps the citations. Texts under the `research_private` and
`restricted` classes are left out unless the caller asks for them.

**“Who quotes the opening of the Iliad?”** `nabu_parallels` on Iliad 1.1,
limited to attribution-class texts, returns the passages that share the
phrase μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος: another edition of the
*Iliad* in the library, Galen's *De placitis Hippocratis et Platonis* 8.2
in two editions, a fragment, and an *Ars rhetorica* marked spurious. Each
hit names the shared phrase, its source and its licence class, and says
there are more than five.

**“Show me the first line of the Iliad with an English translation.”**
`nabu_show` with `parallel: true` sets μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος
beside the Perseus English, “Sing, O goddess, the anger [mênis] of
Achilles son of Peleus…”, and says that the English block covers lines
1.1 to 1.39 and was clipped.

**“Where does Gothic *guþ* come from?”** `nabu_etym` walks it to
Proto-Germanic *\*gudą* “god, deity”, with 64 cognates of which 13 are
attested in the library, each with a passage count (Middle High German
*got*, Old Norse *guð*, Old English *god* among them), and above it two
Proto-Indo-European roots: *\*gʷʰew-* “to honour, venerate” and
*\*ǵʰutós* “libated, poured”.

**“What survives from Segesta?”** `nabu_place` resolves Pleiades 462487,
Segesta/Egesta, a settlement from the archaic to the late antique period,
and counts the inscriptions that carry that place: 477 in I.Sicily and
one in the Epigraphic Database Heidelberg. Inscriptions that only name
Segesta in their findspot text are counted apart, never merged.

**“Where is *šarru*, ‘king’, attested?”** `nabu_search` by [lemma]({{ '/glossary/' | relative_url }}#lemma), limited to
attribution-class texts, returns Babylonian tablets of the Achaemenid
period (CT 55, 011 is the first)
where the word is written with the logogram LUGAL, “king of Babylon, king
of the lands”, each hit marked as an automatic ([silver]({{ '/glossary/' | relative_url }}#gold-and-silver)) lemma, with the
gloss “king”.

## Run the demo

The public image `{{ mcp.image }}` serves the Greek New Testament, Hebrew
Bible, Latin Vulgate, World English Bible, LSJ and Lewis & Short through
the read-only MCP server. There is nothing to clone and no sync to run.
Every source in the image and its license are listed in
[the license table below](#what-the-demo-carries). The full library is a
local build ([Quickstart]({{ '/quickstart/' | relative_url }})).

**Docker (stdio):**

```
docker run -i --rm {{ mcp.image }}
```

**Claude Code:**

```
claude mcp add nabu -- docker run -i --rm {{ mcp.image }}
```

**Any MCP client** that reads the standard `mcpServers` configuration
(Claude Desktop's `claude_desktop_config.json`, Cursor's `mcp.json`, and
others):

```json
{{ mcp.client_config }}
```

**Check that it answers:** pipe the protocol handshake into the image. The
second line of output is the `tools/list` reply, naming all
{{ mcp.tool_count }} tools:

```
{{ mcp.verify_command }}
```

**Editors, one click** (both need Docker installed locally):

- [Install in VS Code]({{ mcp.vscode_install_url }})
  (or through the [vscode.dev redirect]({{ mcp.vscode_redirect_url }}))
- [Add to Cursor]({{ mcp.cursor_install_url }})
  (or through the [cursor.com redirect]({{ mcp.cursor_redirect_url }}))

**Docker Desktop's MCP Toolkit**: a one-entry custom catalog
([docker-mcp-catalog.yaml]({{ '/docker-mcp-catalog.yaml' | relative_url }})):

```
docker mcp catalog import https://arvicco.github.io/nabu/docker-mcp-catalog.yaml
# current Toolkit CLIs, which replaced `import`:
docker mcp catalog create nabu --from-legacy-catalog https://arvicco.github.io/nabu/docker-mcp-catalog.yaml
```

**Over HTTP** (streamable HTTP; `PORT` sets the port, default 8080):

```
docker run --rm -p 8080:8080 {{ mcp.image }} bin/nabu mcp --http
# endpoint: POST http://localhost:8080/mcp
```

### Hosted, one click

Both buttons deploy the same prebuilt image, release {{ mcp.version }}, as
an HTTP endpoint at `https://<your-service>/mcp`, on your own account: the
deployer's plan pays, and a free instance is enough, since the demo
answers comfortably within 512 MB.

[![Deploy to Render](https://render.com/images/deploy-to-render-button.svg)](https://render.com/deploy?repo=https://github.com/arvicco/nabu)
[![Deploy to Koyeb](https://www.koyeb.com/static/images/deploy/button.svg)]({{ mcp.koyeb_deploy_url }})

- [Deploy to Render](https://render.com/deploy?repo=https://github.com/arvicco/nabu).
  Render reads the repository's `render.yaml`, a Blueprint that names the
  prebuilt image by its release tag, then pulls that image and starts it
  in HTTP mode. It does not compile anything from the repository, and
  auto-deploys are off, so a deployed instance changes only when you
  redeploy it. **Render's free instances sleep after fifteen minutes
  without traffic, and the first request after that waits about a minute
  while the instance wakes.**
- [Deploy to Koyeb]({{ mcp.koyeb_deploy_url }}).
  Koyeb pulls the same tagged image directly. **Its free instance scales
  to zero after an hour without traffic, so the first request after a
  quiet spell pays a cold start of a few seconds.**

**Access control over HTTP.** Local stdio is the default: the client
starts the container itself and talks to it over a pipe, so nothing
listens on the network. HTTP mode is different. The server has no
authentication and no TLS of its own, and inside the image it binds every
interface, so anyone who can reach `/mcp` can call every tool. The tools
are read-only and the demo data is openly licensed, but a hosted endpoint
you don't mean to be public needs its own access control in front of it
(a reverse proxy that authenticates, a private network, or your platform's
access rules), with TLS terminated there. Browser requests from origins
other than loopback are refused unless listed in
`NABU_MCP_ALLOWED_ORIGINS`.

## Connect your own library

The demo carries a small open slice. To put the whole of your own library
behind an assistant, install Nabu first
([Quickstart]({{ '/quickstart/' | relative_url }})); the server is the
command `bin/nabu mcp` in your checkout.

**Claude Code** in the checkout needs nothing more: the repository's
`.mcp.json` names the server, and Claude Code offers it the first time it
opens there. To have the tools in every project, register it once for
your user, with your checkout's absolute path:

```
claude mcp add --scope user nabu \
  --env BUNDLE_GEMFILE=/path/to/nabu/Gemfile \
  -- bundle exec /path/to/nabu/bin/nabu mcp
```

**Claude Desktop and other clients** that read an `mcpServers` file take
one entry, again with absolute paths; restart the client after editing:

```json
{
  "mcpServers": {
    "nabu": {
      "command": "bundle",
      "args": ["exec", "/path/to/nabu/bin/nabu", "mcp"],
      "env": { "BUNDLE_GEMFILE": "/path/to/nabu/Gemfile" }
    }
  }
}
```

The full reference, with every tool's arguments and the agent frameworks,
is the repository's
[server documentation](https://github.com/arvicco/nabu/blob/main/docs/mcp.md).

## The skill

The tools say what the library holds; a skill tells the assistant how to
use them well. [nabu-skill](https://github.com/arvicco/nabu-skill) is a
published Agent Skill: how a library is organised, how to call each tool,
what each licence class allows when quoting, and the library's limits (an
empty result is not proof of absence; checked and automatic lemmas are
never added together). It holds guidance only, no data. In Claude Code:

```
/plugin marketplace add arvicco/nabu-skill
/plugin install nabu@nabu-skill
```

Any client that reads Agent Skills can take it with
`npx skills add arvicco/nabu-skill`. The repository also ships one skill
per research desk, under
[`skills/`](https://github.com/arvicco/nabu/tree/main/skills).

## The tools

The server answers `tools/list` with these {{ mcp.tool_count }} tools, every
one read-only and every payload stamped with the license class of the text
it carries. Each tool's input schema and a short description come back from
`tools/list` itself; `help: true` on any tool returns its full guide.

| Tool | What it does |
|---|---|
{% for tool in site.data.mcp.tools %}| `{{ tool.name }}` | {{ tool.title }} |
{% endfor %}

### A sample call

One `tools/call` against the demo image (the protocol is JSON-RPC 2.0,
one object per line on stdin and stdout). The request:

```json
{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"nabu_show","arguments":{"urn":"urn:nabu:sblgnt:john:1.1"}}}
```

The reply's `content[0].text` is a JSON document. Unwrapped, it reads
as follows (the `provenance` load record is trimmed here):

```json
{
  "type": "passage",
  "urn": "urn:nabu:sblgnt:john:1.1",
  "language": "grc",
  "license_class": "attribution",
  "source": "sblgnt",
  "document_urn": "urn:nabu:sblgnt:john",
  "document_title": "ΚΑΤΑ ΙΩΑΝΝΗΝ",
  "text": "Ἐν ἀρχῇ ἦν ὁ λόγος, καὶ ὁ λόγος ἦν πρὸς τὸν θεόν, καὶ θεὸς ἦν ὁ λόγος.",
  "sequence": 0,
  "revision": 1,
  "withdrawn": false,
  "provenance": [ … ]
}
```

## What the demo carries

The demo is built only from sources whose license class is `open` or
`attribution`, and the build refuses anything else. The demo set is the
texts and dictionaries in the image; the instruments are the registries
and gazetteers the tools read. The image's `/demo/demo-census.json` lists the
same sources with their document and passage counts.

| Source | Role | Class | License |
|---|---|---|---|
{% for src in mcp.demo_sources %}| [{{ src.name }}]({{ src.upstream_url }}) (`{{ src.slug }}`) | {% if src.role == "demo" %}demo set{% else %}instrument{% endif %} | {{ src.license_class }} | {{ src.license }} |
{% endfor %}
