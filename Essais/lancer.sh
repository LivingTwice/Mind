#!/bin/bash
# Fait vivre une copie de contrôle de Mind et vérifie ce qu'elle fait. Ta bibliothèque n'est jamais ouverte : chaque scénario a la sienne, jetable.
#   ./Essais/lancer.sh            tout
#   ./Essais/lancer.sh import     les imports, ensemble, en arrière-plan
#   ./Essais/lancer.sh duo        la synchronisation : deux copies ouvertes ensemble
#   ./Essais/lancer.sh unites     les règles seules, en quelques secondes
#   ./Essais/lancer.sh extension  l'extension dans un vrai Chrome, sans fenêtre, profil jetable (Node requis)
#   ./Essais/lancer.sh deepseek   ce qui part chez DeepSeek et ce qui ne part jamais, devant un faux service local
#   ./Essais/lancer.sh boutons    les boutons, l'un après l'autre : la copie passe devant, ne touche pas à la souris pendant ce temps
#   ./Essais/lancer.sh import-video boutons-accueil    ceux-là seulement
set -uo pipefail
cd "$(dirname "$0")/.."
here="$PWD/Essais"; work="${MIND_ESSAIS:-${TMPDIR:-/tmp}/mind-essais}"; mkdir -p "$work"
# MIND_PARTAGE : un autre lieu d'échange pour les duos, par exemple un dossier jetable d'iCloud Drive.
share="${MIND_PARTAGE:-$work}"
if [[ -z "${MIND_APP:-}" ]]; then app=$(./build.sh debug) || { echo "$app"; exit 1; }; else app="$MIND_APP"; fi
# Les règles pures, sans ouvrir l'app : la fusion entre Macs, les noms de fichiers.
tools="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
# Les sources communes se compilent une seule fois, en un module que chaque essai regarde de l'intérieur.
common() {
  local list; list=(Mind/Model/{Record,Card,Kind,Text,Names,Goods,When,Wording,Sayings,Recall,Kinship,Typo,Prose,Manuscript,Form,Source,Citer}.swift Mind/Press/{Opus,Setter,Binder,Weaver,Word,Latex}.swift Mind/Editor/Outline.swift Mind/Brain/{Glossary,Shelves}.swift)
  # Rien n'a changé depuis la dernière fois : le module sert encore.
  if [[ -f "$work/regles/libRegles.a" ]]; then local new=0; for f in "${list[@]}" "$0"; do [[ "$f" -nt "$work/regles/libRegles.a" ]] && new=1; done; [[ $new == 0 ]] && return 0; fi
  rm -rf "$work/regles"; mkdir -p "$work/regles"; local out
  if ! out=$(DEVELOPER_DIR="$tools" xcrun swiftc -O -j 8 -swift-version 5 -target arm64-apple-macos26.0 -enable-testing -parse-as-library -module-name Regles -emit-module -emit-module-path "$work/regles/Regles.swiftmodule" -emit-library -static -o "$work/regles/libRegles.a" "${list[@]}" 2>&1); then echo "$out" | grep "error:"; rm -f "$work/regles/libRegles.a"; return 1; fi
  [[ -f "$work/regles/Regles.swiftmodule" ]]
}
unit() {
  [[ -d "$here/unites/$1" ]] || return 1
  local d="$work/regles/$1"; mkdir -p "$d"; { echo "@testable import Regles"; echo '#sourceLocation(file: "'"Essais/unites/$1/main.swift"'", line: 1)'; cat "$here/unites/$1/main.swift"; } > "$d/main.swift"
  # Sans exécutable neuf, l'essai échoue : celui de la dernière fois ne répond pas à sa place.
  rm -f "$work/$1"; DEVELOPER_DIR="$tools" xcrun swiftc -O -swift-version 5 -target arm64-apple-macos26.0 -I "$work/regles" -L "$work/regles" -lRegles -o "$work/$1" "$d/main.swift" 2>&1 | grep "error:"
  "$work/$1"
}
rules=0; if [[ $# == 0 || " $* " == *" unites "* ]]; then 
  # Trois à la fois : c'est là que passe le temps.
  common || { echo "✗ les sources des règles ne se compilent pas"; exit 1; }
  for u in "$here"/unites/*/; do while [[ $(jobs -rp | wc -l) -ge 3 ]]; do sleep 0.2; done; n=$(basename "$u"); { unit "$n" > "$work/$n.regles" 2>&1; echo $? > "$work/$n.code"; } & done; wait
  for u in "$here"/unites/*/; do n=$(basename "$u"); cat "$work/$n.regles"; [[ $(cat "$work/$n.code") == 0 ]] || rules=1; done; [[ $# == 1 ]] && exit $rules; fi
# L'extension : Chrome dépose ses plis par l'exécutable de Mind, dans une bibliothèque jetable.
if [[ $# == 0 || " $* " == *" extension "* ]]; then
  chrome="${NAVIGATEUR:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
  if command -v node > /dev/null && [[ -x "$chrome" ]]; then
    rm -rf "$work/extension"; mkdir -p "$work/extension"
    if node "$here/extension/essai.mjs" "$app/Contents/MacOS/Mind" "$work/extension" "$app/Contents/Resources/Extension" > "$work/extension/journal.txt" 2>&1; then echo "✓ extension : $(grep -c '^  ok' "$work/extension/journal.txt") vérifications"; else rules=1; echo "✗ extension"; grep "NON" "$work/extension/journal.txt"; fi
  else echo "– extension : il faut Node et Chrome, essai passé"; fi
  [[ $# == 1 ]] && exit $rules
fi
# DeepSeek en option : un faux service répond sur ce Mac, aucune clé ni aucun texte ne sort.
if [[ $# == 0 || " $* " == *" deepseek "* ]]; then
  rm -rf "$work/deepseek"; mkdir -p "$work/deepseek"
  if python3 -I "$here/deepseek/essai.py" "$app/Contents/MacOS/Mind" "$work/deepseek" > "$work/deepseek/journal.txt" 2>&1; then echo "✓ deepseek : $(grep -c '^  ok' "$work/deepseek/journal.txt") vérifications"; else rules=1; echo "✗ deepseek"; grep "NON" "$work/deepseek/journal.txt"; fi
  [[ $# == 1 ]] && exit $rules
fi
names=(); for want in "${@:-}"; do for f in "$here"/scenarios/"$want"*.txt; do [[ -f $f ]] && names+=("$(basename "$f" .txt)"); done; done
# Un duo : deux copies ouvertes ensemble, reliées par un dossier qui tient lieu d'iCloud.
for n in "${names[@]:-}"; do case $n in duo*.a) rm -rf "$share/${n%.a}.partage"; mkdir -p "$share/${n%.a}.partage";; esac; done
[[ ${#names[@]} -gt 0 ]] || { echo "Aucun scénario de ce nom. Il y a : $(ls "$here/scenarios" | sed 's/\.txt//' | tr '\n' ' ')"; exit 1; }
one() {
  local n=$1 lib="$work/$1"; rm -rf "$lib"; mkdir -p "$lib/bibliotheque" "$lib/images"
  if grep -q "@lot" "$here/scenarios/$n.txt"; then
    # Soixante images toutes différentes : un commentaire JPEG distinct suffit.
    for d in a b; do mkdir -p "$lib/lot/$d"; for i in $(seq 1 30); do { head -c 2 "$here/matiere/vert.jpg"; printf '\xff\xfe\x00\x06%s-%02d' "$d" "$i"; tail -c +3 "$here/matiere/vert.jpg"; } > "$lib/lot/$d/image $d$i.jpg"; done; done
  fi
  sed -e "s|@lot|$lib/lot|g" -e "s|@/|$here/matiere/|g" -e "s|@sortie|$lib/sortie|g" "$here/scenarios/$n.txt" > "$lib/scenario.txt"
  # « ---relance--- » : l'app se ferme, puis rouvre la même bibliothèque.
  local parts; parts=$(awk -v d="$lib" 'BEGIN{i=0} /^---relance---$/{i++; next} {print > (d "/partie-" i ".txt")} END{print i}' "$lib/scenario.txt")
  local cloud=(); case $n in duo*) cloud=(MIND_CLOUD="$share/${n%.*}.partage/Mind");; esac
  : > "$lib/journal.txt"
  local i code=0; for ((i = 0; i <= parts && code == 0; i++)); do
  env ${cloud[@]+"${cloud[@]}"} MIND_LIBRARY="$lib/bibliotheque" MIND_SHOTS="$lib/images" MIND_SCRIPT="$lib/partie-$i.txt" "$app/Contents/MacOS/Mind" >> "$lib/journal.txt" 2>&1 & local pid=$!
  ( trap 'kill $nap 2>/dev/null' TERM; sleep "${LIMITE:-150}" & nap=$!; wait $nap && kill $pid ) 2>/dev/null & local guard=$!
  wait $pid; code=$?; { kill $guard; wait $guard; } 2>/dev/null
  done; echo $code > "$lib/code"
}
# La barre garde son brouillon dans les réglages, communs à toutes les copies : ses essais passent seuls, comme les boutons.
alone() { [[ $1 == boutons* || $1 == brouillon || $1 == dehors* || $1 == eclairs* ]]; }
for n in "${names[@]}"; do if alone "$n"; then continue; fi; while [[ $(jobs -rp | wc -l) -ge ${ENSEMBLE:-4} ]]; do sleep 0.2; done; one "$n" & done; wait
for n in "${names[@]}"; do alone "$n" && one "$n"; done
bad=0
for n in "${names[@]}"; do
  log="$work/$n/journal.txt"; ok=$(grep -c "^✓" "$log"); ko=$(grep -c "^✗" "$log")
  if [[ $(cat "$work/$n/code") == 0 ]]; then echo "✓ $n : $ok vérifications"; else bad=$((bad + 1)); echo "✗ $n : $ok réussies, $ko ratées, code $(cat "$work/$n/code")"; grep "^✗" "$log" | sed 's/^/    /'; fi
done
echo; [[ $bad == 0 ]] && echo "Tout passe. Journaux et images : $work" || echo "$bad scénario(s) en échec. Journaux et images : $work"
exit $((bad + rules > 0))
