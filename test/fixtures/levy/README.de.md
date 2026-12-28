# Levys Wörterbücher – digitale Ausgabe

<p align="center">
  <img src="portraits/levy.jpg" alt="Jacob Levy" title="Jacob Levy" height="180">
  <br>
  <sub>Jacob Levy</sub>
</p>

[English](README.md) · **Deutsch**

[![DOI](https://zenodo.org/badge/DOI/10.5281/zenodo.24465108.svg)](https://doi.org/10.5281/zenodo.24465108)

Jacob Levys zwei Wörterbücher des nachbiblischen Hebräisch und Aramäisch, nach den gedruckten Bänden transkribiert, als strukturierte Daten und als fertiges DSL-Wörterbuch:

| Werk | Einträge | Stichwörter | verlinkte Stellen | erklärte Abkürzungen |
| --- | ---: | ---: | ---: | ---: |
| *Neuhebräisches und chaldäisches Wörterbuch über die Talmudim und Midraschim*, Bd. 1–4, 2. Auflage, Berlin und Wien 1924, mit den Nachträgen von H. L. Fleischer und L. Goldschmidt | 19.503 | 23.362 | 52.495 | 120.075 |
| *Chaldäisches Wörterbuch über die Targumim und einen großen Theil des rabbinischen Schriftthums*, Bd. 1–2 | 7.232 | 8.682 | 38.605 | 63.018 |

Die Daten entstanden für die freie Desktop-Bibliothek [Safran](https://github.com/mitkin89/Safran). Dort sind beide Wörterbücher offline durchsuchbar, mit den zitierten Texten und mit Wortkarten zu den Targumim verknüpft.

## Inhalt

| Ordner | Inhalt |
| --- | --- |
| `data/<werk>.json` | `{"title", "entries": [{"heads": [...], "html": "...", "text": "..."}]}` – Stichwörter (unpunktiert; jede Schreibvariante ein eigenes Stichwort), der Artikel als HTML und als reiner Text |
| `dsl/<werk>.dsl` | dasselbe als ABBYY-Lingvo-DSL-Wörterbuch (UTF-8 mit BOM) für GoldenDict, Safran und andere Wörterbuchprogramme |
| `abbreviations/<werk>.json` | Levys Abkürzungsverzeichnisse, Grundlage der Erklärungen im HTML |

Die Auszeichnung im HTML ist in der [englischen Fassung](README.md#html-markup) beschrieben: Abkürzungen mit Auflösung (`<abbr data-t>`), Stellenangaben als Sefaria-Verweise (`<a data-sref>`), Nachträge von Fleischer und (ohne Namen) Goldschmidt am Ende des jeweiligen Eintrags.

## Methode und Verlässlichkeit

- Die Seiten wurden mit Claude (Anthropic, 2026) nach den Seitenbildern in eScriptorium transkribiert und zu Einträgen zusammengesetzt; Abkürzungen und Stellenangaben wurden per Skript ausgezeichnet. Nachträge, die an anderer Stelle der Bände gedruckt sind, stehen bei ihrem Eintrag.
- Das ist eine Arbeitstranskription, **keine kritische Edition**, und nicht vollständig gegen den Druck Korrektur gelesen. Fehler bitte als Issue melden, mit Stichwort und möglichst der Seite im Druck.

## Änderungen in 1.3.0 (1. 12. 2026)

- *Chaldäisches Wörterbuch*: Die Stellenangaben führen jetzt auf den zitierten Targum statt auf den hebräischen Bibeltext (30 594 Stellen). Pentateuch: Onkelos (7 347), bei Levys „J.“ und „J. I“ Pseudo-Jonathan (3 602), bei „J. II“ das Fragmententargum (Targum Jerusalem, 772); Propheten: Targum Jonathan (9 052); Schriften: der Targum des jeweiligen Buches (8 139), bei „Esth. II“ Targum Scheni (523); Chronik: Targum der Chronik (1 159). Daniel, Esra und Nehemia sowie Stellen nach „hbr.“ oder „zu …“ verweisen weiter auf die Bibel.
- *Wörterbuch über die Talmudim und Midraschim*: Jalkut-Angaben nach Blatt und Spalte („Jalk. zu Ps. 105, 123ᵇ“) waren als Vers verlinkt; jetzt ist nur das Kapitel verlinkt (4 Stellen).
- *Wörterbuch über die Talmudim und Midraschim*: Alle 376 Jalkut-Angaben nach Blatt und Spalte der Ausgabe Venedig 1566 („Jalk. I, 195ᵃ“) sind mit dem Remes verlinkt. Die Konkordanz Blatt/Spalte → Remes entstand, indem die Spaltenanfänge im Venediger Druck (BSB-Digitalisat) gelesen und zusammen mit Levys Zitaten mit dem Jalkut-Text abgeglichen wurden.
- *Chaldäisches Wörterbuch*: 10 weitere Jalkut-Stellen nach Remes verlinkt.

## Änderungen in 1.2.0 (1. 12. 2026)

- Mischna-Stellen ohne vorangestelltes „M“ („Aboth 1, 13“, „Ohol. III, 5“) sind jetzt verlinkt: 440 im *Wörterbuch über die Talmudim und Midraschim*, 55 im *Chaldäischen Wörterbuch*. Nur Stellen, die es in der Mischna gibt; nach „j.“, „Tos.“, „b.“ oder einem Midrasch-Titel wird nicht als Mischna verlinkt.
- Jalkut Schimoni nach Remes („Jalk. II § 302“) ist verlinkt (23); Levys Angaben nach Blatt und Spalte („Jalk. I, 195ᵃ“) sind über eine Konkordanz mit der Ausgabe Venedig 1566 mit dem Remes verlinkt (376).

## Änderungen in 1.1.0 (30. 11. 2026)

- Jeruschalmi-Stellen mit Blatt und Spalte der Krotoschiner Ausgabe („j. Ber. II, 4ᵈ“) verweisen jetzt auf die genaue Stelle in Guggenheimers Zählung (Kapitel:Halacha:Segment, Anfang der Spalte), über die Konkordanz Venedig/Krotoschin von Sefaria; 9764 Stellen im Talmud-/Midrasch-Wörterbuch, bisher nur auf das Kapitel.
- Neu verlinkt: Sifre nach Piska (194, z. B. „Sifre Haasinu § 308“ → Sifrei Devarim 308) und Midrasch Tehillim nach Psalm (193).

## Lizenz

- Levys Wörterbücher und die Nachträge von Fleischer und Goldschmidt sind **gemeinfrei** (Levy †1878, Fleischer †1888, Goldschmidt †1950).
- Transkription, strukturierte Daten, DSL-Dateien und Abkürzungslisten: **[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/deed.de)**, siehe [LICENSE.md](LICENSE.md).

## Zitieren

Siehe [CITATION.cff](CITATION.cff). Jede Version wird auf Zenodo mit eigener DOI archiviert.

> Itkin, Igor Mendel (Hg.). *Levy's dictionaries – digital edition*. Version 1.3.0, 2026. Zenodo. https://doi.org/10.5281/zenodo.24465108
