# Passer Magamel de la démonstration au réel

Tant que `docs/config.js` est vide, l'application reste en démonstration. Fais d'abord tout avec les clés **de test** de Stripe : aucun argent ne bouge.

## 1. La base (Supabase)

1. Crée un compte et un projet sur supabase.com, en région européenne.
2. Ouvre **SQL Editor**, colle le contenu de `serveur/supabase/migrations/0001_magamel.sql`, puis exécute.
3. Dans **Authentication**, garde la connexion par e-mail et mets `{{ .Token }}` dans le modèle d'e-mail, pour envoyer un code. Un service d'envoi (SMTP) est à relier avant l'ouverture au public.
4. Dans **Database > Extensions**, active `pg_cron`, puis exécute la ligne `cron.schedule` écrite à la fin du fichier SQL. C'est l'horloge du pilote automatique.

## 2. Le paiement (Stripe)

1. Crée un compte sur stripe.com et reste en mode test.
2. Active **Customer Portal** (changement de carte) et **Connect** (paiement des livreurs).
3. Installe l'outil Supabase, puis envoie les trois fonctions depuis le dossier `serveur` :

```
npx supabase login
npx supabase link --project-ref TON_PROJET
npx supabase secrets set STRIPE_SECRET_KEY=sk_test_... SITE_URL=https://ton-adresse/ ASSISTANT_SECRET=une-longue-phrase
npx supabase functions deploy paiement stripe-webhook assistant
```

4. Dans Stripe, **Developers > Webhooks**, ajoute `https://TON_PROJET.supabase.co/functions/v1/stripe-webhook` avec ces événements : `checkout.session.completed`, `checkout.session.async_payment_succeeded`, `customer.subscription.updated`, `customer.subscription.deleted`, `invoice.paid`, `invoice.payment_failed`, `charge.refunded`.
5. Copie le secret du webhook : `npx supabase secrets set STRIPE_WEBHOOK_SECRET=whsec_...`

## 3. Le pilote automatique

- Les règles (commandes, tournées, stocks, promotions) tournent dans la base.
- Pour les réponses rédigées : `npx supabase secrets set ANTHROPIC_API_KEY=...`
- Pour les SMS d'urgence : `npx supabase secrets set TWILIO_SID=... TWILIO_TOKEN=... TWILIO_NUMERO=+33...`, puis écris ton numéro dans Gestion > Pilote automatique.
- Dans **Integrations > Cron**, appelle la fonction `assistant` chaque minute, avec l'en-tête `x-magamel` égal à `ASSISTANT_SECRET`.
- Pas encore automatique en réel : les rappels de paiement (à activer dans Stripe, **Billing > Revenue recovery**), les repas de fidélité et le versement du lundi.

## 4. Relier l'application

Copie `docs/config.exemple.js` en `docs/config.js` et remplis les deux lignes. Ce fichier n'est jamais écrasé par une mise à jour. **Aucune clé secrète ne va dedans.**

Connecte-toi une fois avec ton adresse, puis exécute dans SQL Editor :

```
update public.profils set role = 'admin' where id = (select id from auth.users where email = 'ton@adresse.fr');
```

Le rôle `cuisine` se donne de la même façon. Un livreur demande son compte dans l'application, et tu le valides.

Dans l'APK, la page de paiement de Stripe revient pour l'instant sur le site web, pas dans l'application : à terminer pendant les essais.

## 5. Avant d'ouvrir au public

- Société immatriculée, puis clés Stripe réelles.
- Déclaration de la cuisine, formation à l'hygiène, plan de maîtrise sanitaire, et les quatorze allergènes par plat.
- Conditions de vente, confidentialité et mentions légales complétées et relues par un juriste.
- Titres-restaurant : accord de la CNTR et des émetteurs, puis ouverture par Stripe (accès sur demande).
- Un essai complet avec un vrai client, une vraie cuisine et un vrai livreur.

## Ce qui a été vérifié

Les tables, les droits et le parcours complet ont été testés sur une base PostgreSQL locale, avec quatre comptes séparés. Les fonctions Stripe, assistant et SMS sont contrôlées à la compilation, mais **n'ont pas encore parlé aux vrais services** : le premier essai en mode test est indispensable.
