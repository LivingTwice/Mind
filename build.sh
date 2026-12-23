#!/bin/bash
# Construit Mind.app à la racine du dossier.
#   ./build.sh debug      garde la version de contrôle dans le dossier temporaire
#   ./build.sh distribuer range dans build/ une image disque à partager, sans rien de ce Mac : ni certificat, ni identifiant à soi
#   ./build.sh installer  construit, puis remplace l'app du Dock (~/Applications), l'ancienne va à la Corbeille
set -uo pipefail
cd "$(dirname "$0")"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
config=Release; [[ "${1:-}" == debug ]] && config=Debug
# L'œil de Mind pèse trop lourd pour le dépôt : il se télécharge une fois.
[[ -f Mind/Resources/Regard.mlpackage/Data/com.apple.CoreML/weights/weight.bin ]] || ./Outils/regard/telecharger.sh >&2 || exit 1
# iCloud Drive ajoute des attributs que la signature refuse : on construit hors de Documents.
out="${MIND_BUILD:-${TMPDIR:-/tmp}/mind-build}"; set -- "${1:-}"
# L'image à partager porte l'identifiant commun, même si Local.xcconfig en donne un autre.
[[ "$1" == distribuer ]] && { out="$out-distribution"; set -- "$1" "MIND_ID=io.github.livingtwice.mind"; }
app="$out/$config/Mind.app"
if ! log=$(xcodebuild -project Mind.xcodeproj -target Mind -configuration "$config" SYMROOT="$out" OBJROOT="$out/obj" CURRENT_PROJECT_VERSION="$(date +%Y%m%d.%H%M)" ${2:+"$2"} build -quiet 2>&1); then
  echo "$log" | grep -E "error:|rror " | sort -u; echo "Échec de la construction"; exit 1
fi
# macOS range l'icône d'une app sous son emplacement et la DATE de son dossier, pas sous sa version. Xcode garde la date
# de la toute première construction : sans date neuve, le Dock ressort l'icône d'une version d'alors.
touch "$app"
if [[ "$1" == distribuer ]]; then
  # Les chemins de la machine qui construit n'ont rien à faire dans l'app : on les retire, puis on signe sans certificat.
  strip -S "$app/Contents/MacOS/Mind" "$app/Contents/PlugIns/Partage.appex/Contents/MacOS/Partage" 2>/dev/null
  codesign -f -s - --entitlements Partage/Partage.entitlements "$app/Contents/PlugIns/Partage.appex" 2>/dev/null && codesign -f -s - "$app" 2>/dev/null && codesign --verify --deep --strict "$app" || { echo "La signature a échoué"; exit 1; }
  if grep -rqF "$HOME" "$app"; then echo "Un chemin de ce Mac est resté dans l'app : rien n'est emballé"; exit 1; fi
  version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$app/Contents/Info.plist"); disk="$out/disque"; rm -rf "$disk"; mkdir -p "$disk" build
  ditto --norsrc --noextattr "$app" "$disk/Mind.app" && ln -s /Applications "$disk/Applications" && hdiutil create -quiet -ov -volname "Mind $version" -srcfolder "$disk" -format ULMO "build/Mind-$version.dmg" || exit 1
  (cd build && shasum -a 256 "Mind-$version.dmg" | tee "Mind-$version.dmg.sha256"); exit 0
fi
# macOS attache ses autorisations (Accessibilité, Écran, Automatisation) à la signature. Sans certificat, elle change à chaque
# construction et tout serait à autoriser de nouveau. Avec celui de Xcode, s'il est là, elles tiennent d'une version à l'autre.
if [[ $config == Release ]]; then
  who=$(security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development/{print $2; exit}')
  if [[ -n "$who" ]]; then codesign -f -s "$who" --timestamp=none --entitlements Partage/Partage.entitlements "$app/Contents/PlugIns/Partage.appex" 2>/dev/null && codesign -f -s "$who" --timestamp=none "$app" 2>/dev/null || { echo "La signature a échoué"; exit 1; }; fi
fi
if [[ $config == Release ]]; then rm -rf Mind.app && ditto --norsrc --noextattr "$app" Mind.app && touch Mind.app && echo "Mind.app prêt"
  # Seule la copie installée porte l'icône et les liens « mind:// » : les autres s'effacent du registre des apps.
  registry=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  for a in "$app" "$PWD/Mind.app"; do "$registry" -u "$a" 2>/dev/null; done
  [[ "${1:-}" == installer ]] || exit 0
  home="$HOME/Applications/Mind.app"
  # Jamais de force : une app ouverte finit d'abord ce qu'elle écrit.
  # Fenêtre fermée, elle veille seulement : on lui demande de partir, et la nouvelle prend sa place.
  pid=$(pgrep -f "^$home/Contents/MacOS/Mind" | head -1); back=0
  if [[ -n "$pid" ]]; then
    if ! lsappinfo info -only ApplicationType "$pid" | grep -q UIElement; then echo "Mind est ouverte : ferme sa fenêtre (⌘Q), puis relance ./build.sh installer"; exit 1; fi
    kill -TERM "$pid"; for _ in $(seq 1 60); do kill -0 "$pid" 2>/dev/null || break; sleep 0.2; done
    if kill -0 "$pid" 2>/dev/null; then echo "Mind ne s'est pas arrêtée : quitte-la, puis relance ./build.sh installer"; exit 1; fi; back=1
  fi
  mkdir -p "$HOME/Applications"
  if [[ -e "$home" ]]; then old="$HOME/.Trash/Mind (avant le $(date '+%d-%m %Hh%M.%S')).app"; mv "$home" "$old" || exit 1; "$registry" -u "$old" 2>/dev/null; fi
  ditto --norsrc --noextattr "$app" "$home" && touch "$home" && "$registry" -f "$home" && codesign --verify --deep "$home" && echo "Installée dans $home"
  # macOS éteint d'office les extensions des apps qui ne viennent pas de l'App Store. Éteinte à la main (« - »), elle le reste.
  share=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$home/Contents/PlugIns/Partage.appex/Contents/Info.plist"); pluginkit -a "$home/Contents/PlugIns/Partage.appex" 2>/dev/null
  pluginkit -m -i $share 2>/dev/null | grep -q '^-' || pluginkit -e use -i $share 2>/dev/null
  if [[ $back == 1 ]]; then open -g -j "$home" --args --fond; fi
else echo "$app"; fi
