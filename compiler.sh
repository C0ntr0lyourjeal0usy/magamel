#!/usr/bin/env bash
# Magamel : envoie les changements, compile l'APK sur GitHub et le range dans Téléchargements.
set -euo pipefail
cd "$(dirname "$0")"
D=$(git remote get-url origin | sed -E 's#.*github.com[:/]##; s#\.git$##')
dernier() { gh run list -R "$D" --workflow apk.yml -L 1 --json databaseId -q '.[0].databaseId // 0' 2>/dev/null || echo 0; }
if [ "${1:-}" != "--suivre" ]; then
  AVANT=$(dernier)
  # tes réglages de mise en service ne sont jamais écrasés
  [ -f docs/config.js ] || cp docs/config.exemple.js docs/config.js
  git add -A
  if git diff --cached --quiet; then gh workflow run apk.yml -R "$D" --ref main
  else git commit -q -m "${1:-Mise à jour}"; git push -q origin main; fi
fi
echo "La compilation démarre sur GitHub…"
R=0
for _ in $(seq 40); do R=$(dernier); R=${R:-0}; [ "$R" != 0 ] && [ "$R" != "${AVANT:-0}" ] && break; R=0; sleep 3; done
[ "$R" != 0 ] || { echo "Aucune compilation trouvée. Regarde l'onglet Actions : https://github.com/$D/actions"; exit 1; }
if ! gh run watch "$R" -R "$D" --exit-status --interval 10; then
  echo; echo "La compilation a échoué. Copie-colle ces lignes à Claude :"; gh run view "$R" -R "$D" --log-failed | tail -40; exit 1
fi
rm -rf .apk; gh run download "$R" -R "$D" -n Magamel-apk -D .apk
if [ -d "$HOME/storage/downloads" ]; then S="$HOME/storage/downloads/Magamel.apk"; else S="$HOME/Magamel.apk"; fi
rm -f "$S"; cp .apk/Magamel.apk "$S"; rm -rf .apk
# prévient Android que le fichier existe, sinon il n'apparaît pas toujours dans « Mes fichiers »
command -v termux-media-scan >/dev/null && termux-media-scan "$S" >/dev/null 2>&1 || am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file:///storage/emulated/0/Download/Magamel.apk" >/dev/null 2>&1 || true
echo; echo "APK prêt : Mes fichiers > Stockage interne > Download > Magamel.apk"
echo "L'installer : termux-open $S"
echo "Le partager : termux-open --send $S"
echo "Le télécharger : https://github.com/$D/releases/download/apk/Magamel.apk"
