// Runs lib/nabu/ui/public/app.js under a minimal stand-in for the browser's
// document (no library, no network) and renders every card of text and of
// dictionary entry from real tool answers, reporting each card's labels.
// Driven by test/ui/label_strip_test.rb: node label_strip_harness.js APP_JS ANSWERS_JSON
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
    const self = this;
    this.classList = {
      add(name) { self.className = (self.className + " " + name).trim(); },
      remove() {},
      toggle() {}
    };
  }
  appendChild(child) { this.children.push(child); child.parentNode = this; return child; }
  append(...children) { children.forEach((c) => this.appendChild(typeof c === "string" ? new Text(c) : c)); }
  insertBefore(child, ref) {
    const at = this.children.indexOf(ref);
    this.children.splice(at < 0 ? this.children.length : at, 0, child);
    return child;
  }
  removeChild(child) { this.children = this.children.filter((c) => c !== child); return child; }
  after() {}
  get firstChild() { return this.children[0] || null; }
  setAttribute(key, value) { this.attributes[key] = value; }
  getAttribute(key) { return this.attributes[key]; }
  addEventListener() {}
  scrollIntoView() {}
  set textContent(value) { this.children = [new Text(value)]; }
  get textContent() { return this.children.map((c) => c.textContent).join(""); }
  classes() { return this.className.split(/\s+/).filter(Boolean); }
  each(visit) {
    visit(this);
    this.children.forEach((c) => { if (c instanceof Element) c.each(visit); });
  }
  querySelector(selector) {
    const wanted = selector.split(".").filter(Boolean);
    let found = null;
    this.each((n) => { if (!found && n !== this && wanted.every((c) => n.classes().includes(c))) found = n; });
    return found;
  }
  querySelectorAll() { return []; }
}

globalThis.document = {
  createElement: (tag) => new Element(tag),
  createTextNode: (text) => new Text(text),
  getElementById: () => new Element("div"),
  querySelectorAll: () => []
};
globalThis.window = { addEventListener() {} };
globalThis.location = { hash: "" };
globalThis.fetch = () => Promise.reject(new Error("no network here"));

const [appPath, answersPath] = process.argv.slice(2);
const source = fs.readFileSync(appPath, "utf8");
const tail = /\}\)\(\);\s*$/;
if (!tail.test(source)) throw new Error("app.js no longer ends with its closing })();");
const exposed = "globalThis.nabuCards = { labelStrip, searchHit, passageView, documentView, parallelView, " +
  "entryCard, overviewRow, otherCopies, defineGroups, sidePanel };\n})();\n";
(0, eval)(source.replace(tail, exposed));

const cards = globalThis.nabuCards;
const answers = JSON.parse(fs.readFileSync(answersPath, "utf8"));

function report(name, node) {
  const labels = [];
  node.each((n) => {
    const classes = n.classes();
    if (classes.includes("lab") || classes.includes("chip")) {
      labels.push({ classes: classes, text: n.textContent, title: n.attributes.title || null,
                    fill: n.style.props["--lab-fill"] || null });
    }
  });
  return { card: name, labels: labels, text: node.textContent };
}

const out = [];
answers.hits.forEach((hit, i) => out.push(report("search hit " + i, cards.searchHit(hit))));
out.push(report("read screen head", cards.passageView(answers.passage)));
out.push(report("document head", cards.documentView(answers.document)));
out.push(report("translation view", cards.parallelView(answers.parallel)));
answers.works.forEach((work, i) => out.push(report("also held " + i, cards.otherCopies(work))));
answers.entries.forEach((entry, i) => out.push(report("entry " + i, cards.entryCard(entry))));
answers.overview.forEach((row, i) => out.push(report("overview row " + i, cards.overviewRow(row))));
if (answers.define) {
  const grouped = cards.defineGroups(answers.define, "kalb-");
  grouped.each((n) => {
    if (n.classes().includes("dlang")) out.push(report("grouped language " + out.length, n));
  });
  out.push(report("grouped overview", grouped));
}
out.push(report("strip of a bare record", cards.labelStrip({ language: "xyz", license_class: "open" })));
// The colour key: branch before family; an isolate takes the neutral fill.
const branchRecords = {
  "latin by branch": { language: "lat", language_name: "Latin", family: "ine", branch: "itc" },
  "greek by branch": { language: "grc", language_name: "Ancient Greek", family: "ine", branch: "grk" },
  "mycenaean beside greek": { language: "gmy", language_name: "Mycenaean Greek", family: "ine", branch: "gmy" },
  "hebrew by branch": { language: "hbo", language_name: "Hebrew", family: "afa", branch: "sem" },
  "mayan by family": { language: "quc", language_name: "K'iche'", family: "myn" },
  "sumerian isolate": { language: "sux", language_name: "Sumerian", family: "sux" }
};
for (const [name, record] of Object.entries(branchRecords)) out.push(report(name, cards.labelStrip(record)));
// The read screen's side panel: its language line, by name.
if (answers.panel) out.push(Object.assign(report("side panel", cards.sidePanel(answers.panel)), { panel: true }));
process.stdout.write(JSON.stringify(out));
