#!/usr/bin/env bash
# Magamel : crée le dépôt GitHub, met l'application web en ligne et compile l'APK.
set -euo pipefail
NOM=magamel
cd "$(dirname "$0")"
dit() { printf '\n\033[1;33m%s\033[0m\n' "$1"; }
for c in git gh openssl; do command -v $c >/dev/null || { echo "Il manque $c. Lance : pkg install -y git gh openssl-tool"; exit 1; }; done

dit "1/6  Connexion à GitHub"
gh auth status -h github.com >/dev/null 2>&1 || gh auth login -h github.com -p https -w -s workflow
DROITS=$(gh auth status -h github.com 2>&1 || true)
case "$DROITS" in *workflow*) ;; *) gh auth refresh -h github.com -s workflow ;; esac
gh auth setup-git
U=$(gh api user -q .login); ID=$(gh api user -q .id); D="$U/$NOM"
echo "Compte : $U"

dit "2/6  Clé de signature"
CLE="$HOME/magamel-cle"; mkdir -p "$CLE"; chmod 700 "$CLE"
if [ ! -s "$CLE/cle.p12" ]; then
  openssl rand -hex 16 > "$CLE/motdepasse.txt"
  openssl req -x509 -newkey rsa:2048 -nodes -days 10950 -subj "/CN=Magamel" -keyout "$CLE/k.pem" -out "$CLE/c.pem" 2>/dev/null
  openssl pkcs12 -export -inkey "$CLE/k.pem" -in "$CLE/c.pem" -name magamel -out "$CLE/cle.p12" -passout "file:$CLE/motdepasse.txt"
  rm -f "$CLE/k.pem" "$CLE/c.pem"; chmod 600 "$CLE"/*
  echo "Clé créée dans $CLE. Garde une copie de ce dossier, sans la partager."
else echo "Clé déjà présente, elle est réutilisée."; fi

dit "3/6  Dépôt GitHub"
[ -d .git ] || git init -q -b main
git config user.name "$U"; git config user.email "$ID+$U@users.noreply.github.com"
if gh repo view "$D" >/dev/null 2>&1; then
  echo "Le dépôt $D existe déjà, il est réutilisé."
else
  gh repo create "$D" --public --description "Magamel, maquette" >/dev/null; echo "Dépôt public créé : $D"
fi
git remote get-url origin >/dev/null 2>&1 || git remote add origin "https://github.com/$D.git"
base64 < "$CLE/cle.p12" | tr -d '\n' | gh secret set KEYSTORE_B64 -R "$D"
tr -d '\n' < "$CLE/motdepasse.txt" | gh secret set KEYSTORE_PASS -R "$D"

dit "4/6  Envoi des fichiers"
AVANT=$(gh run list -R "$D" --workflow apk.yml -L 1 --json databaseId -q '.[0].databaseId // 0' 2>/dev/null || echo 0)
git add -A; git diff --cached --quiet || git commit -q -m "Magamel : application web et Android"
MODE=--suivre
[ "$(git rev-parse HEAD)" = "$(git rev-parse -q --verify origin/main || true)" ] && MODE=""   # rien de neuf : on relance quand même une compilation
if ! git push -q -u origin main; then
  echo "L'envoi est refusé : le dépôt $D contient déjà autre chose. Rien n'a été écrasé."; exit 1
fi

dit "5/6  Application web"
if gh api -X POST "repos/$D/pages" -f 'source[branch]=main' -f 'source[path]=/docs' >/dev/null 2>&1 || gh api "repos/$D/pages" >/dev/null 2>&1; then
  echo "Adresse pour l'iPhone, prête dans quelques minutes :"; gh api "repos/$D/pages" -q .html_url
else echo "À activer à la main : GitHub, Settings, Pages, branche main, dossier /docs"; fi

dit "6/6  Compilation de l'APK"
AVANT=${AVANT:-0} bash compiler.sh $MODE
