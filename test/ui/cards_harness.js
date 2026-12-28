// Runs lib/nabu/ui/public/app.js under a minimal stand-in for the browser's
// document and draws the card screens' bodies (placeCard, entityCard,
// languageCard, sourceCard, holdingRow) and the Read side panel from real
// tool answers, reporting each one's text and the links it carries.
// Driven by test/ui/cards_screen_test.rb and test/ui/route_box_test.rb (the
// one box: routeLine, routeChoices): node cards_harness.js APP_JS ANSWERS_JSON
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
  "globalThis.nabuCards = { placeCard, entityCard, languageCard, sourceCard, holdingRow, sidePanel, routeLine, routeChoices };\n})();\n"));

function report(node) {
  const links = [];
  const tables = [];
  node.each((n) => {
    if (n.tagName === "A") links.push({ href: n.attributes.href, text: n.textContent, classes: n.className });
    if (n.tagName === "CAPTION") tables.push(n.textContent);
  });
  return { text: node.textContent, links: links, captions: tables };
}

const cards = globalThis.nabuCards;
const answers = JSON.parse(fs.readFileSync(answersPath, "utf8"));
const out = {};
if (answers.place) out.place = report(cards.placeCard(answers.place));
if (answers.entity) out.entity = report(cards.entityCard(answers.entity));
if (answers.language) out.language = report(cards.languageCard(answers.language));
if (answers.source) out.source = report(cards.sourceCard(answers.source));
if (answers.holdings) out.holdings = answers.holdings.map((row) => report(cards.holdingRow(row)));
if (answers.panel) out.panel = report(cards.sidePanel(answers.panel));
// The one box: { name: { q, route } } → the line it shows, and the list
// when no reading was chosen.
if (answers.routes) {
  out.routes = {};
  for (const [name, taken] of Object.entries(answers.routes)) {
    out.routes[name] = { line: report(cards.routeLine(taken.q, taken.route)),
                         choices: report(cards.routeChoices(taken.route)) };
  }
}
process.stdout.write(JSON.stringify(out));
