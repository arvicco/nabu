---
title: Sample results
permalink: /samples/
description: >-
  What a search, a passage, a dictionary entry and a concordance look like
  in Nabu, set out for a reader without a terminal, each with the command
  that produced it.
---

Nabu is used from the command line, or through an AI assistant, so its
answers arrive as text in a terminal. This page sets four of them out as
they would read on a page, for anyone deciding whether the library is
worth installing. Each was taken from a run against the full library on
**25 December 2026**; the command stands above it, exactly as typed in a
Nabu checkout, and anything left out is said. All four follow one word,
μῆνις, “wrath”, the first word of the *Iliad*, and every text shown is
public domain or held under an attribution licence. The same commands
work in your own library once it holds these sources
([Quickstart]({{ '/quickstart/' | relative_url }})); an assistant reaches
them through the [Assistant]({{ '/mcp/' | relative_url }}) page's tools.

## A search

A phrase search across every Greek text in the library. Accents and
capitals do not matter in the query; the hit shows the text as the
edition prints it, with the matched word marked. The filter keeps texts
held under an attribution licence.

<p class="command-line">Command: <code class="command">bin/nabu search "μῆνιν ἄειδε" --license attribution --limit 4</code></p>

<div class="result result-search">
<ol class="hits">
<li><span class="text"><mark>Μῆνιν</mark> ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος</span><br>
<span class="urn">urn:cts:greekLit:tlg0012.tlg001.cllg-grc1:1.1</span> <span class="label">grc</span></li>
<li><span class="text"><mark>μῆνιν</mark> ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος</span><br>
<span class="urn">urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1</span> <span class="label">grc</span></li>
<li><span class="text"><mark>Μῆνιν</mark> ἄειδε μαθὼν καὶ Μῆνιν ἄειδε διδάξας,</span><br>
<span class="urn">urn:cts:greekLit:tlg7052.tlg003.cllg-grc1:145.1</span> <span class="label">grc</span></li>
<li><span class="text">" <mark>μῆνιν</mark> ἄειδε θεά".</span><br>
<span class="urn">urn:nabu:glaux:1168-001:1027791</span> <span class="label">grc</span></li>
</ol>
<p class="result-note">4 hits. The earliest-composed text holding these
words as one phrase leads (the work itself before the later texts that
quote it); the rest keep their rank.</p>
</div>

Each hit is a URN, a stable address in the library: the first two are
the *Iliad* in two editions, the last two are later texts quoting it.
Any URN opens with `bin/nabu show`, as below.

## A passage

One line read by its URN. The passage comes with everything the library
knows about it: the work and its author, the source and the licence it is
held under, the upstream revision it was taken from, the language stage
and the date of composition.

<p class="command-line">Command: <code class="command">bin/nabu show urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1</code></p>

<div class="result result-passage">
<p class="passage">μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος</p>
<p class="urn">urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1 <span class="label">grc</span></p>
<dl>
<dt>Document</dt><dd><em>Iliad</em> (urn:cts:greekLit:tlg0012.tlg001.perseus-grc2)</dd>
<dt>Author</dt><dd>Homer</dd>
<dt>Source</dt><dd>perseus-greek</dd>
<dt>Licence</dt><dd><span class="label">attribution</span></dd>
<dt>Revision</dt><dd>1</dd>
<dt>Upstream</dt><dd>pin daa9bbe6fd77, last synced 2026-12-12 (retrieval date not recorded)</dd>
<dt>Language stage</dt><dd>grc:cla, Classical Greek (probable; a rule for the source, an approximation)</dd>
<dt>Date</dt><dd>800–701 BCE, date of composition, from the GLAUx concordance</dd>
<dt>The same work</dt><dd>10 other holdings, each with its URN; among them three further editions, translations into Polish, Arabic and English, and papyrus witnesses</dd>
</dl>
<p class="result-note">Left out here: the load record (when the passage
entered this library) and the list of the ten other holdings.</p>
</div>

With `--parallel`, the same command sets the Greek beside the Perseus
English translation, line by line where the translation allows it.

## A dictionary entry

The word looked up in Liddell–Scott–Jones, *A Greek-English Lexicon*.
The entry prints whole, and every citation in it that points at a text
the library holds is resolved to that passage's URN, so the cited line
can be opened.

<p class="command-line">Command: <code class="command">bin/nabu define μῆνις --dictionary lsj</code></p>

<div class="result result-entry">
<p><strong>μῆνις</strong> <span class="label">grc</span> — A Greek-English Lexicon (Liddell-Scott-Jones) <span class="label">attribution</span><br>
<span class="urn">urn:nabu:dict:lsj:n67485</span></p>
<p>Gloss: <strong>wrath</strong></p>
<p>μῆνις, Dor. and Aeol. μᾶν-, ἡ, gen.<br>
A. μήνιος Pl. R. 390e, later μήνιδος Ael. Fr. 80, Them. Or. 22.265d,
Jul. Or. 2.50b, AP 9.168 (Pall.):—wrath; from Hom. downwds. freq. of the
wrath of the gods, Il. 5.34, al., A. Ag. 701 (lyr.), Pl. Lg. 880e,
Men. 585; μῆνιν ἔχειν ἀπὸ θεοῦ Vett. Val. 184.3; μ. χθονίων Pi. P. 4.159;
also of the dead worshipped as heroes, τοῖσι μ. κατέσκηψε Ταλθυβίου
Hdt. 7.134, cf. 137; μ. τῶν τετελευτηκότων Pl. Hp.Ma. 282a; of injured
parents, A. Ag. 155 (lyr.), Ch. 294; of suppliants, Id. Eu. 234, cf.
E. Heracl. 762 (lyr.): but also, generally, of the wrath of Achilles,
Il. 1.1, al., cf. Alc. Supp. 10.7; of the revengeful temper of a people,
Hes. Sc. 21, Hdt. 7.229: c. gen. objecti, ὅτου . . μ. τοσήνδε πράγματος
στήσας ἔχεις S. OT 699: in pl., Αἰήταο μήνιες A.R. 4.1205.</p>
<p class="meta">Resolved citations, each a passage held in this library:</p>
<dl>
<dt>Pl. R. 390e</dt><dd class="urn">urn:cts:greekLit:tlg0059.tlg030.cllg-grc1:390e</dd>
<dt>Ael. Fr. 80</dt><dd class="urn">urn:cts:greekLit:tlg0545.tlg004.1st1K-grc1:80</dd>
<dt>Them. Or. 22.265d</dt><dd class="urn">urn:cts:greekLit:tlg2001.tlg022.cllg-grc1:265d</dd>
<dt>Il. 5.34</dt><dd class="urn">urn:cts:greekLit:tlg0012.tlg001.cllg-grc1:5.34</dd>
<dt>A. Ag. 701</dt><dd class="urn">urn:cts:greekLit:tlg0085.tlg005.1st1K-grc1:701</dd>
<dt>Pl. Lg. 880e</dt><dd class="urn">urn:cts:greekLit:tlg0059.tlg034.cllg-grc1:880e</dd>
<dt>Pi. P. 4.159</dt><dd class="urn">urn:cts:greekLit:tlg0033.tlg002.cllg-grc1:4.159</dd>
<dt>Hdt. 7.134</dt><dd class="urn">urn:cts:greekLit:tlg0016.tlg001.cllg-grc1:7.134</dd>
<dt>Pl. Hp.Ma. 282a</dt><dd class="urn">urn:cts:greekLit:tlg0059.tlg025.cllg-grc1:282a</dd>
<dt>A. Ag. 155</dt><dd class="urn">urn:cts:greekLit:tlg0085.tlg005.1st1K-grc1:155</dd>
<dt>Ch. 294</dt><dd class="urn">urn:cts:greekLit:tlg0085.tlg006.1st1K-grc1:294</dd>
<dt>Id. Eu. 234</dt><dd class="urn">urn:cts:greekLit:tlg0085.tlg007.1st1K-grc1:234</dd>
</dl>
<p class="result-note">… and 5 more (<code>--long</code> shows all).</p>
</div>

Without `--dictionary`, the same lookup answers from every Greek
dictionary the library holds, each entry under its own licence.

## A concordance

Every line holding the word, with the word in a fixed column and its
context to either side, so usage can be read down the page. This one is
limited to the Perseus Greek texts.

<p class="command-line">Command: <code class="command">bin/nabu concord μῆνιν --source perseus-greek --limit 8</code></p>

<div class="result result-concordance">
<div class="kwic-wrap">
<table class="kwic">
<tbody>
<tr><td class="left">ἔμμεναι. ἀλλʼ οὐ θήν τοι ἀδευκέα</td><td class="key">μῆνιν</td><td>ἀέξω,</td><td class="urn">urn:cts:greekLit:tlg0001.tlg001.perseus-grc2:1.1339</td></tr>
<tr><td class="left">στεῦται ἀμειλίκτοιο Διὸς θυμαλγέα</td><td class="key">μῆνιν</td><td></td><td class="urn">urn:cts:greekLit:tlg0001.tlg001.perseus-grc2:3.337</td></tr>
<tr><td class="left"></td><td class="key">μῆνιν</td><td>ἐμᾷ χθονὶ κεύθειν·</td><td class="urn">urn:cts:greekLit:tlg0006.tlg004.perseus-grc2:762</td></tr>
<tr><td class="left"></td><td class="key">μῆνιν</td><td>θυγατρὸς ἀνοσίων νυμφευμάτων,</td><td class="urn">urn:cts:greekLit:tlg0006.tlg012.perseus-grc2:1261</td></tr>
<tr><td class="left"></td><td class="key">μῆνιν</td><td>δʼ ἔσχες μεγάλας</td><td class="urn">urn:cts:greekLit:tlg0006.tlg014.perseus-grc2:1355</td></tr>
<tr><td class="left">… ὑμετέρην κακότητα, μή τι θεοῖς τούτων</td><td class="key">μῆνιν</td><td>ἐπαμφέρετε. αὐτοὶ γὰρ τούτους ηὐξήσατε…</td><td class="urn">urn:cts:greekLit:tlg0007.tlg007.perseus-grc2:30.6</td></tr>
<tr><td class="left">…λλον ἐπὶ τοῖς ἱεροῖς προφαίνεσθαι θεῶν</td><td class="key">μῆνιν</td><td>ἱλασμοῦ καὶ χαριστηρίων δεομένην.</td><td class="urn">urn:cts:greekLit:tlg0007.tlg011.perseus-grc2:7.5</td></tr>
<tr><td class="left">…ίαν καὶ τὴν δόξαν αὐτοῦ προεμένων, εἰς</td><td class="key">μῆνιν</td><td>ἀνῆγε Διονύσου καὶ νέμεσιν. ἦν δὲ Θηβα…</td><td class="urn">urn:cts:greekLit:tlg0007.tlg047.perseus-grc2:13.3</td></tr>
</tbody>
</table>
</div>
<p class="result-note">8 lines of 98 matching passages (keyword in the
edition's own text; corpus order).</p>
</div>

The lines come from Apollonius' *Argonautica*, Euripides' *Heracleidae*,
*Electra* and *Helen*, and Plutarch's *Solon*, *Camillus* and
*Alexander*. With `--lemma μῆνις` the concordance
finds every inflected form of the word instead of one spelling, and
`--out` writes all the lines to a file with a licence manifest beside it.

## What else answers this way

These four are a small part of the tools: alignment of one verse across
its witnesses, etymology, intertext, places, dates and kinds of text, and
exports for analysis are described on [Tools]({{ '/tools/' | relative_url }})
and walked through by field on [Examples]({{ '/examples/' | relative_url }}).
How to cite what you find is on [Cite and reuse]({{ '/cite/' | relative_url }}).
