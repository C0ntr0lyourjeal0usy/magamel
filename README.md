# Magamel

Repas livrés au travail, par abonnement. Un seul programme, quatre espaces : client, livreur, cuisine, administrateur.

Livré en **démonstration** : comptes en un appui, commandes fictives, aucun paiement réel. Pour passer au réel, suivre `serveur/GUIDE.md`.

- `docs/` : application web, mise en ligne par GitHub Pages
- `docs/config.js` : adresse de ta base ; vide, l'application reste en démonstration
- `serveur/` : base de données, paiement Stripe, assistant, et leur guide
- `android/` : application Android, qui embarque le contenu de `docs/`
- `installer.sh` : première installation depuis Termux
- `compiler.sh "message"` : envoie les changements et recompile l'APK
