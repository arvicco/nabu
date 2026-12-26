// Runs lib/nabu/ui/public/app.js under a minimal stand-in for the browser's
// document and draws one dictionary entry card (entryCard) from a real
// define answer, reporting its sense-by-sense block: each sense row's text,
// its depth and the links it carries.
// Driven by test/ui/entry_senses_test.rb: node entry_senses_harness.js APP_JS ENTRY_JSON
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
  find(name) {
    let found = null;
    this.each((n) => { if (!found && n.className.split(/\s+/).includes(name)) found = n; });
    return found;
  }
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

const [appPath, entryPath] = process.argv.slice(2);
const source = fs.readFileSync(appPath, "utf8");
const tail = /\}\)\(\);\s*$/;
if (!tail.test(source)) throw new Error("app.js no longer ends with its closing })();");
(0, eval)(source.replace(tail, "globalThis.nabuCards = { entryCard };\n})();\n"));

const card = globalThis.nabuCards.entryCard(JSON.parse(fs.readFileSync(entryPath, "utf8")));
const tree = card.find("sense-tree");
const rows = [];
if (tree) {
  tree.children.forEach((row) => {
    const links = [];
    row.each((n) => { if (n.tagName === "A") links.push({ href: n.attributes.href, text: n.textContent }); });
    rows.push({ text: row.children[0].textContent, depth: (row.style.props || {})["--depth"] || null, links: links });
  });
}
process.stdout.write(JSON.stringify({ tree: Boolean(tree), rows: rows }));
