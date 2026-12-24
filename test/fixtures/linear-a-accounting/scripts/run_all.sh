#!/bin/sh
# F7 pubblico, rilancio completo.
# Uso: sh run_all.sh <lineara.xyz> <f7_dir> <passo1_data> <gurdzhi_results> <out> [sigla_map.csv] [passo4_dir]
# Con passo4_dir (passo 4, 11/12/2026): rifà la verifica dei KU-RO con il parser corretto (in passo4_dir),
# traduzioni inglesi, pagine ritrovate, SigLA in un file a parte, ordinamento senza Hogan e Gurdzhi.
set -e
D=$(dirname "$0")
if [ -n "$7" ]; then python3 "$D/kuro_check.py" "$1/LinearAInscriptions.js" "$7" > "$7/kuro_check.log"; fi
python3 "$D/build_edition.py" "$1" "$2" "$3" "$4" "$5" $6 $7
python3 "$D/paraphrase.py" "$5" 100000 > "$5/../paraphrases.txt"
python3 "$D/verify_numbers.py" "$5"
python3 "$D/export_json.py" "$5"
python3 "$D/cards.py" "$5" --all > "$5/records.md"
