# License

The Hebrew transcriptions in `data/manuscripts/` and the catalogue in `data/index.json` come from
**Corpus Masoreticum**, Heidelberg Center for Jewish Studies, published in BIMA
(https://bima2.corpusmasoreticum.de/manuscripts) under the
**Creative Commons Attribution-ShareAlike 4.0 International License (CC BY-SA 4.0)**:
https://creativecommons.org/licenses/by-sa/4.0/ (legal code: https://creativecommons.org/licenses/by-sa/4.0/legalcode).

Changes: conversion of the published JSON into a text projection; omission of SVG paths, image data, token
geometry and account/editor metadata; a chapter/page index based solely on the references of the BibleText.
Only pages marked as published were retrieved (24 November 2026); the SHA-256 of every source response is in
`reports/import-report.json`. Manuscript images and their separate rights are not included.

The German working translations (`data/translations-de/`, the German column of `data/notes.tsv`), the word
references (`data/word-links.json`) and the reports are adaptations of these transcriptions and are licensed
under the same **CC BY-SA 4.0**. Bible quotations in the translations are taken from older German Bible translations
that are also published in Safran (Philippson, Zunz, Hirsch, Mendelssohn, Herxheimer and others, named per reading). Word positions
refer to the Westminster Leningrad Codex (Open Scriptures Hebrew Bible, CC BY 4.0); its text is not included.

`scripts/` – MIT License (from Safran, https://github.com/mitkin89/Safran):

    Copyright (c) 2026 mitkin89
    Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated
    documentation files (the "Software"), to deal in the Software without restriction, including without limitation
    the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and
    to permit persons to whom the Software is furnished to do so, subject to the following conditions: The above
    copyright notice and this permission notice shall be included in all copies or substantial portions of the
    Software. THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND.

Attribution: Corpus Masoreticum, Heidelberg Center for Jewish Studies (BIMA transcriptions); Igor Mendel Itkin
(ed.), Masorah notes from Corpus Masoreticum with German working translations, with the version (and DOI) of
the release you use.
