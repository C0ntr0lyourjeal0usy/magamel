#!/usr/bin/env bash
# Magamel : envoie les changements, compile l'APK sur GitHub et le range dans Téléchargements.
set -euo pipefail
cd "$(dirname "$0")"
D=$(git remote get-url origin | sed -E 's#.*github.com[:/]##; s#\.git$##')
dernier() { gh run list -R "$D" --workflow apk.yml -L 1 --json databaseId -q '.[0].databaseId // 0' 2>/dev/null || echo 0; }
if [ "${1:-}" != "--suivre" ]; then
  AVANT=$(dernier)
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
echo; echo "APK prêt : $S"
