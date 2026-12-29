// Runs lib/nabu/ui/public/app.js under a minimal stand-in for the browser's
// document and draws the Statistics panels (statsAnswer) and the Sign by
// sign reading (signsAnswer) from real tool answers, reporting each one's
// text, the links it carries and its table headers.
// Driven by test/ui/stats_screen_test.rb: node stats_harness.js APP_JS ANSWERS_JSON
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
(0, eval)(source.replace(tail, "globalThis.nabuStats = { statsAnswer, signsAnswer };\n})();\n"));

function report(node) {
  const links = [];
  const headers = [];
  node.each((n) => {
    if (n.tagName === "A") links.push({ href: n.attributes.href, text: n.textContent });
    if (n.tagName === "TH" && n.attributes.scope === "col") headers.push(n.textContent);
  });
  return { text: node.textContent, links: links, headers: headers };
}

const screens = globalThis.nabuStats;
const answers = JSON.parse(fs.readFileSync(answersPath, "utf8"));
const out = {};
for (const [name, [data, params]] of Object.entries(answers)) {
  const search = new URLSearchParams(params);
  out[name] = report(name === "signs" ? screens.signsAnswer(data, search) : screens.statsAnswer(search.get("panel"), data, search));
}
process.stdout.write(JSON.stringify(out));
