#!/usr/bin/env node
'use strict';
// Checks the dataset: file hashes from manifest.json, every German note bound to an existing Masorah context
// (same type, label and reading UUIDs), the notes.tsv row count and the totals in manifest.json.
// Usage: node scripts/validate.cjs   (from the repository root; Node.js 18+)
const fs = require('fs'), path = require('path'), crypto = require('crypto');
const ROOT = path.resolve(__dirname, '..');
const read = f => fs.readFileSync(path.join(ROOT, f));
const manifest = JSON.parse(read('manifest.json'));
const errors = [];
const fail = m => { if (errors.length < 50) errors.push(m); else if (errors.length === 50) errors.push('…'); };

for (const [f, h] of Object.entries(manifest.files)) {
  if (!fs.existsSync(path.join(ROOT, f))) { fail('missing ' + f); continue; }
  if (crypto.createHash('sha256').update(read(f)).digest('hex') !== h) fail('hash differs: ' + f);
}

let notes = 0, readings = 0, translated = 0;
for (const m of manifest.manuscripts) {
  const ms = JSON.parse(read(m.file)), tr = JSON.parse(read(m.translations));
  if (ms.id !== m.id || tr.manuscript !== m.id) fail('manuscript id mismatch: ' + m.file);
  const ctx = new Map();
  for (const p of ms.pages) for (const c of p.contexts || []) ctx.set(c.uuid, c);
  for (const [uuid, n] of Object.entries(tr.notes)) {
    const c = ctx.get(uuid);
    if (!c) { fail(`${m.label}: translation for unknown context ${uuid}`); continue; }
    if (c.type !== n.type || c.label !== n.label) fail(`${m.label} ${uuid}: type/label differ from source`);
    const src = new Set((c.readings || []).map(r => r.uuid));
    for (const r of n.readings) {
      if (!src.has(r.uuid)) fail(`${m.label} ${uuid}: reading ${r.uuid} not in source`);
      if (!['draft', 'partial'].includes(r.status)) fail(`${m.label} ${r.uuid}: status ${r.status}`);
      translated++;
    }
  }
  for (const p of ms.pages) for (const c of p.contexts || []) {
    if (!['mp', 'mm', 'mf'].includes(c.type) || !(c.readings || []).some(r => (r.text || '').trim())) continue;
    notes++; readings += c.readings.length;
  }
}
const tsvRows = read('data/notes.tsv').toString().split('\n').filter(Boolean).length - 1;
const k = manifest.counts;
if (notes !== k.masoraNotes) fail(`notes ${notes} ≠ manifest ${k.masoraNotes}`);
if (readings !== k.masoraReadings || tsvRows !== readings) fail(`readings ${readings} / tsv ${tsvRows} ≠ manifest ${k.masoraReadings}`);
if (translated !== k.readingsWithGerman) fail(`German readings ${translated} ≠ manifest ${k.readingsWithGerman}`);

if (errors.length) { console.error(errors.join('\n')); process.exit(1); }
console.log(`ok: ${manifest.manuscripts.length} manuscripts, ${notes} notes, ${readings} readings, ${translated} with German; ${Object.keys(manifest.files).length} files match manifest.json`);
