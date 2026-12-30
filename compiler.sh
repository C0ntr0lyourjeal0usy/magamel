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
  git diff --cached --quiet || git commit -q -m "${1:-Mise à jour}"
  # un envoi interrompu la fois d'avant est repris : on compare avec ce que GitHub a vraiment
  LA=$(git ls-remote origin refs/heads/main | cut -f1)
  if [ "$LA" = "$(git rev-parse HEAD)" ]; then echo "Rien de nouveau à envoyer, je relance la compilation."; gh workflow run apk.yml -R "$D" --ref main
  else
    echo "Envoi de « $(git log -1 --format=%s) » vers GitHub…"
    git -c http.postBuffer=157286400 push origin main || { echo; echo "L'envoi vers GitHub a échoué, rien n'a été compilé. Vérifie la connexion et relance la même commande."; exit 1; }
  fi
fi
echo "La compilation démarre sur GitHub…"
R=0
for _ in $(seq 40); do R=$(dernier); R=${R:-0}; [ "$R" != 0 ] && [ "$R" != "${AVANT:-0}" ] && break; R=0; sleep 3; done
[ "$R" != 0 ] || { echo "Aucune compilation trouvée. Regarde l'onglet Actions : https://github.com/$D/actions"; exit 1; }
if ! gh run watch "$R" -R "$D" --exit-status --interval 10; then
  echo; echo "La compilation a échoué. Copie-colle ces lignes à Claude :"; gh run view "$R" -R "$D" --log-failed | tail -40; exit 1
fi
echo "Téléchargement de l'APK sur le téléphone…"
rm -rf .apk; mkdir -p .apk
# le téléchargement ne peut plus rester bloqué : au bout de trois minutes, on passe par la page de la version
timeout 180 gh run download "$R" -R "$D" -n Magamel-apk -D .apk < /dev/null || { rm -f .apk/Magamel.apk; curl -fL --retry 3 --max-time 300 -o .apk/Magamel.apk "https://github.com/$D/releases/download/apk/Magamel.apk" || { echo; echo "La version est compilée mais le téléchargement a échoué. Prends l'APK ici : https://github.com/$D/releases"; exit 1; }; }
if [ -d "$HOME/storage/downloads" ]; then S="$HOME/storage/downloads/Magamel.apk"; else S="$HOME/Magamel.apk"; fi
rm -f "$S"; cp .apk/Magamel.apk "$S"; rm -rf .apk
# prévient Android que le fichier existe, sinon il n'apparaît pas toujours dans « Mes fichiers »
command -v termux-media-scan >/dev/null && termux-media-scan "$S" >/dev/null 2>&1 || am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file:///storage/emulated/0/Download/Magamel.apk" >/dev/null 2>&1 || true
echo; echo "APK prêt : Mes fichiers > Stockage interne > Download > Magamel.apk"
echo "L'installer : termux-open $S"
echo "Le partager : termux-open --send $S"
echo "Le télécharger : https://github.com/$D/releases/download/apk/Magamel.apk"
