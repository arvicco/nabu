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
    return timeline.date_class ? span + " (" + timeline.date_class + ")" : span;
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

  // A snippet with its match in [brackets] → the text with <mark> runs.
  function marked(snippet, language) {
    const node = libText("p", "", language);
    const parts = String(snippet).split(/\[([^\]]*)\]/);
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

  function languageLabel(record) {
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
    const label = el("span", { class: "lab lang" + (tier && tier !== "certain" ? " uncertain" : ""),
                               title: tip.join(" · ") }, name);
    const hue = familyHue(record);
    if (hue !== null) label.style.setProperty("--lab-fill", "var(--fam-" + hue + ")");
    return label;
  }

  // A hit's date {span, basis}, or a record's timeline: "29–19 BCE, composition".
  function dateText(record) {
    if (record.date && present(record.date.span)) {
      return record.date.span + (record.date.basis ? ", " + record.date.basis : "");
    }
    const line = record.timeline;
    if (!line || typeof line !== "object") return null;
    const span = dateLabel({ not_before: line.not_before, not_after: line.not_after });
    return span ? span + (line.date_class ? ", " + line.date_class : "") : null;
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
    return pick(record, "place") || (record.timeline && pick(record.timeline, "place"));
  }

  function labelStrip(record) {
    const strip = el("span", { class: "labels" });
    if (!record) return strip;
    const neutral = (text, what) => (present(text) ? el("span", { class: "lab", title: what }, text) : null);
    strip.append(...[languageLabel(record), neutral(dateText(record), "date"), neutral(kindText(record), "kind"),
                     neutral(placeText(record), "place"),
                     present(record.license_class) ? licenceChip(record) : null].filter(Boolean));
    return strip;
  }

  // -- Search ---------------------------------------------------------------------

  function searchForm(params) {
    const q = el("input", { class: "q text", name: "q", value: params.get("q") || "", "aria-label": "Search words",
                            placeholder: "words, \"a phrase\", or a prefix*" });
    q.dir = "auto";
    const field = (name, label, placeholder) =>
      el("label", {}, label, el("input", { name: name, value: params.get(name) || "", placeholder: placeholder || "" }));
    const form = el("form", { class: "ask" }, q, el("button", { type: "submit" }, "Search"));
    const filters = el("div", { class: "filters" },
      field("lang", "Language", "grc, lat, …"), field("source", "Source", "slug"),
      field("from", "From", "year, -300"), field("to", "To", "year"));
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      const values = { q: q.value.trim() };
      filters.querySelectorAll("input").forEach((input) => { values[input.name] = input.value.trim(); });
      location.hash = route("search", values);
    });
    return [form, filters];
  }

  async function searchScreen(params) {
    setNav("search");
    clear(main);
    main.append(...searchForm(params));
    const q = params.get("q");
    if (!q) {
      main.appendChild(noteBlock("Matching ignores accents and other marks (μηνιν finds μῆνιν); " +
        "the lines are shown as stored. Put a phrase in double quotes; end a word with * for a prefix."));
      return;
    }
    const args = { query: q, limit: 20 };
    for (const key of ["lang", "source"]) if (params.get(key)) args[key] = params.get(key);
    for (const key of ["from", "to"]) {
      const value = params.get(key);
      if (value && /^-?\d+$/.test(value)) args[key] = parseInt(value, 10);
    }
    const holder = el("div", {}, el("p", { class: "count" }, "Searching…"));
    main.appendChild(holder);
    const body = await api("search", args);
    clear(holder);
    if (!body.data) { holder.appendChild(failure(body)); return; }
    const matches = body.data.matches || [];
    holder.appendChild(el("p", { class: "count" }, matches.length + " shown" + (body.data.note ? " — " + body.data.note : "")));
    for (const hit of matches) holder.appendChild(searchHit(hit));
    for (const key of ["ranking_note", "order_note", "hint"]) {
      if (present(body.data[key])) holder.appendChild(noteBlock(body.data[key]));
    }
  }

  function searchHit(hit) {
    const work = pick(hit, "document");
    // The label strip carries the hit's language or lect, its date, kind,
    // place and licence class.
    const also = Array.isArray(hit.also_held_in) && hit.also_held_in.length
      ? el("span", {}, "also held in " + hit.also_held_in.length + " more") : null;
    return el("article", { class: "card" },
      el("div", { class: "strip" }, labelStrip(hit)),
      marked(hit.snippet || hit.text || "", hit.language),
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
        extra.appendChild(body.data ? parallelView(body.data) : failure(body));
      });
      return button;
    };
    const translate = offer ? besideButton(offer, false) : null;
    const alsoBeside = offer && Array.isArray(offer.others)
      ? offer.others.flatMap((other) => [" ", besideButton(other, true)]) : [];
    const section = el("section", {},
      el("h1", {}, [author, title].filter(present).join(", ") + (suffix ? " " + suffix : "")),
      el("p", { class: "sub" }, (data.source || "") + " ", labelStrip(data)),
      el("p", {}, view.earlier),
      text,
      el("p", {}, view.later),
      data.withdrawn ? noteBlock("This passage is withdrawn upstream; it is kept and shown flagged.") : null,
      el("p", {}, translate, ...alsoBeside, translate ? " " : null, verticalSwitch(text), " ",
         el("a", { href: route("read", { urn: data.document_urn }) }, "The whole document")),
      extra);
    return el("div", { class: "reading" }, section, sidePanel(data));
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
    add("Language", el("p", {}, data.language + (data.lect ? " (" + data.lect +
      (data.lect_certainty && data.lect_certainty.tier ? " — " + data.lect_certainty.tier : "") + ")" : "")));
    const upstream = upstreamLines(data.upstream);
    add("Where it came from", el("p", {}, data.source || "",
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
      const label = [other.title, other.source, other.role].filter(present).join(" · ");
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
    const w = params.get("w");
    if (!w) { main.appendChild(noteBlock("Marks are optional: μηνις finds μῆνις.")); return; }
    const holder = el("div", {}, el("p", { class: "count" }, "Looking up…"));
    main.appendChild(holder);
    const args = { lemma: w, limit: 10 };
    if (params.get("lang")) args.lang = params.get("lang");
    const body = await api("define", args);
    clear(holder);
    if (!body.data) { holder.appendChild(failure(body)); return; }
    const entries = body.data.entries || [];
    holder.appendChild(libText("h1", w, entries[0] && entries[0].language));
    // The tool's overview names every dictionary that has the word, beyond
    // the entries shown; without it the shown entries stand in.
    const overview = Array.isArray(body.data.overview) ? body.data.overview : entries.map((e) => (
      { dictionary: e.dictionary, gloss: e.gloss, entries: 1, language: e.language, language_name: e.language_name,
        lect: e.lect, lect_name: e.lect_name, family: e.family }));
    const total = overview.reduce((sum, row) => sum + (row.entries || 1), 0);
    holder.appendChild(el("p", { class: "count" },
      total + " entries in " + overview.length + " dictionar" + (overview.length === 1 ? "y" : "ies") +
      ", " + entries.length + " shown" + (body.data.note ? " — " + body.data.note : "")));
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
    if (resolved.length) {
      card.appendChild(el("details", {}, el("summary", {}, resolved.length + " citations found in the library"),
        el("ul", { class: "copies" }, resolved.map((c) => el("li", {}, readLink(c.resolved_urn, c.label), " ",
                                                             el("span", { class: "urn" }, c.resolved_urn))))));
    }
    if (entry.license) card.appendChild(el("p", { class: "licence" }, "Licence: " + entry.license));
    card.appendChild(el("p", { class: "urn" }, entry.urn));
    return card;
  }

  // One row of the overview of dictionaries holding the word: the
  // dictionary, the language or lect of its headwords, the gloss.
  function overviewRow(row) {
    const cell = el("td", { class: "labels-cell" }, labelStrip(row));
    return el("tr", {}, el("td", {}, row.dictionary), cell,
      libText("td", (row.gloss || "") + (row.entries > 1 ? " (" + row.entries + " entries)" : ""), null));
  }

  // -- Signs ----------------------------------------------------------------------

  async function signScreen(params) {
    setNav("sign");
    clear(main);
    const q = el("input", { class: "q text", name: "q", value: params.get("q") || "", "aria-label": "Sign",
                            placeholder: "𓋹, S34, 𒀭, AN, MZL10, 水, qi, …" });
    const chosen = params.get("as") || "any";
    const as = el("select", { name: "as", "aria-label": "Read it as" },
      SIGN_QUALIFIERS.map(([value, label]) => el("option", { value: value, selected: chosen === value }, label)));
    const form = el("form", { class: "ask" }, q, as, el("button", { type: "submit" }, "Show the sign"));
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      location.hash = route("sign", { q: q.value.trim(), as: as.value === "any" ? "" : as.value });
    });
    main.appendChild(form);
    main.appendChild(noteBlock("Every sign is printed with its code point and its catalogue codes beside the glyph: " +
      "where this computer lacks a font for it, a box shows next to the answer, never instead of it. Fonts that help: " +
      "Noto Sans Egyptian Hieroglyphs and Noto Sans Cuneiform (macOS ships both; Linux packages; free downloads), " +
      "Segoe UI Historic (ships with Windows 10 and 11). No font covers the hieroglyphs added in Unicode 16 yet."));
    const query = params.get("q");
    if (!query) return;
    const holder = el("div", {}, el("p", { class: "count" }, "Looking up…"));
    main.appendChild(holder);
    const args = { query: query };
    if (params.get("as")) args.as = params.get("as");
    for (const key of ["offset", "tone"]) if (params.get(key)) args[key] = Number(params.get(key));
    const body = await api("char", args);
    clear(holder);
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
    ["han", "Han character"], ["han-reading", "Han reading (pinyin, on/kun)"], ["identity", "Identity (code point)"]];

  // One lens's answer, drawn by its kind.
  function signAnswer(query, data, params) {
    if (data.kind === "han") return hanCard(data);
    if (data.kind === "han-reading") return readingList(query, data, params);
    if (data.kind === "identity") return identityCard(data);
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
      field("lang", "Language", "grc, lat, …"), field("source", "Source", "slug"),
      field("from", "From", "year, -300"), field("to", "To", "year"), field("century", "Century", "5, -2"),
      el("label", {}, "Order", sort));
    const submit = (event) => {
      if (event) event.preventDefault();
      const values = { q: q.value.trim(), mode: mode.value, sort: sort.value };
      filters.querySelectorAll("input").forEach((input) => { values[input.name] = input.value.trim(); });
      location.hash = route("concord", values);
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
    for (const key of ["lang", "source", "sort"]) if (params.get(key)) args[key] = params.get(key);
    for (const key of ["from", "to", "century"]) {
      const value = params.get(key);
      if (value && /^-?\d+$/.test(value)) args[key] = parseInt(value, 10);
    }
    return args;
  }

  function concordParams(params, changes) {
    const values = {};
    for (const [key, value] of params.entries()) values[key] = value;
    return route("concord", Object.assign(values, changes));
  }

  async function concordScreen(params) {
    setNav("concord");
    main.classList.add("wide");
    clear(main);
    main.append(...concordForm(params));
    const q = params.get("q");
    if (!q) {
      main.appendChild(noteBlock("Every line that holds the words, the keyword in one column and its context either side. " +
        "Matching ignores accents and other marks; the lines are shown as stored. A lemma finds every inflected form " +
        "in the annotated texts. Order the lines by the word before or after the keyword to see its company."));
      return;
    }
    const page = Math.max(1, parseInt(params.get("page") || "1", 10) || 1);
    const offset = (page - 1) * CONCORD_LINES;
    const holder = el("div", {}, el("p", { class: "count" }, "Reading the lines…"));
    main.appendChild(holder);
    const body = await api("concord", concordArgs(params, offset));
    clear(holder);
    if (!body.data) { holder.appendChild(failure(body)); return; }
    const data = body.data;
    const rows = data.rows || [];
    holder.appendChild(el("p", { class: "count" }, data.note || ""));
    if (!rows.length) {
      if (data.coverage) holder.appendChild(noteBlock(data.coverage));
      return;
    }
    holder.appendChild(concordCounts(data.counts, data.total, data.total_bounded, params));
    for (const note of data.notes || []) holder.appendChild(noteBlock(note));
    holder.appendChild(concordLines(rows, params));
    holder.appendChild(concordPaging(params, page, offset, rows.length, data));
  }

  // The counts above the lines: how the matches read fall by language,
  // century and source. Language and source narrow the concordance.
  function concordCounts(counts, total, bounded, params) {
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
    line("Language", counts.language, "language", "lang");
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
        el("div", { class: "kwic-meta", role: "cell" }, labelStrip(row), " ",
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

  // -- the router ---------------------------------------------------------------

  function dispatch() {
    const hash = location.hash.replace(/^#/, "");
    const [screen, query] = hash.split("?", 2);
    const params = new URLSearchParams(query || "");
    switch (screen) {
      case "read": return readScreen(params);
      case "define": return defineScreen(params);
      case "sign": return signScreen(params);
      case "concord": return concordScreen(params);
      default: return searchScreen(params);
    }
  }

  window.addEventListener("hashchange", dispatch);
  renderFooter();
  about().then(dispatch);
})();
