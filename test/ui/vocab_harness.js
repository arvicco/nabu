// Runs lib/nabu/ui/public/app.js under a minimal stand-in for the browser's
// document and draws the Vocabulary screen's answers (vocabProfile,
// senseAnswer, formulasAnswer, notesAnswer), the Saved sets cards (setCard,
// setHref) and the box that saves a set under a command (saveSetBox),
// reporting each one's text and the links it carries.
// Driven by test/ui/vocab_screen_test.rb: node vocab_harness.js APP_JS ANSWERS_JSON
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
(0, eval)(source.replace(tail,
  "globalThis.nabuVocab = { vocabProfile, senseAnswer, formulasAnswer, notesAnswer, setCard, setHref, " +
  "saveSetBox, rememberRequest, vocabTabs };\n})();\n"));

function report(node) {
  const links = [];
  const captions = [];
  const forms = [];
  node.each((n) => {
    if (n.tagName === "A") links.push({ href: n.attributes.href, text: n.textContent });
    if (n.tagName === "CAPTION") captions.push(n.textContent);
    if (n.tagName === "FORM") forms.push(n.className);
  });
  return { text: node.textContent, links: links, captions: captions, forms: forms };
}

function drawn(nodes) {
  const box = document.createElement("div");
  for (const node of [].concat(nodes)) if (node) box.appendChild(node);
  return report(box);
}

const v = globalThis.nabuVocab;
const answers = JSON.parse(fs.readFileSync(answersPath, "utf8"));
const out = {};
if (answers.vocab) out.vocab = drawn(v.vocabProfile(answers.vocab));
if (answers.bare) out.bare = drawn(v.vocabProfile(answers.bare));
if (answers.sense) out.sense = drawn(v.senseAnswer(answers.sense));
if (answers.formulas) out.formulas = drawn(v.formulasAnswer(answers.formulas));
if (answers.notes) out.notes = drawn(v.notesAnswer(answers.notes));
if (answers.sets) {
  out.sets = answers.sets.map((row) => Object.assign(drawn(v.setCard(row, false)), { open: v.setHref(row) }));
}
out.tabs = drawn(v.vocabTabs("formulas"));
// The save box: shown under a command the page asked for on a screen that
// saves, and only there.
const asked = { command: "nabu search arma --limit 20" };
v.rememberRequest("search", { query: "arma", limit: 20 }, { data: asked });
v.rememberRequest("define", { lemma: "arma" }, { data: { command: "nabu define arma" } });
out.save = {
  search: drawn(v.saveSetBox(asked)),
  define: v.saveSetBox({ command: "nabu define arma" }) === null,
  unasked: v.saveSetBox({ command: "nabu search other" }) === null
};
process.stdout.write(JSON.stringify(out));
