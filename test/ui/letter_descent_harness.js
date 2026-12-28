// Runs lib/nabu/ui/public/app.js under a minimal stand-in for the browser's
// document and draws a letter's descent from the sign tool's real answer:
// the tree drawing the word-descent screen uses (dscDrawing) and the table
// of every step (dscLetterTable). Reports the drawing's boxes (their link
// and text) and the table's rows (their cells and links).
// Driven by test/ui/letter_descent_screen_test.rb:
//   node letter_descent_harness.js APP_JS ANSWER_JSON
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
  links() {
    const found = [];
    this.each((n) => { if (n.tagName === "A") found.push({ href: n.attributes.href, text: n.textContent }); });
    return found;
  }
}

globalThis.document = {
  createElement: (tag) => new Element(tag),
  createElementNS: (_ns, tag) => new Element(tag),
  createTextNode: (text) => new Text(text),
  getElementById: () => new Element("div"),
  querySelectorAll: () => []
};
globalThis.window = { addEventListener() {} };
globalThis.location = { hash: "" };
globalThis.fetch = () => Promise.reject(new Error("no network here"));

const [appPath, answerPath] = process.argv.slice(2);
const source = fs.readFileSync(appPath, "utf8");
const tail = /\}\)\(\);\s*$/;
if (!tail.test(source)) throw new Error("app.js no longer ends with its closing })();");
(0, eval)(source.replace(tail, "globalThis.nabuPanel = { dscDrawing, dscLetterTable, dscIsLetter };\n})();\n"));

const record = JSON.parse(fs.readFileSync(answerPath, "utf8")).data;
const tree = record.descent;
const nodes = new Map(tree.nodes.map((n) => [n.id, n]));
const params = new URLSearchParams("w=" + encodeURIComponent(record.glyph));
const svg = globalThis.nabuPanel.dscDrawing(tree, nodes, params);
const boxes = [];
svg.each((n) => {
  if (n.tagName === "G" && n.attributes.class === "dsc-node") {
    boxes.push({ links: n.links(), text: n.textContent });
  }
});
const paths = [];
svg.each((n) => { if (n.tagName === "PATH" && /\be\b/.test(n.attributes.class || "")) paths.push(n.attributes.class); });
const table = globalThis.nabuPanel.dscLetterTable(record);
const rows = [];
table.each((n) => {
  if (n.tagName === "TR") rows.push({ cells: n.children.map((c) => c.textContent), links: n.links() });
});
const letters = ["𐤀", "A", "ᚠ", "ـعـ", "father", "PS"].map((t) => globalThis.nabuPanel.dscIsLetter(t));
process.stdout.write(JSON.stringify({ boxes, paths, rows, letters }));
