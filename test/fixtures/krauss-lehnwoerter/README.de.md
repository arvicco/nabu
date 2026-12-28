# Samuel Krauss – digitale Ausgabe

<p align="center">
  <img src="portraits/krauss.jpg" alt="Samuel Krauss" title="Samuel Krauss" height="180">
  <br>
  <sub>Samuel Krauss</sub>
</p>

[![DOI](https://zenodo.org/badge/DOI/10.5281/zenodo.24465261.svg)](https://doi.org/10.5281/zenodo.24465261)

[English](README.md) · **Deutsch**

Zwei Werke von Samuel Krauss (1866–1948) zur Sprache und Sachkultur des Talmud, nach den gedruckten Bänden transkribiert:

| Werk | Inhalt |
| --- | --- |
| *Griechische und lateinische Lehnwörter im Talmud, Midrasch und Targum*, Teil II (Berlin 1899), mit Bemerkungen von Immanuel Löw | das Wörterbuch der griechischen und lateinischen Lehnwörter: 6.329 Einträge, Abkürzungen erklärt, Stellen aus Bibel, Mischna, Tosefta, Talmud und Midrasch aufgelöst – als JSON und als DSL-Wörterbuch |
| *Talmudische Archäologie*, Bd. I–III (Leipzig 1910–1912) | der ganze Text, §§ 1–300 und die *Nachträge und Berichtigungen*, mit allen 8.657 Anmerkungen und 75 Abbildungen; das Register aus Bd. III (11.727 Einträge) als Wörterbuch mit Verweisen auf die Paragraphen; das Verzeichnis der zitierten Literatur |

Die Daten entstanden für die freie Desktop-Bibliothek [Safran](https://github.com/mitkin89/Safran). Dort steht die *Archäologie* in der Bibliothek, und beide Register dienen als Wörterbücher.

Aufbau und Auszeichnung sind in der [englischen Fassung](README.md#contents) beschrieben.

## Methode und Verlässlichkeit

- Die Seiten wurden mit Claude (Anthropic, 2026) nach den Seitenbildern in eScriptorium transkribiert (*Archäologie*: Digitalisate des Getty Research Institute im Internet Archive); Abkürzungen, Kurztitel und Stellenangaben wurden per Skript ausgezeichnet.
- Das ist eine Arbeitstranskription, **keine kritische Edition**, und nicht vollständig gegen den Druck Korrektur gelesen. Fehler bitte als Issue melden, mit Stichwort oder Paragraph.

## Änderungen in 1.3.0 (1. 12. 2026)

- *Archäologie*: Die Stellenangaben sind jetzt auch im Repo verlinkt (24 046 `<a class="aref" data-sref="…">`), so wie Safran sie beim Lesen erkennt: Bibel, Mischna, Tosefta (auch über Zuckermandels Seite, „T 5,4, 602₁₁“), Bavli, Jeruschalmi, Midrasch rabba, Sifre, Josephus, Maimonides. Bisher stand der Text ohne Links im Repo. Die Markdown-Fassung bleibt ohne Links.
- *Archäologie*: ein doppeltes „und“ in § 86 berichtigt.
- *Lehnwörter*: Jalkut-Schimoni-Stellen nach Remes („Jalk Esth § 1049“, „Sam § 165“) sind jetzt verlinkt (733). Jede Nummer wird gegen den Remes-Bereich des genannten Buches geprüft; Angaben nach Blatt und Spalte der Ausgabe Venedig 1566 („50ᶜ₁₅“) bleiben vorerst unverlinkt.

## Änderungen in 1.2.0 (1. 12. 2026)

- *Lehnwörter*: Mischna-Stellen ohne vorangestelltes „M“ („Kel. XV, 1“, „Sota IX, 15“) sind jetzt verlinkt (122), ebenso Midrasch rabba in der Form „Gen r c. 1“, „Thr r c. 1“ (92) und Tosefta mit römischem Kapitel („T Bm XI, 10“, 19).
- Die *Archäologie* ist unverändert.

## Änderungen in 1.1.0 (30. 11. 2026)

- *Lehnwörter*: Jeruschalmi-Stellen nach Krotoschiner Blatt („50ᵇ₃₂“) verweisen jetzt auf die genaue Stelle in Guggenheimers Zählung statt auf den Traktat (2198 Stellen, über die Konkordanz Venedig/Krotoschin von Sefaria); Sifre ist nach Piska verlinkt (239).
- Die *Archäologie* ist unverändert.

## Lizenz

- Samuel Krauss (†1948) und Immanuel Löw (†1944): Die gedruckten Werke sind **gemeinfrei**.
- Transkription, strukturierte Daten, DSL-Dateien, die entnommenen Abbildungen und die Listen: **[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/deed.de)**, siehe [LICENSE.md](LICENSE.md).

## Zitieren

Itkin, Igor Mendel (Hg.): *Samuel Krauss – digital edition*, Version 1.3.0, 2026. https://doi.org/10.5281/zenodo.24465261

Siehe [CITATION.cff](CITATION.cff). Jede Version wird auf Zenodo mit eigener DOI archiviert.
