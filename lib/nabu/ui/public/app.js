// Nabu Server — the reader's pages. Plain JavaScript, no build step, no
// library, nothing fetched from anywhere but this program on this computer.
// Every piece of library text is set as TEXT (createTextNode/textContent),
// never parsed as markup. The screens are routed by the part of the address
// after "#", so a passage or a search can be bookmarked.
"use strict";

(function () {
  const main = document.getElementById("main");
  const banner = document.getElementById("changed");
  const footer = document.getElementById("footer");
  let lastLibrary = null;
  let lastVersion = null;
  // The held-out licence classes, as the tool layer names them (/api/about).
  let withheld = new Set();
  // The lines the read screen shows before and after the asked passage,
  // and asks for again at each "Earlier lines" / "Later lines".
  const CONTEXT_LINES = 12;

  // -- small helpers ----------------------------------------------------------

  // el("p", {class: "x", lang: "grc"}, "text", childNode, ...)
  function el(tag, attrs, ...children) {
    const node = document.createElement(tag);
    for (const [key, value] of Object.entries(attrs || {})) {
      if (value === null || value === undefined || value === false) continue;
      if (key === "class") node.className = value;
      else if (key === "text") node.textContent = value;
      else if (key.startsWith("on")) node.addEventListener(key.slice(2), value);
      else node.setAttribute(key, value === true ? "" : String(value));
    }
    for (const child of children.flat()) {
      if (child === null || child === undefined || child === false) continue;
      node.appendChild(typeof child === "string" || typeof child === "number" ? document.createTextNode(String(child)) : child);
    }
    return node;
  }

  // A run of library text in its own language and direction: dir="auto"
  // lets Hebrew, Arabic and Syriac run right to left inside the page.
  function libText(tag, text, language, extraClass) {
    const node = el(tag, { class: "text" + (extraClass ? " " + extraClass : "") });
    node.dir = "auto";
    if (language) node.lang = language;
    node.textContent = text == null ? "" : String(text);
    return node;
  }

  function clear(node) {
    while (node.firstChild) node.removeChild(node.firstChild);
  }

  function present(value) {
    return value !== null && value !== undefined && value !== "" && !(Array.isArray(value) && value.length === 0);
  }

  // The first present field among several names — the tool layer may name a
  // field one way or another while it grows; absent means not shown.
  function pick(obj, ...names) {
    if (!obj) return null;
    for (const name of names) if (present(obj[name])) return obj[name];
    return null;
  }

  function year(y) {
    if (typeof y !== "number") return String(y);
    return y < 0 ? (-y) + " BCE" : y + " CE";
  }

  function dateLabel(timeline) {
    if (!timeline) return null;
    if (typeof timeline === "string") return timeline;
    const from = timeline.not_before, to = timeline.not_after;
    let span = null;
    if (typeof from === "number" && typeof to === "number") {
      span = from === to ? year(from) : (from < 0 && to < 0 ? (-from) + "–" + (-to) + " BCE" : year(from) + " – " + year(to));
    } else if (typeof from === "number") span = "after " + year(from);
    else if (typeof to === "number") span = "before " + year(to);
    if (!span) return null;
    const basis = timeline.date_class_label || timeline.date_class;
    return basis ? span + " (" + basis + ")" : span;
  }

  function route(screen, params) {
    const query = new URLSearchParams();
    for (const [key, value] of Object.entries(params || {})) if (present(value)) query.set(key, value);
    const tail = query.toString();
    return "#" + screen + (tail ? "?" + tail : "");
  }

  function readLink(urn, label) {
    return el("a", { href: route("read", { urn: urn }) }, label || urn);
  }

  async function api(name, args) {
    let response;
    try {
      response = await fetch("/api/" + name, {
        method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(args)
      });
    } catch (e) {
      return { ok: false, note: "The Nabu program on this computer does not answer. Is `nabu server` still running?" };
    }
    let body;
    try { body = await response.json(); } catch (e) { body = { ok: false, note: "unreadable answer (" + response.status + ")" }; }
    if (body.error) return { ok: false, note: body.error };
    stamp(body.library, body.version);
    rememberRequest(name, args, body);
    return body;
  }

  // -- version and library state ------------------------------------------------

  function stamp(library, version) {
    if (library) lastLibrary = library;
    if (version) lastVersion = version;
    const lines = [];
    if (lastLibrary && lastLibrary.changed) {
      lines.push("The library changed since this server started (state " + lastLibrary.started + " → " +
                 lastLibrary.state + "). Answers come from the new state; restart `nabu server` to be sure every part is current.");
    }
    if (lastVersion && lastVersion.stale) {
      lines.push("This server runs Nabu " + lastVersion.running + "; the program on disk is now " +
                 lastVersion.on_disk + ". Stop it and run `nabu server` again to use the new one.");
    }
    banner.hidden = lines.length === 0;
    banner.textContent = lines.join(" ");
    renderFooter();
  }

  function renderFooter(bind) {
    clear(footer);
    const parts = [];
    if (lastVersion) parts.push("Nabu " + lastVersion.running);
    if (lastLibrary && lastLibrary.state) {
      parts.push("library state " + lastLibrary.state + (lastLibrary.recorded ? " (" + lastLibrary.recorded + ")" : ""));
    }
    footer.appendChild(document.createTextNode(
      (bind && bind !== "127.0.0.1" && bind !== "::1" && bind !== "localhost"
        ? "Listening on " + bind + ". "
        : "Runs on this computer only. ") +
      "Restricted-licence texts are never shown here." + (parts.length ? " " + parts.join(" · ") + "." : "")));
  }

  async function about() {
    try {
      const response = await fetch("/api/about");
      const body = await response.json();
      stamp(body.library, body.version);
      if (Array.isArray(body.withheld_classes)) withheld = new Set(body.withheld_classes);
      renderFooter(body.bind);
    } catch (e) { /* the footer keeps its fixed line */ }
  }

  // -- shared pieces ------------------------------------------------------------

  function licenceChip(record) {
    return el("span", { class: "chip", title: "licence class" }, record.license_class || "licence class not stated");
  }

  function noteBlock(text) {
    return el("p", { class: "note" }, text);
  }

  function failure(body) {
    return el("p", { class: "note error" }, body.note || "No answer.");
  }

  // A snippet with its matches marked ⟪so⟫ (the tool record's one mark,
  // which no edition uses) → the text with <mark> runs; the text's own
  // editorial [brackets] stay text.
  function marked(snippet, language) {
    const node = libText("p", "", language);
    const parts = String(snippet).split(/⟪([^⟪⟫]*)⟫/);
    parts.forEach((part, i) => {
      if (i % 2 === 1) node.appendChild(el("mark", {}, part));
      else if (part) node.appendChild(document.createTextNode(part));
    });
    return node;
  }

  function setNav(screen) {
    document.querySelectorAll("nav a").forEach((a) => a.classList.toggle("on", a.dataset.screen === screen));
    main.classList.toggle("wide", screen === "read");
  }

  // -- the label strip ----------------------------------------------------------
  //
  // labelStrip(record) → one node: language or lect · date · kind · place ·
  // licence, the parts the record holds, in that order, on every text and
  // every dictionary entry. The record is what the tools return (a search
  // hit, a passage or document record, a translation side, another copy of
  // a work, a dictionary entry or overview row); a part with nothing held
  // is left out. The language label is filled with its branch's hue, else
  // its family's (familyHue; the fills are in app.css), dashed when the
  // lect is placed with less than full certainty, and carries code and
  // tier in its tooltip. Every label has its words: colour is never the
  // only carrier.

  // The colour key is the record's `branch` (the first-level branch below
  // the top family, which the tools give in a large family: Italic,
  // Hellenic, Germanic, Semitic…), else its `family` (the top anchor of
  // the line of descent) → a hue in app.css (--fam-0 … --fam-39). The
  // branches and families the library holds most are fixed here, each to
  // its own hue; a few registry nodes share their neighbour's (HUE_ALIAS);
  // any other key takes a hue from its code, the same on every page. An
  // isolate (its own family, no branch) or an unplaced language takes the
  // neutral fill.
  const FAMILY_HUES = 40;
  const FAMILY_HUE = {
    itc: 0, grk: 1, gem: 2, iir: 3, sem: 4, "ine-bsl": 5, cel: 6, "ine-ana": 7, xcl: 8, sqj: 9,
    egy: 10, ber: 11, cdc: 12, zhx: 13, tbq: 14, "sit-kir": 15, "urj-fin": 16, smi: 17, syd: 18, hu: 19,
    poz: 20, dra: 21, trk: 22, ccn: 23, myn: 24, aav: 25, nic: 26, jpx: 27, "qfa-xgs": 28, tuw: 29,
    tai: 30, ccs: 31, "qfa-kor": 32, azc: 33, omq: 34, qwe: 35, tup: 36, txb: 37, ine: 38, afa: 39
  };
  // Mycenaean sits beside Hellenic, Tocharian A beside B, Austronesian's
  // proto-language with its one branch.
  const HUE_ALIAS = { gmy: "grk", xto: "txb", map: "poz" };

  function familyHue(record) {
    let key = pick(record, "branch", "family");
    if (!present(key)) return null;
    if (Object.prototype.hasOwnProperty.call(HUE_ALIAS, key)) key = HUE_ALIAS[key];
    if (Object.prototype.hasOwnProperty.call(FAMILY_HUE, key)) return FAMILY_HUE[key];
    const own = String(record.lect || record.language || "").split(/[:/~@]/)[0];
    if (!present(record.branch) && key === own) return null;
    let hash = 0;
    for (const ch of String(key)) hash = (hash * 31 + ch.codePointAt(0)) % 9973;
    return hash % FAMILY_HUES;
  }

  // +narrow+ (optional): the screen's address with a filter changed — the
  // label then keeps only the results in this language or stage, and a
  // small arrow beside it opens the language's card (labelStrip).
  function languageLabel(record, narrow) {
    const name = pick(record, "lect_name", "language_name") || record.lect || record.language;
    if (!present(name)) return null;
    const tier = record.lect_certainty && record.lect_certainty.tier;
    const tip = [];
    if (present(record.language)) {
      tip.push("language: " + (record.language_name ? record.language_name + " (" + record.language + ")" : record.language));
    }
    if (present(record.lect)) {
      tip.push("lect: " + (record.lect_name ? record.lect_name + " (" + record.lect + ")" : record.lect) +
               (tier ? ", placed " + tier : ""));
    }
    if (present(record.family)) tip.push("family: " + record.family + (record.branch ? ", branch " + record.branch : ""));
    // The label opens the language's card (its code without a stage), or
    // on a result list keeps only the results of this language or stage.
    const card = present(record.language) ? route("language", { code: record.language }) : null;
    const keep = narrow && present(record.lect || record.language) ? narrow({ lang: record.lect || record.language }) : null;
    if (keep) tip.push("click: keep only " + name);
    const href = keep || card;
    const label = el(href ? "a" : "span", { class: "lab lang" + (tier && tier !== "certain" ? " uncertain" : ""),
                                            title: tip.join(" · "), href: href }, name);
    const hue = familyHue(record);
    if (hue !== null) label.style.setProperty("--lab-fill", "var(--fam-" + hue + ")");
    return label;
  }

  // A hit's date {span, basis}, or a record's timeline: "29–19 BCE, composition".
  function dateText(record) {
    if (record.date && present(record.date.span)) {
      const basis = record.date.basis_label || record.date.basis;
      return record.date.span + (basis ? ", " + basis : "");
    }
    const line = record.timeline;
    if (!line || typeof line !== "object") return null;
    const span = dateLabel({ not_before: line.not_before, not_after: line.not_after });
    const lineBasis = line.date_class_label || line.date_class;
    return span ? span + (lineBasis ? ", " + lineBasis : "") : null;
  }

  // The kind as a hit carries it (a string) or as a record does ([{value}]).
  function kindText(record) {
    const kind = record.kind;
    if (Array.isArray(kind)) {
      const values = kind.map((k) => (typeof k === "string" ? k : k && k.value)).filter(present);
      return values.length ? values.join(" · ") : null;
    }
    return present(kind) ? String(kind) : null;
  }

  function placeText(record) {
    return pick(record, "place") || (record.timeline && rolePlace(record.timeline));
  }

  // A timeline's place with its role beside it ("Jerusalem (destination)")
  // when the record names one: a role place is not where the text was
  // written or found.
  function rolePlace(line) {
    const name = pick(line, "place");
    if (!present(name)) return null;
    return present(line.place_role_label) ? name + " (" + line.place_role_label + ")" : name;
  }

  // labelStrip(record, narrow): +narrow+ (optional, on the Search and
  // Concordance results) turns the labels into filters — a click on the
  // language, the date, the kind or the place keeps only the results that
  // share it (narrow(changes) → the screen's address with those filters
  // set) — and puts a small arrow beside the language and the place that
  // opens its card. A role place (a letter's sender's place) is no
  // provenance, so it stays a plain label.
  function labelStrip(record, narrow) {
    const strip = el("span", { class: "labels" });
    if (!record) return strip;
    const neutral = (text, what, changes) => {
      if (!present(text)) return null;
      if (narrow && changes) return el("a", { class: "lab", title: what + " · click: keep only " + text, href: narrow(changes) }, text);
      return el("span", { class: "lab", title: what }, text);
    };
    const kind = kindText(record);
    const place = placeText(record);
    const provenance = present(place) && !ROLE_PLACE.test(place) ? place : null;
    const language = languageLabel(record, narrow);
    strip.append(...[language,
                     narrow && language && present(record.language)
                       ? cardArrow(route("language", { code: record.language }), "The card of " + language.textContent) : null,
                     neutral(dateText(record), "date", dateFilter(record)),
                     neutral(kind, "kind", present(kind) ? { kind: kind.split(" · ")[0] } : null),
                     neutral(place, "place", provenance ? { place: provenance } : null),
                     narrow && provenance ? cardArrow(route("place", { q: provenance }), "The card of " + provenance) : null,
                     present(record.license_class) ? licenceChip(record) : null,
                     qualityChip(record)].filter(Boolean));
    return strip;
  }

  // What each text-quality label means (Nabu::TextQuality::LABELS).
  const QUALITY_WORDS = {
    "transcribed": "transcribed by hand from the print or manuscript",
    "corrected-ocr": "OCR or handwriting recognition, corrected",
    "machine-read": "read from the scans by a language model, uncorrected",
    "raw-ocr": "OCR or handwriting recognition, uncorrected",
    "machine-translated": "machine translation"
  };

  // The source's text quality, on a record whose text is not edited (the
  // tools leave the label off edited text, so ordinary strips do not grow).
  function qualityChip(record) {
    const quality = record.text_quality;
    if (!present(quality) || quality === "edited") return null;
    return el("span", { class: "chip", title: "text quality: " + (QUALITY_WORDS[quality] || quality) }, quality);
  }

  // The words PlaceRoles (lib/nabu/place_roles.rb) puts beside a role place.
  const ROLE_PLACE = / \((the sender's place|destination|where received)\)$/;

  function cardArrow(href, label) {
    return el("a", { class: "lab-card", href: href, title: label, "aria-label": label }, "↗");
  }

  // The century of a signed historical year (no year 0): 79 → 1, -29 → -1.
  function centuryOf(y) {
    return y > 0 ? Math.floor((y - 1) / 100) + 1 : -(Math.floor((-y - 1) / 100) + 1);
  }

  // The date filter a record's date label stands for: its century when the
  // dates fall in one, else its span as from/to (the two never together).
  function dateFilter(record) {
    const line = record.date && typeof record.date.not_before === "number" ? record.date : record.timeline;
    if (!line || typeof line !== "object") return null;
    const from = line.not_before, to = line.not_after;
    if (typeof from !== "number" || typeof to !== "number") return null;
    if (centuryOf(from) === centuryOf(to)) return { century: String(centuryOf(from)), from: "", to: "" };
    return { from: String(from), to: String(to), century: "" };
  }

  // -- Search ---------------------------------------------------------------------

  // -- the filters Search and Concordance share ------------------------------------

  // The part of the library a search reads (the tools' `tier`): the core
  // by default, the printed books of 1500–1800 alone, or both.
  const TIERS = [["", "Core library"], ["print", "Printed books 1500–1800"], ["all", "Everything held"]];

  function choice(params, name, label, options, title) {
    return el("label", { title: title || null }, label,
      el("select", { name: name },
        options.map(([value, text]) => el("option", { value: value, selected: (params.get(name) || "") === value }, text))));
  }

  function tierChoice(params) {
    return choice(params, "tier", "Part", TIERS,
      "Core: everything outside the printed books of 1500–1800 (the default). Printed books: those books alone. " +
      "Everything held: both. A source chosen by name reads its own part.");
  }

  // The text a search keeps by how it came to be (the tools' `quality`):
  // every source by default, or the better texts only.
  const QUALITIES = [["", "Any text"], ["edited", "Edited only"],
                     ["edited,transcribed", "Edited or hand-transcribed"],
                     ["edited,transcribed,corrected-ocr,machine-read", "No uncorrected OCR"]];

  function qualityChoice(params) {
    return choice(params, "quality", "Text", QUALITIES,
      "How the text came to be: an editor's text, a hand transcription, corrected OCR, a model's reading " +
      "of the scans, uncorrected OCR. A result whose text is not edited carries its label.");
  }

  // The tool's filters from the address: the reader's own boxes only.
  function filterArgs(params, args) {
    for (const key of ["lang", "source", "place", "kind", "tier", "quality"]) if (params.get(key)) args[key] = params.get(key);
    for (const key of ["from", "to", "century"]) {
      const value = params.get(key);
      if (value && /^-?\d+$/.test(value)) args[key] = parseInt(value, 10);
    }
    return args;
  }

  // The address of +screen+ with +changes+ over the present parameters.
  function changedRoute(screen, params, changes) {
    const values = {};
    for (const [key, value] of params.entries()) values[key] = value;
    return route(screen, Object.assign(values, changes));
  }

  // The values of a form's boxes and choices, by name.
  function formValues(box, values) {
    box.querySelectorAll("input, select").forEach((input) => { values[input.name] = input.value.trim(); });
    return values;
  }

  // -- Search ---------------------------------------------------------------------

  // What the Search screen shows: a page of hits, the count alone, or the
  // count century by century (the command line's search --count and
  // vocab --by-century).
  const SEARCH_SHOWS = [["", "the passages"], ["count", "how many"], ["century", "how many, by century"]];

  // What the box holds: words, a lemma, or a word pattern in brackets (the
  // command line's search --tokens, over the annotated texts).
  const SEARCH_MODES = [["", "the words"], ["lemma", "every form of a lemma"], ["tokens", "a word pattern"]];

  function searchForm(params) {
    const q = el("input", { class: "q text", name: "q", value: params.get("q") || "", "aria-label": "Search words",
                            placeholder: "words, \"a phrase\", a prefix*, or a lemma" });
    q.dir = "auto";
    const field = (name, label, placeholder) =>
      el("label", {}, label, el("input", { name: name, value: params.get(name) || "", placeholder: placeholder || "" }));
    const current = params.get("mode") || "";
    const mode = el("select", { name: "mode", "aria-label": "Match" },
      SEARCH_MODES.map(([value, label]) => el("option", { value: value, selected: current === value }, label)));
    const show = el("select", { name: "show", "aria-label": "Show" },
      SEARCH_SHOWS.map(([value, label]) => el("option", { value: value, selected: (params.get("show") || "") === value }, label)));
    const form = el("form", { class: "ask" }, q, mode, show, el("button", { type: "submit" }, "Search"));
    const filters = el("div", { class: "filters" },
      stageField(field("lang", "Language", "grc, lat, or lat:med"), "search"), field("source", "Source", "slug"),
      field("from", "From", "year, -300"), field("to", "To", "year"), field("century", "Century", "5, -2"),
      field("place", "Place", "tm:2810, a name"), field("kind", "Kind", "letter, funerary"), tierChoice(params),
      qualityChoice(params));
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      location.hash = route("search", formValues(filters, { q: q.value.trim(), mode: mode.value, show: show.value }));
    });
    return [form, filters];
  }

  async function searchScreen(params) {
    setNav("search");
    clear(main);
    main.append(...searchForm(params));
    const command = main.appendChild(commandSlot());
    const q = params.get("q");
    if (!q) {
      if (params.get("place")) {
        main.appendChild(noteBlock("Type the words to look for: the search keeps the texts found or written at " +
          params.get("place") + "."));
      }
      main.appendChild(noteBlock("Matching ignores accents and other marks (μηνιν finds μῆνιν); " +
        "the lines are shown as stored. Put a phrase in double quotes; end a word with * for a prefix. " +
        "Every form of a lemma finds the inflected forms in the annotated texts (pietas finds pietatem). " +
        "A word pattern asks the annotated texts word by word, one bracket per word, with a language or a source: " +
        "[pos=\"ADP\"] [case=\"dat\" & number=\"pl\"] is a preposition followed by a dative plural. " +
        "Show how many to count every match instead of reading a page; by century to see when the words were written. " +
        "A click on a result's language, date, kind or place keeps only the results that share it."));
      return;
    }
    const lemma = params.get("mode") === "lemma";
    const show = params.get("show") || "";
    const holder = el("div", {}, el("p", { class: "count" }, show ? "Counting…" : "Searching…"));
    main.appendChild(holder);
    if (params.get("mode") === "tokens") return tokenSearch(params, q, show, holder, command);
    if (show === "century") return searchByCentury(params, q, lemma, holder, command);

    // The page size rides a count too: it is the command line's own, so the
    // command shown under the count carries no page size.
    const args = filterArgs(params, lemma ? { lemma: q } : { query: q });
    if (show === "count") args.count = true;
    args.limit = 20;
    const body = await api("search", args);
    clear(holder);
    showCommand(command, body.data);
    if (!body.data) { holder.appendChild(failure(body)); return; }
    if (show === "count" && typeof body.data.count === "number") {
      holder.append(el("p", { class: "big-count" }, cardNumber(body.data.count) +
                       (body.data.count === 1 ? " matching passage" : " matching passages")),
                    // The note opens with the same number: said once, above it.
                    el("p", { class: "count" }, String(body.data.note || "").replace(/^\d+ matching passages? — /, "")),
                    el("p", {}, el("a", { href: changedRoute("search", params, { show: "" }) }, "Read the passages →")));
      return;
    }
    const matches = body.data.matches || [];
    holder.appendChild(el("p", { class: "count" }, matches.length + " shown" + (body.data.note ? " — " + body.data.note : "")));
    if (Array.isArray(body.data.form_of) && body.data.form_of.length) holder.appendChild(formOfLine(body.data.form_of, params));
    const narrow = (changes) => changedRoute("search", params, changes);
    for (const hit of matches) holder.appendChild(searchHit(hit, narrow));
    for (const key of ["ranking_note", "order_note", "hint"]) {
      if (present(body.data[key])) holder.appendChild(noteBlock(body.data[key]));
    }
  }

  // A word pattern (the command line's search --tokens): the language and
  // the source scope it — the other filters are not read by the token
  // query, so the page says so instead of sending them. Each match is a
  // hit with the matched words marked, then their lemma, part of speech
  // and morphology.
  async function tokenSearch(params, q, show, holder, command) {
    clear(holder);
    if (!params.get("lang") && !params.get("source")) {
      holder.appendChild(noteBlock("A word pattern reads one language's or one source's annotated texts: " +
        "give a language (got, grc, lat) or a source below."));
      return;
    }
    if (show === "century") {
      holder.appendChild(noteBlock("A word pattern is counted with how many; by century counts words and lemmas."));
      return;
    }
    const ignored = ["from", "to", "century", "place", "kind", "tier"].filter((key) => params.get(key));
    const args = { tokens: q };
    for (const key of ["lang", "source"]) if (params.get(key)) args[key] = params.get(key);
    if (show === "count") args.count = true;
    else args.limit = 20;
    holder.appendChild(el("p", { class: "count" }, show ? "Counting…" : "Searching…"));
    const body = await api("search", args);
    clear(holder);
    showCommand(command, body.data);
    if (!body.data) { holder.appendChild(failure(body)); return; }
    if (ignored.length) {
      holder.appendChild(noteBlock("A word pattern reads the language and the source only; not applied: " +
                                   ignored.join(", ") + "."));
    }
    if (show === "count" && typeof body.data.count === "number") {
      holder.append(el("p", { class: "big-count" }, cardNumber(body.data.count) +
                       (body.data.count === 1 ? " match" : " matches")),
                    el("p", { class: "count" }, String(body.data.note || "")),
                    el("p", {}, el("a", { href: changedRoute("search", params, { show: "" }) }, "Read the matches →")));
      return;
    }
    const matches = body.data.matches || [];
    holder.appendChild(el("p", { class: "count" }, matches.length + " shown" + (body.data.note ? " — " + body.data.note : "")));
    const narrow = (changes) => changedRoute("search", params, changes);
    for (const hit of matches) {
      const card = holder.appendChild(searchHit(hit, narrow));
      const words = Array.isArray(hit.words) ? hit.words : [];
      const ref = present(hit.ref) ? hit.ref + " — " : "";
      if (words.length) card.appendChild(el("p", { class: "note" }, ref + words.map(tokenWordLine).join("; ")));
    }
  }

  // One matched word's analysis: form: lemma POS morphology.
  function tokenWordLine(word) {
    const parts = [word.lemma, word.pos || word.tag, word.morph].filter(present);
    return word.form + ": " + parts.join(" ");
  }

  // A form that is no lemma: the lemmas it is a form of, each a search.
  function formOfLine(forms, params) {
    const parts = [];
    forms.forEach((form, i) => {
      const lemma = typeof form === "string" ? form : pick(form, "lemma");
      if (!present(lemma)) return;
      if (parts.length) parts.push(" · ");
      const count = form && typeof form === "object" ? pick(form, "passages_spelled") : null;
      parts.push(el("a", { href: changedRoute("search", params, { q: lemma, mode: "lemma" }) }, lemma),
                 present(count) ? " " + cardNumber(count) : "");
    });
    return el("p", { class: "note" }, "A form of: ", ...parts);
  }

  // The count century by century (the concordance tool's by_century: the
  // command line's vocab --by-century) — a text query only; a lemma's
  // centuries are on the Lemma screen.
  async function searchByCentury(params, q, lemma, holder, command) {
    if (lemma) {
      clear(holder);
      holder.appendChild(el("p", { class: "note" }, "A lemma is counted century by century on the Lemma screen: ",
        el("a", { href: route("lemma", { w: q, lang: (params.get("lang") || "").split(/[:/]/)[0] }) }, q + " →")));
      return;
    }
    const args = filterArgs(params, { query: q, by_century: true, limit: 1 });
    // The century count reads every text; it takes no quality choice.
    const everyText = present(args.quality);
    delete args.quality;
    const body = await api("concord", args);
    clear(holder);
    if (everyText) holder.appendChild(noteBlock("The count by century reads every text, whatever its quality."));
    showCommand(command, body.data);
    if (!body.data) { holder.appendChild(failure(body)); return; }
    const block = body.data.by_century;
    if (!block || !Array.isArray(block.centuries) || (!block.centuries.length && !block.not_placed)) {
      holder.appendChild(noteBlock("No dated document holds these words" + (block && block.note ? " (" + block.note + ")" : "") + "."));
      return;
    }
    holder.appendChild(el("p", { class: "count" }, cardNumber(block.total_documents) + " dated documents hold the words; " +
      (block.dated || "")));
    holder.appendChild(centuryCounts(block, params));
    if (block.not_placed) holder.appendChild(noteBlock("Not placed in a century: " + block.not_placed.why + "."));
    for (const text of [block.per_million, block.note]) if (present(text)) holder.appendChild(noteBlock(text));
    if (present(block.reference_works_left_out)) {
      holder.appendChild(noteBlock(cardNumber(block.reference_works_left_out) +
        " grammars, dictionaries or word lists about the language, written in another, left out."));
    }
  }

  // The by-century table: each century's documents (a bar beside the
  // number, scaled to the largest), and the matching words and their rate
  // per million words where the tool gives them.
  // The documents counted in no century close the table as a row of
  // their own (the command line's "not placed in a century").
  function centuryCounts(block, params, caption) {
    const rows = block.centuries.concat(block.not_placed
      ? [Object.assign({}, block.not_placed, { century: block.not_placed.row })] : []);
    const rated = rows.some((row) => present(row.per_million));
    const most = Math.max(1, ...rows.map((row) => (rated ? row.per_million || 0 : row.documents || 0)));
    const head = ["Century", "Documents"].concat(rated ? ["Words", "Per million words"] : []);
    const table = el("table", { class: "syn card-table by-century" },
      el("caption", {}, caption || "Documents holding the words, by century"),
      el("thead", {}, el("tr", {}, head.map((text) => el("th", { scope: "col" }, text)), el("th", { scope: "col" }, ""))));
    const body = el("tbody");
    for (const row of rows) {
      const value = rated ? row.per_million || 0 : row.documents || 0;
      const bar = el("span", { class: "bar", "aria-hidden": "true" });
      bar.style.setProperty("--bar", Math.round((value / most) * 100) + "%");
      const label = present(row.century) ? String(row.century) : "undated";
      const cells = [el("td", {}, cardNumber(row.documents))].concat(rated
        ? [el("td", {}, present(row.words) ? cardNumber(row.words) : ""),
           el("td", {}, present(row.per_million) ? String(row.per_million) : "")] : []);
      body.appendChild(el("tr", {}, el("th", { scope: "row" }, label), cells, el("td", { class: "bar-cell" }, bar)));
    }
    table.appendChild(body);
    return table;
  }

  function searchHit(hit, narrow) {
    const work = pick(hit, "title", "document");
    // The label strip carries the hit's language or lect, its date, kind,
    // place and licence class.
    const also = Array.isArray(hit.also_held_in) && hit.also_held_in.length
      ? el("span", {}, "also held in " + hit.also_held_in.length + " more") : null;
    const elsewhere = Array.isArray(hit.elsewhere) && hit.elsewhere.length
      ? el("p", { class: "note" }, "Also in the passage, outside this window: " + hit.elsewhere.join(", ")) : null;
    return el("article", { class: "card" },
      el("div", { class: "strip" }, labelStrip(hit, narrow)),
      marked(hit.snippet || hit.text || "", hit.language),
      elsewhere,
      el("div", { class: "meta" },
        // Some sources title the document "Author — Work" already.
        el("span", { class: "work" }, (hit.author && !String(work || "").startsWith(hit.author)
          ? [hit.author, work] : [work]).filter(present).join(", ")),
        el("span", {}, hit.source || ""),
        also,
        readLink(hit.urn, "Read in context →")),
      el("div", { class: "urn" }, hit.urn));
  }

  // -- Read -----------------------------------------------------------------------

  async function readScreen(params) {
    setNav("read");
    clear(main);
    const urn = params.get("urn");
    const form = el("form", { class: "ask" },
      el("input", { class: "q", name: "urn", value: urn || "", "aria-label": "Address (urn)",
                    placeholder: "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1" }),
      el("button", { type: "submit" }, "Open"));
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      location.hash = route("read", { urn: form.elements.urn.value.trim() });
    });
    main.appendChild(form);
    const command = main.appendChild(commandSlot());
    if (!urn) {
      main.appendChild(noteBlock("Open a passage from a search hit or a dictionary citation, or paste its address here."));
      return;
    }
    const holder = el("div", {}, el("p", { class: "count" }, "Opening…"));
    main.appendChild(holder);
    // A passage answers with the lines around it (the tool's `window`);
    // any other address answers as it always did and says so in a note.
    const body = await api("show", { urn: urn, context: CONTEXT_LINES });
    clear(holder);
    showCommand(command, body.data);
    if (!body.data) { holder.appendChild(failure(body)); return; }
    const data = body.data;
    if (data.type === "passage") holder.appendChild(passageView(data));
    else if (Array.isArray(data.passages)) holder.appendChild(documentView(data));
    else if (data.dictionary) holder.appendChild(entryCard(data));
    else holder.appendChild(noteBlock("This address answers a shape these pages do not draw yet; it is shown as data below."),
                            el("pre", { class: "urn" }, JSON.stringify(data, null, 2)));
  }

  function verticalSwitch(target) {
    const states = [["", "Horizontal"], ["vertical", "Vertical, right to left"], ["vertical-lr", "Vertical, left to right"]];
    let i = 0;
    const button = el("button", { class: "small plain", type: "button", title: "Turn the text for vertical scripts" },
                      "Writing: " + states[0][1]);
    button.addEventListener("click", () => {
      target.classList.remove("vertical", "vertical-lr");
      i = (i + 1) % states.length;
      if (states[i][0]) target.classList.add(states[i][0]);
      button.textContent = "Writing: " + states[i][1];
    });
    return button;
  }

  // A line's citation suffix under its document ("1.5"), or its whole urn.
  function suffixOf(documentUrn, urn) {
    return urn.startsWith(documentUrn + ":") ? urn.slice(documentUrn.length + 1) : urn;
  }

  // The asked passage inside the lines around it (the show tool's
  // `window`: anchor, passages, more_before, more_after), the passage
  // marked; "Earlier lines" and "Later lines" ask the tool again around
  // the first or last line shown and add what is new.
  function windowView(data) {
    const box = el("div", { class: "passage" });
    const shown = new Set();
    const lineRow = (line, anchor) => el("div", { class: "line" + (line.urn === anchor ? " on" : ""),
                                                  "aria-current": line.urn === anchor ? "true" : null },
      el("a", { class: "n", href: route("read", { urn: line.urn }) }, suffixOf(data.document_urn, line.urn)),
      libText("span", line.text, line.language || data.language),
      line.withdrawn ? el("span", { class: "count" }, " (withdrawn)") : null);
    const win = data.window;
    const lines = win && Array.isArray(win.passages) ? win.passages : [data];
    const anchor = win ? win.anchor : data.urn;
    for (const line of lines) { shown.add(line.urn); box.appendChild(lineRow(line, anchor)); }
    let first = lines[0].urn, last = lines[lines.length - 1].urn;
    let before = win ? win.more_before : 0, after = win ? win.more_after : 0;

    const earlier = el("button", { class: "small plain", type: "button" }, "");
    const later = el("button", { class: "small plain", type: "button" }, "");
    const label = () => {
      earlier.textContent = "Earlier lines (" + before + " more)";
      later.textContent = "Later lines (" + after + " more)";
      earlier.hidden = before === 0;
      later.hidden = after === 0;
    };
    const page = async (button, from, atStart) => {
      button.disabled = true;
      const body = await api("show", { urn: from, context: CONTEXT_LINES });
      button.disabled = false;
      const more = body.data && body.data.window;
      if (!more) { box.after(failure(body)); return; }
      const fresh = more.passages.filter((line) => !shown.has(line.urn));
      fresh.forEach((line) => shown.add(line.urn));
      if (atStart) {
        const anchorRow = box.firstChild;
        fresh.forEach((line) => box.insertBefore(lineRow(line, anchor), anchorRow));
        if (fresh.length) first = fresh[0].urn;
        before = more.more_before;
      } else {
        fresh.forEach((line) => box.appendChild(lineRow(line, anchor)));
        if (fresh.length) last = fresh[fresh.length - 1].urn;
        after = more.more_after;
      }
      label();
    };
    earlier.addEventListener("click", () => page(earlier, first, true));
    later.addEventListener("click", () => page(later, last, false));
    label();
    const focus = box.querySelector(".line.on");
    if (focus) setTimeout(() => focus.scrollIntoView({ block: "center" }), 0);
    return { box: box, earlier: earlier, later: later };
  }

  function passageView(data) {
    const author = pick(data, "author");
    const title = pick(data, "document_title") || data.document_urn;
    const suffix = data.urn.startsWith(data.document_urn + ":") ? data.urn.slice(data.document_urn.length + 1) : "";
    const view = windowView(data);
    const text = view.box;
    const extra = el("div", {});
    // The record says what the button will show (translation_offer: the
    // counterpart's language by name and its role) and which other
    // counterparts there are; no offer, no button.
    const offer = data.translation_offer;
    const besideButton = (choice, lang) => {
      const button = el("button", { class: "small plain", type: "button" }, choice.label);
      button.addEventListener("click", async () => {
        clear(extra);
        extra.appendChild(el("p", { class: "count" }, "Opening " + choice.language_name + "…"));
        const args = { urn: data.urn, parallel: true };
        if (lang) args.parallel_lang = choice.language;
        const body = await api("show", args);
        clear(extra);
        if (body.data) showCommand(commandSlotNow, body.data);
        extra.appendChild(body.data ? parallelView(body.data) : failure(body));
      });
      return button;
    };
    const translate = offer ? besideButton(offer, false) : null;
    const alsoBeside = offer && Array.isArray(offer.others)
      ? offer.others.flatMap((other) => [" ", besideButton(other, true)]) : [];
    const section = el("section", {},
      el("h1", {}, [author, title].filter(present).join(", ") + (suffix ? " " + suffix : "")),
      el("p", { class: "sub" }, (data.source || "") + " ", labelStrip(data),
         present(data.translator) ? " translated by " + data.translator : null),
      el("p", {}, view.earlier),
      text,
      el("p", {}, view.later),
      data.withdrawn ? noteBlock("This passage is withdrawn upstream; it is kept and shown flagged.") : null,
      el("p", {}, translate, ...alsoBeside, translate ? " " : null, verticalSwitch(text), " ",
         el("a", { href: route("read", { urn: data.document_urn }) }, "The whole document")),
      extra);
    return el("div", { class: "reading" }, section,
              el("div", { class: "read-side" }, sidePanel(data), connectionsPanel(data)));
  }

  // The show tool's record (author, license, upstream {url, pins}, works):
  // each key present only when the fact is held; absent means not shown.
  function upstreamLines(upstream) {
    if (!upstream || typeof upstream !== "object") return [];
    const lines = [];
    if (upstream.url) lines.push(el("a", { href: upstream.url, rel: "noreferrer" }, upstream.url));
    const pin = Array.isArray(upstream.pins) ? upstream.pins[0] : null;
    if (pin) {
      const parts = [];
      if (pin.retrieved) parts.push("retrieved " + pin.retrieved);
      if (pin.sha) parts.push("version " + String(pin.sha).slice(0, 12));
      if (parts.length) lines.push(parts.join(", "));
    }
    if (upstream.pins_total) lines.push("(" + upstream.pins_total + " upstream pins; the first is shown)");
    return lines;
  }

  // The citation the show tool returns — the text `nabu cite` prints — with
  // a copy button; nothing when the tool gives none.
  function citeBlock(citation) {
    if (!present(citation)) return [];
    const copy = el("button", { class: "small", type: "button" }, "Copy citation");
    copy.addEventListener("click", async () => {
      try { await navigator.clipboard.writeText(citation); copy.textContent = "Copied"; } catch (e) { copy.textContent = "Select the text to copy"; }
    });
    return [el("div", { class: "cite" }, citation), copy];
  }

  function sidePanel(data) {
    const panel = el("aside", { class: "panel" });
    const add = (heading, ...content) => {
      const parts = content.filter(present);
      if (parts.length) panel.append(el("h2", {}, heading), ...parts);
    };
    add("What it is", el("p", {}, [data.author, data.document_title].filter(present).join(", ") || data.document_urn));
    const when = dateLabel(data.timeline);
    add("When", when ? el("p", {}, when + (data.timeline.date_raw ? " · " + data.timeline.date_raw : "")) : null);
    // The language and its stage by name (the record's language_name and
    // lect_name), the bare code only where no name is held.
    const langName = data.language_name || "language code " + data.language;
    const lectName = data.lect && data.lect !== data.language ? (data.lect_name || "stage " + data.lect) : null;
    const certainty = data.lect_certainty && data.lect_certainty.tier ? " (" + data.lect_certainty.tier + ")" : "";
    add("Language", el("p", {}, present(data.language) ? el("a", { href: route("language", { code: data.language }) }, langName) : langName,
                       lectName && lectName !== langName ? " — " + lectName + certainty : ""));
    add("Where it was found", ...placeLines(data));
    const upstream = upstreamLines(data.upstream);
    add("Where it came from", el("p", {}, present(data.source) ? el("a", { href: route("source", { slug: data.source }) }, data.source) : "",
      upstream.flatMap((line) => [el("br"), line])));
    // The document's own page upstream, only where the library holds it.
    if (present(data.document_url)) {
      add("This document upstream", el("p", { class: "urn" },
        el("a", { href: data.document_url, rel: "noreferrer" }, data.document_url)));
    }
    if (data.credit) add("Credit", el("p", {}, data.credit));
    // The licence is never hidden: the source's own wording when the tool
    // gives it (it can run to a paragraph, so it wraps), the class always.
    add("Licence", el("p", { class: "licence-text" }, data.license ? data.license + " " : "", licenceChip(data)));
    add("Cite", ...citeBlock(data.citation));
    if (Array.isArray(data.works)) {
      for (const work of data.works) add(otherCopiesHeading(work), otherCopies(work));
      if (data.works_note) add("More works", el("p", { class: "count" }, data.works_note));
    }
    if (Array.isArray(data.notes) && data.notes.length) {
      add("Your notes", el("ul", { class: "copies" }, data.notes.map((n) => el("li", {}, typeof n === "string" ? n : (n.body || n.text || JSON.stringify(n))))));
    }
    add("Address", el("p", { class: "urn" }, data.urn));
    return panel;
  }

  function otherCopiesHeading(work) {
    return "Other copies of this work" + (work.title ? " — " + work.title : "");
  }

  // One work's other holdings. A holding of a held-out licence class is
  // listed as text: the read screen would only answer that it is withheld.
  function otherCopies(work) {
    const others = Array.isArray(work.others) ? work.others : [];
    if (!others.length) return el("p", { class: "count" }, "No other copy held.");
    const list = el("ul", { class: "copies" }, others.map((other) => {
      const label = [other.title, other.source, other.role,
                     present(other.translator) ? "by " + other.translator : null].filter(present).join(" · ");
      if (withheld.has(other.license_class)) {
        return el("li", {}, label + " (" + other.license_class + ", not shown here) ", labelStrip(other));
      }
      return el("li", {}, readLink(other.urn, label || other.urn), " ", labelStrip(other));
    }));
    const wrap = el("div", {}, list);
    if (work.note) wrap.appendChild(el("p", { class: "count" }, work.note));
    else if (work.others_total > others.length) {
      wrap.appendChild(el("p", { class: "count" }, others.length + " of " + work.others_total + " shown"));
    }
    return wrap;
  }

  function documentView(data) {
    const box = el("div", { class: "passage" });
    for (const line of data.passages || []) {
      box.appendChild(el("div", { class: "line" },
        el("a", { class: "n", href: route("read", { urn: line.urn }) }, suffixOf(data.urn, line.urn)),
        libText("span", line.text, line.language)));
    }
    const address = present(data.document_url)
      ? el("p", { class: "urn" }, "This document upstream: ",
           el("a", { href: data.document_url, rel: "noreferrer" }, data.document_url))
      : null;
    const cite = citeBlock(data.citation);
    return el("div", {}, el("h1", {}, [data.author, data.title || data.urn].filter(present).join(", ")),
      el("p", { class: "sub" }, (data.source || "") + " ", labelStrip(data)),
      data.license ? el("p", { class: "licence licence-text" }, "Licence: " + data.license) : null,
      address, box, data.note ? noteBlock(data.note) : null, verticalSwitch(box),
      cite.length ? el("div", {}, el("h2", {}, "Cite"), ...cite) : null);
  }

  function parallelView(data) {
    const rows = el("div", {});
    rows.appendChild(el("p", { class: "sub" },
      (data.left.title || data.left.urn) + " ", labelStrip(data.left),
      " beside " + (data.right.title || data.right.urn) + " ", labelStrip(data.right)));
    // Paired only as whole works: said in words before the text, so the
    // window beside the passage is never taken for its counterpart.
    if (data.alignment_note) rows.appendChild(noteBlock(data.alignment_note));
    const translators = translatorsLine(data);
    if (translators) rows.appendChild(translators);
    for (const row of data.rows || []) {
      rows.appendChild(el("div", { class: "parallel" + (row.approximate ? " approximate" : "") },
        row.left ? libText("div", row.left.text, row.left.language) : el("div", { class: "note" }, "—"),
        row.right ? libText("div", row.right.text, row.right.language) : el("div", { class: "note" }, "nothing paired with this line")));
      if (row.label) {
        rows.appendChild(el("p", { class: "count" }, "Beside it: " + row.label));
      } else if (row.covers_first) {
        rows.appendChild(el("p", { class: "count" }, "One translation block covering " + row.covers_first + "–" + row.covers_last));
      }
    }
    if (data.note) rows.appendChild(noteBlock(data.note));
    return rows;
  }

  // -- Read: the other translators -------------------------------------------------

  // Beside a translation: whose it is, and the other translators' editions
  // of the same work in that language (the show tool's right.translator and
  // other_counterparts entries naming a translator), each a link to its
  // line at the same citation where held, else to the whole translation.
  function translatorsLine(data) {
    const others = (data.other_counterparts || []).filter((other) => present(other.translator) && present(other.urn));
    const own = data.right && data.right.translator;
    if (!present(own) && !others.length) return null;
    const line = el("p", { class: "count translators" });
    if (present(own)) line.appendChild(document.createTextNode("This translation is " + own + "'s."));
    if (others.length) {
      line.appendChild(document.createTextNode((present(own) ? " " : "") + "Also translated by "));
      others.forEach((other, i) => {
        if (i) line.appendChild(document.createTextNode(i === others.length - 1 ? " and " : ", "));
        line.appendChild(readLink(other.passage || other.urn, other.translator));
      });
      line.appendChild(document.createTextNode("."));
    }
    return line;
  }

  // -- Read: parallels and links beside the passage ---------------------------------
  //
  // A second panel beside the passage: the passages that share its wording
  // (the parallels tool, found when asked), the links recorded for it (the
  // links tool: cross-references, mined reuse and the other kinds, each
  // kind counted) and the dictionary entries whose citations point at it.
  // Every item opens the other passage in Read and carries the label strip.
  // An empty group says why it is empty: nothing shares the wording, the
  // passage is too short to compare, or no link-mining run has read this
  // source, so the empty list proves nothing.

  // The kinds of link, in the order the panel lists them, as a reader names
  // them; a kind not named here is listed after them under its own name.
  const LINK_KINDS = [
    ["reference", "Cross-references"], ["parallel", "Parallels found by a mining run"], ["reuse", "Text reuse"],
    ["formula", "Shared formulas"], ["cognate", "Cognate lines"], ["translation", "Translations"],
    ["equivalent", "Equivalent passages"], ["parallel-witness", "Parallel witnesses"],
    ["chant-identity", "The same chant"], ["same-artifact", "The same object"], ["etymology", "Etymologies"],
    ["person-name-candidate", "Possible personal names"], ["place-candidate", "Possible place names"]
  ];

  // A passage up to forty words is compared at once; a longer one when the
  // reader asks. Measured on the full library with the bounded lookup:
  // Matthew 4.4 (20 words) under half a second, a 21-word sentence of
  // Caesar about 2 s, a 38-word one 1–3.5 s; a page-long passage has its
  // rarest four-word runs looked up first and answers within ten seconds,
  // saying when it compared only part. The other screens answer meanwhile.
  const CONN_AUTO_WORDS = 40;
  const CONN_AUTO_CHARS = 320;

  function connectionsPanel(data) {
    const body = el("div", {}, el("p", { class: "count" }, "Looking for parallels and links…"));
    const panel = el("aside", { class: "panel conn", "aria-label": "Parallels and links" },
                     el("h2", {}, "Parallels and links"), body);
    const text = String(data.text || "").trim();
    const words = text ? text.split(/\s+/).length : 0;
    const long = words > CONN_AUTO_WORDS || Array.from(text).length > CONN_AUTO_CHARS;
    const parallels = long ? Promise.resolve(null) : api("parallels", { urn: data.urn, limit: 10 });
    Promise.all([parallels, api("links", { urn: data.urn, limit: 8 })]).then(([found, links]) => {
      clear(body);
      body.appendChild(connectionsBody(found, links, long ? words : 0));
      const ask = body.querySelector("button.conn-ask");
      if (!ask) return;
      ask.addEventListener("click", async () => {
        ask.disabled = true;
        ask.textContent = "Looking through the library…";
        const answer = await api("parallels", { urn: data.urn, limit: 10 });
        clear(body);
        body.appendChild(connectionsBody(answer, links, 0));
      });
    });
    return panel;
  }

  // The panel's content from the two answers (the page's envelopes); with
  // +longWords+ (a long passage not yet compared) a button that compares it.
  function connectionsBody(parallels, links, longWords) {
    const box = el("div", {});
    if (longWords) {
      box.append(el("h3", {}, "Sharing its wording"),
        noteBlock("This passage is long (" + longWords + " words). Looking for the passages that share four " +
                  "words in a row with it takes up to ten seconds; its rarest wording is compared first."),
        el("p", {}, el("button", { class: "small plain conn-ask", type: "button" }, "Look for passages sharing its wording")));
    } else {
      box.append(...parallelGroups(parallels));
    }
    box.append(...linkGroups(links));
    box.append(...citationGroup(links));
    return box;
  }

  function connGroup(title, count, items, more) {
    return [el("h3", {}, title + " (" + count + ")"), el("ul", { class: "conn-list" }, items),
            more ? el("p", { class: "count" }, more) : null].filter(Boolean);
  }

  function connItem(record, label, ...extra) {
    const held = present(record.document) || present(record.language_name) || present(record.headword);
    const name = held ? readLink(record.urn, label || record.urn)
                      : el("span", {}, (label || record.urn) + " (not held in the library)");
    return el("li", {}, name, " ", labelStrip(record), ...extra);
  }

  function parallelGroups(answer) {
    const data = answer && answer.data;
    if (!data) return [el("h3", {}, "Sharing its wording"), noteBlock("The parallels could not be looked up for this passage.")];
    if (!data.gram_count) {
      return [el("h3", {}, "Sharing its wording"),
              noteBlock("This passage is too short to compare: four words in a row are needed.")];
    }
    const hits = data.hits || [];
    const out = [];
    if (!hits.length) {
      out.push(el("h3", {}, "Sharing its wording (0)"),
               noteBlock("No other passage held shares four words in a row with this one."));
    } else {
      out.push(...connGroup("Sharing its wording", hits.length, hits.map((hit) => connItem(hit, hit.document,
        hit.composed_earlier ? el("span", { class: "count" }, " written earlier") : null,
        hit.contemporary ? el("span", { class: "count" }, " of the same date") : null,
        Array.isArray(hit.also_held_in) && hit.also_held_in.length
          ? el("span", { class: "count" }, (hit.composed_earlier ? " · " : " ") + "also held in " +
                                           hit.also_held_in.length + " more") : null,
        Array.isArray(hit.evidence) && hit.evidence.length ? libText("div", hit.evidence[0], hit.language, "conn-ev") : null,
        parallelsAlsoLine(hit))),
        hits.length >= 10 ? "The ten closest are shown." : null));
    }
    const partial = parallelsPartialNote(data);
    if (partial) out.push(partial);
    const echoes = data.lemma_echoes || [];
    if (echoes.length) {
      out.push(...connGroup("Sharing its rare words", echoes.length, echoes.map((echo) => connItem(echo, echo.urn,
        Array.isArray(echo.shared_lemmas) ? libText("div", echo.shared_lemmas.join(", "), echo.language, "conn-ev") : null))));
    }
    return out;
  }

  // The hit's text's other passages sharing the wording (the tool's
  // `also`), three as links into Read by their place, the rest counted.
  const CONN_ALSO_SHOWN = 3;
  function parallelsAlsoLine(hit) {
    const also = Array.isArray(hit.also) ? hit.also : [];
    if (!also.length) return null;
    const line = el("div", { class: "count" }, "Also in this text: ");
    also.slice(0, CONN_ALSO_SHOWN).forEach((locus, i) => {
      if (i) line.appendChild(document.createTextNode(", "));
      const place = String(locus.urn).split(":").pop();
      const link = readLink(locus.urn, place);
      if (locus.words) link.title = locus.words;
      line.appendChild(link);
    });
    const rest = (hit.also_total || also.length) - Math.min(also.length, CONN_ALSO_SHOWN);
    if (rest > 0) line.appendChild(document.createTextNode(" and " + rest + " more"));
    return line;
  }

  // A long passage compared on part of its wording, said under the list.
  function parallelsPartialNote(data) {
    const c = data.compared;
    if (!data.partial || !c) return null;
    const parts = [];
    if (c.runs < c.runs_total) {
      parts.push((c.rarest_first ? "on its " + c.runs + " rarest" : "on its first " + c.runs) +
                 " runs of four words out of " + c.runs_total);
    }
    if (c.rare_words < c.rare_words_total) parts.push("on " + c.rare_words + " of its " + c.rare_words_total + " rare words");
    if (!parts.length) return noteBlock("This long passage was compared only in part: the time allowed ran out.");
    return noteBlock("This long passage was compared " + parts.join(", and ") + ".");
  }

  function linkKindName(kind) {
    const known = LINK_KINDS.find(([key]) => key === kind);
    return known ? known[1] : kind;
  }

  function linkGroups(answer) {
    const data = answer && answer.data;
    if (!data) {
      return [el("h3", {}, "Links"), noteBlock(answer && answer.ok && /journal/.test(answer.note || "")
        ? "No links have been mined on this library, so none can be shown."
        : "No links are recorded for this passage.")];
    }
    const kinds = data.kinds || {};
    const counts = data.counts || {};
    const order = LINK_KINDS.map(([key]) => key);
    const present_ = Object.keys(kinds).filter((kind) => (kinds[kind] || []).length)
      .sort((a, b) => (order.indexOf(a) + 1 || 99) - (order.indexOf(b) + 1 || 99) || a.localeCompare(b));
    const coverage = data.coverage;
    const out = [];
    if (!present_.length) {
      out.push(el("h3", {}, "Links (0)"), noteBlock(coverage && !coverage.covered
        ? "No link-mining run has read the texts of " + coverage.source + ", so an empty list here does not mean " +
          "this passage has no links."
        : "No links are recorded for this passage."));
      return out;
    }
    for (const kind of present_) {
      const edges = kinds[kind];
      const total = counts[kind] || edges.length;
      out.push(...connGroup(linkKindName(kind), total, edges.map((edge) => connItem(edge, edge.document,
        present(edge.detail) && typeof edge.detail === "string" ? el("div", { class: "count" }, edge.detail) : null)),
        total > edges.length ? edges.length + " of " + total + " shown." : null));
    }
    if (coverage && !coverage.covered) {
      out.push(noteBlock("No link-mining run has read the texts of " + coverage.source +
        " itself; the links above were found from the passages they come from."));
    }
    return out;
  }

  function citationGroup(answer) {
    const cited = answer && answer.data && answer.data.cited_by_dictionaries;
    if (!cited) return [];
    const entries = cited.entries || [];
    if (!entries.length) return [el("h3", {}, "Cited in dictionaries (0)"), noteBlock("No dictionary held cites this passage.")];
    return connGroup("Cited in dictionaries", cited.total, entries.map((entry) =>
      connItem(entry, entry.headword + " — " + entry.dictionary_title,
               present(entry.label) ? el("div", { class: "count" }, "cited as " + entry.label) : null)),
      cited.total > entries.length ? entries.length + " of " + cited.total + " shown." : null);
  }

  // -- Define ---------------------------------------------------------------------

  async function defineScreen(params) {
    setNav("define");
    clear(main);
    const word = el("input", { class: "q text", name: "w", value: params.get("w") || "", "aria-label": "Word",
                               placeholder: "λόγος, virtus, …" });
    word.dir = "auto";
    const lang = el("input", { name: "lang", value: params.get("lang") || "", placeholder: "language (optional)",
                               "aria-label": "Language" });
    const form = el("form", { class: "ask" }, word, lang, el("button", { type: "submit" }, "Look up"));
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      location.hash = route("define", { w: word.value.trim(), lang: lang.value.trim() });
    });
    main.appendChild(form);
    const command = main.appendChild(commandSlot());
    const w = params.get("w");
    if (!w) { main.appendChild(noteBlock("Marks are optional: μηνις finds μῆνις.")); return; }
    const holder = el("div", {}, el("p", { class: "count" }, "Looking up…"));
    main.appendChild(holder);
    // No limit: the grouped overview takes every match (a limit would
    // bound it), each language opening to its entries.
    const args = { lemma: w };
    if (params.get("lang")) args.lang = params.get("lang");
    const body = await api("define", args);
    clear(holder);
    showCommand(command, body.data);
    if (!body.data) { holder.appendChild(failure(body)); return; }
    const entries = body.data.entries || [];
    holder.appendChild(libText("h1", w, entries[0] && entries[0].language));
    const wordLinks = () => el("p", {}, el("a", { href: route("descent", { w: w, lang: params.get("lang") }) }, "Descent"),
                               " · ", el("a", { href: route("lemma", { w: w, lang: params.get("lang") }) }, "Lemma"));
    // The grouped overview (the tool's `groups`): your word, then each
    // similar word, by language and sense; each language opens to its
    // full entries. The word's Descent and Lemma links head it too.
    if (Array.isArray(body.data.groups) && body.data.groups.length) {
      holder.appendChild(wordLinks());
      holder.appendChild(defineGroups(body.data, w));
      return;
    }
    // The tool's overview names every dictionary that has the word, beyond
    // the entries shown; without it the shown entries stand in.
    const overview = Array.isArray(body.data.overview) ? body.data.overview : entries.map((e) => (
      { dictionary: e.dictionary, gloss: e.gloss, entries: 1, language: e.language, language_name: e.language_name,
        lect: e.lect, lect_name: e.lect_name, family: e.family }));
    const total = overview.reduce((sum, row) => sum + (row.entries || 1), 0);
    holder.appendChild(el("p", { class: "count" },
      total + " entries in " + overview.length + " dictionar" + (overview.length === 1 ? "y" : "ies") +
      ", " + entries.length + " shown" + (body.data.note ? " — " + body.data.note : "")));
    holder.appendChild(wordLinks());
    const table = el("table", { class: "overview" });
    for (const row of overview) table.appendChild(overviewRow(row));
    if (overview.length) holder.appendChild(table);
    for (const entry of entries) holder.appendChild(entryCard(entry));
  }

  // The body with every citation the library resolved made a link into Read.
  function linkedBody(entry) {
    const node = libText("p", "", entry.language, "body");
    const body = entry.body || "";
    const resolved = (entry.citations || []).filter((c) => c.resolved_urn && c.label);
    let at = 0;
    while (at < body.length) {
      let best = null;
      for (const citation of resolved) {
        const i = body.indexOf(citation.label, at);
        if (i >= 0 && (!best || i < best.i || (i === best.i && citation.label.length > best.c.label.length))) best = { i: i, c: citation };
      }
      if (!best) { node.appendChild(document.createTextNode(body.slice(at))); break; }
      if (best.i > at) node.appendChild(document.createTextNode(body.slice(at, best.i)));
      node.appendChild(readLink(best.c.resolved_urn, best.c.label));
      at = best.i + best.c.label.length;
    }
    return node;
  }

  function entryCard(entry) {
    const resolved = (entry.citations || []).filter((c) => c.resolved_urn);
    const card = el("article", { class: "card" },
      libText("h2", entry.headword, entry.language),
      el("div", { class: "dict" }, (entry.dictionary_title || entry.dictionary) + " ", labelStrip(entry)),
      entry.gloss ? el("p", {}, el("b", {}, entry.gloss)) : null,
      linkedBody(entry),
      entry.note ? noteBlock(entry.note) : null);
    if (entry.attestations) card.appendChild(entryAttestations(entry));
    else if (Array.isArray(entry.senses) && entry.senses.length) card.appendChild(entrySenses(entry));
    if (resolved.length) {
      card.appendChild(el("details", {}, el("summary", {}, resolved.length + " citations found in the library"),
        el("ul", { class: "copies" }, resolved.map((c) => el("li", {}, readLink(c.resolved_urn, c.label), " ",
                                                             el("span", { class: "urn" }, c.resolved_urn))))));
    }
    if (entry.license) card.appendChild(el("p", { class: "licence" }, "Licence: " + entry.license));
    card.appendChild(el("p", { class: "urn" }, entry.urn));
    return card;
  }

  // The attestations of one sense (the tool's `senses`): each numbered
  // sense of the entry that holds a passage in the library, in the
  // dictionary's order and indented by depth — its numeral, its opening
  // words, and its own held passages as links into Read.
  function entrySenses(entry) {
    const list = el("div", { class: "sense-tree" });
    for (const sense of entry.senses) {
      const row = el("div", { class: "sense-row" },
        el("p", {}, el("b", {}, (sense.label || "–") + ". "), sense.gloss || ""));
      row.style.setProperty("--depth", String(Math.max(0, (sense.path || "").split(".").length - 1)));
      const cites = sense.citations || [];
      if (cites.length || sense.citations_more) {
        const items = cites.map((c) => el("li", {}, readLink(c.resolved_urn, c.label), " ",
                                         el("span", { class: "urn" }, c.resolved_urn)));
        if (sense.citations_more) items.push(el("li", { class: "sub" }, "and " + sense.citations_more + " more"));
        row.appendChild(el("ul", { class: "copies" }, items));
      }
      list.appendChild(row);
    }
    if (entry.senses_more) list.appendChild(el("p", { class: "sub" }, "and " + entry.senses_more + " more senses"));
    return el("details", { open: true }, el("summary", {}, "Passages in the library, sense by sense"), list);
  }

  // The attestations of each sense (the record's `attestations`): every
  // sense the dictionary numbers, indented by depth, with the count of its
  // citations and of those found in the library, the earliest dated one,
  // and the first passages oldest first, each a link into Read with its
  // date and snippet; then the entry's coverage. A dictionary that
  // attaches no citation to a sense gives one list, said so.
  function entryAttestations(entry) {
    const att = entry.attestations;
    const list = el("div", { class: "sense-tree attest" });
    for (const sense of att.senses || []) {
      const head = sense.path ? el("b", {}, (sense.label || "–") + ". ") : null;
      const words = sense.path ? (sense.gloss || "") : (att.sensed ? "Before the first sense" : "The entry's citations");
      const line = el("p", {}, head, words);
      if (sense.cited) line.appendChild(el("span", { class: "attest-count" }, " — " + attestCounts(sense)));
      const row = el("div", { class: "sense-row" }, line);
      row.style.setProperty("--depth", String(Math.max(0, (sense.path || "").split(".").length - 1)));
      const items = (sense.passages || []).map((p) => el("li", {}, readLink(p.urn, p.label),
        p.date ? el("span", { class: "attest-date" }, " " + attestDate(p)) : null,
        p.snippet ? marked(p.snippet, entry.language) : null));
      if (sense.passages_more) items.push(el("li", { class: "sub" }, "and " + sense.passages_more + " more"));
      if (items.length) row.appendChild(el("ul", { class: "copies" }, items));
      list.appendChild(row);
    }
    if (att.senses_more) list.appendChild(el("p", { class: "sub" }, "and " + att.senses_more + " more senses"));
    return el("details", { open: true }, el("summary", {}, "Passages in the library, sense by sense"),
      att.note ? noteBlock("This dictionary does not attach its citations to senses: they are listed under the entry.") : null,
      list, el("p", { class: "sub attest-coverage" }, attestCoverage(att.coverage || {})));
  }

  function attestCounts(sense) {
    const n = sense.cited + (sense.cited === 1 ? " citation, " : " citations, ") +
              (sense.resolved ? sense.resolved : "none") + " in the library";
    return sense.earliest ? n + "; earliest " + sense.earliest.label + " (" + attestDate(sense.earliest) + ")" : n;
  }

  function attestDate(p) {
    return p.date_basis ? p.date + ", " + p.date_basis : p.date;
  }

  function attestCoverage(c) {
    const missed = Object.entries(c.unresolved || {}).map((pair) => pair[0] + " " + pair[1]);
    const n = c.citations || 0;
    return n + (n === 1 ? " citation" : " citations") + ", " + (c.resolved || 0) + " found in the library" +
      (missed.length ? "; not found: " + missed.join(", ") : "") + ".";
  }

  // One row of the overview of dictionaries holding the word: the
  // dictionary, the language or lect of its headwords, the gloss.
  function overviewRow(row) {
    const cell = el("td", { class: "labels-cell" }, labelStrip(row));
    return el("tr", {}, el("td", {}, row.dictionary), cell,
      libText("td", (row.gloss_from === "entry" ? "from the entry: " : "") + (row.gloss || "") + (row.entries > 1 ? " (" + row.entries + " entries)" : ""), null));
  }

  // The senses a language lists before "Show more" (the command line's
  // overview shows as many: Query::DefineGroups::SENSES_SHOWN).
  const SENSES_SHOWN = 4;

  // The grouped overview: the count in words, then each word — yours
  // first, then the similar ones with the rule that reached them — and
  // inside each its languages.
  function defineGroups(data, w) {
    const wrap = el("div", { class: "dgroups" },
      el("p", { class: "count" }, (data.summary || "") +
         (data.groups_more ? " " + data.groups_more + " more matching entries are not grouped here." : "")),
      noteBlock("Each language lists its senses, the dictionaries that give each, and the word each row matched. " +
                "Open “Read the entries” under a language for its full entries; “Only this language” narrows the lookup."));
    for (const word of data.groups) {
      const lead = (word.languages || [])[0];
      const section = el("section", { class: "dword" },
        el("h2", {}, word.match === "exact" ? "Your word: " : "Similar word: ",
           libText("span", word.word, lead && lead.language)),
        word.rule ? el("p", { class: "sub" }, "Reached because " + word.rule + ".") : null);
      for (const language of word.languages || []) section.appendChild(defineLanguage(language, w));
      wrap.appendChild(section);
    }
    return wrap;
  }

  // One language of a word: its label (the strip's colours), its counts,
  // its senses, and the entries behind a fold, fetched when opened.
  function defineLanguage(language, w) {
    const block = el("div", { class: "dlang" + (language.look_alike ? " alike" : "") });
    const hue = familyHue(language);
    if (hue !== null) block.style.setProperty("--lab-fill", "var(--fam-" + hue + ")");
    const n = language.entries || 0;
    const dictionaries = (language.dictionaries || []).length;
    block.appendChild(el("div", { class: "dlang-head" }, labelStrip(language),
      el("span", { class: "count" }, n + (n === 1 ? " entry" : " entries") +
         (dictionaries > 1 ? " in " + dictionaries + " dictionaries" : "")),
      language.look_alike ? el("span", { class: "chip" }, "same letters in another language") : null,
      language.kin ? el("span", { class: "chip" }, language.kin) : null,
      el("a", { href: route("define", { w: w, lang: language.language }) }, "Only this language")));
    const senses = language.senses || [];
    const list = el("ol", { class: "senses" });
    senses.forEach((sense, i) => {
      const row = senseRow(sense, language);
      if (i >= SENSES_SHOWN) row.hidden = true;
      list.appendChild(row);
    });
    block.appendChild(list);
    const hidden = senses.length - SENSES_SHOWN;
    if (hidden > 0) {
      const more = el("button", { class: "small plain", type: "button" },
                      "Show " + hidden + " more sense" + (hidden === 1 ? "" : "s"));
      more.addEventListener("click", () => {
        list.querySelectorAll("li[hidden]").forEach((li) => { li.hidden = false; });
        more.remove();
      });
      block.appendChild(more);
    }
    if (language.senses_more) {
      block.appendChild(noteBlock(language.senses_more + " further senses are in the entries below."));
    }
    const fold = el("details", { class: "dentries" },
      el("summary", {}, "Read the " + (n === 1 ? "entry" : n + " entries")));
    fold.addEventListener("toggle", async () => {
      if (!fold.open || fold.dataset.loaded) return;
      fold.dataset.loaded = "1";
      for (const urn of language.urns || []) {
        const answer = await api("show", { urn: urn });
        fold.appendChild(answer.data && answer.data.dictionary ? entryCard(answer.data) : failure(answer));
      }
    });
    block.appendChild(fold);
    return block;
  }

  // One sense: its words (or, for an entry with no short gloss, the
  // entry's opening words, said so), the headword each matched in its
  // own script with the shelf's Latin spelling, and the dictionaries.
  function senseRow(sense, language) {
    const heads = [];
    (sense.headwords || []).forEach((h, i) => {
      if (i) heads.push(", ");
      heads.push(libText("b", h.headword, language.language));
      if (present(h.romanized)) heads.push(" (" + h.romanized + ")");
      if (present(h.matched)) heads.push(el("span", { class: "matched" }, " [" + h.matched + "]"));
    });
    return el("li", {},
      sense.from_body ? el("span", { class: "from-body", title: "This entry has no short gloss; its opening words stand here." },
                           "from the entry: ") : null,
      libText("span", sense.gloss, null),
      el("span", { class: "heads" }, " — ", ...heads),
      el("span", { class: "cited", title: (sense.dictionaries || []).join(", ") }, " · " + (sense.cited_by || "")));
  }

  // -- Signs ----------------------------------------------------------------------

  async function signScreen(params) {
    setNav("sign");
    clear(main);
    const q = el("input", { class: "q text", name: "q", value: params.get("q") || "", "aria-label": "Sign",
                            placeholder: "𓋹, S34, 𒀭, AN, MZL10, 水, qi, 𐤀, U+10900, 氵青, water, …" });
    const chosen = params.get("as") || "any";
    const as = el("select", { name: "as", "aria-label": "Read it as" },
      SIGN_QUALIFIERS.map(([value, label]) => el("option", { value: value, selected: chosen === value }, label)));
    const form = el("form", { class: "ask" }, q, as, el("button", { type: "submit" }, "Show the sign"));
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      location.hash = route("sign", { q: q.value.trim(), as: as.value === "any" ? "" : as.value });
    });
    main.appendChild(form);
    const command = main.appendChild(commandSlot());
    main.appendChild(noteBlock("Every sign is printed with its code point and its catalogue codes beside the glyph: " +
      "where this computer lacks a font for it, a box shows next to the answer, never instead of it. Fonts that help: " +
      "Noto Sans Egyptian Hieroglyphs and Noto Sans Cuneiform (macOS ships both; Linux packages; free downloads), " +
      "Segoe UI Historic (ships with Windows 10 and 11). No font covers the hieroglyphs added in Unicode 16 yet. " +
      "Other historic scripts each have a free Noto Sans font of their own (Noto Sans Phoenician, Noto Sans Runic, " +
      "Noto Sans Linear B, …)."));
    const query = params.get("q");
    if (!query) return;
    const holder = el("div", {}, el("p", { class: "count" }, "Looking up…"));
    main.appendChild(holder);
    const args = { query: query };
    if (params.get("as")) args.as = params.get("as");
    for (const key of ["offset", "tone"]) if (params.get(key)) args[key] = Number(params.get(key));
    const body = await api("char", args);
    clear(holder);
    showCommand(command, body.data);
    // A corpus state the tool says in words (no sign list held, no Han
    // dictionaries) is a plain note; red is kept for a request that failed.
    if (!body.data) { holder.appendChild(body.ok ? noteBlock(body.note || "No answer.") : failure(body)); return; }
    holder.appendChild(Array.isArray(body.data.groups) ? signGroups(query, body.data, params) : signAnswer(query, body.data, params));
  }

  function codepointOf(glyph) {
    return Array.from(glyph || "").map((ch) => "U+" + ch.codePointAt(0).toString(16).toUpperCase().padStart(4, "0")).join(" ");
  }

  function codes(rows) {
    const dl = el("dl", { class: "codes" });
    for (const [label, value] of rows) {
      if (!present(value)) continue;
      dl.append(el("dt", {}, label), el("dd", {}, Array.isArray(value) ? value.join(", ") : String(value)));
    }
    return dl;
  }

  function signCard(data) {
    const card = data.card;
    const wrap = el("div", {});
    if (!card) {
      if (Array.isArray(data.candidates) && data.candidates.length) {
        wrap.appendChild(el("p", {}, "More than one sign answers this; choose one:"));
        wrap.appendChild(el("ul", { class: "copies" }, data.candidates.map((c) => {
          const name = typeof c === "string" ? c : (c.name || c.code || JSON.stringify(c));
          return el("li", {}, el("a", { href: route("sign", { q: name }) }, (c.glyph ? c.glyph + " " : "") + name));
        })));
      } else {
        // A miss: the tool's plain note, the sign names nearest a mistyped
        // one, and what the screen takes.
        wrap.appendChild(noteBlock(data.note || "No sign card for this."));
        if (Array.isArray(data.nearest) && data.nearest.length) {
          wrap.appendChild(el("p", {}, "Nearest sign names:"));
          wrap.appendChild(el("ul", { class: "copies" }, data.nearest.map((c) => el("li", {},
            el("a", { href: route("sign", { q: c.name }) }, (c.glyph ? c.glyph + " " : "") + c.name)))));
        }
        if (data.hint) wrap.appendChild(noteBlock(data.hint));
        if (data.takes) wrap.appendChild(noteBlock(data.takes));
      }
      return wrap;
    }
    const glyph = card.glyph || "";
    // The code point is printed from the card, or computed from the glyph
    // itself, so it is there even when the card lacks it.
    const codepoint = card.codepoint || (Array.isArray(card.codepoints) ? card.codepoints.join(" ") : null) || codepointOf(glyph);
    const mdc = card.jsesh_sign && Array.isArray(card.jsesh_sign.values)
      ? card.jsesh_sign.values.map((v) => v.value) : null;
    const lists = card.lists ? Object.entries(card.lists).map(([k, v]) => k + " " + [].concat(v).join("/")) : null;
    const values = Array.isArray(card.values) ? card.values.map((v) => (typeof v === "string" ? v : v.value)) : null;
    const meaning = Array.isArray(card.glosses) ? card.glosses.filter((g) => g.meaning).map((g) => g.reading + ": " + g.meaning) : null;
    const senses = Array.isArray(card.senses) ? card.senses.map((s) => (s.pos ? s.pos + ": " : "") + s.gloss) : null;
    wrap.appendChild(el("article", { class: "card" },
      el("div", { class: "sign" },
        libText("div", glyph, null, "glyph"),
        codes([
          ["code point", codepoint],
          ["name", card.name || card.uname],
          ["Gardiner / Unikemet", card.unik],
          ["JSesh", card.jsesh || (card.jsesh_sign && card.jsesh_sign.code)],
          ["MdC", mdc],
          ["Hieroglyphica", card.hg],
          ["IFAO", card.ifao],
          ["catalogue", card.cat],
          ["sign lists", lists],
          ["description", card.desc],
          ["function", card.func],
          ["phonetic value", card.fval],
          ["values", values],
          ["meanings", meaning],
          ["senses", senses]
        ]))));
    const attribution = Array.isArray(data.attribution) ? data.attribution : [];
    wrap.appendChild(el("p", { class: "dict" }, "Spine: " + (data.source || "") + " · ", licenceChip(data)));
    if (data.license) wrap.appendChild(el("p", { class: "licence" }, "Licence: " + data.license));
    if (attribution.length) {
      wrap.appendChild(el("details", { open: true }, el("summary", {}, "Sources of this card"),
        el("ul", { class: "copies" }, attribution.map((a) => el("li", {},
          (a.role ? a.role + ": " : "") + a.source + " — " + (a.license || a.license_class || "licence not stated"),
          a.upstream_url ? el("span", {}, " · ", el("a", { href: a.upstream_url, rel: "noreferrer" }, a.upstream_url)) : null)))));
    }
    return wrap;
  }

  // The Han character card: the keys `nabu char 水 --json` prints, which the
  // sign tool serves under kind "han". A section the library cannot back
  // for this character is left out, never printed empty.
  function hanCard(data) {
    const card = data.card || {};
    const glyph = card.glyph || data.glyph || "";
    const first = (rows) => (Array.isArray(rows) ? rows.map((r) => (r.lines && r.lines[0]) || r.gloss).filter(Boolean) : null);
    const ja = card.readings_ja || {};
    const radical = card.radical ? [card.radical.number, card.radical.glyph, card.radical.name].filter(present).join(" ") : null;
    const pedagogy = card.pedagogy ? [card.pedagogy.grade && "Jōyō grade " + card.pedagogy.grade,
      card.pedagogy.jlpt && "JLPT " + card.pedagogy.jlpt, card.pedagogy.freq && "newspaper frequency " + card.pedagogy.freq]
      .filter(Boolean).join(" · ") : null;
    const sinoxenic = Array.isArray(card.readings_sinoxenic) ? card.readings_sinoxenic : [];
    const corpus = card.corpus ? Object.entries(card.corpus).sort((a, b) => b[1] - a[1])
      .map(([language, count]) => language + " " + Number(count).toLocaleString("en")) : null;
    const wrap = el("div", {});
    wrap.appendChild(el("article", { class: "card" },
      el("div", { class: "sign" },
        libText("div", glyph, null, "glyph"),
        codes([
          ["code point", card.codepoint || codepointOf(glyph)],
          ["radical", radical],
          ["strokes", card.total_strokes],
          ["definition (Unihan)", card.definition],
          ...sinoxenic.map(([label, value]) => [label, value]),
          ["on (Japanese)", ja.on],
          ["kun (Japanese)", ja.kun],
          ["meanings", ja.meanings],
          ["variants", Array.isArray(card.variants) ? card.variants.map((v) => v.relation + ": " + v.glyph) : null],
          ["decomposition", Array.isArray(card.ids) ? card.ids.map((i) => i.sequence) : null],
          ["Old Chinese", first(card.old_chinese)],
          ["Middle Chinese", first(card.middle_chinese)],
          ["Shuowen", first(card.shuowen)],
          ["pedagogy", pedagogy],
          ["dictionaries that hold it", card.held_shelves],
          ["in the library, by language", corpus]
        ]))));
    appendHanKeys(wrap, data.key, card.unihan_keys);
    wrap.appendChild(el("p", {}, el("a", { href: route("define", { w: glyph }) }, "Every dictionary entry for " + glyph)));
    if (data.source) wrap.appendChild(el("p", { class: "dict" }, "Spine: " + data.source + " · ", licenceChip(data)));
    if (data.license) wrap.appendChild(el("p", { class: "licence" }, "Licence: " + data.license));
    const attribution = Array.isArray(data.attribution) ? data.attribution : [];
    if (attribution.length) {
      wrap.appendChild(el("details", {}, el("summary", {}, "Sources of this card"),
        el("ul", { class: "copies" }, attribution.map((a) => el("li", {},
          a.source + " — " + (a.license || a.license_class || "licence not stated"))))));
    }
    return wrap;
  }

  // What the sign box's input may be read as: the sign tool's qualifiers
  // (the command line's --as words), in the order the control offers them.
  const SIGN_QUALIFIERS = [["any", "Any"], ["cuneiform-value", "Cuneiform value"],
    ["sign-name", "Sign name or list number"], ["hieroglyph", "Hieroglyph (Gardiner code)"],
    ["han", "Han character"], ["han-reading", "Han reading (pinyin, on/kun)"], ["identity", "Identity (code point)"],
    ["unicode-name", "Unicode code point or name"], ["component", "Component (signs containing it)"],
    ["sense", "Sense (signs meaning it)"], ["cantonese", "Cantonese reading"], ["korean", "Korean reading"],
    ["vietnamese", "Vietnamese reading"], ["middle-chinese", "Middle Chinese reading"],
    ["old-chinese", "Old Chinese reading"], ["han-index", "Han dictionary number or code"],
    ["karlgren", "Karlgren (Grammata Serica) number"], ["morohashi", "Morohashi number"],
    ["kangxi", "Kangxi zidian page.position"], ["guangyun", "Guangyun page.position"],
    ["hanyu-da-zidian", "Hanyu Da Zidian number"], ["phonetic-series", "Phonetic series number"],
    ["cangjie", "Cangjie code"], ["four-corner", "Four-corner code"]];

  // One lens's answer, drawn by its kind.
  function signAnswer(query, data, params) {
    if (data.kind === "han") return hanCard(data);
    if (data.kind === "han-reading") return readingList(query, data, params);
    if (data.kind === "identity") return identityCard(data);
    if (data.kind === "unicode") return unicodeCard(data);
    if (data.kind === "sign-search") return signSearchList(query, data, params);
    if (data.kind === "han-index") return hanIndexList(data);
    if (data.kind === "sign-list") return signListCard(data);
    return signCard(data);
  }

  // Several lenses answered: a counted line naming them, then each as a
  // section that opens, with the link that narrows the box to it.
  function signGroups(query, data, params) {
    const wrap = el("div", {});
    wrap.appendChild(el("p", { class: "count" }, "“" + query + "” answers in " + data.groups.length + " ways: " +
      data.groups.map((g) => g.label + " (" + g.count + ")").join(" · ")));
    data.groups.forEach((group, i) => {
      const narrow = el("a", { href: route("sign", { q: query, as: group.as }) }, "show only this");
      wrap.appendChild(el("details", { class: "sign-group", open: i === 0 },
        el("summary", {}, group.label + ": " + group.summary + " "), el("p", { class: "count" }, narrow),
        signAnswer(query, group.answer, params)));
    });
    return wrap;
  }

  // Every Han character a reading names, a page at a time; the tones held
  // are links that keep one tone.
  function readingList(query, data, params) {
    const base = query.replace(/[1-5]$/, "");
    const offset = data.offset || 0;
    const matches = Array.isArray(data.matches) ? data.matches : [];
    const wrap = el("div", {});
    wrap.appendChild(el("p", { class: "count" }, data.total + " Han character" + (data.total === 1 ? "" : "s") +
      " read " + query + (data.tone ? " in tone " + data.tone : "") +
      (data.total > matches.length ? ", " + (offset + 1) + "–" + (offset + matches.length) + " shown" : "") +
      (data.order === "attestation" ? "; the characters the library's texts carry most come first" : "")));
    const tones = Object.entries(data.tones || {});
    if (tones.length > 1 || data.tone) {
      const links = [el("a", { href: route("sign", { q: base, as: "han-reading" }) }, "every tone")];
      for (const [tone, count] of tones) {
        links.push(" · ", el("a", { href: route("sign", { q: base, as: "han-reading", tone: tone }) },
          base + tone + " (" + count + ")"));
      }
      wrap.appendChild(el("p", { class: "reading-tones" }, "Tone: ", ...links, " (5 = neutral)"));
    }
    wrap.appendChild(el("ul", { class: "reading-list" }, matches.map((m) => el("li", {},
      el("a", { href: route("sign", { q: m.glyph, as: "han" }) }, libText("span", m.glyph, "zh", "glyph-small")),
      " " + m.reading + (m.kind === "pinyin" ? "" : " (" + (m.kind === "on" ? "Japanese on" : "Japanese kun") + ")")))));
    const pager = el("p", { class: "count" });
    const page = (to) => route("sign", { q: query, as: "han-reading", tone: params.get("tone"), offset: to || "" });
    if (offset > 0) pager.appendChild(el("a", { href: page(Math.max(0, offset - (data.limit || matches.length))) }, "Previous"));
    if (offset + matches.length < data.total) {
      if (offset > 0) pager.appendChild(document.createTextNode(" · "));
      pager.appendChild(el("a", { href: page(offset + matches.length) }, "Next"));
    }
    if (pager.firstChild) wrap.appendChild(pager);
    if (data.searched) wrap.appendChild(noteBlock("Readings searched: " + data.searched + ". Also held: " + data.shown_only + "."));
    if (data.source) wrap.appendChild(el("p", { class: "dict" }, "Spine: " + data.source + " · ", licenceChip(data)));
    return wrap;
  }

  // The glyph itself: its code point and, where the Unicode data is held,
  // its name, script and block.
  function identityCard(data) {
    const card = data.universal || data.reduced || {};
    return el("article", { class: "card" }, el("div", { class: "sign" },
      libText("div", card.glyph || data.glyph || "", null, "glyph"),
      codes([["code point", card.codepoint], ["name", card.name], ["script", card.script],
             ["block", card.block], ["category", card.category]])));
  }

  // The generic card every other encoded character gets, from the Unicode
  // Character Database: the keys `nabu char --json` prints under "unicode".
  // A name that several signs share comes back as a list to choose from.
  function unicodeCard(data) {
    const wrap = el("div", {});
    const u = data.unicode;
    const signLink = (row, tail) => el("li", {}, el("a", { href: route("sign", { q: row.glyph || row.codepoint }) },
      [row.glyph, row.codepoint, row.name].filter(present).join(" ")), tail ? " — " + tail : "");
    if (!u) {
      const matches = Array.isArray(data.matches) ? data.matches : [];
      wrap.appendChild(el("p", {}, data.total + " Unicode characters carry this in their name; choose one:"));
      wrap.appendChild(el("ul", { class: "copies" }, matches.map((row) => signLink(row, row.script))));
      if (data.total > matches.length) wrap.appendChild(noteBlock("… " + (data.total - matches.length) + " more: give more of the name."));
      return wrap;
    }
    const id = u.identity || {};
    const decomposition = id.decomposition && Array.isArray(id.decomposition.parts)
      ? id.decomposition.parts.map((p) => [p.glyph, p.codepoint, p.name].filter(present).join(" ")).join(" + ")
        + (id.decomposition.kind ? " (" + id.decomposition.kind + ")" : "") : null;
    const aliases = Array.isArray(id.aliases) ? id.aliases.map((a) => a.name + " (" + a.type + ")") : null;
    wrap.appendChild(el("article", { class: "card" },
      el("div", { class: "sign" },
        libText("div", id.glyph || data.input || "", null, "glyph"),
        codes([
          ["code point", id.codepoint],
          ["name", id.name],
          ["category", id.category],
          ["script", id.script ? id.script + (id.script_code ? " (" + id.script_code + ")" : "") : null],
          ["also used in", u.script_extensions],
          ["block", id.block],
          ["in Unicode since", id.age],
          ["formal aliases", aliases],
          ["numeric value", id.numeric],
          ["decomposes into", decomposition],
          ["direction", u.bidi ? u.bidi.label : null],
          ["reading", id.reading],
          ["also called (code charts)", id.chart_aliases],
          ["notes (code charts)", id.chart_notes],
          ["about the script", id.script_context]
        ]))));
    appendNameFields(wrap, u.name_fields);
    if (Array.isArray(u.related) && u.related.length) {
      wrap.appendChild(el("p", {}, "Related signs:"));
      wrap.appendChild(el("ul", { class: "copies" }, u.related.map((row) => signLink(row, row.relation))));
    }
    if (Array.isArray(id.see_also) && id.see_also.length) {
      wrap.appendChild(el("p", {}, "See also (code charts):"));
      wrap.appendChild(el("ul", { class: "copies" }, id.see_also.map((row) => signLink({ glyph: row.glyph, codepoint: row.codepoint, name: row.text }))));
    }
    const att = u.attestation;
    if (att) {
      const languages = (att.languages || []).map((row) => (row.name ? row.name + " (" + row.code + ")" : row.code || "language not stated")
        + " " + Number(row.passages).toLocaleString("en"));
      wrap.appendChild(el("p", {}, att.passages
        ? "In the library: " + Number(att.passages).toLocaleString("en") + " passages carry it — " + languages.join(" · ")
        : "In the library: no passage carries it."));
      if (att.passages) wrap.appendChild(el("p", {}, el("a", { href: route("search", { q: id.glyph }) }, "Search the library for " + id.glyph)));
    }
    signNotes(wrap, u);
    signLists(wrap, u.sign_lists);
    if (data.source) wrap.appendChild(el("p", { class: "dict" }, "Spine: " + data.source + " · ", licenceChip(data)));
    if (data.license) wrap.appendChild(el("p", { class: "licence" }, "Licence: " + data.license));
    return wrap;
  }

  // The library's own notes on a sign, under the Unicode card: the
  // Translingual Wiktionary entry (its definition, the letter's names,
  // value and descent, the shelf named) and the held texts about the
  // script, each opening in the reader at the sign's own stanza where
  // there is one. The keys `nabu char --json` prints under "unicode".
  function signNotes(wrap, u) {
    const entries = Array.isArray(u.translingual) ? u.translingual : [];
    for (const entry of entries) {
      wrap.appendChild(el("article", { class: "card sign-notes" },
        el("p", {}, "Wiktionary (Translingual): " + (entry.definition || "")),
        codes([
          ["name", entry.names && entry.names.length ? entry.names.join(" · ") : null],
          ["value", entry.values && entry.values.length ? entry.values.join(" · ") : null],
          ["descent", entry.descent]
        ]),
        entry.descent && entry.headword
          ? el("p", {}, el("a", { href: route("descent", { w: entry.headword }) }, "Descent across scripts, drawn"))
          : null,
        el("p", { class: "dict" }, "From " + entry.source_label + " (" + entry.source + ")")));
    }
    const texts = Array.isArray(u.texts) ? u.texts : [];
    if (texts.length) {
      wrap.appendChild(el("p", {}, "Texts about the script:"));
      wrap.appendChild(el("ul", { class: "copies" }, texts.map((text) => el("li", {},
        readLink(text.passage || text.urn, text.title + (text.passage ? " (its stanza)" : "")),
        text.note ? " — " + text.note : "",
        text.stanza ? el("blockquote", {}, text.stanza) : "",
        text.translation ? el("p", { class: "dict" }, "Translated: " + text.translation) : ""))));
    }
  }

  // What the held sign lists say about a sign (the card's sign_lists, the
  // same rows `nabu char` prints): per list the sign's number, name and
  // value, the list's other facts and its corpus count, then the sources
  // line naming the list each fact comes from.
  function signLists(wrap, facts) {
    if (!Array.isArray(facts) || !facts.length) return;
    for (const fact of facts) {
      const counterpart = fact.counterpart && fact.counterpart.glyph
        ? fact.counterpart.glyph + " " + fact.counterpart.codepoint + " " + fact.counterpart.name : null;
      const rows = [["number", fact.number], ["name", fact.name], ["value", fact.value]]
        .concat((fact.fields || []).map(([label, value]) => [label, label === "Linear B counterpart" && counterpart ? counterpart : value]))
        .concat([["attested", fact.attestations == null ? null : Number(fact.attestations).toLocaleString("en") + " times in the list's corpus"]]);
      wrap.appendChild(el("article", { class: "card sign-lists" },
        el("p", {}, fact.script + " — " + fact.list), codes(rows)));
    }
    const sources = [...new Set(facts.map((fact) => fact.list + " — " + fact.source))];
    wrap.appendChild(el("p", { class: "dict" }, "Sources: " + sources.join(" · ")));
  }

  // A sign no Unicode character encodes, answered by a held list's number.
  function signListCard(data) {
    const wrap = el("div", {});
    signLists(wrap, data.sign_lists);
    return wrap;
  }

  // Signs searched by component, sense or a Han reading in one language: one
  // counted list grouped by script, each sign a link to its own card, a page
  // at a time (the same page through every script).
  function signSearchList(query, data, params) {
    const wrap = el("div", {});
    const scripts = Array.isArray(data.scripts) ? data.scripts : [];
    if (!scripts.length) {
      wrap.appendChild(noteBlock(data.note || "No sign answers."));
      return wrap;
    }
    const total = Number(data.total || 0).toLocaleString("en");
    wrap.appendChild(el("p", { class: "count" }, total + " sign" + (data.total === 1 ? "" : "s") + " — " +
      scripts.map((s) => s.label + " " + Number(s.count).toLocaleString("en")).join(" · ") +
      (data.order === "attestation" ? "; the characters the library's texts carry most come first" : "")));
    const offset = data.offset || 0;
    let more = false;
    for (const script of scripts) {
      const hits = Array.isArray(script.hits) ? script.hits : [];
      more = more || offset + hits.length < script.count;
      const shown = hits.length < script.count ? ", " + (offset + 1) + "–" + (offset + hits.length) + " shown" : "";
      wrap.appendChild(el("h3", { class: "sign-search-script" }, script.label + " (" + Number(script.count).toLocaleString("en") + shown + ")"));
      wrap.appendChild(el("ul", { class: "sign-search-list" }, hits.map((hit) => {
        const target = script.script === "cuneiform" ? hit.sign : (hit.glyph || hit.sign);
        const name = script.script === "cuneiform" ? [hit.glyph, hit.sign].filter(present).join(" ") : (hit.glyph || hit.sign);
        const detail = data.search === "sense" ? hit.field + ": " + hit.text : hit.text;
        return el("li", {},
          el("a", { href: route("sign", { q: target, as: script.as }) },
            libText("span", name, script.script === "han" ? "zh" : null, "glyph-small")),
          hit.code ? el("span", { class: "sign-search-code" }, " " + hit.code) : "",
          hit.codepoint ? el("span", { class: "sign-search-code" }, " " + hit.codepoint) : "",
          present(detail) ? " " + detail : "");
      })));
    }
    const pager = el("p", { class: "count" });
    const limit = data.limit || 60;
    const page = (to) => route("sign", { q: query, as: params.get("as") || "", offset: to || "" });
    if (offset > 0) pager.appendChild(el("a", { href: page(Math.max(0, offset - limit)) }, "Previous"));
    if (more) {
      if (offset > 0) pager.appendChild(document.createTextNode(" · "));
      pager.appendChild(el("a", { href: page(offset + limit) }, "Next"));
    }
    if (pager.firstChild) wrap.appendChild(pager);
    if (data.source) wrap.appendChild(el("p", { class: "dict" }, "Spine: " + data.source + " · ", licenceChip(data)));
    const attribution = Array.isArray(data.attribution) ? data.attribution : [];
    if (attribution.length) {
      wrap.appendChild(el("details", {}, el("summary", {}, "Sources of this list"),
        el("ul", { class: "copies" }, attribution.map((a) => el("li", {},
          (a.role ? a.role + ": " : "") + a.source + " — " + (a.license || a.license_class || "licence not stated"))))));
    }
    return wrap;
  }

  // The Han card's dictionary keys (Unihan): where the character stands in
  // the printed dictionaries, its structure keys and Cantonese readings.
  // A card opened by such a number says which one first.
  function appendHanKeys(wrap, key, keys) {
    if (key && key.label) wrap.appendChild(el("p", { class: "count" }, "Opened by: " + key.label + " " + key.value));
    if (!Array.isArray(keys) || !keys.length) return;
    wrap.appendChild(el("details", { class: "han-keys", open: true }, el("summary", {}, "Dictionary keys (Unihan)"),
      codes(keys.map((row) => [row.label, row.values]))));
  }

  // Every Han character one dictionary key names (a Karlgren series, a
  // Cangjie code, a Kangxi page), each opening its card.
  function hanIndexList(data) {
    const matches = Array.isArray(data.matches) ? data.matches : [];
    const wrap = el("div", {});
    wrap.appendChild(el("p", { class: "count" }, data.total + " Han characters at " + data.label + " " + data.key +
      (data.total > matches.length ? ", the first " + matches.length + " shown" : "")));
    wrap.appendChild(el("ul", { class: "reading-list" }, matches.map((m) => el("li", {},
      el("a", { href: route("sign", { q: m.glyph, as: "han" }) }, libText("span", m.glyph, "zh", "glyph-small")),
      " " + m.codepoint + " · " + m.value))));
    return wrap;
  }

  // The fields a sign's Unicode name gives (its number in a sign list, its
  // sound value, its traditional name), each with its source.
  function appendNameFields(wrap, fields) {
    if (!Array.isArray(fields) || !fields.length) return;
    wrap.appendChild(el("details", { class: "name-fields", open: true }, el("summary", {}, "What the name tells"),
      codes(fields.map((f) => [f.label, f.value + " (" + f.source + ")"]))));
  }

  // -- Concordance ----------------------------------------------------------------

  // Lines per page of the concordance (the tool gives at most 50 at a time).
  const CONCORD_LINES = 25;
  // The orders the concordance tool offers, as the reader sees them.
  const CONCORD_SORTS = [["", "Corpus order"], ["left1", "Word before"], ["left2", "Second word before"],
                         ["right1", "Word after"], ["right2", "Second word after"], ["date", "Date"], ["source", "Source"]];
  // A strong right-to-left letter (Hebrew, Arabic, Syriac, Thaana, N'Ko,
  // Samaritan, Mandaic, and the historic right-to-left blocks).
  const RTL_LETTER = /[֐-ࣿיִ-﷿ﹰ-﻿\u{10800}-\u{10FFF}\u{1E800}-\u{1EFFF}]/u;
  const LTR_LETTER = /[A-Za-zÀ-֏ऀ-῿Ⰰ-﬜\u{10000}-\u{107FF}\u{11000}-\u{1E7FF}\u{1F000}-\u{3FFFF}]/u;

  // Whether a line reads right to left: the first strong letter of its
  // keyword (or, failing that, of its context) decides.
  function rightToLeft(row) {
    for (const text of [row.keyword, row.left, row.right]) {
      for (const ch of String(text || "")) {
        if (RTL_LETTER.test(ch)) return true;
        if (LTR_LETTER.test(ch)) return false;
      }
    }
    return false;
  }

  function concordForm(params) {
    const q = el("input", { class: "q text", name: "q", value: params.get("q") || "", "aria-label": "Words or lemma",
                            placeholder: "arma, μῆνιν, \"in principio\", or a lemma" });
    q.dir = "auto";
    const mode = el("select", { name: "mode", "aria-label": "Match" },
      el("option", { value: "", selected: params.get("mode") !== "lemma" }, "the words"),
      el("option", { value: "lemma", selected: params.get("mode") === "lemma" }, "every form of a lemma"));
    const sort = el("select", { name: "sort", "aria-label": "Order" },
      CONCORD_SORTS.map(([value, label]) => el("option", { value: value, selected: (params.get("sort") || "") === value }, label)));
    const field = (name, label, placeholder) =>
      el("label", {}, label, el("input", { name: name, value: params.get(name) || "", placeholder: placeholder || "" }));
    const form = el("form", { class: "ask" }, q, mode, el("button", { type: "submit" }, "Concordance"));
    const filters = el("div", { class: "filters" },
      stageField(field("lang", "Language", "grc, lat, or lat:med"), "concordance"), field("source", "Source", "slug"),
      field("from", "From", "year, -300"), field("to", "To", "year"), field("century", "Century", "5, -2"),
      field("place", "Place", "tm:2810, a name"), field("kind", "Kind", "letter, funerary"), tierChoice(params),
      qualityChoice(params), el("label", {}, "Order", sort));
    const submit = (event) => {
      if (event) event.preventDefault();
      location.hash = route("concord", formValues(filters, { q: q.value.trim(), mode: mode.value }));
    };
    form.addEventListener("submit", submit);
    sort.addEventListener("change", () => { if (q.value.trim()) submit(); });
    return [form, filters];
  }

  // The tool's arguments from the address: the reader's own filters only.
  function concordArgs(params, offset) {
    const q = params.get("q");
    const args = params.get("mode") === "lemma" ? { lemma: q } : { query: q };
    args.limit = CONCORD_LINES;
    if (offset > 0) args.offset = offset;
    if (params.get("sort")) args.sort = params.get("sort");
    return filterArgs(params, args);
  }

  function concordParams(params, changes) {
    return changedRoute("concord", params, changes);
  }

  async function concordScreen(params) {
    setNav("concord");
    main.classList.add("wide");
    clear(main);
    main.append(...concordForm(params));
    const command = main.appendChild(commandSlot());
    const q = params.get("q");
    if (!q) {
      main.appendChild(noteBlock("Every line that holds the words, the keyword in one column and its context either side. " +
        "Matching ignores accents and other marks; the lines are shown as stored. A lemma finds every inflected form " +
        "in the annotated texts. Order the lines by the word before or after the keyword to see its company. " +
        "A click on a line's language, date, kind or place keeps only the lines that share it."));
      return;
    }
    const page = Math.max(1, parseInt(params.get("page") || "1", 10) || 1);
    const offset = (page - 1) * CONCORD_LINES;
    const holder = el("div", {}, el("p", { class: "count" }, "Reading the lines…"));
    main.appendChild(holder);
    const body = await api("concord", concordArgs(params, offset));
    clear(holder);
    showCommand(command, body.data);
    if (!body.data) { holder.appendChild(failure(body)); return; }
    const data = body.data;
    const rows = data.rows || [];
    holder.appendChild(el("p", { class: "count" }, data.note || ""));
    if (!rows.length) {
      if (data.withheld_note) holder.appendChild(noteBlock(data.withheld_note[0].toUpperCase() + data.withheld_note.slice(1) + "."));
      if (data.coverage) holder.appendChild(noteBlock(data.coverage));
      return;
    }
    holder.appendChild(concordCounts(data.counts, data.total, data.total_bounded, params, data.stage));
    if (data.withheld_note) holder.appendChild(noteBlock(data.withheld_note[0].toUpperCase() + data.withheld_note.slice(1) + "."));
    for (const note of data.notes || []) holder.appendChild(noteBlock(note));
    holder.appendChild(concordLines(rows.filter((row) => row.located !== false), params));
    const unlocated = concordUnlocated(rows);
    if (unlocated) holder.appendChild(unlocated);
    holder.appendChild(concordPaging(params, page, offset, rows.length, data));
  }

  // The counts above the lines: how the matches read fall by language,
  // century and source. Language and source narrow the concordance.
  function concordCounts(counts, total, bounded, params, stage) {
    const box = el("div", { class: "kwic-counts" });
    if (!counts) return box;
    const scope = counts.complete
      ? "All " + counts.over + " matches"
      : "The first " + counts.over + " matches read (of " + (bounded ? "at least " : "") + total + ")";
    box.appendChild(el("p", { class: "count" }, scope + ", counted:"));
    const line = (label, items, key, narrow) => {
      if (!Array.isArray(items) || !items.length) return;
      const parts = [];
      items.forEach((item, i) => {
        if (i) parts.push(" · ");
        const name = item[key] === null || item[key] === undefined ? (key === "century" ? "undated" : "not stated") : item[key];
        parts.push(narrow && item[key] ? el("a", { href: concordParams(params, { [narrow]: item[key], page: "" }) }, name) : name,
                   " " + item.passages);
      });
      box.appendChild(el("p", { class: "kwic-count" }, el("b", {}, label + ": "), ...parts));
    };
    // Under a stage the language line names the stage the lines were kept to.
    line("Language", stage ? [{ language: stage.name, passages: counts.over }] : counts.language, "language", stage ? null : "lang");
    line("Century", counts.century, "century", null);
    line("Source", counts.source, "source", "source");
    return box;
  }

  // Keyword in context: one grid, so the keyword column lines up down the
  // page. A right-to-left line puts its words before the keyword on the
  // right of it and its words after on the left; each context is clipped
  // on its far side, never next to the keyword.
  function concordLines(rows, params) {
    const sorted = params.get("sort") || "";
    const head = (label, sort) => el("div", { class: "kwic-head" },
      sort ? el("a", { href: concordParams(params, { sort: sorted === sort ? "" : sort, page: "" }),
                       title: sorted === sort ? "Back to corpus order" : "Order by this word" },
                label + (sorted === sort ? " ▲" : "")) : label);
    const grid = el("div", { class: "kwic", role: "table", "aria-label": "Concordance lines" });
    grid.append(head("Before", "left1"), head("Keyword", null), head("After", "right1"), head("", null));
    // A click on a line's language, date, kind or place keeps only the lines that share it.
    const narrow = (changes) => concordParams(params, Object.assign({ page: "" }, changes));
    for (const row of rows) {
      const rtl = rightToLeft(row);
      const before = libText("span", row.left, row.language);
      const after = libText("span", row.right, row.language);
      const keyword = libText("a", row.keyword, row.language);
      keyword.href = route("read", { urn: row.urn });
      keyword.title = "Read " + row.urn + " in context";
      grid.append(
        el("div", { class: "left", role: "cell" }, rtl ? after : before),
        el("div", { class: "key" + (rtl ? " rtl" : ""), role: "cell" }, keyword),
        el("div", { class: "right", role: "cell" }, rtl ? before : after),
        el("div", { class: "kwic-meta", role: "cell" }, labelStrip(row, narrow), " ",
           el("span", { class: "kwic-source" }, row.source || ""), " ", readLink(row.urn, "Read")));
    }
    return grid;
  }

  function concordPaging(params, page, offset, shown, data) {
    const over = data.counts ? data.counts.over : data.total;
    const nav = el("p", { class: "kwic-paging" });
    if (page > 1) nav.append(el("a", { href: concordParams(params, { page: String(page - 1) }) }, "← Earlier lines"), " ");
    nav.append(el("span", { class: "count" }, "lines " + (offset + 1) + "–" + (offset + shown)), " ");
    if (offset + shown < over) nav.append(el("a", { href: concordParams(params, { page: String(page + 1) }) }, "Later lines →"), " ");
    const save = el("button", { class: "small plain", type: "button" }, "Save these lines");
    save.addEventListener("click", () => saveConcord(data, params, offset));
    nav.append(save);
    return nav;
  }

  // The shown lines as a tab-separated file, built here in the page: the
  // server writes nothing.
  function saveConcord(data, params, offset) {
    const cell = (value) => String(value === null || value === undefined ? "" : value).replace(/[\t\r\n]+/g, " ");
    const lines = [["urn", "language", "date", "source", "license_class", "left", "keyword", "right"].join("\t")];
    for (const row of data.rows || []) {
      lines.push([row.urn, row.language, row.date && row.date.span, row.source, row.license_class,
                  row.left, row.keyword, row.right].map(cell).join("\t"));
    }
    const blob = new Blob([lines.join("\n") + "\n"], { type: "text/tab-separated-values;charset=utf-8" });
    const name = "concordance-" + (params.get("q") || "lines").replace(/[^\p{L}\p{N}]+/gu, "-").replace(/^-|-$/g, "") +
      "-" + (offset + 1) + "-" + (offset + (data.rows || []).length) + ".tsv";
    const link = el("a", { href: URL.createObjectURL(blob), download: name });
    document.body.appendChild(link);
    link.click();
    setTimeout(() => { URL.revokeObjectURL(link.href); link.remove(); }, 0);
  }

  // -- Descent --------------------------------------------------------------------
  //
  // A word's line of descent drawn as a tree (drawing A): the root at the
  // top, the walked line down the left, each line node's other children
  // (the sisters) fanned to the right on the row below it, capped with a
  // "+N more" link that opens the node. Everything drawn comes from the
  // etymology tool's `descent` record; this code only places it. Inherited
  // edges are solid, borrowed edges dashed with an arrow towards the
  // borrower, derived edges dotted, a descendant of unstated kind thin,
  // a cognate (no direction) dotted grey. A reconstructed form is starred
  // and its box dashed. The same content follows as a plain list.

  const DSC = { boxW: 132, boxH: 64, colGap: 14, rowGap: 44, axisW: 112, pad: 8, perLine: 5, pillW: 72 };
  const DSC_NS = "http://www.w3.org/2000/svg";

  function svgEl(tag, attrs, ...children) {
    const node = document.createElementNS(DSC_NS, tag);
    for (const [key, value] of Object.entries(attrs || {})) {
      if (value === null || value === undefined || value === false) continue;
      if (key === "text") node.textContent = value;
      else node.setAttribute(key, String(value));
    }
    for (const child of children.flat()) if (child) node.appendChild(child);
    return node;
  }

  function dscNumber(n) {
    return typeof n === "number" ? n.toLocaleString("en-US") : "";
  }

  function dscYear(y) {
    return y < 0 ? (-y) + " BCE" : y + " CE";
  }

  // The registry's band for the language, as the axis prints it.
  function dscBand(node) {
    if (node.sign) return node.codepoint || ""; // a letter: its code point, no date
    const band = node.band;
    if (!band) return node.reconstructed ? "reconstructed, no date" : "no date in the registry";
    const from = band.from, to = band.to;
    if (typeof from === "number" && typeof to === "number") {
      return from < 0 && to < 0 ? (-from) + "–" + (-to) + " BCE" : dscYear(from) + " – " + dscYear(to);
    }
    if (typeof from === "number") return "from " + dscYear(from);
    if (typeof to === "number") return "to " + dscYear(to);
    return "no date in the registry";
  }

  function dscLanguage(node) {
    return node.language_name || node.lect_name || (node.language ? "language " + node.language : "language not named");
  }

  const DSC_RELATION = {
    inherited: "inherited", borrowed: "borrowed", "learned-borrowing": "learned borrowing",
    derived: "derived", descendant: "descendant (kind not stated)", cognate: "cognate"
  };

  function dscEdgeClass(edge, walked) {
    const kind = { inherited: "e-inh", borrowed: "e-loan", "learned-borrowing": "e-loan", derived: "e-der",
                   descendant: "e-desc", cognate: "e-cog",
                   // a letter's steps, as the entries word them
                   from: "e-inh", "derived from": "e-inh", "inherited from": "e-inh", "modified from": "e-inh",
                   "variant of": "e-inh", "ultimately from": "e-der", "borrowed from": "e-loan" }[edge.relation] || "e-desc";
    return "e " + kind + (edge.uncertain ? " e-unc" : "") + (walked ? " walk" : "");
  }

  function dscIsLoan(edge) {
    return edge.relation === "borrowed" || edge.relation === "learned-borrowing" || edge.relation === "borrowed from";
  }

  function dscStated(edge) {
    const by = edge.stated_by || {};
    return (DSC_RELATION[edge.relation] || edge.relation) + " · " + (by.title || by.slug || "dictionary not named") +
      (by.license_class ? " (" + by.license_class + ")" : "");
  }

  function dscDefineHref(node) {
    if (node.sign) return route("sign", { q: node.sign }); // a letter opens its sign card
    return route("define", { w: node.form, lang: node.language });
  }

  function dscSearchHref(node) {
    return route("concord", { q: node.search_lemma || node.form, mode: "lemma", lang: node.language });
  }

  function dscRoute(params, changes) {
    const values = { w: params.get("w"), lang: params.get("lang"), entry: params.get("entry"), expand: params.get("expand"),
                     kind: params.get("kind") };
    return route("descent", Object.assign(values, changes));
  }

  function dscClip(text, max) {
    const chars = Array.from(String(text || ""));
    return chars.length > max ? chars.slice(0, max - 1).join("") + "…" : chars.join("");
  }

  async function descentScreen(params) {
    setNav("descent");
    main.classList.add("wide");
    clear(main);
    const word = el("input", { class: "q text dsc-word", name: "w", value: params.get("w") || "", "aria-label": "Word",
                               placeholder: "father, pater, wine, fæder, …" });
    word.dir = "auto";
    const lang = el("input", { name: "lang", value: params.get("lang") || "", placeholder: "language (optional)",
                               "aria-label": "Language" });
    const form = el("form", { class: "ask" }, word, lang, el("button", { type: "submit" }, "Draw the descent"));
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      location.hash = route("descent", { w: word.value.trim(), lang: lang.value.trim() });
    });
    main.appendChild(form);
    const command = main.appendChild(commandSlot());
    const w = params.get("w");
    if (!w) {
      main.appendChild(noteBlock("Give a word and, if you know it, its language (la or lat for Latin, ang for Old English, " +
        "en for English …). The line is drawn from the etymological dictionaries the library holds, with the " +
        "dictionary that states each step; a step no dictionary states is not drawn. A single letter (𐤀, A, ᚠ) " +
        "draws the letter's descent across scripts."));
      return;
    }
    if (dscIsLetter(w) && !params.get("lang") && params.get("kind") !== "word") return letterDescent(w, command, params);
    const holder = el("div", {}, el("p", { class: "count" }, "Walking the dictionaries…"));
    main.appendChild(holder);
    const args = { lemma: w, limit: 10 };
    for (const key of ["lang", "entry", "expand"]) if (params.get(key)) args[key] = params.get(key);
    const body = await api("etym", args);
    clear(holder);
    showCommand(command, body.data);
    if (!body.data) { holder.appendChild(body.ok ? noteBlock(body.note || "No answer.") : failure(body)); return; }
    holder.appendChild(libText("h1", w, params.get("lang")));
    const tree = body.data.descent;
    if (!tree) {
      const held = (body.data.dictionary_entries || []).length;
      holder.appendChild(noteBlock(held
        ? "No dictionary the library holds states a line of descent for this word; " + held + " dictionary entr" +
          (held === 1 ? "y holds" : "ies hold") + " it."
        : "No dictionary the library holds states a line of descent for this word."));
      holder.appendChild(el("p", {}, el("a", { href: route("define", { w: w, lang: params.get("lang") }) },
                                        "Look the word up in the Dictionary")));
      return;
    }
    const nodes = new Map(tree.nodes.map((n) => [n.id, n]));
    const drawn = tree.nodes.length;
    holder.appendChild(el("p", { class: "count" },
      drawn + " words drawn" + (tree.not_drawn && tree.not_drawn.nodes ? ", " + dscNumber(tree.not_drawn.nodes) +
        " more named by the same dictionaries not drawn" : "") +
      " — dates are the registry's for each language, never the date of the word."));
    holder.appendChild(dscLegend());
    holder.appendChild(el("div", { class: "dsc-fig" }, dscDrawing(tree, nodes, params)));
    holder.appendChild(dscList(tree, nodes, params));
    if ((tree.other_entries || []).length) holder.appendChild(dscOthers(tree.other_entries, params));
  }

  function dscLegend() {
    const swatch = (cls, arrow) => {
      const svg = svgEl("svg", { width: 46, height: 12, "aria-hidden": "true", class: "dsc-sw" });
      if (arrow) svg.appendChild(dscMarkerDefs("dsc-arr-lg"));
      svg.appendChild(svgEl("path", { d: "M2,6 L42,6", class: cls, "marker-end": arrow ? "url(#dsc-arr-lg)" : null }));
      return svg;
    };
    const box = (cls) => svgEl("svg", { width: 26, height: 14, "aria-hidden": "true", class: "dsc-sw" },
      svgEl("rect", { x: 1, y: 1, width: 24, height: 12, rx: 3, class: cls }));
    const item = (graphic, text) => el("span", {}, graphic, " " + text);
    return el("div", { class: "dsc-legend" },
      item(swatch("e e-inh"), "inherited"),
      item(swatch("e e-loan", true), "borrowed (arrow: donor → borrower)"),
      item(swatch("e e-der"), "derived"),
      item(swatch("e e-desc"), "descendant, kind not stated"),
      item(swatch("e e-cog"), "cognate (no direction)"),
      item(box("n"), "attested form"),
      item(box("n rc"), "*reconstructed form"),
      item(box("n wk"), "the line of the word asked"),
      el("span", {}, el("b", {}, "1,234"), " passages held (lemma) → Concordance; ", el("b", {}, "~56"),
         " automatic lemmatization only"),
      el("span", {}, el("b", {}, "D"), " a dictionary entry is held → Dictionary"));
  }

  function dscMarkerDefs(id) {
    return svgEl("defs", {}, svgEl("marker", { id: id, viewBox: "0 0 10 10", refX: 9, refY: 5, markerWidth: 8,
                                               markerHeight: 8, orient: "auto-start-reverse" },
      svgEl("path", { d: "M1,1 L9,5 L1,9", class: "dsc-mk" })));
  }

  // Rows: the walked line's nodes, one per row, in column 0; the sisters of
  // walked[i] on the row of walked[i + 1] (columns 1 …, wrapped at perLine);
  // the asked word's own children on a last row.
  function dscRows(tree, nodes) {
    const walked = tree.walked;
    const childrenOf = (id) => tree.nodes.filter((n) => n.parent === id && !n.walked).map((n) => n.id);
    const rows = walked.map((id, i) => ({ main: id, parent: i > 0 ? walked[i - 1] : null,
                                          sisters: i > 0 ? childrenOf(walked[i - 1]) : [] }));
    const last = walked[walked.length - 1];
    const own = childrenOf(last);
    if (own.length || (nodes.get(last).children_hidden || 0) > 0) rows.push({ main: null, parent: last, sisters: own });
    return rows;
  }

  function dscDrawing(tree, nodes, params) {
    const rows = dscRows(tree, nodes);
    const colX = (col) => DSC.axisW + DSC.pad + col * (DSC.boxW + DSC.colGap);
    let y = DSC.pad + 18;
    let maxCols = 1;
    const place = new Map();
    for (const row of rows) {
      row.lines = Math.max(1, Math.ceil(row.sisters.length / DSC.perLine));
      row.y = y;
      if (row.main) place.set(row.main, { x: colX(0), y: y });
      row.sisters.forEach((id, k) => {
        const line = Math.floor(k / DSC.perLine);
        const col = 1 + (k % DSC.perLine);
        maxCols = Math.max(maxCols, col + 1);
        place.set(id, { x: colX(col), y: y + line * (DSC.boxH + DSC.rowGap), line: line });
      });
      const parent = row.parent && nodes.get(row.parent);
      if (parent && (parent.children_hidden > 0 || tree.expanded === row.parent)) {
        maxCols = Math.max(maxCols, Math.min(row.sisters.length, DSC.perLine) + 1);
      }
      y += row.lines * (DSC.boxH + DSC.rowGap);
    }
    const width = colX(maxCols) + DSC.pillW + DSC.pad;
    const height = y;
    const svg = svgEl("svg", { width: width, height: height, viewBox: "0 0 " + width + " " + height, class: "dsc",
                               role: "group",
                               "aria-label": "The line of descent, drawn as a tree; the list below carries the same content" });
    svg.appendChild(dscMarkerDefs("dsc-arr"));
    svg.appendChild(dscAxis(rows, nodes, height));
    const edges = svgEl("g", { class: "dsc-edges" });
    const labels = svgEl("g", { class: "dsc-edge-labels" });
    for (const edge of tree.edges) {
      if (!edge.tree) continue;
      const from = place.get(edge.from), to = place.get(edge.to);
      if (!from || !to) continue;
      const walked = nodes.get(edge.from).walked && nodes.get(edge.to).walked;
      let d;
      if (walked) {
        const cx = from.x + 28;
        d = "M" + cx + "," + (from.y + DSC.boxH) + " L" + cx + "," + to.y;
        labels.appendChild(svgEl("text", { x: cx + 8, y: from.y + DSC.boxH + 16, class: "dsc-el",
                                           text: DSC_RELATION[edge.relation] === "descendant (kind not stated)"
                                             ? "descendant" : (DSC_RELATION[edge.relation] || edge.relation) }));
      } else {
        const busX = colX(1) - DSC.colGap / 2;
        const busY = to.y - 12;
        const cx = to.x + DSC.boxW / 2;
        d = "M" + (from.x + DSC.boxW) + "," + (from.y + DSC.boxH / 2) + " L" + busX + "," + (from.y + DSC.boxH / 2) +
            " L" + busX + "," + busY + " L" + cx + "," + busY + " L" + cx + "," + to.y;
      }
      const path = svgEl("path", { d: d, class: dscEdgeClass(edge, walked),
                                   "marker-end": dscIsLoan(edge) ? "url(#dsc-arr)" : null });
      path.appendChild(svgEl("title", { text: dscStated(edge) }));
      edges.appendChild(path);
    }
    svg.append(edges, labels);
    for (const [id, at] of place) svg.appendChild(dscNode(nodes.get(id), at));
    for (const row of rows) {
      const parent = row.parent && nodes.get(row.parent);
      if (!parent) continue;
      const k = row.sisters.length;
      const line = Math.max(0, Math.ceil(k / DSC.perLine) - 1);
      const col = k === 0 ? 1 : 1 + Math.min(k - 1, DSC.perLine - 1) + 1;
      const at = { x: Math.min(colX(col), colX(DSC.perLine + 1)), y: row.y + line * (DSC.boxH + DSC.rowGap) + DSC.boxH / 2 - 11 };
      if (parent.children_hidden > 0) {
        svg.appendChild(dscPill(at, "+" + dscNumber(parent.children_hidden) + " more",
          parent.sign ? route("descent", { w: parent.sign }) : dscRoute(params, { expand: parent.id }),
          "Show " + parent.children_hidden + " more words listed under " + parent.form));
      } else if (tree.expanded === parent.id) {
        svg.appendChild(dscPill(at, "fewer", dscRoute(params, { expand: null }), "Show fewer words under " + parent.form));
      }
    }
    return svg;
  }

  function dscAxis(rows, nodes, height) {
    const g = svgEl("g", { class: "dsc-axis" });
    const x = DSC.axisW - 14;
    const letters = Array.from(nodes.values()).some((n) => n.sign);
    g.appendChild(svgEl("text", { x: 4, y: DSC.pad + 4, class: "dsc-ax dsc-ax-head",
                                  text: letters ? "Scripts" : "Dates (registry)" }));
    g.appendChild(svgEl("path", { d: "M" + x + "," + (DSC.pad + 14) + " L" + x + "," + (height - DSC.pad), class: "dsc-tick" }));
    for (const row of rows) {
      if (!row.main) continue;
      const node = nodes.get(row.main);
      const mid = row.y + DSC.boxH / 2;
      g.appendChild(svgEl("path", { d: "M" + (x - 4) + "," + mid + " L" + (x + 4) + "," + mid, class: "dsc-tick" }));
      const text = svgEl("text", { x: 4, y: mid - 4, class: "dsc-ax" });
      text.appendChild(svgEl("tspan", { x: 4, dy: 0, text: dscClip(dscLanguage(node), 16) }));
      text.appendChild(svgEl("tspan", { x: 4, dy: 13, class: "dsc-ax-band",
                                        text: node.band || node.sign ? dscBand(node)
                                          : (node.reconstructed ? "reconstructed" : "undated") }));
      g.appendChild(text);
    }
    return g;
  }

  function dscNode(node, at) {
    const g = svgEl("g", { class: "dsc-node", transform: "translate(" + at.x + "," + at.y + ")" });
    g.appendChild(svgEl("rect", { width: DSC.boxW, height: DSC.boxH, rx: 6,
                                  class: "n" + (node.reconstructed ? " rc" : "") + (node.walked ? " wk" : "") +
                                         (node.query ? " q" : "") }));
    const by = node.dictionary || {};
    const tip = node.sign
      ? [node.form + (node.roman && node.roman !== node.form ? " (" + node.roman + ")" : ""), dscLanguage(node),
         node.codepoint, node.unicode_name, node.letter_name ? "named " + node.letter_name : null].filter(Boolean)
      : [node.form + (node.roman && node.roman !== node.form ? " (" + node.roman + ")" : ""),
         dscLanguage(node) + (node.stage && node.stage !== node.language_name ? ", " + node.stage : ""),
         "registry date of the language: " + dscBand(node),
         node.reconstructed ? "reconstructed" : "attested",
         "stated by " + (by.title || by.slug || "—") + (by.license_class ? " (" + by.license_class + ")" : "")];
    g.appendChild(svgEl("title", { text: tip.join(" · ") }));
    const formLink = svgEl("a", { href: dscDefineHref(node), class: "dsc-form",
                                  "aria-label": node.form + ", " + dscLanguage(node) +
                                    (node.sign ? ": open its sign card" : ": open in the Dictionary") },
      svgEl("text", { x: 10, y: 21, class: "fm text" + (node.reconstructed ? " it" : ""), lang: node.language,
                      text: dscClip(node.form, 12) }));
    g.appendChild(formLink);
    if (node.gloss) g.appendChild(svgEl("text", { x: 10, y: 36, class: "gl", text: dscClip(node.gloss, 21) }));
    const label = svgEl("g", { class: "dsc-lab-g" });
    const name = dscClip(dscLanguage(node), 16);
    const labW = Math.min(DSC.boxW - 26, 10 + Array.from(name).length * 6);
    const fill = svgEl("rect", { x: 8, y: DSC.boxH - 21, width: labW, height: 15, rx: 3, class: "dsc-lab" });
    const hue = familyHue(node);
    if (hue !== null) fill.style.setProperty("--lab-fill", "var(--fam-" + hue + ")");
    label.append(fill, svgEl("text", { x: 13, y: DSC.boxH - 10, class: "dsc-lab-t", text: name }));
    g.appendChild(label);
    const count = node.attested_count || node.silver_count;
    if (count) {
      const text = (node.attested_count ? "" : "~") + dscNumber(count);
      const w = 10 + text.length * 6.6;
      g.appendChild(svgEl("a", { href: dscSearchHref(node), class: "dsc-count",
                                 "aria-label": text + " passages of " + node.form + " held: open them in the Concordance" },
        svgEl("rect", { x: DSC.boxW - w - 6, y: 6, width: w, height: 16, rx: 4,
                        class: "dsc-badge" + (node.attested_count ? "" : " silver") }),
        svgEl("text", { x: DSC.boxW - w / 2 - 6, y: 18, class: "dsc-badge-t", "text-anchor": "middle", text: text })));
    }
    if (node.held_entry) {
      g.appendChild(svgEl("text", { x: DSC.boxW - 16, y: DSC.boxH - 9, class: "dsc-d", text: "D" },
        svgEl("title", { text: "a dictionary entry is held" })));
    }
    return g;
  }

  function dscPill(at, text, href, label) {
    return svgEl("a", { href: href, class: "dsc-pill", "aria-label": label },
      svgEl("rect", { x: at.x, y: at.y, width: DSC.pillW - 12, height: 22, rx: 11, class: "dsc-pill-r" }),
      svgEl("text", { x: at.x + (DSC.pillW - 12) / 2, y: at.y + 15, "text-anchor": "middle", class: "dsc-pill-t", text: text }));
  }

  // The same content for readers who cannot use the drawing (and for print).
  function dscList(tree, nodes, params) {
    const section = el("section", { class: "dsc-list" }, el("h2", {}, "The same line, as a list"));
    const edgeTo = new Map(tree.edges.filter((e) => e.tree).map((e) => [e.to, e]));
    const others = (id) => tree.edges.filter((e) => !e.tree && e.to === id);
    const item = (node) => {
      const li = el("li", {},
        el("a", { href: dscDefineHref(node) }, libText("span", node.form, node.language)), " — ", dscLanguage(node),
        node.stage && node.stage !== node.language_name ? " (" + node.stage + ")" : "",
        ", " + dscBand(node));
      if (node.gloss) li.append(" — “" + node.gloss + "”");
      const edge = edgeTo.get(node.id);
      if (edge) li.append(el("span", { class: "dsc-from" }, " ← " + dscStated(edge) + " from " + nodes.get(edge.from).form));
      const also = others(node.id).filter((e) => nodes.get(e.from));
      if (also.length) {
        li.append(el("span", { class: "dsc-from" },
          "; also listed under " + also.map((e) => nodes.get(e.from).form + " (" + dscStated(e) + ")").join(", ")));
      }
      const count = node.attested_count || node.silver_count;
      if (count) {
        li.append(" · ", el("a", { href: dscSearchHref(node) },
          dscNumber(count) + (count === 1 ? " passage" : " passages") +
          (node.attested_count ? "" : " (automatic lemmatization only)")));
      }
      if (node.held_entry) li.append(" · dictionary entry held");
      return li;
    };
    const ol = el("ol", {});
    tree.walked.forEach((id) => {
      const node = nodes.get(id);
      const li = item(node);
      const sisters = tree.nodes.filter((n) => n.parent === id && !n.walked);
      if (sisters.length || node.children_hidden > 0) {
        const ul = el("ul", {}, sisters.map(item));
        if (node.children_hidden > 0) {
          ul.appendChild(el("li", {}, el("a", { href: node.sign ? route("descent", { w: node.sign }) : dscRoute(params, { expand: id }) },
            dscNumber(node.children_hidden) + " more listed under " + node.form)));
        }
        li.appendChild(ul);
      }
      ol.appendChild(li);
    });
    section.appendChild(ol);
    return section;
  }

  function dscOthers(entries, params) {
    return el("section", { class: "dsc-list" },
      el("h2", {}, "Other entries that name this word, off this line"),
      el("ul", {}, entries.map((entry) => el("li", {},
        libText("span", entry.headword, entry.language), " — ", entry.language_name || entry.language || "",
        " · " + (entry.dictionary_title || entry.dictionary) + (entry.license_class ? " (" + entry.license_class + ")" : ""),
        " · ", el("a", { href: dscRoute(params, { entry: entry.urn, expand: null }) }, "Draw from this entry")))));
  }

  // -- A letter's descent across scripts --------------------------------------------
  //
  // One letter typed into the Descent screen (or its sign card's Descent
  // link) draws the letter's descent: the chain up to the earliest letter
  // the held Wiktionary character entries name, the letters derived from
  // it, by the same drawing routine as a word's line (dscDrawing), each box
  // opening the letter's sign card. Everything comes from the sign tool's
  // `descent` record; the table below carries every step with the entry
  // that states it.

  // One letter: a single character with its marks (or a tatweel-joined
  // form), no space.
  function dscIsLetter(text) {
    const chars = Array.from(String(text || "").normalize("NFC")).filter((c) => !/[\p{M}ـ]/u.test(c));
    return chars.length === 1 && /\p{L}/u.test(chars[0]);
  }

  async function letterDescent(glyph, command, params) {
    const holder = el("div", {}, el("p", { class: "count" }, "Reading the letter's descent…"));
    main.appendChild(holder);
    const body = await api("char", { query: glyph, descent: true });
    clear(holder);
    showCommand(command, body.data);
    if (!body.data) { holder.appendChild(body.ok ? noteBlock(body.note || "No answer.") : failure(body)); return; }
    const record = body.data;
    holder.appendChild(el("h1", {}, libText("span", record.glyph, null), " ",
      el("span", { class: "dsc-letter-id" }, [record.codepoint, record.script, record.name].filter(Boolean).join(" · "))));
    holder.appendChild(el("p", {}, el("a", { href: route("sign", { q: record.glyph }) }, "Its sign card"), " · ",
      el("a", { href: route("descent", { w: record.glyph, kind: "word" }) }, "Draw the word " + record.glyph + " instead")));
    const tree = record.descent;
    if (!tree) {
      holder.appendChild(noteBlock(record.note || "The held entries name no parent or child letter for this letter."));
      holder.appendChild(el("p", { class: "dict" }, record.limits || ""));
      return;
    }
    const nodes = new Map(tree.nodes.map((n) => [n.id, n]));
    const total = (record.up || []).length + (record.down || []).length + 1;
    holder.appendChild(el("p", { class: "count" },
      total + (total === 1 ? " letter" : " letters") + " in this descent" +
      (record.earliest ? ", the earliest the entries name " + record.earliest.glyph +
        (record.earliest.script ? " (" + record.earliest.script + ")" : "") : "") +
      (tree.not_drawn && tree.not_drawn.nodes ? "; " + dscNumber(tree.not_drawn.nodes) + " not drawn, all in the table" : "") + "."));
    holder.appendChild(dscLetterLegend());
    holder.appendChild(el("div", { class: "dsc-fig" }, dscDrawing(tree, nodes, params)));
    holder.appendChild(dscLetterTable(record));
    const shelves = (record.attribution || []).map((row) => row.source);
    holder.appendChild(el("p", { class: "dict" }, record.limits + " From " + record.source_label +
      " (" + (shelves.length ? shelves : [record.source]).join(", ") + ") · ", licenceChip(record)));
  }

  function dscLetterLegend() {
    const swatch = (cls, arrow) => {
      const svg = svgEl("svg", { width: 46, height: 12, "aria-hidden": "true", class: "dsc-sw" });
      if (arrow) svg.appendChild(dscMarkerDefs("dsc-arr-lt"));
      svg.appendChild(svgEl("path", { d: "M2,6 L42,6", class: cls, "marker-end": arrow ? "url(#dsc-arr-lt)" : null }));
      return svg;
    };
    const box = (cls) => svgEl("svg", { width: 26, height: 14, "aria-hidden": "true", class: "dsc-sw" },
      svgEl("rect", { x: 1, y: 1, width: 24, height: 12, rx: 3, class: cls }));
    const item = (graphic, text) => el("span", {}, graphic, " " + text);
    return el("div", { class: "dsc-legend" },
      item(swatch("e e-inh"), "from (as the entry words it: from, derived from, modified from …)"),
      item(swatch("e e-der"), "ultimately from"),
      item(swatch("e e-desc"), "listed among its descendants"),
      item(swatch("e e-loan", true), "borrowed"),
      item(swatch("e e-inh e-unc"), "hedged by the entry (probably, possibly, or …)"),
      item(box("n wk"), "the line of the letter asked"),
      el("span", {}, el("b", {}, "D"), " a Translingual (all-script) entry is held"));
  }

  // Every step up and down, with the entries that state it: the table that
  // carries the drawing's content (and what the drawing leaves out).
  function dscLetterTable(record) {
    const section = el("section", { class: "dsc-list" }, el("h2", {}, "Every step, with the entry that states it"));
    const table = el("table", { class: "dsc-letter-table" });
    table.appendChild(el("thead", {}, el("tr", {},
      el("th", { scope: "col" }, "Letter"), el("th", { scope: "col" }, "Script"),
      el("th", { scope: "col" }, "Step"), el("th", { scope: "col" }, "Stated by"))));
    const letterCell = (glyph, roman, name) => el("td", {},
      el("a", { href: route("sign", { q: glyph }), "aria-label": glyph + ": its sign card" }, libText("span", glyph, null)),
      [roman, name ? "“" + name + "”" : null].filter(Boolean).length
        ? " (" + [roman, name ? "“" + name + "”" : null].filter(Boolean).join(", ") + ")" : "");
    const stated = (edge) => el("td", {}, ...edge.sources.flatMap((source, i) => [
      i ? "; " : "",
      el("a", { href: route("define", { w: source.entry, lang: source.language || "mul" }) }, source.entry),
      " — " + (source.read_from === "descendants" ? "its descendants list" : "its etymology" +
        (source.said ? ": “" + source.said + "”" : ""))]));
    const step = (edge, other) => (edge.relation || "") + (edge.uncertain ? " (hedged)" : "") + " " + other;
    const tbody = el("tbody", {});
    for (const edge of record.up || []) {
      tbody.appendChild(el("tr", {}, letterCell(edge.parent, edge.parent_roman, edge.parent_name),
        el("td", {}, edge.parent_script || edge.parent_label || ""),
        el("td", {}, "up: " + edge.child + " " + step(edge, edge.parent)), stated(edge)));
    }
    for (const edge of record.other_parents || []) {
      tbody.appendChild(el("tr", {}, letterCell(edge.parent, edge.parent_roman, edge.parent_name),
        el("td", {}, edge.parent_script || edge.parent_label || ""),
        el("td", {}, "also stated: " + edge.child + " " + step(edge, edge.parent)), stated(edge)));
    }
    for (const edge of record.down || []) {
      tbody.appendChild(el("tr", {}, letterCell(edge.child, edge.child_roman, null),
        el("td", {}, edge.child_script || edge.child_label || ""),
        el("td", {}, "down " + edge.depth + ": " + step(edge, edge.parent)), stated(edge)));
    }
    table.appendChild(tbody);
    section.appendChild(table);
    return section;
  }

  // The matches whose word the tool could not find in the line as written:
  // never drawn as lines, counted in a sentence with a link to each passage.
  function concordUnlocated(rows) {
    const lost = rows.filter((row) => row.located === false);
    if (!lost.length) return null;
    const box = el("div", { class: "note kwic-unlocated" },
      el("p", {}, lost.length + (lost.length === 1 ? " match whose word" : " matches whose word") +
                  " could not be shown in context — read " + (lost.length === 1 ? "it" : "them") + " whole:"));
    const list = el("ul", {});
    for (const row of lost) list.appendChild(el("li", {}, readLink(row.urn), row.source ? " · " + row.source : ""));
    box.appendChild(list);
    return box;
  }

  // The Language box of the search and concordance screens: a language
  // code, or a language and its stage (lat:med), which keeps that period.
  function stageField(label, screen) {
    const input = label.querySelector("input");
    if (input) input.title = "A language (lat), or a language and its stage (lat:med, Medieval Latin): " +
      "the " + screen + " then keeps the passages of that stage only.";
    return label;
  }

  // -- Lemma ----------------------------------------------------------------------
  //
  // A lemma's page: its attestation over time as a bar chart by century
  // (per million running words where the tool gives the rate, else the
  // count; every century between the first and the last drawn, an empty
  // one as an empty slot), the same numbers as a table for a screen reader
  // and for print, its spellings, the dictionaries that hold it (into the
  // Dictionary screen) and its earliest attestations (into Read). A typed
  // form that is no lemma is resolved to the lemma it is a form of. All
  // from the lemma tool's record; the earliest passages come in a second
  // call, so the card draws at once.

  const LEMMA_EARLIEST = 10;
  const LEM = { slot: 30, bar: 22, h: 150, padL: 64, padR: 10, padT: 28, padB: 54 };

  function lemNumber(n, digits) {
    if (typeof n !== "number") return "—";
    return n.toLocaleString("en-US", { maximumFractionDigits: digits === undefined ? 0 : digits });
  }

  function lemLanguages(data) {
    const names = data.language_names || {};
    return (data.languages || []).map((code) => names[code] || "language code " + code).join(", ");
  }

  function lemCount(row) {
    return ((row.gold && row.gold.occurrences) || 0) + ((row.silver && row.silver.occurrences) || 0);
  }

  function lemRate(row) {
    return row.per_million && typeof row.per_million.all === "number" ? row.per_million.all : null;
  }

  // The dated centuries from the first to the last, an absent one as an
  // empty row (the tool's `index` is the signed century, with no year 0).
  function lemCenturies(curve) {
    const dated = curve.filter((row) => typeof row.index === "number");
    if (!dated.length) return [];
    const by = new Map(dated.map((row) => [row.index, row]));
    const out = [];
    for (let i = dated[0].index; i <= dated[dated.length - 1].index; i++) {
      if (i === 0) continue;
      out.push(by.get(i) || { index: i, century: (i < 0 ? -i : i) + lemOrdinal(Math.abs(i)) + " c. " + (i < 0 ? "BCE" : "CE"),
                              empty: true });
    }
    return out;
  }

  function lemOrdinal(n) {
    const tens = n % 100;
    if (tens >= 11 && tens <= 13) return "th";
    return { 1: "st", 2: "nd", 3: "rd" }[n % 10] || "th";
  }

  function lemRoute(params, changes) {
    const values = { w: params.get("w"), lang: params.get("lang"), view: params.get("view") };
    return route("lemma", Object.assign(values, changes));
  }

  async function lemmaScreen(params) {
    setNav("lemma");
    clear(main);
    const word = el("input", { class: "q text", name: "w", value: params.get("w") || "", "aria-label": "Lemma or form",
                               placeholder: "hostis, λόγος, tulit, …" });
    word.dir = "auto";
    const lang = el("input", { name: "lang", value: params.get("lang") || "", placeholder: "language (optional)",
                               "aria-label": "Language" });
    const form = el("form", { class: "ask" }, word, lang, el("button", { type: "submit" }, "Show the lemma"));
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      location.hash = route("lemma", { w: word.value.trim(), lang: lang.value.trim() });
    });
    main.appendChild(form);
    const command = main.appendChild(commandSlot());
    const w = params.get("w");
    if (!w) {
      main.appendChild(noteBlock("Give a lemma (its dictionary form) or any form of it, and, if you know it, its " +
        "language (lat for Latin, grc for Ancient Greek …). The page shows how often the word is attested in each " +
        "century, its spellings, its earliest attestations and the dictionaries that hold it."));
      return;
    }
    const holder = main.appendChild(el("div", {}, el("p", { class: "count" }, "Reading the lemma…")));
    const args = { lemma: w };
    if (params.get("lang")) args.language = params.get("lang");
    const body = await api("lemma", args);
    clear(holder);
    showCommand(command, body.data);
    if (!body.data) { holder.appendChild(body.ok ? noteBlock(body.note || "No answer.") : failure(body)); return; }
    let data = body.data;
    if (data.note && !data.curve) { holder.appendChild(noteBlock(data.note)); return; }
    let typed = null;
    if (data.status === "unattested" && (data.form_of || []).length) {
      typed = data;
      const lemma = await api("lemma", Object.assign({}, args, { lemma: data.form_of[0].lemma }));
      if (lemma.data && lemma.data.status === "ok") { data = lemma.data; showCommand(command, data); }
    }
    const language = params.get("lang") || (data.languages || [])[0];
    holder.appendChild(libText("h1", data.lemma, language));
    if (typed) holder.appendChild(lemFormOf(typed, params));
    if (data.status !== "ok") {
      holder.appendChild(noteBlock("No attestation of " + data.lemma + " as a lemma is held" +
        (params.get("lang") ? " in this language" : "") + ": the library's lemmatized texts do not file a word under it."));
      holder.appendChild(el("p", {}, el("a", { href: route("search", { q: w }) }, "Search the texts for " + w)));
      holder.appendChild(lemDictionaries(data, w));
      return;
    }
    holder.appendChild(lemSummary(data));
    holder.appendChild(lemCurve(data, params));
    if ((data.forms || []).length) holder.appendChild(lemForms(data));
    holder.appendChild(lemDictionaries(data, data.lemma));
    const early = holder.appendChild(el("section", { class: "lem-early" }, el("h2", {}, "Earliest attestations"),
      el("p", { class: "count" }, "Reading the earliest passages…")));
    const more = await api("lemma", Object.assign({}, args, { lemma: data.lemma, earliest: LEMMA_EARLIEST }));
    if (!early.isConnected) return;
    early.replaceWith(lemEarliest(more, data));
  }

  function lemFormOf(typed, params) {
    const [first, ...others] = typed.form_of;
    const p = el("p", { class: "note" }, libText("span", typed.lemma, params.get("lang")), " is not a lemma: it is a form of ",
      libText("b", first.lemma, (first.languages || [])[0]),
      " (" + lemNumber(first.passages) + (first.passages === 1 ? " passage" : " passages") + " spelled so), shown here.");
    if (others.length) {
      p.append(" Also a form of: ");
      others.forEach((c, i) => {
        if (i) p.append(", ");
        p.append(el("a", { href: lemRoute(params, { w: c.lemma }) }, libText("span", c.lemma, (c.languages || [])[0])));
      });
      p.append(".");
    }
    return p;
  }

  function lemSummary(data) {
    const total = (data.curve || []).reduce((sum, row) => sum + lemCount(row), 0);
    const span = data.first
      ? (data.first.century === data.last.century ? "attested in the " + data.first.century + " only"
        : "first attested in the " + data.first.century + (data.first.bases.length ? " (" + data.first.bases.join(", ") + " date)" : "") +
          ", last in the " + data.last.century + (data.last.bases.length ? " (" + data.last.bases.join(", ") + " date)" : ""))
      : "no dated attestation";
    return el("p", { class: "count" }, lemLanguages(data) + " · " + lemNumber(total) + " attesting passages · " + span + ".");
  }

  function lemCurve(data, params) {
    const rows = lemCenturies(data.curve || []);
    const rated = data.denominators === "ok" && rows.some((row) => lemRate(row) !== null);
    const byCount = params.get("view") === "count" || !rated;
    const section = el("section", { class: "lem-curve" }, el("h2", {}, "Attestation by century"));
    if (rated) {
      section.appendChild(el("p", { class: "lem-view" }, "Drawn as: ",
        byCount ? el("a", { href: lemRoute(params, { view: "" }) }, "per million words") : el("b", {}, "per million words"),
        " · ",
        byCount ? el("b", {}, "passages") : el("a", { href: lemRoute(params, { view: "count" }) }, "passages")));
    }
    if (!rows.length) {
      section.appendChild(noteBlock("Every attestation held sits in an undated document; the table below counts them."));
    } else {
      section.appendChild(el("div", { class: "lem-fig" }, lemChart(rows, byCount)));
    }
    section.appendChild(lemTable(data, rated));
    const basis = data.basis;
    section.appendChild(el("p", { class: "lem-basis" },
      "A century is the midpoint of the attesting document's date. " +
      (rated ? "Per million: the lemma's " + (data.unit || "attestations") + " per million lemmatized words of the same " +
        "language and century, every source — compare rates across centuries, not counts. " : "") +
      (basis && basis.dated_share && typeof basis.dated_share.gold === "number"
        ? "Share of the words in dated documents: " + lemNumber(basis.dated_share.gold * 100, 1) + "% (verified annotation)" +
          (typeof basis.dated_share.silver === "number" ? ", " + lemNumber(basis.dated_share.silver * 100, 1) + "% (automatic)" : "") + "."
        : "")));
    return section;
  }

  // The bar chart, drawn by the page; hidden from a screen reader, which
  // reads the table instead.
  function lemChart(rows, byCount) {
    const value = (row) => (row.empty ? 0 : (byCount ? lemCount(row) : (lemRate(row) || 0)));
    const max = Math.max(1, ...rows.map(value));
    const width = LEM.padL + rows.length * LEM.slot + LEM.padR;
    const height = LEM.padT + LEM.h + LEM.padB;
    const base = LEM.padT + LEM.h;
    const svg = svgEl("svg", { width: width, height: height, viewBox: "0 0 " + width + " " + height,
                               class: "lem-chart", "aria-hidden": "true" });
    for (const f of [0, 0.5, 1]) {
      const y = base - f * LEM.h;
      svg.appendChild(svgEl("path", { d: "M" + LEM.padL + "," + y + " L" + (width - LEM.padR) + "," + y,
                                      class: f === 0 ? "axis" : "grid" }));
      svg.appendChild(svgEl("text", { x: LEM.padL - 6, y: y + 4, "text-anchor": "end", class: "tick",
                                      text: lemNumber(max * f, max * f < 10 && f > 0 ? 1 : 0) }));
    }
    svg.appendChild(svgEl("text", { x: 4, y: 12, class: "tick head",
                                    text: byCount ? "passages" : "per million" }));
    rows.forEach((row, i) => {
      const x = LEM.padL + i * LEM.slot + (LEM.slot - LEM.bar) / 2;
      const v = value(row);
      const h = row.empty ? 0 : Math.max(v > 0 ? 2 : 0, (v / max) * LEM.h);
      if (h > 0) {
        const bar = svgEl("rect", { x: x, y: base - h, width: LEM.bar, height: h, rx: 3, class: "bar" });
        bar.appendChild(svgEl("title", { text: row.century + ": " + lemNumber(lemCount(row)) + " passages" +
          (lemRate(row) !== null ? ", " + lemNumber(lemRate(row), 1) + " per million" : "") }));
        svg.appendChild(bar);
      }
      const label = svgEl("text", { x: x + LEM.bar / 2, y: base + 12, class: "tick", "text-anchor": "end",
                                    transform: "rotate(-45 " + (x + LEM.bar / 2) + " " + (base + 12) + ")",
                                    text: row.century.replace(" c.", "") });
      svg.appendChild(label);
    });
    return svg;
  }

  function lemTable(data, rated) {
    const head = ["Century", "Passages (verified)", "Passages (automatic)"];
    if (rated) head.push("Per million words", "Words held");
    const table = el("table", { class: "overview lem-table" },
      el("caption", {}, "The same by century, with the undated attestations last"),
      el("thead", {}, el("tr", {}, head.map((h) => el("th", { scope: "col" }, h)))));
    const tbody = el("tbody", {});
    for (const row of data.curve || []) {
      const cells = [el("th", { scope: "row" }, row.century),
                     el("td", {}, lemNumber(row.gold && row.gold.occurrences)),
                     el("td", {}, lemNumber(row.silver && row.silver.occurrences))];
      if (rated) {
        const words = row.words ? (row.words.gold || 0) + (row.words.silver || 0) : null;
        cells.push(el("td", {}, lemRate(row) === null ? "—" : lemNumber(lemRate(row), 1)), el("td", {}, lemNumber(words)));
      }
      tbody.appendChild(el("tr", {}, cells));
    }
    table.appendChild(tbody);
    return table;
  }

  function lemForms(data) {
    const shown = data.forms.length;
    return el("section", { class: "lem-forms" },
      el("h2", {}, "Spellings"),
      el("p", { class: "count" }, (data.forms_total > shown ? shown + " of " + data.forms_total : String(shown)) +
        (shown === 1 ? " spelling" : " spellings") + " — " + (data.forms_note || "")),
      el("ul", { class: "lem-form-list" }, data.forms.map((f) => el("li", {},
        el("a", { href: route("concord", { q: f.form, lang: (data.languages || [])[0] }) },
           libText("span", f.form, (data.languages || [])[0])),
        " " + lemNumber(f.passages)))));
  }

  function lemDictionaries(data, w) {
    const rows = data.dictionaries || [];
    const section = el("section", { class: "lem-dicts" }, el("h2", {}, "In the dictionaries"));
    if (!rows.length) {
      section.appendChild(noteBlock("No dictionary the library holds has an entry under this word."));
      return section;
    }
    const list = el("ul", {});
    for (const row of rows) {
      const href = route("define", { w: row.headword || w, lang: row.language });
      list.appendChild(el("li", {},
        el("a", { href: href }, row.title || row.dictionary),
        " — ", libText("span", row.headword || w, row.language),
        row.gloss ? " “" + row.gloss + "”" : "",
        row.entries > 1 ? " · " + row.entries + " entries" : "",
        " · ", row.language_name || "language code " + row.language,
        " ", licenceChip(row)));
    }
    section.appendChild(list);
    return section;
  }

  function lemEarliest(body, data) {
    const section = el("section", { class: "lem-early" }, el("h2", {}, "Earliest attestations"));
    if (!body.data) { section.appendChild(body.ok ? noteBlock(body.note || "No answer.") : failure(body)); return section; }
    const rows = body.data.earliest || [];
    if (!rows.length) {
      section.appendChild(noteBlock("No dated passage attesting this lemma can be shown here."));
      return section;
    }
    section.appendChild(el("p", { class: "count" }, "The " + rows.length + " oldest passages, by the date of their " +
      "document" + (body.data.earliest_undated ? "; " + lemNumber(body.data.earliest_undated) +
      " more sit in undated documents" : "") + "."));
    if (body.data.earliest_undated_note) section.appendChild(noteBlock("Why the table differs: " + body.data.earliest_undated_note + "."));
    const list = el("ol", { class: "lem-early-list" });
    for (const row of rows) {
      const date = row.date && row.date.span ? row.date.span + (row.date.basis ? " (" + row.date.basis + ")" : "") : "undated";
      list.appendChild(el("li", { class: "card" },
        el("p", { class: "meta" }, el("b", {}, date), " · ", readLink(row.urn, row.title || row.document || "Read the passage"),
           row.source ? " · " + row.source : "",
           row.tier && row.tier !== "gold" ? el("span", { class: "chip", title: "automatic lemmatization: check the reading" },
             "automatic") : ""),
        labelStrip(row),
        marked(row.snippet || "", row.language)));
    }
    section.appendChild(list);
    if (rows.some((row) => row.tier && row.tier !== "gold")) {
      section.appendChild(noteBlock("Passages marked automatic rest on automatic lemmatization: check the reading " +
        "before citing one as an early attestation."));
    }
    return section;
  }

  // -- Witnesses ------------------------------------------------------------------
  //
  // One reference of an aligned work (MARK 4.14, PSA 22.1, KOKIN 2, a
  // chapter such as JON 1) across every witness the library holds, as a
  // synopsis table: one row per witness that has the reference — its name,
  // its label strip (language by name, date, kind, place, licence) and its
  // text — and the witnesses with nothing there counted in one sentence,
  // never listed. Under it the verse's cognates (the cognates tool: words of
  // different witnesses that descend from one reconstructed root) and a form
  // for the renderings of a lemma across the witnesses (the align tool's
  // `renderings`). Everything drawn comes from the tools' records.

  // The cognate sets the screen asks for (the tool's ceiling is 50).
  const ALN_COGNATES = 20;

  async function alignScreen(params) {
    setNav("align");
    main.classList.add("wide");
    clear(main);
    const ref = el("input", { class: "q", name: "ref", value: params.get("ref") || "", "aria-label": "Reference",
                              placeholder: "MARK 4.14, PSA 22.1, KOKIN 2, JON 1, …" });
    const work = el("input", { name: "work", value: params.get("work") || "", "aria-label": "Work",
                               placeholder: "work (optional): nt, psalms, …" });
    const form = el("form", { class: "ask" }, ref, work, el("button", { type: "submit" }, "Show the witnesses"));
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      location.hash = route("align", { ref: ref.value.trim(), work: work.value.trim() });
    });
    main.appendChild(form);
    const command = main.appendChild(commandSlot());
    const asked = params.get("ref");
    const lemma = params.get("lemma");
    let workId = params.get("work");
    if (!asked && !lemma) {
      main.appendChild(noteBlock("Give a reference of a work the library holds in several witnesses: a verse of " +
        "the New Testament (MARK 4.14), a psalm (PSA 22.1), a poem of the Kokinshū (KOKIN 2), or a whole chapter " +
        "(JON 1). Each witness that has it is shown in its own row with its language, date and text; the verse's " +
        "cognates follow, and below them how each witness renders a word. When more than one work holds the " +
        "reference, name the work (nt for the New Testament)."));
      main.appendChild(alnRenderingsForm(params, [], workId));
      return;
    }
    const holder = main.appendChild(el("div", {}));
    let labels = [];
    if (asked) {
      holder.appendChild(el("p", { class: "count" }, "Reading the witnesses…"));
      const args = { ref: asked };
      if (workId) args.work = workId;
      const body = await api("align", args);
      clear(holder);
      showCommand(command, body.data);
      if (!body.data) { holder.appendChild(body.ok ? noteBlock(body.note || "No answer.") : failure(body)); return; }
      const data = body.data;
      workId = data.work || workId;
      holder.appendChild(alnSynopsis(data));
      labels = alnLabels(data);
      const where = data.ref || data.query;
      const cognates = holder.appendChild(el("section", { class: "aln-section" },
        el("h2", {}, "Cognates in " + where), el("p", { class: "count" }, "Walking the roots…")));
      alnCognates(cognates, where, workId);
    }
    holder.appendChild(alnRenderingsForm(params, labels, workId));
    if (lemma) {
      const section = holder.appendChild(el("section", { class: "aln-section" }));
      const slot = section.appendChild(commandSlot());
      const box = section.appendChild(el("div", {}, el("p", { class: "count" }, "Reading the lemmas of every witness…")));
      const args = { renderings: lemma };
      if (workId) args.work = workId;
      if (params.get("base")) args.base = params.get("base");
      const answer = await api("align", args);
      clear(box);
      showCommand(slot, answer.data);
      if (!answer.data) { box.appendChild(answer.ok ? noteBlock(answer.note || "No answer.") : failure(answer)); return; }
      box.appendChild(alnRenderings(answer.data));
    }
  }

  // The witness names a synopsis holds, offered in the base box of the
  // renderings form.
  function alnLabels(data) {
    const columns = (data.witnesses || []).concat(...(data.refs || []).map((group) => group.witnesses || []));
    return Array.from(new Set(columns.map((witness) => witness.label)));
  }

  // The synopsis: one table per reference (a chapter or range gives one
  // per verse), each with a caption, column headers and the witness's name
  // as its row header; the absent witnesses counted under it.
  function alnSynopsis(data) {
    const wrap = el("div", {});
    const range = data.type === "alignment_range";
    const groups = range ? (data.refs || []) : [{ ref: data.ref, witnesses: data.witnesses || [] }];
    const absent = data.absent_counts ? data.absent_counts.total || 0 : 0;
    wrap.appendChild(el("h1", {}, (data.ref || data.query) + " — " + (data.title || data.work)));
    if (range) {
      wrap.appendChild(el("p", { class: "count" }, groups.length + " references in order" +
        (data.truncated ? ", the first " + data.shown_refs + " of " + data.total_refs + ": narrow the range to see the rest" : "") + "."));
    }
    for (const group of groups) {
      const rows = (group.witnesses || []).filter((witness) => witness.status === "ok" || witness.status === "withheld");
      const attesting = rows.filter((witness) => witness.status === "ok").length;
      const total = (group.witnesses || []).length + absent;
      if (!rows.length) {
        wrap.appendChild(el("p", { class: "count" }, group.ref + ": none of the " + dscNumber(total) + " witnesses has it."));
        continue;
      }
      const table = el("table", { class: "syn" },
        el("caption", {}, group.ref + ": " + attesting + " of " + dscNumber(total) + " witnesses have it"),
        el("thead", {}, el("tr", {}, el("th", { scope: "col" }, "Witness"),
                                     el("th", { scope: "col" }, "Language and date"), el("th", { scope: "col" }, "Text"))));
      const tbody = table.appendChild(el("tbody", {}));
      for (const witness of rows) {
        const text = el("td", { class: "syn-text" });
        if (witness.status === "withheld") {
          text.appendChild(el("span", { class: "count" }, "Not shown here: its licence (" + witness.license_class +
            ") keeps it to private research."));
        }
        for (const sentence of witness.sentences || []) {
          const line = el("div", { class: "syn-line" }, libText("span", sentence.text, witness.language), " ",
                          readLink(sentence.urn, "Read"));
          const covers = (sentence.refs || []).filter((r) => r !== group.ref);
          if (covers.length) line.appendChild(el("span", { class: "count" }, " (the sentence runs on into " + covers.join(", ") + ")"));
          if (sentence.native_ref) line.appendChild(el("span", { class: "count" }, " (" + sentence.native_ref + " in its own numbering)"));
          text.appendChild(line);
        }
        tbody.appendChild(el("tr", {},
          el("th", { scope: "row" }, witness.label, present(witness.title) && witness.title !== witness.label
            ? el("span", { class: "syn-title" }, witness.title) : null),
          el("td", { class: "labels-cell" }, labelStrip(witness)), text));
      }
      wrap.appendChild(table);
    }
    if (absent) wrap.appendChild(noteBlock(alnAbsent(data.absent_counts, range)));
    return wrap;
  }

  // The witnesses with nothing at the reference, in one sentence.
  function alnAbsent(counts, range) {
    const parts = [];
    if (counts.not_attested) parts.push(dscNumber(counts.not_attested) + " do not have it");
    if (counts.not_synced) parts.push(dscNumber(counts.not_synced) + " are named but not yet in the library");
    return dscNumber(counts.total) + (counts.total === 1 ? " further witness" : " further witnesses") +
      " of this work hold nothing " + (range ? "in this range" : "at this reference") +
      (parts.length ? " (" + parts.join("; ") + ")" : "") + ": they are counted here, not listed.";
  }

  // The verse's cognates: each root with the words of the witnesses that
  // descend from it, the dictionary's shelf named; asked once the
  // synopsis is drawn.
  async function alnCognates(section, target, work) {
    const args = { target: target, limit: ALN_COGNATES };
    if (work) args.work = work;
    const body = await api("cognates", args);
    section.querySelectorAll("p.count").forEach((p) => p.remove());
    const slot = commandSlot();
    section.appendChild(slot);
    showCommand(slot, body.data);
    if (!body.data) { section.appendChild(body.ok ? noteBlock(body.note || "No answer.") : failure(body)); return; }
    const data = body.data;
    const groups = data.groups || [];
    const suppressed = data.suppressed_common_word_hits || 0;
    if (!groups.length) {
      section.appendChild(noteBlock("No two witnesses here use words that a dictionary the library holds traces to " +
        "one reconstructed root." + (suppressed ? " " + suppressed + " matches on very common words are left out." : "") +
        " Few words are traced so far, so this is no sign that the words are unrelated."));
      return;
    }
    section.appendChild(el("p", { class: "count" }, (data.total > groups.length
      ? "The first " + groups.length + " of " + data.total + " roots"
      : groups.length + (groups.length === 1 ? " root" : " roots")) + " met by words of two or more languages" +
      (suppressed ? "; " + suppressed + " matches on very common words left out" : "") + "."));
    section.appendChild(noteBlock("A reconstructed root, as an etymological dictionary the library holds gives it, with " +
      "the words of each witness that descend from it. A Germanic root met by a Slavic word is likely a borrowing, " +
      "not common descent; a word the dictionary marks as borrowed says so."));
    const table = el("table", { class: "syn" },
      el("caption", {}, "Roots shared by the witnesses of " + target),
      el("thead", {}, el("tr", {}, el("th", { scope: "col" }, "Root"), el("th", { scope: "col" }, "Words in the witnesses"))));
    const tbody = table.appendChild(el("tbody", {}));
    for (const group of groups) {
      const root = group.root || {};
      const words = el("ul", { class: "syn-words" }, (group.witnesses || []).map((word) => el("li", {},
        languageLabel(word), " ",
        el("a", { href: route("define", { w: word.lemma, lang: word.language }) }, libText("span", word.lemma, word.language)),
        present(word.surfaces) && !(word.surfaces.length === 1 && word.surfaces[0] === word.lemma)
          ? el("span", { class: "count" }, " — written " + word.surfaces.join(", ")) : null,
        word.borrowed ? el("span", { class: "chip" }, "borrowed") : null)));
      tbody.appendChild(el("tr", {},
        el("th", { scope: "row" }, libText("span", root.headword, null, "it"),
           el("span", { class: "syn-title" }, (root.shelf_name || root.shelf || "") + (root.gloss ? " — “" + root.gloss + "”" : "")),
           group.ref !== target ? el("span", { class: "syn-title" }, group.ref) : null),
        el("td", {}, words)));
    }
    section.appendChild(table);
  }

  // The renderings form: a lemma of the base witness, and the base.
  function alnRenderingsForm(params, labels, work) {
    const lemma = el("input", { class: "q text", name: "lemma", value: params.get("lemma") || "",
                                "aria-label": "Lemma", placeholder: "a word of the base witness: λόγος" });
    lemma.dir = "auto";
    const list = el("datalist", { id: "aln-bases" }, labels.map((label) => el("option", { value: label })));
    const base = el("input", { name: "base", value: params.get("base") || "", list: "aln-bases", "aria-label": "Base witness",
                               placeholder: "base witness (optional)" });
    const form = el("form", { class: "ask" }, lemma, base, list, el("button", { type: "submit" }, "Show the renderings"));
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      location.hash = route("align", { ref: params.get("ref"), work: work || params.get("work"),
                                       lemma: lemma.value.trim(), base: base.value.trim() });
    });
    return el("section", { class: "aln-section" }, el("h2", {}, "How each witness renders a word"),
      el("p", { class: "sub" }, "A dictionary form (lemma) of the base witness — the first one, unless you name another. " +
        "For each other witness: the lemmas standing in the same verses across the whole work, the true " +
        "rendering usually first."), form);
  }

  // How each witness renders the lemma: one row per witness, its lemmas in
  // the same verses with the verses each shares and the Dice score.
  function alnRenderings(data) {
    const wrap = el("div", {});
    wrap.appendChild(el("h2", {}, "How each witness renders ", libText("span", data.lemma, data.base_language)));
    wrap.appendChild(el("p", { class: "sub" }, "The base, " + data.base +
      (data.base_language_name ? " (" + data.base_language_name + ")" : "") + ", has " + data.lemma + " in " +
      dscNumber(data.verses) + (data.verses === 1 ? " verse" : " verses") + ". The witnesses are aligned verse by verse, " +
      "not word by word: the score (Dice, 1.00 = exactly the same verses) ranks each lemma by how closely its " +
      "verses match those of " + data.lemma + "."));
    const witnesses = data.witnesses || [];
    if (witnesses.length) {
      const table = el("table", { class: "syn" },
        el("caption", {}, "The renderings of " + data.lemma + " in " + (data.title || data.work)),
        el("thead", {}, el("tr", {}, el("th", { scope: "col" }, "Witness"), el("th", { scope: "col" }, "Language"),
                                     el("th", { scope: "col" }, "Verses it holds"),
                                     el("th", { scope: "col" }, "Lemmas in the same verses"))));
      const tbody = table.appendChild(el("tbody", {}));
      for (const witness of witnesses) {
        const lemmas = el("td", {});
        if (witness.status === "withheld") {
          lemmas.appendChild(el("span", { class: "count" }, "Not shown here: its licence (" + witness.license_class +
            ") keeps it to private research."));
        } else {
          lemmas.appendChild(el("ol", { class: "syn-words" }, (witness.renderings || []).map((row) => el("li", {},
            el("a", { href: route("concord", { q: row.lemma, mode: "lemma", lang: witness.language }) },
               libText("span", row.lemma, witness.language)),
            el("span", { class: "count" }, " — " + dscNumber(row.verses) + (row.verses === 1 ? " verse" : " verses") +
               ", Dice " + Number(row.dice).toFixed(2))))));
        }
        tbody.appendChild(el("tr", {}, el("th", { scope: "row" }, witness.label),
          el("td", { class: "labels-cell" }, languageLabel(witness)),
          el("td", {}, witness.status === "withheld" ? "—" : dscNumber(witness.shared) + " of " + dscNumber(data.verses)),
          lemmas));
      }
      wrap.appendChild(table);
    }
    const counts = data.absent_counts || {};
    if (counts.total) {
      const parts = [];
      if (counts.no_lemmas) parts.push(dscNumber(counts.no_lemmas) + " store no lemmas");
      if (counts.not_synced) parts.push(dscNumber(counts.not_synced) + " are not yet in the library");
      if (counts.no_shared) parts.push(dscNumber(counts.no_shared) + " hold none of these verses");
      wrap.appendChild(noteBlock(dscNumber(counts.total) + (counts.total === 1 ? " witness gives" : " witnesses give") +
        " no renderings (" + parts.join("; ") + "): counted here, not listed."));
    }
    return wrap;
  }

  // -- Cards: places, people, languages, holdings --------------------------------
  //
  // One screen per card, each a function of the address's own parameters,
  // so any link (or a box that routes anything) opens it:
  //   placeScreen      #place?q=      a place id, ref or exact name (nabu_place)
  //   entityScreen     #entity?name=&also=&source=   passages naming someone (nabu_entity), the
  //                                                  person records of the name (nabu_person)
  //   languageScreen   #language?code=               one language's card (nabu_language)
  //   languagesScreen  #languages?filter=&all=       the held languages (nabu_language, list)
  //   holdingsScreen   #holdings?filter=             every source by heading (nabu_list, sources)
  //   kindsScreen      #kinds?class=                 the kinds of text, a class's sources (nabu_kind)
  //   sourceScreen     #source?slug=&offset=         a source's card and documents (nabu_list, card)
  // Each draws only what its tool gives; the links between them carry the
  // same words the tools take.

  const CARD_DOCUMENTS = 50;

  function placeHref(query) { return route("place", { q: query }); }
  function languageHref(code) { return route("language", { code: code }); }
  function sourceHref(slug) { return route("source", { slug: slug }); }

  // The Read panel's place lines: the findspot the gazetteer resolves (a
  // link to its card), else the place the record names, linked where it
  // carries a gazetteer reference the place card opens.
  function placeLines(data) {
    const spot = data.findspot;
    if (spot && present(spot.pleiades_id)) {
      return [el("p", {}, el("a", { href: placeHref(String(spot.pleiades_id)) }, spot.title || "Pleiades " + spot.pleiades_id))];
    }
    const line = data.timeline && typeof data.timeline === "object" ? data.timeline : {};
    const name = rolePlace(line);
    const ref = String(line.place_ref || "").split(/[\s|;,]+/)
      .find((token) => /^[a-z]+:[^\s]+$/.test(token) && !/^https?:/.test(token)) ||
      ((String(line.place_ref || "").match(/pleiades\.stoa\.org\/places\/(\d+)/) || [])[1]);
    if (!present(name) && !ref) return [];
    return [el("p", {}, ref ? el("a", { href: placeHref(ref) }, name || ref) : name)];
  }

  function cardNumber(n) {
    return typeof n === "number" ? n.toLocaleString("en-US") : String(n == null ? "" : n);
  }

  // A one-field form for a card screen: input name, label, placeholder,
  // the button's word, and the screen it routes to.
  function cardForm(screen, name, label, placeholder, value, button, extra) {
    const input = el("input", { class: "q text", name: name, value: value || "", "aria-label": label,
                                placeholder: placeholder });
    input.dir = "auto";
    const form = el("form", { class: "ask", role: "search" }, input, ...(extra || []),
                    el("button", { type: "submit" }, button));
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      const values = {};
      form.querySelectorAll("input").forEach((field) => { values[field.name] = field.value.trim(); });
      location.hash = route(screen, values);
    });
    return form;
  }

  // A definition list of the fields present: [[term, value or node], …].
  function factList(rows) {
    const list = el("dl", { class: "facts" });
    for (const [term, value] of rows) {
      if (!present(value)) continue;
      list.append(el("dt", {}, term), el("dd", {}, value));
    }
    return list;
  }

  // A small table by century: [[label, count]], with a caption.
  function centuryTable(caption, rows, unit) {
    const table = el("table", { class: "syn card-table" }, el("caption", {}, caption),
      el("thead", {}, el("tr", {}, el("th", { scope: "col" }, "Century"), el("th", { scope: "col" }, unit))));
    const body = el("tbody");
    for (const [label, n] of rows) body.appendChild(el("tr", {}, el("th", { scope: "row" }, label), el("td", {}, cardNumber(n))));
    table.appendChild(body);
    return table;
  }

  // -- Place ---------------------------------------------------------------------------

  async function placeScreen(params) {
    setNav("place");
    clear(main);
    const q = params.get("q");
    main.appendChild(cardForm("place", "q", "Place", "Lilybaeum, 462281, tm:2788, cigs:GIR", q, "Open"));
    const command = main.appendChild(commandSlot());
    if (!q) {
      main.appendChild(noteBlock("A place by its exact name in the gazetteer (Segesta, not Seges), its Pleiades " +
        "number, or a reference from another gazetteer (tm:2788, cigs:GIR). The card counts the documents found " +
        "or written there, source by source and century by century."));
      return;
    }
    const holder = main.appendChild(el("div", {}, el("p", { class: "count" }, "Opening…")));
    const body = await api("place", { query: q });
    clear(holder);
    showCommand(command, body.data);
    if (!body.data) { holder.appendChild(failure(body)); return; }
    const cards = body.data.cards || [];
    if (cards.length > 1) holder.appendChild(el("p", { class: "count" }, cards.length + " places carry this name."));
    for (const card of cards) holder.appendChild(placeCard(card));
    if (Array.isArray(body.data.unlinked) && body.data.unlinked.length) {
      holder.appendChild(el("section", { class: "card-section" },
        el("h2", {}, "Mentioned without an identifier"),
        el("p", { class: "note" }, "Documents whose recorded findspot names “" + body.data.unlinked_term +
          "” but carry no gazetteer number; counted apart, never added to the place's own documents."),
        sourceCountList(body.data.unlinked)));
    }
  }

  function placeCard(card) {
    const title = card.title || card.ref || card.pleiades_id;
    const ref = card.ref || (card.pleiades_id ? "pleiades:" + card.pleiades_id : null);
    const point = typeof card.lat === "number" && typeof card.lon === "number"
      ? card.lat.toFixed(2) + ", " + card.lon.toFixed(2) : null;
    const periods = Array.isArray(card.time_periods) && card.time_periods.length
      ? (card.time_periods.length === 1 ? card.time_periods[0]
        : card.time_periods[0] + " … " + card.time_periods[card.time_periods.length - 1]) : null;
    const uri = card.attribution && card.attribution.uri;
    const sameAs = Array.isArray(card.equivalences) && card.equivalences.length
      ? el("span", {}, card.equivalences.flatMap((other, i) => [i ? " · " : "", el("a", { href: placeHref(other) }, other)]))
      : null;
    const section = el("article", { class: "card place-card" },
      el("h1", {}, title),
      factList([
        ["Gazetteer", ref ? el("span", {}, ref, uri ? " · " : "", uri ? el("a", { href: uri, rel: "noreferrer" }, uri) : "") : null],
        ["Also known as", sameAs],
        ["Kind of place", Array.isArray(card.place_types) ? card.place_types.join(" · ") : null],
        ["Periods", periods],
        ["Point", point],
        ["Credit", card.attribution ? (card.attribution.license || card.attribution.source) : null]
      ]),
      card.note ? noteBlock(card.note) : null);
    const total = (card.holdings || []).reduce((n, row) => n + row.documents, 0);
    const axis = (card.axis_holdings || []).reduce((n, row) => n + row.documents, 0);
    section.appendChild(el("h2", {}, "Documents here"));
    if (!total && !axis) section.appendChild(el("p", { class: "count" }, "No document held carries this place."));
    if (total) {
      section.append(el("p", { class: "count" }, cardNumber(total) + " documents whose source records this place by its number"),
                     sourceCountList(card.holdings));
    }
    if (axis) {
      section.append(el("p", { class: "count" }, cardNumber(axis) + " documents placed here by their source or by a matching decision"),
                     axisCountList(card.axis_holdings));
    }
    if (Array.isArray(card.centuries) && card.centuries.length) {
      section.appendChild(centuryTable("Documents by century (each at its earliest date)",
        card.centuries.map((row) => [row.label, row.documents]), "Documents"));
    }
    if (card.undated) section.appendChild(el("p", { class: "count" }, cardNumber(card.undated) + " undated"));
    if (ref) {
      section.appendChild(el("p", {}, el("a", { href: route("search", { place: ref }) }, "Search the texts found or written here →")));
    }
    return section;
  }

  // The axis rows, each naming the documents the place holds in another
  // role ("of these, 12 — the sender's place").
  function axisCountList(rows) {
    return el("ul", { class: "copies" }, (rows || []).map((row) => {
      const roles = Array.isArray(row.roles) && row.roles.length
        ? " (of these, " + row.roles.map((r) => cardNumber(r.documents) + " — " + r.label).join(", ") + ")" : "";
      return el("li", {}, el("a", { href: sourceHref(row.source) }, row.source), " — " + cardNumber(row.documents) + roles);
    }));
  }

  function sourceCountList(rows) {
    return el("ul", { class: "copies" }, (rows || []).map((row) =>
      el("li", {}, el("a", { href: sourceHref(row.source) }, row.source), " — " + cardNumber(row.documents))));
  }

  // -- People (passages naming someone) ------------------------------------------------

  async function entityScreen(params) {
    setNav("entity");
    clear(main);
    const name = params.get("name");
    const also = el("label", { class: "inline" }, "Also as ",
      el("input", { name: "also", value: params.get("also") || "", placeholder: "croesus, other forms", size: 18 }));
    const source = el("label", { class: "inline" }, "Source ",
      el("input", { name: "source", value: params.get("source") || "", placeholder: "slug", size: 10 }));
    main.appendChild(cardForm("entity", "name", "Name", "Κροῖσος, Croesus, Esarhaddon", name, "Find", [also, source]));
    const command = main.appendChild(commandSlot());
    if (!name) {
      main.appendChild(noteBlock("A person's or a place's name as written in one language, three letters or more: " +
        "every passage that names it, counted exactly — the names an edition marks, every form a lemmatized " +
        "text gives the name, and the listed forms elsewhere. Another script or language is another name: add " +
        "it under “Also as”, separated by commas."));
      return;
    }
    const args = { name: name, limit: 30 };
    const others = (params.get("also") || "").split(",").map((s) => s.trim()).filter(present);
    if (others.length) args.also = others;
    if (params.get("source")) args.source = params.get("source");
    const holder = main.appendChild(el("div", {}, el("p", { class: "count" }, "Counting…")));
    // The passages naming it (nabu_entity) and the person records of the
    // name (nabu_person, `nabu person NAME`), asked together.
    const [body, persons] = await Promise.all([api("entity", args), api("person", { name: name, limit: PERSON_CARDS })]);
    clear(holder);
    showCommand(command, body.data);
    if (!body.data) { holder.appendChild(failure(body)); return; }
    const records = personRecords(persons.data, name);
    // The person records drawn in full stand in for the passage card's short list of them.
    holder.appendChild(entityCard(body.data, { people: !records }));
    if (records) holder.appendChild(records);
    const works = await authorWorks(name);
    if (works) holder.appendChild(works);
  }

  // The person records shown at once (homonyms; the total is said beside).
  const PERSON_CARDS = 10;

  // The person records of a name (the person tool: `nabu person NAME`):
  // each authority's card with its names, years, dynasty, its own fields
  // and the texts it cites (a held one opens in Read), then the
  // catalogue's mentions of the name. Nothing when no record and no
  // mention names it.
  function personRecords(data, name) {
    if (!data || data.type !== "person") return null;
    const cards = data.cards || [];
    const mentions = data.mentions || [];
    if (!cards.length && !mentions.length) return null;
    const section = el("section", { class: "card-section" });
    if (cards.length) {
      section.appendChild(el("h2", {}, "Person records of " + name));
      for (const card of cards) section.appendChild(personCard(card));
      if (present(data.note)) section.appendChild(el("p", { class: "count" }, data.note[0].toUpperCase() + data.note.slice(1) + "."));
    }
    if (mentions.length) {
      section.append(el("h2", {}, "In the catalogue"),
        el("p", { class: "count" }, "Values of the documents' own records that name " + name +
          " (" + (data.mentions_note || "catalogue values, not persons") + ")."),
        el("ul", { class: "copies" }, mentions.map((mention) =>
          el("li", {}, libText("span", mention.value, null), " [" + mention.facet + "] — ",
             ...(mention.sources || []).flatMap((row, i) => [i ? " · " : "",
               el("a", { href: sourceHref(row.source) }, row.source), " " + cardNumber(row.documents)])))));
      if (data.mentions_truncated) section.appendChild(el("p", { class: "count" }, "More catalogue values: narrow the name."));
    }
    return section;
  }

  function personCard(card) {
    const years = [card.birth_year, card.death_year].filter((y) => typeof y === "number");
    const dates = years.length === 2 ? dateLabel({ not_before: years[0], not_after: years[1] })
      : typeof card.birth_year === "number" ? "born " + year(card.birth_year)
        : typeof card.death_year === "number" ? "died " + year(card.death_year)
          : typeof card.index_year === "number" ? "indexed at " + year(card.index_year) : null;
    const attributes = card.attributes && typeof card.attributes === "object"
      ? Object.entries(card.attributes).map(([key, value]) => key.replace(/_/g, " ") + ": " + value).join(" · ") : null;
    const texts = card.texts || [];
    return el("article", { class: "card" },
      el("p", {}, libText("b", [card.name_han, card.name].filter(present).join(" · "), null), " ",
         el("span", { class: "chip" }, card.ref || card.authority + ":" + card.person_id)),
      factList([
        ["Dates", dates],
        ["Dynasty", [card.dynasty_han, card.dynasty].filter(present).join(" ") || null],
        ["Female", card.female ? "yes" : null],
        ["The record's fields", attributes],
        ["Other records", present(card.refs) ? String(card.refs) : null]
      ]),
      texts.length ? el("p", { class: "count" }, "Texts it cites: " + cardNumber(card.texts_total) + ", " +
        cardNumber(card.texts_held) + " held") : null,
      texts.length ? el("ul", { class: "copies" }, texts.map((text) => el("li", {},
        text.urn ? readLink(text.urn, text.title || text.publication) : libText("span", text.publication, null),
        text.urn && text.title && text.publication !== text.title ? " — " + text.publication : "",
        text.withheld ? " (held under a " + text.withheld + " licence, not shown)" : "",
        text.source ? el("span", { class: "count" }, " · " + text.source) : null))) : null);
  }

  // The works the library holds by an author of this name (the works
  // route: the list tool's works of an author) — a work held once opens
  // in Read; nothing when the name is no author's.
  async function authorWorks(name) {
    const body = await api("works", { author: name, limit: 20 });
    const rows = body.data && Array.isArray(body.data.rows) ? body.data.rows : [];
    if (!rows.length) return null;
    return el("section", { class: "card-section" }, el("h2", {}, "Works by " + name + " held"),
      el("ul", { class: "copies" }, rows.map((row) => {
        const title = row.title || row.key;
        const opened = String(row.key || "").startsWith("urn:") ? readLink(row.key, title) : libText("span", title, row.language);
        return el("li", {}, opened, row.author && row.match !== "exact" ? " — " + row.author : "",
                  " · " + cardNumber(row.documents) + (row.documents === 1 ? " copy" : " copies"));
      })),
      present(body.data.note) ? el("p", { class: "count" }, body.data.note) : null);
  }

  function entityCard(data, options) {
    const showPeople = !options || options.people !== false;
    const lanes = data.lanes || {};
    const wrap = el("div", { class: "entity" },
      el("h1", {}, (data.names || []).join(" · ")),
      el("p", { class: "count" }, cardNumber(data.total) + " passages in " + cardNumber(data.documents_total) +
        " documents" + (data.withheld ? " · " + cardNumber(data.withheld) + " more under a private licence, not shown" : "")),
      factList([
        ["Marked by the edition", present(lanes.marked) ? cardNumber(lanes.marked) + " passages" : null],
        ["By lemma", present(lanes.lemma) ? cardNumber(lanes.lemma) + " passages" +
          (Array.isArray(lanes.lemma_sources) && lanes.lemma_sources.length ? " (" + lanes.lemma_sources.join(", ") + ")" : "") : null],
        ["By the listed forms", present(lanes.form) ? cardNumber(lanes.form) + " passages" : null],
        ["Forms", Array.isArray(data.forms) && data.forms.length
          ? libText("span", data.forms.join(", ") + (data.forms_clipped ? " …" : ""), null) : null]
      ]),
      present(data.covers) ? el("p", { class: "note" }, "Covers: " + data.covers) : null,
      present(data.cannot_cover) ? el("p", { class: "note" }, "Cannot cover: " + data.cannot_cover) : null);
    if (showPeople && Array.isArray(data.people) && data.people.length) {
      wrap.append(el("h2", {}, "People of this name in the held person records"),
        el("ul", { class: "copies" }, data.people.map((person) =>
          el("li", {}, libText("span", [person.name_han, person.name].filter(present).join(" · "), null),
             " — " + entityLifeDates(person) + (person.dynasty ? " · " + person.dynasty : "") + " · ",
             el("span", { class: "count" }, person.authority + ":" + person.person_id)))));
    }
    if (Array.isArray(data.documents) && data.documents.length) {
      wrap.append(el("h2", {}, "Documents naming it most"),
        el("ul", { class: "copies" }, data.documents.map((doc) =>
          el("li", {}, readLink(doc.urn, doc.title || doc.urn), " — " + cardNumber(doc.passages) + " passages · ",
             el("a", { href: sourceHref(doc.source) }, doc.source)))));
    }
    if (Array.isArray(data.passages) && data.passages.length) {
      wrap.appendChild(el("h2", {}, "Passages"));
      for (const hit of data.passages) {
        wrap.appendChild(el("article", { class: "card" },
          el("div", { class: "strip" }, labelStrip(hit)),
          libText("p", hit.text, hit.language),
          el("div", { class: "meta" }, el("a", { href: sourceHref(hit.source) }, hit.source),
             el("span", {}, (hit.lanes || []).join(", ")), readLink(hit.urn, "Read in context →"))));
      }
      if (present(data.note)) wrap.appendChild(el("p", { class: "count" }, data.note));
    }
    return wrap;
  }

  // A person's life dates as the person record states them.
  function entityLifeDates(person) {
    const born = person.birth_year, died = person.death_year;
    if (typeof born === "number" && typeof died === "number") return dateLabel({ not_before: born, not_after: died });
    if (typeof born === "number") return "born " + year(born);
    return "died " + year(died);
  }

  // -- Languages -----------------------------------------------------------------------

  async function languageScreen(params) {
    setNav("languages");
    clear(main);
    const code = params.get("code");
    main.appendChild(cardForm("language", "code", "Language code", "lat, grc, chu, zle-ort", code, "Open"));
    const command = main.appendChild(commandSlot());
    if (!code) {
      main.appendChild(el("p", {}, el("a", { href: route("languages", {}) }, "Every language the library holds →")));
      return;
    }
    const holder = main.appendChild(el("div", {}, el("p", { class: "count" }, "Opening…")));
    const body = await api("language", { code: code });
    clear(holder);
    showCommand(command, body.data);
    if (!body.data) { holder.appendChild(failure(body)); return; }
    holder.appendChild(languageCard(body.data));
  }

  function bandText(stage) {
    if (!Array.isArray(stage.band)) return null;
    const span = dateLabel({ not_before: stage.band[0], not_after: stage.band[1] });
    return span ? (stage.circa ? "ca. " : "") + span : null;
  }

  // The language notes a reader is shown, by kind, with their headings.
  // The others are kept for the record's other readers: a dataset's
  // calibration priors and coordinates, the sources' notes on what they
  // cover and under which licence class, and the stage list the table
  // below already draws.
  const LANGUAGE_READER_NOTES = { period: "Period", scripts: "Scripts" };

  function languageCard(data) {
    const held = data.holdings || {};
    const name = data.name || data.code;
    const descent = Array.isArray(data.descent) && data.descent.length
      ? el("span", {}, data.descent.flatMap((step, i) => [i ? " ← " : "",
          el("a", { href: languageHref(step.code) }, step.name ? step.name + " (" + step.code + ")" : step.code)]))
      : null;
    const familyHint = data.family_hint ? (data.family_hint.name || data.family_hint.code) + " (" + data.family_hint.code + "-…)" : null;
    const wrap = el("div", { class: "language" },
      el("h1", {}, name + (name !== data.code ? " (" + data.code + ")" : "")),
      el("p", { class: "sub" }, labelStrip({ language: data.code, language_name: name, family: data.family_code,
                                             branch: data.branch })),
      factList([
        ["Family", data.family || familyHint],
        ["Descent", descent ? el("span", {}, data.code, " ← ", descent) : null],
        ["Research desks", Array.isArray(data.axes) && data.axes.length ? data.axes.join(", ") : null]
      ]));
    if (present(data.note)) wrap.appendChild(el("p", { class: "lang-note" }, data.note));
    else if (present(data.note_from_family)) {
      wrap.appendChild(el("p", { class: "note" }, "No note of its own; its family's: " + data.note_from_family));
    }
    for (const [kind, text] of Object.entries(data.extras || {})) {
      if (LANGUAGE_READER_NOTES[kind]) wrap.appendChild(el("p", { class: "note" }, LANGUAGE_READER_NOTES[kind] + ": " + text));
    }
    for (const reading of data.readings || []) {
      wrap.appendChild(el("p", { class: "note" }, el("a", { href: sourceHref(reading.source) }, reading.source),
        " files this code as " + (reading.name || reading.lect) + " — the collection's own usage."));
    }
    wrap.appendChild(el("h2", {}, "What the library holds"));
    const counts = [];
    if (held.documents) counts.push(cardNumber(held.documents) + " documents");
    if (held.passages) counts.push(cardNumber(held.passages) + " passages");
    if (held.lemma_rows) counts.push(cardNumber(held.lemma_rows) + " verified lemma rows");
    if (held.automatic_lemma_rows) counts.push(cardNumber(held.automatic_lemma_rows) + " automatic lemma rows");
    if (held.etymology_edges) counts.push(cardNumber(held.etymology_edges) + " etymology links");
    wrap.appendChild(el("p", {}, counts.length ? counts.join(" · ") : "No text, dictionary or etymology link held."));
    wrap.appendChild(el("p", {},
      el("a", { href: route("search", { lang: data.code }) }, "Search its texts →"), "  ",
      el("a", { href: route("define", { lang: data.code }) }, "Look a word up in its dictionaries →")));
    if (Array.isArray(held.dictionaries) && held.dictionaries.length) {
      wrap.append(el("h3", {}, "Dictionaries on its shelf"),
        el("ul", { class: "copies" }, held.dictionaries.map((shelf) =>
          el("li", {}, shelf.title + " — " + cardNumber(shelf.entries) + " entries"))));
    } else if (present(data.dictionary_pointer)) {
      wrap.appendChild(el("p", { class: "note" }, "Dictionary: " + data.dictionary_pointer));
    }
    if (Array.isArray(held.sources) && held.sources.length) {
      wrap.append(el("h3", {}, "Documents by source"), sourceCountList(held.sources));
    }
    wrap.appendChild(stageTable(data));
    return wrap;
  }

  function stageTable(data) {
    const stages = data.stages || [];
    const registers = data.registers || [];
    if (!stages.length && !registers.length) return el("span");
    const table = el("table", { class: "syn card-table" },
      el("caption", {}, "Stages, oldest first, with their dates and the documents filed under each"),
      el("thead", {}, el("tr", {}, el("th", { scope: "col" }, "Stage"), el("th", { scope: "col" }, "Dates"),
         el("th", { scope: "col" }, "Documents"))));
    const body = el("tbody");
    for (const stage of stages) {
      const label = (stage.reconstructed ? "*" : "") + stage.name;
      body.appendChild(el("tr", {},
        el("th", { scope: "row" }, el("a", { href: route("search", { lang: stage.id }) }, label)),
        el("td", {}, bandText(stage) || "—"), el("td", {}, cardNumber(stage.documents))));
    }
    for (const reg of registers) {
      body.appendChild(el("tr", {}, el("th", { scope: "row" }, reg.name + " (register)"), el("td", {}, "—"),
        el("td", {}, cardNumber(reg.documents) + (reg.passages_inside ? " · " + cardNumber(reg.passages_inside) +
          " passages inside documents of other languages" : ""))));
    }
    if (data.unstaged) {
      body.appendChild(el("tr", {}, el("th", { scope: "row" }, "No stage given"), el("td", {}, "—"),
        el("td", {}, cardNumber(data.unstaged))));
    }
    table.appendChild(body);
    return el("section", {}, el("h2", {}, "Stages"), table,
      stages.some((s) => s.reconstructed) ? el("p", { class: "count" }, "* reconstructed, not attested") : null);
  }

  async function languagesScreen(params) {
    setNav("languages");
    clear(main);
    const filter = el("input", { class: "q", name: "filter", value: params.get("filter") || "", "aria-label": "Filter the languages",
                                 placeholder: "a name or a code: greek, lat, slavonic" });
    const all = el("input", { type: "checkbox", name: "all", checked: params.get("all") === "1" });
    const form = el("form", { class: "ask", role: "search" }, filter,
      el("label", { class: "inline" }, all, " also those held only in dictionaries"));
    form.addEventListener("submit", (event) => event.preventDefault());
    main.appendChild(form);
    const command = main.appendChild(commandSlot());
    const holder = main.appendChild(el("div", {}, el("p", { class: "count" }, "Listing…")));
    const body = await api("language", { list: true });
    clear(holder);
    showCommand(command, body.data);
    if (!body.data) { holder.appendChild(failure(body)); return; }
    const rows = body.data.rows || [];
    const count = holder.appendChild(el("p", { class: "count", "aria-live": "polite" }));
    const list = holder.appendChild(el("ul", { class: "lang-list" }));
    const draw = () => {
      const needle = filter.value.trim().toLowerCase();
      const shown = rows.filter((row) => (all.checked || row.documents > 0) &&
        (!needle || row.code.toLowerCase().includes(needle) || String(row.name || "").toLowerCase().includes(needle)));
      clear(list);
      for (const row of shown) {
        const bits = [];
        if (row.documents) bits.push(cardNumber(row.documents) + " documents");
        if (row.lemma_rows) bits.push(cardNumber(row.lemma_rows) + " lemma rows");
        if (row.automatic_lemma_rows) bits.push(cardNumber(row.automatic_lemma_rows) + " automatic lemma rows");
        if (row.dictionaries) bits.push(cardNumber(row.dictionaries) + (row.dictionaries === 1 ? " dictionary" : " dictionaries"));
        list.appendChild(el("li", {}, labelStrip({ language: row.code, language_name: row.name || row.code,
                                                   family: row.family, branch: row.branch }),
          " ", el("span", { class: "urn" }, row.code), " — " + bits.join(" · ")));
      }
      count.textContent = shown.length + " of " + rows.length + " languages" +
        (all.checked ? "" : " with texts (tick the box for those held only in dictionaries)");
      history.replaceState(null, "", route("languages", { filter: filter.value.trim(), all: all.checked ? "1" : "" }));
    };
    filter.addEventListener("input", draw);
    all.addEventListener("change", draw);
    draw();
  }

  // -- Holdings ------------------------------------------------------------------------

  async function holdingsScreen(params) {
    setNav("holdings");
    clear(main);
    const filter = el("input", { class: "q", name: "filter", value: params.get("filter") || "", "aria-label": "Filter the sources",
                                 placeholder: "a source, a language code or a word of its description" });
    const form = el("form", { class: "ask", role: "search" }, filter);
    form.addEventListener("submit", (event) => event.preventDefault());
    main.appendChild(form);
    main.appendChild(el("p", {}, el("a", { href: route("kinds", {}) }, "The kinds of text the library holds →")));
    const command = main.appendChild(commandSlot());
    const holder = main.appendChild(el("div", {}, el("p", { class: "count" }, "Counting…")));
    const body = await api("list", { browse: "sources" });
    clear(holder);
    showCommand(command, body.data);
    if (!body.data) { holder.appendChild(failure(body)); return; }
    const rows = body.data.rows || [];
    const count = holder.appendChild(el("p", { class: "count", "aria-live": "polite" }));
    const groups = holder.appendChild(el("div"));
    const draw = () => {
      const needle = filter.value.trim().toLowerCase();
      const match = (row) => !needle || row.source.toLowerCase().includes(needle) ||
        (row.languages || []).some((code) => code.toLowerCase() === needle) ||
        String(row.description || "").toLowerCase().includes(needle);
      clear(groups);
      let shown = 0;
      for (const group of body.data.groups || []) {
        const members = rows.filter((row) => row.group === group && match(row));
        if (!members.length) continue;
        shown += members.length;
        groups.append(el("h2", {}, group + " (" + members.length + ")"),
                      el("ul", { class: "holdings" }, members.map(holdingRow)));
      }
      count.textContent = shown + " of " + rows.length + " sources";
      history.replaceState(null, "", route("holdings", { filter: filter.value.trim() }));
    };
    filter.addEventListener("input", draw);
    draw();
  }

  // The kinds of text (the kind tool: `nabu kind census`, and `nabu kind
  // census --class CLASS`): every class family with its documents and the
  // sources holding it, beside the documents no class covers; a class
  // opens the sources holding it, and a search of its texts.
  async function kindsScreen(params) {
    setNav("holdings");
    clear(main);
    const klass = params.get("class");
    main.appendChild(el("p", {}, el("a", { href: route("holdings", {}) }, "← Every source the library holds"),
      klass ? [" · ", el("a", { href: route("kinds", {}) }, "Every kind of text")] : null));
    const command = main.appendChild(commandSlot());
    const holder = main.appendChild(el("div", {}, el("p", { class: "count" }, "Counting…")));
    const body = await api("kind", klass ? { class: klass } : {});
    clear(holder);
    showCommand(command, body.data);
    if (!body.data) { holder.appendChild(body.ok ? noteBlock(body.note || "No answer.") : failure(body)); return; }
    holder.appendChild(body.data.type === "kind_class" ? kindClass(body.data) : kindCensus(body.data));
  }

  function kindCensus(data) {
    const wrap = el("div", {}, el("h1", {}, "Kinds of text"),
      el("p", { class: "count" }, cardNumber(data.classified_documents) + " documents carry a kind (" +
        data.classified_share + "%); " + cardNumber((data.unclassified || {}).documents || 0) + " in " +
        cardNumber((data.unclassified || {}).sources || 0) + " sources carry nothing genre-shaped."));
    const rows = data.classes || [];
    if (!rows.length) { wrap.appendChild(noteBlock("No document carries a kind yet.")); return wrap; }
    wrap.appendChild(statTable("Every class, the largest first", ["Kind", "Documents", "Sources", ""],
      rows.map((row) => [el("a", { href: route("kinds", { class: row.class }) }, row.class), row.documents, row.sources,
                         el("a", { href: route("search", { kind: row.class }) }, "search its texts")])));
    const left = [];
    if (data.unknown_documents) left.push(cardNumber(data.unknown_documents) + " documents whose source says it cannot tell");
    if (data.unmapped_documents) left.push(cardNumber(data.unmapped_documents) + " whose source's value awaits a rule");
    if (data.uncovered && data.uncovered.documents) {
      left.push(cardNumber(data.uncovered.documents) + " under " + cardNumber(data.uncovered.values) +
        " values of an open vocabulary no rule covers");
    }
    if (left.length) wrap.appendChild(noteBlock("Not in a class: " + left.join("; ") + "."));
    return wrap;
  }

  function kindClass(data) {
    return el("div", {}, el("h1", {}, "Kind: " + data.class),
      el("p", { class: "count" }, cardNumber(data.documents) + " documents in " + cardNumber((data.rows || []).length) +
        " sources. ", el("a", { href: route("search", { kind: data.class }) }, "Search its texts →")),
      el("ul", { class: "copies" }, (data.rows || []).map((row) =>
        el("li", {}, el("a", { href: sourceHref(row.source) }, row.source), " — " + cardNumber(row.documents) + " documents"))));
  }

  function holdingRow(row) {
    const bits = [];
    if (row.documents) bits.push(cardNumber(row.documents) + " documents");
    if (row.passages) bits.push(cardNumber(row.passages) + " passages");
    if (row.entries) bits.push(cardNumber(row.entries) + " dictionary entries");
    const closed = (row.license_classes || []).length && row.license_classes.every((klass) => withheld.has(klass));
    const name = closed ? el("b", {}, row.source) : el("a", { href: sourceHref(row.source) }, el("b", {}, row.source));
    return el("li", {}, name, " — " + (bits.join(" · ") || "nothing counted"),
      " ", el("span", { class: "chip" }, (row.license_classes || []).join(", ")),
      closed ? el("span", { class: "count" }, " not shown here") : null,
      present(row.description) ? el("p", { class: "count" }, clipText(row.description, 240)) : null);
  }

  function clipText(text, max) {
    const s = String(text);
    return s.length > max ? s.slice(0, max).replace(/\s+\S*$/, "") + " …" : s;
  }

  async function sourceScreen(params) {
    setNav("holdings");
    clear(main);
    const slug = params.get("slug");
    main.appendChild(cardForm("source", "slug", "Source", "perseus-greek, sblgnt, lsj", slug, "Open"));
    const command = main.appendChild(commandSlot());
    if (!slug) {
      main.appendChild(el("p", {}, el("a", { href: route("holdings", {}) }, "Every source the library holds →")));
      return;
    }
    const holder = main.appendChild(el("div", {}, el("p", { class: "count" }, "Opening…")));
    const body = await api("list", { browse: "card", source: slug });
    clear(holder);
    showCommand(command, body.data);
    if (!body.data) { holder.appendChild(failure(body)); return; }
    holder.appendChild(sourceCard(body.data));
    const status = await api("status", { source: slug });
    const row = status.data && Array.isArray(status.data.sources) ? status.data.sources[0] : null;
    if (row) holder.appendChild(sourceStatus(row));
    if (body.data.documents) holder.appendChild(await sourceDocuments(slug, params));
  }

  // The words for the last upstream check's verdict (the status tool's
  // drift: Health::RemoteProbe's drift statuses, or never_probed); any
  // other value is shown as it stands.
  const DRIFT_WORDS = { never_probed: "not checked yet", current: "unchanged since the library read it",
                        behind: "has newer text than the library holds", unpinned: "not pinned to a version",
                        never_synced: "checked, never read", unknown: "could not be compared",
                        frozen: "frozen (no longer updated)", local: "held on this computer only" };

  // A source's status line (the status tool's row): when the library last
  // read it, and what the last check of its upstream found (dates only).
  function sourceStatus(row) {
    const day = (stamp) => (present(stamp) ? String(stamp).slice(0, 10) : null);
    const upstream = row.upstream || {};
    const drift = present(upstream.drift)
      ? DRIFT_WORDS[upstream.drift] || String(upstream.drift).replace(/_/g, " ") : null;
    const parts = [day(row.last_sync_at) ? "Last read from upstream " + day(row.last_sync_at) : "Not read from upstream yet",
                   drift ? "Upstream " + drift + (day(upstream.checked_at) ? " (checked " + day(upstream.checked_at) + ")" : "") : null];
    return el("p", { class: "count source-status" }, parts.filter(present).join(" · ") + ".");
  }

  function sourceCard(data) {
    const counts = [];
    if (data.documents) counts.push(cardNumber(data.documents) + " documents");
    if (data.passages) counts.push(cardNumber(data.passages) + " passages");
    if (data.entries) counts.push(cardNumber(data.entries) + " dictionary entries");
    if (data.withdrawn) counts.push(cardNumber(data.withdrawn) + " withdrawn");
    const dated = data.dated ? cardNumber(data.dated.documents) + " dated documents, " +
      (dateLabel({ not_before: data.dated.from, not_after: data.dated.to }) || "") : null;
    const languages = (data.languages || []).length
      ? el("span", {}, data.languages.flatMap((row, i) => [i ? " · " : "",
          el("a", { href: languageHref(row.language) }, row.language_name || row.language),
          " " + cardNumber(row.passages)]))
      : null;
    const wrap = el("div", { class: "source-card" },
      el("h1", {}, data.name && data.name !== data.source ? data.name + " (" + data.source + ")" : data.source),
      present(data.description) ? el("p", { class: "lang-note" }, data.description) : null,
      factList([
        ["Holds", counts.join(" · ")],
        ["Passages by language", languages],
        ["Dates", dated],
        ["Licence", el("span", { class: "licence-text" }, data.license ? data.license + " " : "",
                       el("span", { class: "chip" }, (data.license_classes || []).join(", ")))],
        ["Facets", (data.facets || []).length
          ? data.facets.map((f) => f.facet + " (" + cardNumber(f.values) + (f.values === 1 ? " value)" : " values)"))
            .join(" · ") : null]
      ]));
    if ((data.dictionaries || []).length) {
      wrap.append(el("h2", {}, "Dictionaries"), el("ul", { class: "copies" }, data.dictionaries.map((d) =>
        el("li", {}, d.title + " — " + cardNumber(d.entries) + " entries · ",
           el("a", { href: languageHref(d.language) }, d.language)))));
    }
    return wrap;
  }

  async function sourceDocuments(slug, params) {
    const offset = Math.max(0, parseInt(params.get("offset") || "0", 10) || 0);
    const section = el("section", { class: "card-section" }, el("h2", {}, "Documents"));
    const body = await api("list", { browse: "documents", source: slug, limit: CARD_DOCUMENTS, offset: offset });
    if (!body.data) { section.appendChild(failure(body)); return section; }
    const rows = body.data.rows || [];
    section.appendChild(el("ol", { class: "copies doc-list", start: offset + 1 }, rows.map((row) =>
      el("li", {}, readLink(row.urn, row.title || row.urn), " ", labelStrip(row),
         row.withdrawn ? el("span", { class: "count" }, " withdrawn") : null))));
    const total = body.data.total || 0;
    const paging = el("p", { class: "kwic-paging" }, el("span", { class: "count" }, body.data.note || ""));
    if (offset > 0) {
      paging.appendChild(el("a", { href: route("source", { slug: slug, offset: Math.max(0, offset - CARD_DOCUMENTS) || "" }) },
                            "← Earlier documents"));
    }
    if (offset + rows.length < total) {
      paging.appendChild(el("a", { href: route("source", { slug: slug, offset: offset + CARD_DOCUMENTS }) }, "Later documents →"));
    }
    section.appendChild(paging);
    return section;
  }

  // -- Statistics ----------------------------------------------------------------
  //
  // Four panels over the library's counts, each the answer of an assistant
  // tool and of a command: the collocates of a lemma or a word
  // (nabu_collocates, `nabu collocates`), the keywords of one part of the
  // library against another (nabu_keywords, `nabu keywords`), a frequency
  // list (nabu_freq, `nabu freq`) and a word by century with its rate per
  // million (nabu_concord's by_century, the table of `nabu vocab
  // --by-century`). One panel at a time, chosen by the address
  // (#stats?panel=…); the tables carry the counts the commands print, each
  // word a link to the screen that reads it further. An index not built
  // yet is answered by the tool's own note.

  const STATS_PANELS = [["collocates", "Collocates"], ["keywords", "Keywords"], ["freq", "Frequency list"],
                        ["century", "By century"]];

  // Per panel, the fields of its form: [page name, label, placeholder,
  // kind, tool argument]. kind: "main" (the panel's own box), "int",
  // "num", "check", "urns" (addresses, split on spaces), a list of
  // [value, words] choices, or text. The tool argument is the page name
  // unless given.
  const TIER_CHOICES = [["", "core (default)"], ["print", "print"], ["all", "all"]];
  const GRADE_CHOICES = [["", "gold and silver"], ["gold", "gold"], ["silver", "silver"]];
  const STATS_FIELDS = {
    collocates: [
      ["w", "Lemma or word", "hostis, λόγος", "main", "lemma"], ["lang", "Language", "lat, grc"],
      ["words", "Word forms", "", "check"], ["window", "Window", "words, 5", "int"],
      ["measure", "Measure", "", [["", "logDice (default)"], ["ll", "log-likelihood"], ["mi", "mutual information"]]],
      ["source", "Source", "slug"], ["from", "From", "year, -300", "int"], ["to", "To", "year", "int"],
      ["century", "Century", "-4, 6", "int"], ["tier", "Tier", "", TIER_CHOICES],
      ["lemma_tier", "Lemmas", "", GRADE_CHOICES], ["min", "Together at least", "5", "int"],
      ["limit", "Rows", "20", "int"]],
    keywords: [
      ["lang", "A: language", "A: language (lat, grc)", "main"], ["century", "A: century", "1, -4", "int"],
      ["source", "A: source", "slug"], ["against", "B: century", "-1", "int"],
      ["against_lang", "B: language", "default A's"], ["against_source", "B: source", "slug"],
      ["of", "A: documents", "urn urn …", "urns"], ["against_of", "B: documents", "urn urn …", "urns"],
      ["measure", "Rank documents by", "", [["", "G² (default)"], ["logratio", "log ratio"]]],
      ["lemma_tier", "Lemmas", "", GRADE_CHOICES], ["min", "In A at least", "5", "int"],
      ["min_ratio", "Log ratio from", "default 1", "num"], ["all_words", "Keep closed-class words", "", "check"],
      ["limit", "Rows", "20", "int"]],
    freq: [
      ["lang", "Language", "a language: lat, grc (or a source or a document below)", "main"], ["source", "Source", "slug"], ["urn", "Document", "urn:…"],
      ["lemma", "Lemmas", "", "check"], ["from", "From", "year", "int"], ["to", "To", "year", "int"],
      ["century", "Century", "-4, 6", "int"], ["tier", "Tier", "", TIER_CHOICES],
      ["lemma_tier", "Lemmas of", "", GRADE_CHOICES], ["seed", "Sample seed", "1", "int"],
      ["limit", "Rows", "30", "int"]],
    century: [
      ["q", "Word or prefix*", "στρατηγ*, hostis", "main", "query"], ["lang", "Language", "grc, lat"],
      ["from", "From", "year", "int"], ["to", "To", "year", "int"], ["century", "Century", "-4, 6", "int"],
      ["place", "Place", "oxyrhynch%"], ["tier", "Tier", "", TIER_CHOICES]]
  };

  // What each panel asks for before it can count, and says while empty.
  const STATS_INTRO = {
    collocates: "The words found with a lemma more often than their own frequency would lead you to expect, " +
      "ranked by logDice. Give a lemma and its language. Lemmas are counted together in one passage; tick Word " +
      "forms (or give a window, a source or dates) to count the words of the text within a few words of it.",
    keywords: "The words commoner in one part of the library (A) than in another (B), ranked by log-likelihood. " +
      "Give A's language and at least one of B's century, language or source — or set documents against " +
      "documents by their addresses.",
    freq: "The commonest words of a language, a source or one document, with each count and its rate per million " +
      "words. Tick Lemmas for dictionary forms.",
    century: "How many dated documents hold a word in each century, and — for one word or one prefix (στρατηγ*) — " +
      "its rate per million words of that century."
  };

  function statsPanel(params) {
    const asked = params.get("panel");
    return STATS_PANELS.some(([key]) => key === asked) ? asked : "collocates";
  }

  function statsForm(panel, params) {
    const box = el("div", { class: "filters stat-fields" });
    let main_ = null;
    for (const [name, label, placeholder, kind] of STATS_FIELDS[panel]) {
      const value = params.get(name) || "";
      let input;
      if (kind === "check") {
        input = el("input", { type: "checkbox", name: name, checked: value === "1" });
        box.appendChild(el("label", { class: "inline" }, input, " " + label));
        continue;
      }
      if (Array.isArray(kind)) {
        input = el("select", { name: name }, kind.map(([choice, words]) =>
          el("option", { value: choice, selected: choice === value }, words)));
      } else {
        input = el("input", { name: name, value: value, placeholder: placeholder });
      }
      if (kind === "main") {
        input.className = "q text";
        input.setAttribute("aria-label", label);
        input.dir = "auto";
        main_ = input;
        continue;
      }
      box.appendChild(el("label", {}, label, input));
    }
    const form = el("form", { class: "ask" }, main_, el("button", { type: "submit" }, "Count"));
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      const values = { panel: panel };
      [main_, ...box.querySelectorAll("input, select")].forEach((field) => {
        values[field.name] = field.type === "checkbox" ? (field.checked ? "1" : "") : field.value.trim();
      });
      location.hash = route("stats", values);
    });
    return [form, box];
  }

  // The tool's arguments from the address: numbers as numbers, a ticked
  // box as true, addresses as a list; the collocate a row asked for
  // (with) rides along.
  function statsArgs(panel, params) {
    const args = {};
    for (const [name, , , kind, argument] of STATS_FIELDS[panel]) {
      const value = (params.get(name) || "").trim();
      if (!value) continue;
      const key = argument || name;
      if (kind === "check") args[key] = value === "1";
      else if (kind === "int") { if (/^-?\d+$/.test(value)) args[key] = parseInt(value, 10); }
      else if (kind === "num") { if (/^-?\d+(\.\d+)?$/.test(value)) args[key] = parseFloat(value); }
      else if (kind === "urns") args[key] = value.split(/[\s,]+/).filter(Boolean);
      else args[key] = value;
    }
    if (panel === "collocates" && params.get("with")) args.with = params.get("with");
    for (const key of ["words", "lemma", "all_words"]) if (args[key] === false) delete args[key];
    return args;
  }

  function statsReady(panel, args) {
    switch (panel) {
      case "collocates": return present(args.lemma) && (present(args.lang) || (args.words && present(args.source)));
      case "keywords": return present(args.of) || (present(args.lang) &&
        ["against", "against_lang", "against_source"].some((key) => present(args[key])));
      case "freq": return ["urn", "lang", "source"].some((key) => present(args[key]));
      default: return present(args.query);
    }
  }

  // A rate per million with its one decimal and the thousands marked; an
  // absent rate is a dash.
  function rate(value) {
    return typeof value === "number"
      ? value.toLocaleString("en-US", { minimumFractionDigits: 1, maximumFractionDigits: 1 }) : "—";
  }

  async function statsScreen(params) {
    setNav("stats");
    clear(main);
    const panel = statsPanel(params);
    main.appendChild(el("p", { class: "stat-tabs", role: "list" }, STATS_PANELS.map(([key, label]) =>
      el("a", { role: "listitem", href: route("stats", { panel: key }), class: key === panel ? "on" : null,
                "aria-current": key === panel ? "page" : null }, label))));
    main.append(...statsForm(panel, params));
    const command = main.appendChild(commandSlot());
    const args = statsArgs(panel, params);
    if (!statsReady(panel, args)) { main.appendChild(noteBlock(STATS_INTRO[panel])); return; }
    const holder = main.appendChild(el("div", {}, el("p", { class: "count" }, "Counting…")));
    const body = await api(panel, args);
    clear(holder);
    showCommand(command, body.data);
    if (!body.data) { holder.appendChild(body.ok ? noteBlock(body.note || "No answer.") : failure(body)); return; }
    holder.appendChild(statsAnswer(panel, body.data, params));
  }

  // One table: a caption, the column heads (numbers right-aligned), rows
  // of cells (text, numbers or nodes).
  function statTable(caption, heads, rows) {
    const numeric = (cell) => typeof cell === "number" || (typeof cell === "string" && /^[≈\d.,−—-]/.test(cell));
    const first = rows[0] || [];
    const table = el("table", { class: "syn stat-table" }, el("caption", {}, caption),
      el("thead", {}, el("tr", {}, heads.map((head, i) =>
        el("th", { scope: "col", class: i > 0 && numeric(first[i]) ? "num" : null }, head)))));
    const body = el("tbody");
    for (const row of rows) {
      body.appendChild(el("tr", {}, row.map((cell, i) => i === 0
        ? el("th", { scope: "row" }, cell)
        : el("td", { class: numeric(cell) ? "num" : null }, typeof cell === "number" ? cardNumber(cell) : cell))));
    }
    table.appendChild(body);
    return table;
  }

  function statsAnswer(panel, data, params) {
    const wrap = el("div", { class: "stat-answer" });
    if (data.type === "collocate_lines") return statsLines(wrap, data);
    if (data.type === "collocates") return data.unit === "lemmas" ? statsLemmaCollocates(wrap, data, params)
      : statsWordCollocates(wrap, data, params);
    if (data.type === "keywords") return statsKeywords(wrap, data);
    if (data.type === "freq") return statsFreq(wrap, data, params);
    if (panel === "century") return statsCentury(wrap, data, params);
    wrap.appendChild(noteBlock(data.note || "No answer."));
    return wrap;
  }

  function statsHead(data, text) {
    return el("p", { class: "count" }, present(data.language)
      ? labelStrip({ language: data.language, language_name: data.language_name }) : null,
      present(data.language) ? " " : null, text);
  }

  function collocateHref(params, data, collocate) {
    return route("stats", { panel: "collocates", w: data.lemma, lang: data.language, lemma_tier: params.get("lemma_tier"),
                            with: collocate });
  }

  function statsLemmaCollocates(wrap, data, params) {
    const read = data.sampled ? ", read through " + cardNumber(data.read_passages) + " of them spread evenly" : "";
    wrap.appendChild(statsHead(data, data.lemma + ": " + cardNumber(data.node_passages) + " passages" + read + "."));
    wrap.appendChild(noteBlock("Together means " + data.together + ". Ranked by " + data.measure + ", at most 14; " +
      "each point less halves the share the two have in common. Kept: at least " + data.min + " passages together. " +
      "Lemmas of the tiers " + (data.tiers || []).join(" and ") + "."));
    const rows = data.rows || [];
    if (!rows.length) { wrap.appendChild(noteBlock("No lemma passes that floor.")); return wrap; }
    wrap.appendChild(statTable("Collocates of " + data.lemma + " (open one for the passages holding both)",
      ["Collocate", "Together", "Its passages", "logDice"],
      rows.map((row) => [el("a", { href: collocateHref(params, data, row.lemma), lang: data.language }, row.lemma),
                         row.together, row.passages, row.log_dice.toFixed(2)])));
    return wrap;
  }

  function statsWordCollocates(wrap, data, params) {
    if (data.note) wrap.appendChild(noteBlock(data.note));
    if (data.status !== "ok") {
      wrap.appendChild(noteBlock(data.status === "unattested"
        ? "No passage of " + data.scope + " holds " + data.word + "." : "Nothing was counted."));
      return wrap;
    }
    const estimated = data.occurrences_exact ? "" : "about ";
    wrap.appendChild(statsHead(data, data.word + " (as the index folds it: " + data.folded + "): " + estimated +
      cardNumber(data.occurrences) + " occurrences in " + cardNumber(data.node_passages) + " passages of " +
      data.scope + "."));
    const notes = ["Window: " + data.window.left + " words before, " + data.window.right + " after. Score: " +
      data.measure + "."];
    if (data.sampled) {
      notes.push("Read through " + cardNumber(data.read_passages) + " of those passages (sample seed " + data.seed +
        "); a total marked ≈ is estimated from " + cardNumber(data.totals_sample_passages) + " passages of the scope.");
    }
    if ((data.partial || []).length) notes.push("Cut short by the time limit: " + data.partial.join(", ") + ".");
    if (present(data.copies)) notes.push(data.copies[0].toUpperCase() + data.copies.slice(1) + ".");
    notes.forEach((note) => wrap.appendChild(noteBlock(note)));
    const rows = data.rows || [];
    if (!rows.length) { wrap.appendChild(noteBlock("No word passes the floor of " + data.min + ".")); return wrap; }
    wrap.appendChild(statTable("Words near " + data.word, ["Word", "Together", "Passages", "Its total", "Score"],
      rows.map((row) => [el("a", { href: route("search", { q: row.token || row.word, lang: data.language }), lang: data.language },
                            row.word),
                         row.together, row.passages, (row.total_exact ? "" : "≈ ") + cardNumber(row.total),
                         row.score.toFixed(2)])));
    return wrap;
  }

  function statsLines(wrap, data) {
    wrap.appendChild(statsHead(data, cardNumber(data.total) + " passages hold both " + data.lemma + " and " + data.with +
      " (" + data.together + "); " + data.shown + " shown. ",
      el("a", { href: route("stats", { panel: "collocates", w: data.lemma, lang: data.language }) },
         "All collocates of " + data.lemma)));
    for (const line of data.passages || []) {
      // The tool names the asked language once, above the passages.
      const named = line.language === data.language ? Object.assign({ language_name: data.language_name }, line) : line;
      wrap.appendChild(el("article", { class: "card" },
        el("div", { class: "strip" }, labelStrip(named)),
        libText("p", line.text, line.language),
        el("div", { class: "meta" }, el("span", {}, line.source || ""), readLink(line.urn, "Read in context →")),
        el("div", { class: "urn" }, line.urn)));
    }
    return wrap;
  }

  function keywordSide(side) {
    if (side.documents) return side.documents.join(", ") + " (" + cardNumber(side.passages) + " passages)";
    return [side.language_name || side.language, side.century, side.source].filter(present).join(" · ");
  }

  function statsKeywords(wrap, data) {
    const a = data.a || {}, b = data.b || {};
    wrap.appendChild(el("p", { class: "count" },
      present(a.language) ? labelStrip({ language: a.language, language_name: a.language_name }) : null,
      " A: " + keywordSide(a) + " — against B: " + keywordSide(b) + "."));
    if (data.note) { wrap.appendChild(noteBlock(data.note)); return wrap; }
    const notes = [];
    const words = data.unit || "";
    if (data.size_a !== undefined) {
      notes.push("Counted: " + words + " — A holds " + cardNumber(data.size_a) + ", B " + cardNumber(data.size_b) + ".");
    } else if (a.counted !== undefined) {
      notes.push("Counted: " + words + " — A " + cardNumber(a.counted) + ", B " + cardNumber(b.counted) + ".");
    }
    const reading = data.reading;
    if (reading) {
      notes.push("Compared " + reading.compared + (reading.strata ? " (" + reading.strata.join(", ") + ")" : "") +
        "; kept: at least " + reading.min + " in A and a log ratio of " + reading.min_ratio + " or more" +
        (reading.closed_class && !reading.closed_class.kept
          ? "; " + reading.closed_class.left_out + " closed-class words left out" : "") +
        "; ranked by " + reading.ranked_by + ".");
    }
    if (data.measures) notes.push("Measures: " + data.measures + "; ranked by " + data.ranked_by + ".");
    if (data.passing !== undefined) notes.push(cardNumber(data.passing) + " words passed.");
    notes.forEach((note) => wrap.appendChild(noteBlock(note)));
    const rows = data.rows || [];
    if (!rows.length) { wrap.appendChild(noteBlock("No word is commoner in A by that much.")); return wrap; }
    const perMillion = rows[0].per_million_a !== undefined;
    const heads = ["Word", "In A", "In B"].concat(perMillion ? ["A per million", "B per million"] : [], ["G²", "Log ratio"]);
    wrap.appendChild(statTable("Keywords of A against B", heads, rows.map((row) => {
      const word = row.lemma || row.word;
      const link = row.lemma && present(a.language)
        ? el("a", { href: route("lemma", { w: word, lang: a.language }), lang: a.language }, word) : word;
      return [link, row.in_a, row.in_b].concat(perMillion ? [rate(row.per_million_a), rate(row.per_million_b)] : [],
                                               [row.g2, row.log_ratio.toFixed(2)]);
    })));
    return wrap;
  }

  function statsFreq(wrap, data, params) {
    const lemmas = data.unit === "lemmas";
    const lang = params.get("lang");
    const distinct = typeof data.distinct === "number"
      ? ", " + cardNumber(data.distinct) + " distinct " + (lemmas ? "lemmas" : "words") : "";
    wrap.appendChild(el("p", { class: "count" }, data.scope + ": " + cardNumber(data.total) + " " + data.counted +
      distinct + "."));
    const notes = ["Counted: " + data.unit + "."];
    if (data.sample) {
      notes.push("Read through a sample of " + cardNumber(data.sample.passages) + " of the scope's " +
        cardNumber(data.scope_passages) + " passages (seed " + data.sample.seed + "); the counts are the sample's.");
    }
    if (data.partial) notes.push("Cut short by the time limit.");
    if (present(data.copies)) notes.push(data.copies[0].toUpperCase() + data.copies.slice(1) + ".");
    notes.forEach((note) => wrap.appendChild(noteBlock(note)));
    const rows = data.rows || [];
    if (!rows.length) { wrap.appendChild(noteBlock("Nothing is counted in this scope.")); return wrap; }
    wrap.appendChild(statTable("The commonest " + (lemmas ? "lemmas" : "words") + " of " + data.scope,
      ["Rank", lemmas ? "Lemma" : "Word", "Count", "Per million"],
      rows.map((row, i) => {
        const word = row.lemma || row.word;
        const href = lemmas ? route("lemma", { w: word, lang: lang }) : route("search", { q: row.token || word, lang: lang });
        return [String(i + 1), el("a", { href: href, lang: lang }, word), row.count, rate(row.per_million)];
      })));
    return wrap;
  }

  function statsCentury(wrap, data, params) {
    const table = data.by_century;
    if (!table) { wrap.appendChild(noteBlock(data.note || "No answer.")); return wrap; }
    // The documents counted in no century close the table as a row of
    // their own (the command line's "not placed in a century").
    const rows = (table.centuries || []).concat(table.not_placed
      ? [Object.assign({}, table.not_placed, { century: table.not_placed.row })] : []);
    wrap.appendChild(el("p", { class: "count" }, cardNumber(table.total_documents) + " dated documents hold " +
      params.get("q") + ".", " ", el("a", { href: route("concord", { q: params.get("q"), lang: params.get("lang"),
        from: params.get("from"), to: params.get("to"), century: params.get("century") }) }, "Read the lines in the Concordance")));
    const notes = [table.dated[0].toUpperCase() + table.dated.slice(1) + "."];
    if (table.multi_century) notes.push(cardNumber(table.multi_century) + " span two centuries.");
    if (table.not_placed) notes.push("Not placed in a century: " + table.not_placed.why + ".");
    if (table.per_million) notes.push("Per million: " + table.per_million + ".");
    if (table.note) notes.push(table.note[0].toUpperCase() + table.note.slice(1) + ".");
    if (table.reference_works_left_out) {
      notes.push(cardNumber(table.reference_works_left_out) + " reference works about the language left out (a grammar, " +
        "dictionary or word list from 1500 on, written in another language: no text of its century).");
    }
    if (table.year_zero_left_out) {
      notes.push(cardNumber(table.year_zero_left_out) + " documents dated to year 0, which the calendar does not have, left out.");
    }
    if (!rows.length) { wrap.appendChild(noteBlock("No dated document holds it.")); }
    else {
      const rated = rows.some((row) => row.words !== undefined);
      wrap.appendChild(statTable("Dated documents holding " + params.get("q") + ", by century",
        ["Century", "Documents"].concat(rated ? ["Words", "Per million"] : []),
        rows.map((row) => [row.century, row.documents].concat(rated
          ? [row.words === null ? "—" : row.words, row.per_million === null ? "—" : rate(row.per_million)] : []))));
    }
    notes.forEach((note) => wrap.appendChild(noteBlock(note)));
    return wrap;
  }

  // -- Sign by sign ---------------------------------------------------------------
  //
  // Cuneiform transliteration (ATF) read token by token through the
  // Oracc Sign List (nabu_signs, `nabu signs`): a passage or document of
  // the ATF corpora by its address, or lines typed in. Each token shows
  // its sign — the glyph drawn from its code point, its name a link to
  // the sign's own card on the Signs screen — and one plain status; an
  // ambiguous value lists every sign it may be. The sign list's licence
  // and, for an address, the text's are shown under the reading.

  const SIGN_STATUS = {
    deterministic: "one sign", qualified: "the sign named", ambiguous: "one of several signs",
    "no-codepoint": "a sign not in Unicode", broken: "broken", unknown: "not in the sign list"
  };

  async function signsScreen(params) {
    setNav("signs");
    clear(main);
    const q = el("textarea", { class: "q text", name: "q", rows: 3, "aria-label": "Transliteration or address",
                               placeholder: "lugal-e {d}en-lil2-ra — or urn:nabu:cdli:p469841" });
    q.value = params.get("q") || "";
    q.dir = "ltr";
    const lang = el("input", { name: "lang", value: params.get("lang") || "", placeholder: "sux, akk (optional)",
                               "aria-label": "Language" });
    const dialect = el("select", { name: "dialect", "aria-label": "Spelling" },
      [["", "C-ATF (default)"], ["etcsl", "ETCSL (c → š, j → ŋ)"]].map(([value, words]) =>
        el("option", { value: value, selected: value === (params.get("dialect") || "") }, words)));
    const form = el("form", { class: "ask signs-ask" }, q, lang, dialect, el("button", { type: "submit" }, "Read the signs"));
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      location.hash = route("signs", { q: q.value.trim(), lang: lang.value.trim(), dialect: dialect.value });
    });
    main.appendChild(form);
    const command = main.appendChild(commandSlot());
    const input = (params.get("q") || "").trim();
    if (!input) {
      main.appendChild(noteBlock("Type cuneiform transliteration (ATF: lugal-e {d}en-lil2-ra; sz for š, s, for ṣ, " +
        "a digit for the index) or give the address of a passage or tablet of the cuneiform corpora. Each value " +
        "is read through the Oracc Sign List to its sign: the glyph, the sign's name (open it for the sign's card) " +
        "and whether the reading is certain. To look up one sign, use the Signs screen."));
      return;
    }
    const args = input.startsWith("urn:") ? { urn: input } : { text: input };
    if (params.get("lang")) args.lang = params.get("lang");
    if (params.get("dialect")) args.dialect = params.get("dialect");
    const holder = main.appendChild(el("div", {}, el("p", { class: "count" }, "Reading the signs…")));
    const body = await api("signs", args);
    clear(holder);
    showCommand(command, body.data);
    if (!body.data) { holder.appendChild(body.ok ? noteBlock(body.note || "No answer.") : failure(body)); return; }
    holder.appendChild(signsAnswer(body.data, params));
  }

  function signGlyph(codepoints) {
    return (codepoints || []).map((code) => String.fromCodePoint(parseInt(String(code).replace(/^U\+/, ""), 16))).join("");
  }

  function signName(name) {
    return el("a", { href: route("sign", { q: name }), class: "sign-name" }, name);
  }

  function signToken(token) {
    const item = el("li", { class: "tok st-" + token.status },
      el("span", { class: "sg text", lang: "und-Xsux", "aria-hidden": "true" }, signGlyph(token.codepoints)),
      el("span", { class: "val" }, token.input_value));
    if (present(token.sign_name)) item.appendChild(signName(token.sign_name));
    const words = [SIGN_STATUS[token.status] || token.status];
    if (token.determinative) words.push("determinative");
    if (present(token.language_qualifier)) words.push("read in " + token.language_qualifier);
    item.appendChild(el("span", { class: "st" }, words.join(" · ")));
    if ((token.candidates || []).length) {
      item.appendChild(el("span", { class: "cands" }, token.candidates.map((cand) =>
        el("span", { class: "cand" }, el("span", { class: "sg-small text", "aria-hidden": "true" }, signGlyph(cand.codepoints)),
           " ", present(cand.sign_name) ? signName(cand.sign_name) : cand.input_value,
           cand.form_of ? " (a form of " + cand.form_of + ")" : ""))));
    }
    return item;
  }

  function signsAnswer(data, params) {
    const wrap = el("div", { class: "signs-reading" });
    if (data.urn) {
      // The sign desk's record names the language by its code only.
      wrap.appendChild(el("p", { class: "count" }, readLink(data.urn), " ", licenceChip(data),
        " " + [data.source, present(data.language) ? "language code " + data.language : null].filter(present).join(" · ")));
    }
    for (const line of data.lines || []) {
      wrap.appendChild(el("section", { class: "sign-line" },
        el("p", { class: "count" }, "Line " + line.n + (line.urn ? " · " : ""), line.urn ? readLink(line.urn) : null),
        libText("p", line.text, null, "atf"),
        el("ul", { class: "sign-tokens" }, (line.tokens || []).map(signToken))));
    }
    if (!(data.lines || []).length) wrap.appendChild(noteBlock("No line to read."));
    if (data.skipped_lines) wrap.appendChild(noteBlock(cardNumber(data.skipped_lines) + " lines carry no transliteration and were left out."));
    if (present(data.note)) wrap.appendChild(noteBlock(data.note[0].toUpperCase() + data.note.slice(1) + "."));
    const list = data.sign_list;
    if (list) {
      wrap.appendChild(el("p", { class: "count" }, "Signs identified by the Oracc Sign List (" + list.source + ") ",
        licenceChip(list), present(list.license) ? " " + list.license : null));
    }
    return wrap;
  }

  // -- Vocabulary: a text's words, by century, word senses, formulas, your notes ----
  //
  // Five answers of the command line in one screen, each in its own tab:
  // `nabu vocab URN` (a text's distinctive words and those used once),
  // `nabu vocab --by-century [WORD]` (the dated library, or a word across
  // it, century by century: the dated route), `nabu sense TERM` (the
  // passages whose words are annotated with a sense), `nabu formulas
  // SCOPE` (the word runs a tradition repeats) and `nabu note --list` (the
  // notes you wrote). Each list is saved as a file built here in the page.

  const VOCAB_MODES = [["text", "A text's words"], ["century", "By century"], ["sense", "Word senses"],
                       ["formulas", "Formulas"], ["notes", "Your notes"]];

  function vocabMode(params) {
    const mode = params.get("mode") || "text";
    return VOCAB_MODES.some(([value]) => value === mode) ? mode : "text";
  }

  function vocabTabs(mode) {
    return el("p", { class: "tabs", role: "tablist" }, VOCAB_MODES.map(([value, label]) =>
      el("a", { href: route("vocab", { mode: value }), role: "tab", class: value === mode ? "on" : null,
                "aria-selected": value === mode ? "true" : "false" }, label)));
  }

  function vocabForm(mode, params) {
    const field = (name, label, placeholder, extra) =>
      el("label", {}, label, el("input", Object.assign({ name: name, value: params.get(name) || "",
                                                         placeholder: placeholder || "" }, extra || {})));
    const specs = {
      text: [["urn", "An address: a document, a passage or a range", "urn:nabu:proiel:caes-gal"], []],
      century: [["q", "A word or prefix* (or none: the dated library itself)", "στρατηγ*, hostis"],
                [field("lang", "Language", "grc, lat"), field("license", "Licence class", "open, attribution"),
                 field("from", "From", "year, -300"), field("to", "To", "year"), field("century", "Century", "5, -2"),
                 field("place", "Place", "oxyrhynch%"), tierChoice(params)]],
      sense: [["q", "A sense: its number or its name", "finger, 59344, circum%"],
              [field("source", "Source", "slug")]],
      formulas: [["scope", "A source, or the start of an address", "aspr, urn:cts:greekLit:tlg0012"],
                 [field("lang", "Language", "grc"), field("gram", "Words", "4", { type: "number", min: 2, max: 8 }),
                  field("min", "At least", "3", { type: "number", min: 2 })]],
      notes: [["topic", "A topic (or none: every note)", "notes, lexicon"], []]
    };
    const [[name, label, placeholder], extras] = specs[mode];
    const box = el("input", { class: "q text", name: name, value: params.get(name) || "", "aria-label": label,
                              placeholder: placeholder });
    box.dir = "auto";
    const gloss = mode === "sense" ? el("label", {}, el("input", { type: "checkbox", name: "gloss",
                                                                    checked: params.get("gloss") === "1" }),
                                        " also inside the gloss") : null;
    if (gloss) extras.push(gloss);
    const form = el("form", { class: "ask" }, box, el("button", { type: "submit" },
      { text: "Profile", century: "Count", sense: "Find", formulas: "Mine", notes: "List" }[mode]));
    const filters = el("div", { class: "filters" }, extras);
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      // By century counts with no word too (the dated library): "go" marks the asking.
      const values = { mode: mode, [name]: box.value.trim(), go: mode === "century" ? "1" : "" };
      filters.querySelectorAll("input, select").forEach((input) => {
        values[input.name] = input.type === "checkbox" ? (input.checked ? "1" : "") : input.value.trim();
      });
      location.hash = route("vocab", values);
    });
    return [form, extras.length ? filters : null];
  }

  const VOCAB_INTRO = {
    text: "The words of one text against the whole library: its most distinctive lemmas (used here far more " +
      "than elsewhere) and those it uses only once. A text needs lemmas — a treebank, a lemmatized edition " +
      "or a lemma layer; one without says so and names the languages that have them.",
    century: "The dated library century by century: with no word, how many dated documents each century " +
      "holds; with a word or a prefix* (στρατηγ*), how many of them hold it, and for one word or one prefix the " +
      "matching words per million words of the century. A document counts in the century of its earliest year; " +
      "undated documents are not counted. Press Count with the box empty for the dated library itself.",
    sense: "The passages whose words are annotated with a word sense (the Digital Corpus of Sanskrit marks " +
      "its words with numbered senses): by the sense's number, or its name.",
    formulas: "The runs of words a tradition repeats — Homer's \"swift-footed Achilles\", the Old English " +
      "\"hwæt ic hatte\" — counted in one source or one work, each with the places it occurs.",
    notes: "The notes you wrote on texts, passages, dictionary entries and languages (`nabu note`)."
  };

  async function vocabScreen(params) {
    setNav("vocab");
    clear(main);
    const mode = vocabMode(params);
    main.append(vocabTabs(mode), ...vocabForm(mode, params).filter(Boolean));
    const command = main.appendChild(commandSlot());
    const asked = { text: params.get("urn"), century: params.get("q") || params.get("go"), sense: params.get("q"),
                    formulas: params.get("scope"), notes: "every note" }[mode];
    if (!asked) { main.appendChild(noteBlock(VOCAB_INTRO[mode])); return; }
    const holder = main.appendChild(el("div", {}, el("p", { class: "count" }, "Reading…")));
    const [endpoint, args] = vocabRequest(mode, params);
    const body = await api(endpoint, args);
    clear(holder);
    showCommand(command, body.data);
    if (!body.data) { holder.appendChild(body.ok ? noteBlock(body.note || "No answer.") : failure(body)); return; }
    const draw = { text: vocabProfile, century: datedAnswer, sense: senseAnswer, formulas: formulasAnswer,
                   notes: notesAnswer }[mode];
    holder.append(...draw(body.data, params));
  }

  // The most passages the sense desk lists at once (the search tool's ceiling).
  const SENSE_MOST = 50;

  function vocabRequest(mode, params) {
    const number = (key) => (/^\d+$/.test(params.get(key) || "") ? parseInt(params.get(key), 10) : undefined);
    switch (mode) {
      case "sense": {
        const args = { sense: params.get("q") };
        if (params.get("gloss") === "1") args.sense_gloss = true;
        if (params.get("source")) args.source = params.get("source");
        if (number("limit") !== undefined) args.limit = number("limit");
        return ["sense", args];
      }
      case "formulas": {
        const args = { scope: params.get("scope") };
        if (params.get("lang")) args.lang = params.get("lang");
        if (number("gram") !== undefined) args.gram_size = number("gram");
        if (number("min") !== undefined) args.min_count = number("min");
        return ["formulas", args];
      }
      case "century": {
        const args = {};
        for (const key of ["lang", "license", "place", "tier"]) if (params.get(key)) args[key] = params.get(key);
        if (params.get("q")) args.query = params.get("q");
        for (const key of ["from", "to", "century"]) {
          if (/^-?\d+$/.test(params.get(key) || "")) args[key] = parseInt(params.get(key), 10);
        }
        return ["dated", args];
      }
      case "notes": return ["notes", params.get("topic") ? { topic: params.get("topic") } : {}];
      default: return ["vocab", { urn: params.get("urn") }];
    }
  }

  // The vocabulary tool's table by century (`nabu vocab --by-century`):
  // the dated library, or the documents holding a word, century by
  // century, with the rate per million words where the tool gives it.
  function datedAnswer(data, params) {
    const out = [];
    const word = data.query;
    // (the row of documents placed in no century closes the saved table
    // as it closes the drawn one)
    const rows = (data.centuries || []).concat(data.not_placed
      ? [Object.assign({}, data.not_placed, { century: data.not_placed.row })] : []);
    out.push(el("p", { class: "count" }, cardNumber(data.total_documents) + " dated documents" +
      (word ? " hold " + word : " in the library") + (data.tier ? " (" + data.tier + ")" : "") + "." +
      (present(data.dated) ? " " + data.dated[0].toUpperCase() + data.dated.slice(1) + "." : "")));
    if (!rows.length) {
      out.push(noteBlock(word ? "No dated document holds it." : "No dated document is held in this part of the library."));
      return out;
    }
    out.push(centuryCounts(Object.assign({}, data, { centuries: data.centuries || [] }), params,
      word ? "Documents holding " + word + ", by century" : "Dated documents, by century"));
    const notes = [];
    if (data.multi_century) notes.push(cardNumber(data.multi_century) + " span more than one century.");
    if (data.not_placed) notes.push("Not placed in a century: " + data.not_placed.why + ".");
    if (present(data.per_million)) notes.push("Per million: " + data.per_million + ".");
    if (present(data.note)) notes.push(data.note[0].toUpperCase() + data.note.slice(1) + ".");
    if (data.reference_works_left_out) {
      notes.push(cardNumber(data.reference_works_left_out) + " reference works about the language left out (a grammar, " +
        "dictionary or word list from 1500 on, written in another language: no text of its century).");
    }
    if (data.year_zero_left_out) {
      notes.push(cardNumber(data.year_zero_left_out) + " documents dated to year 0, which the calendar does not have, left out.");
    }
    notes.forEach((note) => out.push(noteBlock(note)));
    if (word) {
      out.push(el("p", {}, el("a", { href: route("concord", { q: word, lang: params.get("lang"), from: params.get("from"),
        to: params.get("to"), century: params.get("century"), tier: params.get("tier") }) }, "Read the lines in the Concordance")));
    }
    out.push(el("p", {}, saveRowsButton("Save this table", "by-century-" + fileStem(word || "dated") + ".tsv",
      ["century", "documents", "words", "per_million"],
      rows.map((row) => [row.century, row.documents, row.words, row.per_million]))));
    return out;
  }

  // A tab-separated file of +rows+, built here: the server writes nothing.
  function saveRowsButton(label, fileName, header, rows) {
    const button = el("button", { class: "small plain", type: "button" }, label);
    button.addEventListener("click", () => {
      const cell = (value) => String(value === null || value === undefined ? "" : value).replace(/[\t\r\n]+/g, " ");
      const text = [header, ...rows].map((row) => row.map(cell).join("\t")).join("\n") + "\n";
      const blob = new Blob([text], { type: "text/tab-separated-values;charset=utf-8" });
      const link = el("a", { href: URL.createObjectURL(blob), download: fileName });
      document.body.appendChild(link);
      link.click();
      setTimeout(() => { URL.revokeObjectURL(link.href); link.remove(); }, 0);
    });
    return button;
  }

  function fileStem(text) {
    return String(text || "list").replace(/[^\p{L}\p{N}]+/gu, "-").replace(/^-|-$/g, "") || "list";
  }

  function vocabProfile(data) {
    const out = [];
    const lemmas = data.unit === "passage" ? "lemma-passage pairs" : "words with a lemma";
    out.push(el("h1", {}, readLink(data.urn, data.title || data.urn)),
             el("p", { class: "sub" }, [data.language, data.kind, cardNumber(data.passages) + " passages"]
               .filter(Boolean).join(" · ")));
    if (!data.total_tokens) {
      out.push(noteBlock("This text carries no lemmas: none of its " + cardNumber(data.passages) +
        " passages is annotated or covered by a lemma layer."));
      const languages = (data.gold_languages || []).slice(0, 12);
      if (languages.length) {
        out.push(el("p", { class: "count" }, "Languages with verified lemmas: ",
          languages.flatMap((row, i) => [i ? " · " : "", el("a", { href: languageHref(row.language) }, row.language),
                                     " " + cardNumber(row.count)])));
      }
      return out;
    }
    const tier = data.lemma_tier === "silver" ? " Automatic lemmas, not checked by hand." : "";
    out.push(el("p", { class: "count" }, cardNumber(data.total_tokens) + " " + lemmas + " · " +
      cardNumber(data.distinct_lemmas) + " distinct lemmas · " + cardNumber(data.hapax_count) +
      (data.unit === "passage" ? " in one passage only" : " used once") + " (" + cardNumber(data.annotated_passages) +
      " of " + cardNumber(data.passages) + " passages carry lemmas)." + tier));
    if (data.unit === "passage") {
      out.push(noteBlock("The lemmas come from a lemma layer, which gives each passage its lemmas, not each " +
        "word: a lemma is counted once per passage, here and in the library."));
    }
    const rows = data.distinctive || [];
    if (rows.length) {
      const here = data.unit === "passage" ? "Passages here" : "Here";
      const table = el("table", { class: "syn card-table" },
        el("caption", {}, "The most distinctive lemmas: used here far more than in the library"),
        el("thead", {}, el("tr", {}, el("th", { scope: "col" }, "Lemma"), el("th", { scope: "col" }, here),
          el("th", { scope: "col" }, "In the library"), el("th", { scope: "col" }, "Score"))));
      const body = el("tbody");
      for (const row of rows) {
        const lemma = libText("a", row.lemma, data.language);
        lemma.setAttribute("href", route("lemma", { w: row.lemma, lang: data.language }));
        body.appendChild(el("tr", {}, el("th", { scope: "row" }, lemma), el("td", {}, cardNumber(row.here)),
          el("td", {}, cardNumber(row.library)), el("td", {}, String(row.score))));
      }
      table.appendChild(body);
      out.push(table);
    }
    if ((data.hapax || []).length) {
      const more = data.hapax_count - data.hapax.length;
      out.push(el("p", {}, el("b", {}, data.unit === "passage" ? "In one passage only: " : "Used once: "),
        libText("span", data.hapax.join(", "), data.language), more > 0 ? " (and " + cardNumber(more) + " more)" : ""));
    }
    out.push(el("p", {}, saveRowsButton("Save this list", "vocabulary-" + fileStem(data.urn) + ".tsv",
      ["lemma", "here", "library", "score"], rows.map((row) => [row.lemma, row.here, row.library, row.score]))));
    return out;
  }

  function senseAnswer(data, params) {
    const shown = (data.matches || []).length;
    const count = shown < data.passage_total
      ? cardNumber(data.sense_total) + " senses, " + cardNumber(data.passage_total) + " passages; the first " + shown + " shown."
      : data.note || "";
    const out = [el("p", { class: "count" }, count)];
    if (params && shown < data.passage_total && shown < SENSE_MOST) {
      const values = {};
      for (const [key, value] of params.entries()) values[key] = value;
      out.push(el("p", {}, el("a", { href: route("vocab", Object.assign(values, { limit: String(SENSE_MOST) })) },
        "Show the first " + SENSE_MOST + " passages")));
    }
    const senses = data.senses || [];
    if (senses.length) {
      out.push(el("ul", { class: "copies" }, senses.map((sense) =>
        el("li", {}, el("b", {}, sense.headword || String(sense.id)), " ",
           el("span", { class: "count" }, "sense " + sense.id + (sense.gloss ? " — " + sense.gloss : "") +
             " · " + cardNumber(sense.passages) + " passages"),
           sense.urn ? [" ", el("a", { href: route("read", { urn: sense.urn }) }, "entry")] : null))));
    }
    const matches = data.matches || [];
    for (const hit of matches) {
      const tokens = (hit.tokens || []).map((t) => t.form + (t.lemma ? " (" + t.lemma + ")" : "") +
        (t.ids && t.ids.length ? " [" + t.ids.join(", ") + "]" : "")).join(" · ");
      out.push(el("article", { class: "card hit" }, libText("p", hit.text, hit.language),
        el("p", { class: "count" }, "Annotated: ", libText("span", tokens, hit.language)),
        el("div", { class: "meta" }, labelStrip(hit), el("span", {}, hit.source || ""), readLink(hit.urn, "Read"))));
    }
    if (matches.length) {
      out.push(el("p", {}, saveRowsButton("Save these passages", "senses-" + fileStem(data.query) + ".tsv",
        ["urn", "language", "source", "license_class", "tokens", "text"],
        matches.map((hit) => [hit.urn, hit.language, hit.source, hit.license_class,
          (hit.tokens || []).map((t) => t.form + "=" + (t.ids || []).join(",")).join(" "), hit.text]))));
    }
    return out;
  }

  function formulasAnswer(data) {
    const out = [el("p", { class: "count" }, cardNumber(data.passages) + " passages, " + cardNumber(data.words) +
      " words read; " + cardNumber(data.recurring) + " runs of " + data.gram_size + " words recur at least " +
      data.min_count + " times" + (data.formulas.length < data.recurring ? "; the first " + data.formulas.length +
      " by count × length" : "") + ".")];
    if (data.copies_left_out) {
      out.push(noteBlock(cardNumber(data.copies_left_out) + " further editions of works already counted were " +
        "left out, so a work held twice is counted once."));
    }
    if (!data.formulas.length) return out;
    out.push(noteBlock("The words are shown as the index folds them, accents and marks taken off; open a " +
      "place to read the line as stored."));
    const table = el("table", { class: "syn card-table" },
      el("thead", {}, el("tr", {}, el("th", { scope: "col" }, "Formula"), el("th", { scope: "col" }, "Times"),
        el("th", { scope: "col" }, "Where"))));
    const body = el("tbody");
    for (const f of data.formulas) {
      const where = (f.loci || []).flatMap((urn, i) => [i ? " · " : "", readLink(urn, urn.split(":").slice(-2).join(":"))]);
      body.appendChild(el("tr", {}, el("th", { scope: "row" }, libText("span", f.gram, data.lang)),
        el("td", {}, cardNumber(f.count)), el("td", {}, where)));
    }
    table.appendChild(body);
    out.push(table, el("p", {}, saveRowsButton("Save these formulas", "formulas-" + fileStem(data.scope) + ".tsv",
      ["formula", "count", "places"], data.formulas.map((f) => [f.gram, f.count, (f.loci || []).join(" ")]))));
    return out;
  }

  function notesAnswer(data) {
    const rows = data.rows || [];
    const out = [el("p", { class: "count" }, rows.length ? "The first " + rows.length + " of " +
      cardNumber(data.total) + " notes, oldest first." : "No notes" + (data.total ? " to show." : " yet."))];
    if (data.withheld) {
      out.push(noteBlock(cardNumber(data.withheld) + " notes sit on texts held under a restricted licence and " +
        "are not shown here."));
    }
    for (const row of rows) {
      const target = row.urn.startsWith("urn:nabu:lang:")
        ? el("a", { href: languageHref(row.urn.slice("urn:nabu:lang:".length)) }, row.urn)
        : readLink(row.urn);
      out.push(el("article", { class: "card" }, el("p", {}, row.note),
        el("div", { class: "meta" }, target, el("span", {}, row.topic + ", " + row.added),
           (row.tags || []).length ? el("span", {}, row.tags.join(", ")) : null)));
    }
    if (rows.length) {
      out.push(el("p", {}, saveRowsButton("Save these notes", "notes.tsv", ["urn", "topic", "added", "tags", "note"],
        rows.map((row) => [row.urn, row.topic, row.added, (row.tags || []).join(","), row.note]))));
    }
    return out;
  }

  // -- Saved sets -----------------------------------------------------------------
  //
  // The result sets saved with --save (`nabu rerun --list`): each with the
  // command it ran, its total, the library state it ran on and its
  // citation; "Run again" is `nabu rerun NAME`, its report shown as the
  // command prints it; "Open" draws the same question on its screen. A set
  // is saved from the box under the command on Search, Concordance and
  // Lemma.

  // The page address that asks a saved set's question again.
  function setHref(row) {
    const o = row.options || {};
    const first = (row.arguments || []).join(" ");
    const keep = (keys) => { const out = {}; for (const k of keys) if (present(o[k])) out[k] = String(o[k]); return out; };
    switch (row.command) {
      case "search": return route("search", Object.assign({ q: first }, keep(["lang", "source", "from", "to", "place"])));
      case "concord": return route("concord", Object.assign(o.lemma ? { q: o.lemma, mode: "lemma" } : { q: first },
                                                            keep(["lang", "source", "from", "to", "century", "sort"])));
      case "lemma": return route("lemma", { w: first, lang: o.lang });
      default: return null;
    }
  }

  async function setsScreen(params) {
    setNav("sets");
    clear(main);
    main.appendChild(noteBlock("A result set keeps a search, a concordance or a lemma's passages as they " +
      "were: the question, the library state it ran on, the total and every address. Save one from the box " +
      "under the command on Search, Concordance or Lemma; run it again later to see what the library added " +
      "or dropped. The sets are kept in your own folder (local/saved-sets/), never touched by a rebuild."));
    const command = main.appendChild(commandSlot());
    const holder = main.appendChild(el("div", {}, el("p", { class: "count" }, "Reading…")));
    const body = await api("sets", {});
    clear(holder);
    showCommand(command, body.data);
    if (!body.data) { holder.appendChild(body.ok ? noteBlock(body.note || "No answer.") : failure(body)); return; }
    const rows = body.data.sets || [];
    if (!rows.length) { holder.appendChild(el("p", { class: "count" }, "No saved sets yet.")); return; }
    holder.appendChild(el("p", { class: "count" }, rows.length + (rows.length === 1 ? " saved set." : " saved sets.")));
    for (const row of rows) holder.appendChild(setCard(row, params.get("open") === row.name));
  }

  function setCard(row, focus) {
    const report = el("div", { class: "set-report", "aria-live": "polite" });
    const again = el("button", { class: "small", type: "button" }, "Run again");
    again.addEventListener("click", async () => {
      again.disabled = true;
      clear(report);
      report.appendChild(el("p", { class: "count" }, "Running " + row.command_line + " on today's library…"));
      const body = await api("set_rerun", { name: row.name });
      again.disabled = false;
      clear(report);
      if (!body.data) { report.appendChild(body.ok ? noteBlock(body.note || "No answer.") : failure(body)); return; }
      report.appendChild(el("pre", { class: "set-lines" }, (body.data.report || []).join("\n")));
    });
    const href = setHref(row);
    const state = row.state_id ? row.state_id + (row.state_since ? " (" + row.state_since + ")" : "") : "not computed";
    const card = el("article", { class: "card set" + (focus ? " on" : ""), id: "set-" + row.name },
      el("p", {}, el("b", {}, row.name), " ", el("span", { class: "count" }, row.total_label + " · saved " +
        row.saved_on + " · library state " + state)),
      el("p", {}, el("code", { class: "cmd", dir: "ltr" }, row.command_line)),
      el("p", { class: "count" }, "Cite: " + row.citation),
      el("p", { class: "set-actions" }, again, " ", href ? el("a", { href: href }, "Open on its screen") : null),
      report);
    return card;
  }

  // The box under the command on Search, Concordance and Lemma: save what
  // the command shown prints as a result set (the command line's own
  // --save, run by the server). The request is the one the page made.
  const SAVE_SET_SCREENS = { search: true, concord: true, lemma: true };
  // The request behind each command shown, by the command's text.
  const pageRequests = new Map();

  function rememberRequest(name, args, body) {
    if (!SAVE_SET_SCREENS[name] || !body.data || !present(body.data.command)) return;
    if (pageRequests.size > 100) pageRequests.clear();
    pageRequests.set(body.data.command, { name: name, args: args });
  }

  function saveSetBox(data) {
    const words = String(data.command || "").split(" ");
    const screen = words[0] === "nabu" ? words[1] : null;
    const request = pageRequests.get(data.command);
    if (!SAVE_SET_SCREENS[screen] || !request || request.name !== screen) return null;
    const name = el("input", { name: "set", "aria-label": "Name of the set", placeholder: "a name",
                               pattern: "[A-Za-z0-9][A-Za-z0-9_.\\-]{0,63}" });
    const said = el("span", { class: "cmd-status", "aria-live": "polite" });
    const form = el("form", { class: "save-set" }, el("span", {}, "Keep these results as a set:"), name,
      el("button", { class: "small plain", type: "submit" }, "Save as a set"), said);
    form.addEventListener("submit", async (event) => {
      event.preventDefault();
      const wanted = name.value.trim();
      if (!/^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$/.test(wanted)) {
        said.textContent = "A name is one word of letters, digits, - _ or . (at most 64).";
        return;
      }
      const listed = await api("sets", {});
      const taken = ((listed.data && listed.data.sets) || []).some((row) => row.name === wanted);
      if (taken && !window.confirm("A set named " + wanted + " is saved already. Replace it?")) return;
      said.textContent = "Saving…";
      const body = await api("set_save", { name: wanted, screen: screen, args: request.args });
      clear(said);
      if (!body.data) { said.textContent = body.note || "Not saved."; return; }
      said.append((body.data.saved || "Saved.") + " ", el("a", { href: route("sets", { open: wanted }) }, "Saved sets"));
    });
    return form;
  }

  // -- the one box --------------------------------------------------------------
  //
  // The box in the header of every screen takes whatever a reader types. The
  // server decides what it is (/api/route: the reference reader's `route` —
  // screen, args, took_as, also) and the page only follows: #go?q=… asks,
  // then opens the chosen screen in place of itself (so Back returns to the
  // screen the reader was on), and that screen carries one line saying what
  // the input was taken for, with the other readings as links. When no
  // reading can be chosen (a citation several editions hold), #go stays and
  // lists them. Nothing is decided here.

  const SCREEN_NAMES = { read: "Read", define: "Dictionary", sign: "Signs", search: "Search", place: "Places",
                         language: "Languages", source: "Holdings", lemma: "Lemma", descent: "Descent",
                         align: "Witnesses", concord: "Concordance", entity: "People",
                         stats: "Statistics", signs: "Sign by sign", vocab: "Vocabulary",
                         sets: "Saved sets" };
  // The decision the box just followed, shown once on the screen it opened.
  let routeTaken = null;

  function boxWire() {
    const form = document.getElementById("box");
    const input = form && form.querySelector("input");
    if (!input) return;
    const say = form.querySelector(".box-note");
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      const q = input.value.trim();
      if (!q) {
        if (say) say.textContent = "Type a word, a reference, a sign, a place, a language or a source.";
        input.focus();
        return;
      }
      if (say) say.textContent = "";
      location.hash = route("go", { q: q });
    });
    if (!location.hash) input.focus();
  }

  // "Took “μῆνις” as a word the dictionaries hold. Also: as a search · …"
  function routeLine(q, decision) {
    const line = el("p", { class: "took" }, "Took ", libText("q", q), " as " + decision.took_as + ".");
    const also = decision.also || [];
    if (also.length) {
      line.appendChild(document.createTextNode(" Also: "));
      also.forEach((choice, i) => {
        if (i) line.appendChild(document.createTextNode(" · "));
        line.appendChild(el("a", { href: route(choice.screen, choice.args) }, choice.label));
      });
    }
    return line;
  }

  // No one reading chosen: every reading, each with the screen it opens.
  function routeChoices(decision) {
    return el("ul", { class: "copies route-choices" }, (decision.also || []).map((choice) =>
      el("li", {}, el("a", { href: route(choice.screen, choice.args) }, choice.label),
         el("span", { class: "count" }, " — " + (SCREEN_NAMES[choice.screen] || choice.screen)))));
  }

  async function goScreen(params) {
    setNav(null);
    clear(main);
    const q = params.get("q");
    if (!q) {
      main.appendChild(noteBlock("Type anything into the box at the top: a word, a reference (Iliad 1.1, " +
        "MATT 19.28, an address), a sign or a code point, a place, a language, a source. The box says what it " +
        "took it for and offers the other readings."));
      return;
    }
    const holder = main.appendChild(el("div", {}, el("p", { class: "count" }, "Reading it…")));
    const command = main.appendChild(commandSlot());
    const body = await api("route", { query: q });
    clear(holder);
    const decision = body.data && body.data.route;
    if (!decision) { holder.appendChild(body.ok ? noteBlock(body.note || "No answer.") : failure(body)); return; }
    if (decision.screen) {
      routeTaken = { q: q, decision: decision };
      location.replace(route(decision.screen, decision.args));
      return;
    }
    showCommand(command, body.data);
    holder.append(routeLine(q, Object.assign({}, decision, { also: [] })), routeChoices(decision));
  }

  // The line on the screen the box opened, above that screen's own form.
  function showRouteTaken() {
    const taken = routeTaken;
    routeTaken = null;
    if (taken) main.insertBefore(routeLine(taken.q, taken.decision), main.firstChild);
  }

  // -- the command line ---------------------------------------------------------
  //
  // Under each form, once an answer is drawn: the `nabu` command that gives
  // the same answer in a terminal — the tool's `command`, built on the
  // server from the arguments the tool ran with, never assembled here — a
  // Copy button, and a link to the Quickstart, which says how to run it.
  // Where the command line cannot do all the page did, the tool's
  // `command_note` says so under it. Each screen makes its slot with
  // commandSlot() and fills it with showCommand(); a control that draws a
  // new answer (a translation beside the passage) fills it again.

  const QUICKSTART_URL = "https://arvicco.github.io/nabu/quickstart/";
  let commandSlotNow = null;

  function commandSlot() {
    commandSlotNow = el("section", { class: "cmdline", hidden: true, "aria-label": "The same from the command line" });
    return commandSlotNow;
  }

  function showCommand(slot, data) {
    if (!slot) return;
    clear(slot);
    if (!data || !present(data.command)) { slot.hidden = true; return; }
    const code = el("code", { class: "cmd", dir: "ltr" }, data.command);
    const status = el("span", { class: "cmd-status", "aria-live": "polite" });
    const copy = el("button", { class: "small plain", type: "button", "aria-label": "Copy the command" }, "Copy");
    copy.addEventListener("click", async () => {
      try {
        await navigator.clipboard.writeText(data.command);
        status.textContent = "Copied.";
      } catch (e) {
        const range = document.createRange();
        range.selectNodeContents(code);
        const selection = window.getSelection();
        selection.removeAllRanges();
        selection.addRange(range);
        status.textContent = "Selected: copy it with your keyboard.";
      }
    });
    slot.append(
      el("p", { class: "cmd-head" }, el("b", {}, "The same from the command line"),
         el("a", { href: QUICKSTART_URL, rel: "noreferrer" }, "How to run this")),
      el("div", { class: "cmd-row" }, code, copy, status),
      present(data.command_note) ? el("p", { class: "cmd-note" }, data.command_note) : "",
      saveSetBox(data) || "");
    slot.hidden = false;
  }

  // -- the router ---------------------------------------------------------------

  function dispatch() {
    const hash = location.hash.replace(/^#/, "");
    const [screen, query] = hash.split("?", 2);
    const params = new URLSearchParams(query || "");
    const drawn = draw(screen, params);
    showRouteTaken();
    return drawn;
  }

  function draw(screen, params) {
    switch (screen) {
      case "go": return goScreen(params);
      case "read": return readScreen(params);
      case "define": return defineScreen(params);
      case "sign": return signScreen(params);
      case "concord": return concordScreen(params);
      case "descent": return descentScreen(params);
      case "lemma": return lemmaScreen(params);
      case "align": return alignScreen(params);
      case "place": return placeScreen(params);
      case "entity": return entityScreen(params);
      case "language": return languageScreen(params);
      case "languages": return languagesScreen(params);
      case "holdings": return holdingsScreen(params);
      case "kinds": return kindsScreen(params);
      case "source": return sourceScreen(params);
      case "stats": return statsScreen(params);
      case "signs": return signsScreen(params);
      case "vocab": return vocabScreen(params);
      case "sets": return setsScreen(params);
      default: return searchScreen(params);
    }
  }

  window.addEventListener("hashchange", dispatch);
  renderFooter();
  boxWire();
  about().then(dispatch);
})();
