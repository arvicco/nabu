// Runs lib/nabu/ui/public/app.js under a minimal stand-in for the browser's
// document and draws the read screen's panel of parallels and links
// (connectionsBody) from real tool answers, and the line naming a
// translation's translator and the other translators (translatorsLine).
// Reports each block of the panel in order: its tag, its text, its links.
// Driven by test/ui/passage_connections_test.rb:
//   node passage_connections_harness.js APP_JS ANSWERS_JSON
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
(0, eval)(source.replace(tail, "globalThis.nabuPanel = { connectionsBody, translatorsLine };\n})();\n"));

const answers = JSON.parse(fs.readFileSync(answersPath, "utf8"));
const out = {};
if (answers.parallels || answers.links) {
  const box = globalThis.nabuPanel.connectionsBody(answers.parallels, answers.links, answers.long_words || 0);
  out.blocks = box.children.map((block) => ({
    tag: block.tagName.toLowerCase(),
    text: block.textContent,
    items: block.tagName === "UL" ? block.children.map((li) => ({ text: li.textContent, links: li.links() })) : null,
    labels: block.tagName === "UL"
      ? block.children.map((li) => {
        let strip = null;
        li.each((n) => { if (!strip && n.className === "labels") strip = n; });
        return strip ? strip.children.length : 0;
      })
      : null
  }));
}
if (answers.parallel_view) {
  const line = globalThis.nabuPanel.translatorsLine(answers.parallel_view);
  out.translators = line ? { text: line.textContent, links: line.links() } : null;
}
process.stdout.write(JSON.stringify(out));
