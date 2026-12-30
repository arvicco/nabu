// Runs lib/nabu/ui/public/app.js under a minimal stand-in for the browser's
// document and draws the Search, Concordance, source, People, Kinds of
// text and Vocabulary screens
// for each scenario (an address after "#"), answering the page's calls
// from REAL tool answers the test prepared per route (a list: one per
// call, in order), and reports what each screen asked and drew: its
// calls, its text, its links and its choices.
// Driven by test/ui/search_concord_screens_test.rb and
// test/ui/holdings_routes_test.rb:
//   node search_screen_harness.js APP_JS SCENARIOS_JSON
"use strict";

const fs = require("fs");

class Text {
  constructor(text) { this.text = String(text); }
  get textContent() { return this.text; }
}

class Element {
  constructor(tag) {
    this.tagName = tag.toUpperCase();
    this.children = [];
    this.attributes = {};
    this.className = "";
    this.dataset = {};
    this.style = { props: {}, setProperty(key, value) { this.props[key] = value; } };
    this.classList = { add() {}, remove() {}, toggle() {} };
  }
  appendChild(child) { this.children.push(child); return child; }
  append(...children) { children.forEach((c) => this.appendChild(typeof c === "string" ? new Text(c) : c)); }
  removeChild(child) { this.children = this.children.filter((c) => c !== child); return child; }
  get firstChild() { return this.children[0] || null; }
  after() {}
  querySelector() { return null; }
  querySelectorAll() { return []; }
  setAttribute(key, value) { this.attributes[key] = value; }
  getAttribute(key) { return this.attributes[key]; }
  addEventListener() {}
  set textContent(value) { this.children = [new Text(value)]; }
  get textContent() { return this.children.map((c) => c.textContent).join(""); }
  each(visit) {
    visit(this);
    this.children.forEach((c) => { if (c instanceof Element) c.each(visit); });
  }
}

const byId = {};
globalThis.document = {
  createElement: (tag) => new Element(tag),
  createTextNode: (text) => new Text(text),
  getElementById: (id) => (byId[id] = byId[id] || new Element("div")),
  querySelectorAll: () => []
};
globalThis.window = { addEventListener() {} };
globalThis.location = { hash: "" };

const [appPath, scenariosPath] = process.argv.slice(2);
const scenarios = JSON.parse(fs.readFileSync(scenariosPath, "utf8"));
let answers = {};
let calls = [];
// The page's one network: this program. /api/about never answers here, so
// the page's own first draw never runs beside the scenario's.
globalThis.fetch = (url, init) => {
  if (url === "/api/about") return new Promise(() => {});
  const name = url.replace("/api/", "");
  calls.push({ route: name, body: JSON.parse(init.body) });
  const queue = answers[name] || [];
  const answer = queue.shift() || { ok: false, error: "no answer prepared for " + name };
  return Promise.resolve({ status: 200, json: () => Promise.resolve(answer) });
};

const source = fs.readFileSync(appPath, "utf8");
const tail = /\}\)\(\);\s*$/;
if (!tail.test(source)) throw new Error("app.js no longer ends with its closing })();");
(0, eval)(source.replace(tail,
  "globalThis.nabuScreens = { search: searchScreen, concord: concordScreen, source: sourceScreen, " +
  "entity: entityScreen, kinds: kindsScreen, vocab: vocabScreen };\n})();\n"));

function report(node) {
  const links = [];
  const choices = {};
  const fields = [];
  node.each((n) => {
    if (n.tagName === "A") links.push({ href: n.attributes.href, text: n.textContent, title: n.attributes.title || null,
                                        classes: n.className });
    if (n.tagName === "INPUT") fields.push(n.attributes.name);
    if (n.tagName === "SELECT") {
      choices[n.attributes.name] = n.children.map((o) => ({ value: o.attributes.value, text: o.textContent,
                                                            selected: o.attributes.selected !== undefined }));
    }
  });
  return { text: node.textContent, links: links, choices: choices, fields: fields };
}

(async () => {
  const main = document.getElementById("main");
  const out = {};
  for (const [name, scenario] of Object.entries(scenarios)) {
    answers = scenario.answers || {};
    calls = [];
    const [screen, query] = scenario.address.split("?", 2);
    await globalThis.nabuScreens[screen](new URLSearchParams(query || ""));
    out[name] = Object.assign(report(main), { calls: calls });
  }
  process.stdout.write(JSON.stringify(out));
})().catch((e) => { process.stderr.write(String(e && e.stack || e)); process.exit(1); });
