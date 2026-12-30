-- Magamel : base commune aux clients, à la cuisine, aux livreurs et à l'administrateur.
-- Montants en centimes, dates en millisecondes. À exécuter une fois dans Supabase (SQL Editor).

create table profils (id uuid primary key references auth.users on delete cascade, role text not null default 'client' check (role in ('client','livreur','cuisine','admin')), nom text, donnees jsonb not null default '{}', cree timestamptz not null default now());
create table plats (id text primary key, nom text, ouvert boolean not null default true, suivi boolean not null default false, stock int not null default 0 check (stock >= 0), promo bigint not null default 0);
create table reglages (id text primary key, auto boolean not null default true, delai int not null default 3, ouverte boolean not null default true, capacite int not null default 60, alerte text, pilote boolean not null default true, p_commandes boolean not null default true, p_livraisons boolean not null default true, p_stocks boolean not null default true, p_reclamations boolean not null default true, p_relances boolean not null default true, p_promotions boolean not null default true, p_versements boolean not null default false);
create table abonnements (client text primary key, nom text, lieu text, depot text, plan int not null, taille text not null, allergies jsonb not null default '[]', montant int not null, etat text not null default 'attente', renouvelle bigint, moyen text default 'cb', cree bigint, offerts int not null default 0, relances int not null default 0, relance bigint not null default 0, stripe_client text unique, stripe_abonnement text unique);
create sequence numero_commande start 201;
-- etat : -1 attend le paiement, 0 à valider, 1 acceptée, 2 en cuisine, 3 en préparation, 4 prête, 5 en route, 6 livrée, 8 refusée, 9 annulée
create table commandes (id text primary key, numero int not null default nextval('numero_commande'), client text, client_nom text not null default 'Client', prevu bigint not null, lieu text not null, depot text default 'Accueil', plat text not null references plats, taille text not null check (taille in ('S','M','L','XL')), allergies jsonb not null default '[]', note text default '', source text default 'abonnement', regle text, etat int not null default 1 check (etat between -1 and 9), a_encaisser int not null default 0 check (a_encaisser >= 0), motif text, offert boolean not null default false, histo jsonb not null default '[]', lot uuid, tournee text, cree bigint not null default (extract(epoch from now())*1000)::bigint);
create index on commandes (prevu); create index on commandes (client, prevu); create index on commandes (tournee);
create table livreurs (id text primary key, nom text, vehicule text default 'velo', dispo text default 'Libre', solde int not null default 0, etat text not null default 'dossier', stripe_compte text);
create table tournees (id text primary key, lieu text, depot text, prevu bigint, nb int not null default 0, prets int not null default 0, a_encaisser int not null default 0, livreur text, livreur_nom text default '', etat text not null default 'attente', gain int not null default 0, essais int not null default 0, consigne text, publie bigint, parti bigint, livre bigint);
create table codes (tournee text primary key references tournees on delete cascade, code text not null);
create table paiements (id text primary key, client text, nom text, montant int not null, objet text, type text not null, etat text not null, moyen text default 'cb', commande text, rendu int not null default 0, facture text, lot uuid, cree bigint not null default (extract(epoch from now())*1000)::bigint);
create table releves (id text primary key, zone text not null, valeur numeric not null, par text, cree bigint not null);
create table messages (id text primary key, client text, nom text, sujet text, commande text, texte text, reponse text, etat text not null default 'ouvert', auto boolean not null default false, cree bigint not null);
-- ce que le pilote automatique a fait, et ce qu'il demande à l'administrateur
create table actions (id text primary key, type text not null, texte text not null, pourquoi text, etat text not null default 'fait', urgent boolean not null default false, choix jsonb, annule jsonb, client text, prevenu boolean not null default false, cree bigint not null default (extract(epoch from now())*1000)::bigint);
create table achats (id text primary key, plat text not null references plats, qte int not null check (qte > 0), etat text not null default 'commande', recu bigint, cree bigint not null default (extract(epoch from now())*1000)::bigint);
create table lots (id uuid primary key, client text not null, montant int not null, paye boolean not null default false);
create table evenements_stripe (id text primary key, recu timestamptz not null default now());

insert into reglages (id) values ('cuisine');
insert into plats (id, nom) values ('burger','Burger double cheddar'),('poke','Poké au saumon'),('kebab','Galette kebab'),('pizza','Pizza pepperoni'),('salade','Salade poulet avocat'),('wrap','Wrap poulet avocat'),('padthai','Pad thaï au poulet'),('poulet','Poulet croustillant et frites'),('croque','Croque au fromage fondant'),('spaghetti','Spaghettis tomate basilic'),('tacosp','Tacos au poulet grillé'),('ramen','Ramen au bœuf'),('jambon','Le grand jambon fromage'),('curry','Curry rouge au poulet'),('gyros','Pita grillée et ses frites'),('hotdog','Hot-dog garni'),('club','Sandwich toasté à la dinde'),('veggie','Wrap pois chiches et brocoli');

create function maintenant() returns bigint language sql stable as $$ select (extract(epoch from now())*1000)::bigint $$;
create function moi() returns text language sql stable as $$ select auth.uid()::text $$;
create function mon_role() returns text language sql stable security definer set search_path = public as $$ select role from profils where id = auth.uid() $$;
create function equipe() returns boolean language sql stable security definer set search_path = public as $$ select coalesce((select role in ('admin','cuisine') from profils where id = auth.uid()), false) $$;
create function est_admin() returns boolean language sql stable security definer set search_path = public as $$ select coalesce((select role = 'admin' from profils where id = auth.uid()), false) $$;
-- appels du serveur (Stripe) et du SQL Editor : pas d'utilisateur connecté
create function serveur() returns boolean language sql stable as $$ select auth.uid() is null $$;
create function slug(t text) returns text language sql immutable as $$ select trim(both '-' from regexp_replace(translate(lower(t),'àâäáãåçéèêëíìîïñóòôöõúùûüýÿ','aaaaaaceeeeiiiinooooouuuuyy'),'[^a-z0-9]+','-','g')) $$;
-- grille des prix : la seule qui compte pour débiter un client
create function ecart(t text) returns int language sql immutable as $$ select case t when 'S' then -100 when 'M' then 0 when 'L' then 125 when 'XL' then 250 end $$;
create function tarif(p int, t text) returns int language sql immutable as $$ select (case p when 4 then 2900 when 12 then 8400 when 20 then 13500 end) + p * ecart(t) $$;

-- compte créé : profil client
create function nouveau_compte() returns trigger language plpgsql security definer set search_path = public as $$ begin insert into profils (id) values (new.id); return new; end $$;
create trigger nouveau_compte after insert on auth.users for each row execute function nouveau_compte();
create function garde_role() returns trigger language plpgsql as $$ begin if new.role is distinct from old.role and not (est_admin() or serveur()) and coalesce(current_setting('magamel.interne', true),'') <> '1' then raise exception 'Seul l''administrateur change un rôle'; end if; return new; end $$;
create trigger garde_role before update on profils for each row execute function garde_role();

-- ce qu'un client a le droit de changer sur sa commande
create function garde_commande() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not (equipe() or serveur() or coalesce(current_setting('magamel.interne', true),'') = '1') then
    if old.etat not in (0,1) or old.prevu - maintenant() < 3*3600000 then raise exception 'La cuisine a déjà lancé ce repas'; end if;
    if new.etat not in (old.etat, 9) or new.taille <> old.taille or new.client is distinct from old.client or new.a_encaisser <> old.a_encaisser or new.offert <> old.offert or new.numero <> old.numero or new.lot is distinct from old.lot
      then raise exception 'Ce changement passe par la cuisine'; end if;
    if new.prevu <> old.prevu and new.prevu - maintenant() < 3*3600000 then raise exception 'Il faut commander au moins 3 h avant'; end if;
  end if;
  return new;
end $$;
create trigger a_garde_commande before update on commandes for each row execute function garde_commande();

-- la tournée se crée et se compte toute seule
create function range_commande() returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.tournee := 't-' || new.prevu || '-' || slug(new.lieu);
  insert into tournees (id, lieu, depot, prevu) values (new.tournee, new.lieu, new.depot, new.prevu) on conflict do nothing;
  insert into codes values (new.tournee, lpad((1000 + floor(random()*9000))::int::text, 4, '0')) on conflict do nothing;
  if tg_op = 'UPDATE' and new.etat in (2,3) and old.etat < 2 then update plats set stock = greatest(0, stock - 1) where id = new.plat and suivi; end if;
  return new;
end $$;
create trigger b_range_commande before insert or update on commandes for each row execute function range_commande();
create function compte_tournee(t text) returns void language sql security definer set search_path = public as $$
  update tournees set (nb, prets, a_encaisser) = (select count(*), count(*) filter (where etat >= 4), coalesce(sum(a_encaisser),0) from commandes where tournee = t and etat between 1 and 6) where id = t $$;
create function recompte() returns trigger language plpgsql security definer set search_path = public as $$
begin if tg_op <> 'INSERT' then perform compte_tournee(old.tournee); end if; if tg_op <> 'DELETE' then perform compte_tournee(new.tournee); end if; return null; end $$;
create trigger recompte after insert or update or delete on commandes for each row execute function recompte();

-- le client confirme son panier : prix, délai et stock sont vérifiés ici, jamais sur le téléphone
create function commander(lignes jsonb, moyen text default 'cb') returns jsonb language plpgsql security definer set search_path = public as $$
declare a abonnements; l jsonb; total int := 0; suppl int := 0; n int; lot_ uuid := gen_random_uuid(); v_id text; m text; noms text; enc boolean := moyen in ('esp','trp'); premier text;
begin
  select * into a from abonnements where client = moi() for update;
  if a.client is null or not (a.etat = 'actif' or a.etat = 'resilie' and a.renouvelle > maintenant()) then raise exception 'Ton abonnement n''est pas actif'; end if;
  if not (select ouverte from reglages where id = 'cuisine') then raise exception 'La cuisine est fermée pour le moment'; end if;
  if jsonb_array_length(lignes) not between 1 and 40 then raise exception 'Panier vide ou trop grand'; end if;
  for l in select * from jsonb_array_elements(lignes) loop
    if (l->>'prevu')::bigint - maintenant() < 3*3600000 then raise exception 'Il faut commander au moins 3 h avant'; end if;
    if not exists (select 1 from plats where id = l->>'plat' and ouvert and (not suivi or stock > 0)) then raise exception 'Un plat du panier n''est plus disponible'; end if;
    v_id := moi() || '-' || (l->>'jour')::date; m := to_char((l->>'jour')::date, 'YYYY-MM');
    suppl := suppl + case when (select promo from plats where id = l->>'plat') > maintenant() and position(l->>'taille' in 'S,M,L,XL') = 1 + position(a.taille in 'S,M,L,XL') + length(a.taille) then 0 else ecart(l->>'taille') - ecart(a.taille) end;
    insert into commandes (id, client, client_nom, prevu, lieu, depot, plat, taille, allergies, note, etat, lot, histo)
      values (v_id, moi(), coalesce((select nom from profils where id = auth.uid()), 'Client'), (l->>'prevu')::bigint, coalesce(nullif(l->>'lieu',''),'Lieu à préciser'), l->>'depot', l->>'plat', l->>'taille', coalesce(l->'allergies','[]'), coalesce(l->>'note',''), -1, lot_, jsonb_build_array(jsonb_build_array(maintenant(), 'Commande confirmée par le client')))
      on conflict (id) do nothing;
    if not found then
      perform set_config('magamel.interne','1',true);
      update commandes set prevu=(l->>'prevu')::bigint, lieu=coalesce(nullif(l->>'lieu',''),'Lieu à préciser'), depot=l->>'depot', plat=l->>'plat', taille=l->>'taille', etat=-1, lot=lot_, motif=null, offert=false, a_encaisser=0 where id=v_id and etat in (-1,8,9);
      if not found then raise exception 'Un repas est déjà commandé pour ce jour'; end if;
    end if;
    select count(*) into n from commandes where client = moi() and to_char(right(id,10)::date,'YYYY-MM') = m and etat between -1 and 6 and not offert and (etat >= 0 or lot = lot_);
    if n > a.plan + a.offerts then suppl := suppl + round(tarif(a.plan, a.taille)::numeric / a.plan); end if;
    premier := coalesce(premier, v_id);
  end loop;
  total := greatest(0, suppl);
  if total = 0 or enc then
    perform set_config('magamel.interne','1',true);
    update commandes set etat = 1 where lot = lot_;
    if total > 0 then
      update commandes set a_encaisser = total where id = premier;
      insert into paiements (id, client, nom, montant, objet, type, etat, moyen, commande, lot) values ('enc_'||lot_, moi(), a.nom, total, 'Supplément à encaisser', 'supplement', 'a_encaisser', moyen, premier, lot_);
    end if;
    perform set_config('magamel.interne','',true);
    return jsonb_build_object('a_payer', 0, 'lot', lot_);
  end if;
  perform set_config('magamel.interne','',true);
  insert into lots values (lot_, moi(), total);
  return jsonb_build_object('a_payer', total, 'lot', lot_);
end $$;

-- livreur : demande de compte, prise d'une tournée (un seul gagne), départ, remise contre code
create function devenir_livreur(vehicule text) returns void language sql security definer set search_path = public as $$ insert into livreurs (id, nom, vehicule) values (moi(), (select nom from profils where id = auth.uid()), vehicule) on conflict (id) do update set vehicule = excluded.vehicule $$;
create function livreur_actif() returns boolean language sql stable security definer set search_path = public as $$ select exists (select 1 from livreurs where id = auth.uid()::text and etat = 'actif') $$;
create function livreur_valide() returns trigger language plpgsql security definer set search_path = public as $$ begin if new.etat is distinct from old.etat then perform set_config('magamel.interne','1',true); update profils set role = case when new.etat = 'actif' then 'livreur' else 'client' end where id::text = new.id and role in ('client','livreur'); perform set_config('magamel.interne','',true); end if; return new; end $$;
create trigger livreur_valide after update on livreurs for each row execute function livreur_valide();
create function prendre_tournee(tournee text) returns boolean language plpgsql security definer set search_path = public as $$
begin if not livreur_actif() then return false; end if;
  update tournees t set livreur = moi(), livreur_nom = (select nom from livreurs where id = moi()), etat = 'prise' where t.id = prendre_tournee.tournee and (t.livreur = 'publie' or t.livreur = moi() and t.etat = 'prise'); return found; end $$;
create function rendre_tournee(tournee text) returns boolean language plpgsql security definer set search_path = public as $$
begin update tournees t set livreur = 'publie', livreur_nom = '', etat = 'publiee' where t.id = rendre_tournee.tournee and t.livreur = moi() and t.etat = 'prise'; return found; end $$;
create function partir(tournee text) returns void language plpgsql security definer set search_path = public as $$
begin
  update tournees t set etat = 'route', parti = maintenant() where t.id = partir.tournee and t.livreur = moi() and t.etat = 'prise' and t.nb > 0 and t.prets = t.nb;
  if not found then raise exception 'La cuisine n''a pas fini les sacs'; end if;
  perform set_config('magamel.interne','1',true);
  update commandes c set etat = 5, histo = histo || jsonb_build_array(jsonb_build_array(maintenant(), 'Partie avec le livreur')) where c.tournee = partir.tournee and c.etat = 4;
  perform set_config('magamel.interne','',true);
end $$;
create function remettre(tournee text, code_donne text) returns jsonb language plpgsql security definer set search_path = public as $$
declare t tournees; esp int;
begin
  select * into t from tournees x where x.id = remettre.tournee and x.livreur = moi() and x.etat = 'route' for update;
  if t.id is null then raise exception 'Cette tournée n''est pas en cours'; end if;
  if t.essais >= 5 then raise exception 'Trop d''essais, appelle la cuisine'; end if;
  if not exists (select 1 from codes c where c.tournee = t.id and c.code = code_donne) then update tournees set essais = essais + 1 where id = t.id; return jsonb_build_object('ok', false, 'reste', 4 - t.essais); end if;
  update tournees set etat = 'livree', livre = maintenant() where id = t.id;
  select coalesce(sum(p.montant),0) into esp from paiements p join commandes c on c.id = p.commande where c.tournee = t.id and p.etat = 'a_encaisser' and p.moyen = 'esp';
  update paiements p set etat = 'paye' from commandes c where c.id = p.commande and c.tournee = t.id and p.etat = 'a_encaisser';
  update livreurs set solde = solde + t.gain - esp where id = moi();
  perform set_config('magamel.interne','1',true);
  update commandes c set etat = 6, histo = histo || jsonb_build_array(jsonb_build_array(maintenant(), 'Remise contre code')) where c.tournee = t.id and c.etat = 5;
  perform set_config('magamel.interne','',true);
  return jsonb_build_object('ok', true);
end $$;

-- toutes les minutes : envoi en cuisine à l'heure dite, paniers jamais payés effacés au bout de 40 minutes
create function chaque_minute() returns void language plpgsql security definer set search_path = public as $$
begin
  update commandes c set etat = 2, histo = histo || jsonb_build_array(jsonb_build_array(maintenant(), 'Envoyée en cuisine')) from reglages r where r.id = 'cuisine' and r.auto and c.etat = 1 and c.prevu - maintenant() < r.delai * 3600000::bigint and c.prevu > maintenant() - 3600000;
  delete from commandes where etat = -1 and cree < maintenant() - 2400000;
end $$;

-- fonctions réservées au serveur de paiement
create function montant_lot(p_lot uuid, p_client text) returns int language sql stable security definer set search_path = public as $$ select montant from lots where id = p_lot and client = p_client and not paye and exists (select 1 from commandes where lot = p_lot and etat = -1) $$;
create function valider_lot(p_lot uuid) returns void language sql security definer set search_path = public as $$ update lots set paye = true where id = p_lot; update commandes set etat = 1 where lot = p_lot and etat = -1 $$;
create function vider_solde(p_livreur text) returns int language plpgsql security definer set search_path = public as $$ declare n int; begin select solde into n from livreurs where id = p_livreur for update; if n is null or n <= 0 then return 0; end if; update livreurs set solde = 0 where id = p_livreur; return n; end $$;
create function rendre_solde(p_livreur text, p_montant int) returns void language sql security definer set search_path = public as $$ update livreurs set solde = solde + p_montant where id = p_livreur $$;
create function effacer_client(p_client text) returns void language sql security definer set search_path = public as $$
  update commandes set etat = 9 where client = p_client and etat < 2;
  update commandes set client_nom = 'Compte supprimé', allergies = '[]', note = '' where client = p_client and etat >= 6;
  delete from messages where client = p_client; delete from abonnements where client = p_client; delete from livreurs where id = p_client $$;

-- pilote automatique : mêmes règles que dans l'application, toutes les minutes, téléphone éteint ou non
create function note(p_id text, p_type text, p_texte text, p_pourquoi text, p_etat text default 'fait', p_urgent boolean default false, p_choix jsonb default null, p_annule jsonb default null) returns boolean language plpgsql security definer set search_path = public as $$ begin insert into actions (id, type, texte, pourquoi, etat, urgent, choix, annule) values (p_id, p_type, p_texte, p_pourquoi, p_etat, p_urgent, p_choix, p_annule) on conflict do nothing; return found; end $$;
create function pilote() returns void language plpgsql security definer set search_path = public as $$
declare r reglages; o record; t record; p record; charge int; non text; q int; n bigint := maintenant();
begin
  select * into r from reglages where id = 'cuisine'; if not r.pilote then return; end if;
  for o in select c.*, pl.nom plat_nom, pl.ouvert, pl.suivi, pl.stock from commandes c join plats pl on pl.id = c.plat where c.etat = 0 loop
    if o.source = 'allergie' or o.note ~* 'allerg|malade|intol' then
      perform note('cmd-'||o.id, 'commande', o.client_nom||' : '||o.note, o.plat_nom||'. Une allergie se confirme toujours par un humain.', 'question', o.prevu - n < 4*3600000, jsonb_build_array(jsonb_build_array('acc',o.id,'Accepter'), jsonb_build_array('ref',o.id,'Refuser'))); continue; end if;
    if not r.p_commandes then continue; end if;
    select count(*) into charge from commandes where etat in (2,3) and abs(prevu - o.prevu) < 1800000;
    non := case when o.prevu - n < 2400000 then 'Trop tard pour cette heure' when charge >= r.capacite then 'La cuisine est complète à cette heure' when not o.ouvert or o.suivi and o.stock <= 0 then 'Plat épuisé' end;
    update commandes set etat = case when non is not null then 8 when o.prevu - n < r.delai*3600000::bigint then 2 else 1 end, motif = non where id = o.id;
    perform note('cmd-'||o.id, 'commande', 'Commande n° '||o.numero||case when non is null then ' acceptée' else ' refusée' end, coalesce(non, 'Rien ne s''y oppose.'));
  end loop;
  if r.p_livraisons then
    for t in select * from tournees where etat in ('attente','publiee') and nb > 0 and prevu between n - 3600000 and n + greatest(6000000, (r.delai - 3) * 3600000::bigint) loop
      if t.livreur is null then update tournees set livreur = 'publie', etat = 'publiee', publie = n, gain = greatest(gain, round((350 + 225 + 40*t.nb) * case when extract(hour from to_timestamp(t.prevu/1000) at time zone 'Europe/Paris') >= 22 or extract(hour from to_timestamp(t.prevu/1000) at time zone 'Europe/Paris') < 6 then 1.25 else 1 end)::int) where id = t.id;
        perform note('pub-'||t.id, 'livraison', 'Tournée '||t.lieu||' proposée aux livreurs', t.nb||' repas');
      elsif t.livreur = 'publie' and t.prevu - n < 2700000 then perform note('conf-'||t.id, 'livraison', 'Aucun livreur pour '||t.lieu, 'Personne n''a pris la tournée à 45 minutes du départ.', 'question', true, jsonb_build_array(jsonb_build_array('tour',t.id,'Voir la tournée'))); end if;
    end loop;
  end if;
  if r.p_stocks then
    for p in select * from plats where ouvert and suivi and stock <= 4 and not exists (select 1 from achats a where a.plat = plats.id and a.etat = 'commande') loop
      select greatest(15, count(*)*3) into q from commandes where plat = p.id and etat between 1 and 5;
      insert into achats (id, plat, qte) values ('ach-'||p.id||'-'||n/3600000, p.id, q) on conflict do nothing;
      if found then perform note('ach-'||p.id||'-'||n/3600000, 'stock', q||' portions de '||p.nom||' commandées', 'Il en restait '||p.stock||'.', p_annule => jsonb_build_array('achat','ach-'||p.id||'-'||n/3600000)); end if;
    end loop;
  end if;
  for p in select * from releves where cree > n - 86400000 and (zone = 'Congélateur' and valeur > -18 or zone like 'Frigo%' and valeur > 4 or zone = 'Plat chaud' and valeur < 63) loop
    perform note('temp-'||p.id, 'hygiène', p.zone||' à '||p.valeur||' °C', 'Température hors limite. Isole les produits concernés avant de t''en servir.', 'question', true, jsonb_build_array(jsonb_build_array('ges','hyg','Voir les relevés'))); end loop;
  for p in select * from livreurs where etat = 'dossier' loop perform note('dos-'||p.id, 'livreur', 'Dossier de '||coalesce(p.nom,'un livreur')||' à vérifier', 'Une pièce d''identité se contrôle par un humain.', 'question', false, jsonb_build_array(jsonb_build_array('lok',p.id,'Valider'), jsonb_build_array('lno',p.id,'Refuser'))); end loop;
  if r.p_promotions and not exists (select 1 from plats where promo > n) then
    select pl.*, (select count(*) from commandes c where c.plat = pl.id and c.etat between 1 and 5) nb into p from plats pl where ouvert and suivi and stock >= 22 order by nb, pl.stock desc limit 1;
    if p.id is not null and p.nb <= 2 and note('promo-'||p.id||'-'||current_date, 'promotion', 'Taille au-dessus offerte sur '||p.nom, p.stock||' portions en stock.', p_annule => jsonb_build_array('promo',p.id)) then update plats set promo = n + 43200000 where id = p.id; end if;
  end if;
  -- surveillance : cuisine en retard, livreur pas parti, livraison pas faite ; l'alerte s'efface seule quand c'est réglé
  for t in select x.*, to_char(to_timestamp(x.prevu/1000) at time zone 'Europe/Paris', 'HH24 h MI') h from tournees x where x.nb > 0 and x.etat in ('attente','publiee','prise','route') and x.prevu between n - 21600000 and n + 3000000 loop
    if t.etat <> 'route' and t.prets < t.nb then perform note('cui-'||t.id, 'livraison', case when t.nb - t.prets = 1 then 'Un repas n''est pas prêt pour ' else (t.nb - t.prets)||' repas ne sont pas prêts pour ' end||t.lieu, 'La livraison est prévue à '||t.h||'.', 'question', true, jsonb_build_array(jsonb_build_array('tour',t.id,'Voir la tournée')));
    elsif t.etat = 'prise' and t.prevu - n < 900000 then perform note('dep-'||t.id, 'livraison', coalesce(nullif(t.livreur_nom,''),'Le livreur')||' n''est pas encore parti pour '||t.lieu, 'Les repas sont prêts et la livraison est prévue à '||t.h||'.', 'question', true, jsonb_build_array(jsonb_build_array('tour',t.id,'Voir la tournée')));
    elsif t.etat = 'route' and n > t.prevu + 900000 then perform note('liv-'||t.id, 'livraison', 'Livraison pas encore faite à '||t.lieu, coalesce(nullif(t.livreur_nom,''),'Le livreur')||' devait arriver à '||t.h||'.', 'question', true, jsonb_build_array(jsonb_build_array('tour',t.id,'Voir la tournée'))); end if;
    if t.etat = 'route' and t.essais >= 5 then perform note('cod-'||t.id, 'livraison', 'Code de remise refusé cinq fois à '||t.lieu, 'Appelle le client pour vérifier le code.', 'question', true, jsonb_build_array(jsonb_build_array('tour',t.id,'Voir la tournée'))); end if;
  end loop;
  update actions a set etat = 'resolu' from tournees tt where a.etat = 'question' and a.type = 'livraison' and tt.id = substr(a.id, 5) and (a.id like 'cui-%' and tt.prets >= tt.nb or a.id like 'dep-%' and tt.etat in ('route','livree') or (a.id like 'liv-%' or a.id like 'cod-%') and tt.etat = 'livree' or tt.nb = 0);
  update actions a set etat = 'resolu' from tournees tt where a.etat = 'question' and a.id = 'conf-'||tt.id and tt.etat in ('prise','route','livree');
  update actions a set etat = 'resolu' where a.etat = 'question' and (a.type = 'commande' and exists (select 1 from commandes c where 'cmd-'||c.id = a.id and c.etat <> 0) or a.type = 'livreur' and exists (select 1 from livreurs l where 'dos-'||l.id = a.id and l.etat <> 'dossier') or a.type = 'message' and exists (select 1 from messages m where 'msg-'||m.id = a.id and m.etat = 'clos'));
end $$;
-- un repas offert par mois et par client au plus : renvoie faux si le droit est déjà utilisé
create function offrir(p_client text, p_nom text, p_pourquoi text, p_ref text) returns boolean language plpgsql security definer set search_path = public as $$
begin perform 1 from abonnements where client = p_client for update; if not found or exists (select 1 from actions where type = 'geste' and client = p_client and etat <> 'annule' and cree > maintenant() - 2592000000) then return false; end if;
  insert into actions (id, type, texte, pourquoi, client) values (p_ref, 'geste', 'Repas offert à '||p_nom, p_pourquoi, p_client) on conflict do nothing; if not found then return false; end if;
  update abonnements set offerts = offerts + 1 where client = p_client; return true; end $$;
create function offrir_admin(p_client text) returns void language plpgsql security definer set search_path = public as $$ begin if not est_admin() then raise exception 'Réservé à l''administrateur'; end if; update abonnements set offerts = offerts + 1 where client = p_client; insert into actions (id, type, texte, pourquoi, client) select 'off-'||maintenant(), 'geste', 'Repas offert à '||nom, 'Offert par l''administrateur.', client from abonnements where client = p_client; end $$;

-- droits : chacun ne voit que ce qui le concerne
alter table profils enable row level security; alter table plats enable row level security; alter table reglages enable row level security; alter table abonnements enable row level security; alter table commandes enable row level security; alter table livreurs enable row level security; alter table tournees enable row level security; alter table codes enable row level security; alter table paiements enable row level security; alter table releves enable row level security; alter table messages enable row level security; alter table evenements_stripe enable row level security; alter table lots enable row level security; alter table actions enable row level security; alter table achats enable row level security;
create policy p1 on profils for select using (id = auth.uid() or est_admin());
create policy p2 on profils for update using (id = auth.uid() or est_admin()) with check (id = auth.uid() or est_admin());
create policy pl1 on plats for select using (true);
create policy pl2 on plats for all to authenticated using (equipe()) with check (equipe());
create policy r1 on reglages for select using (auth.uid() is not null);
create policy r2 on reglages for update to authenticated using (est_admin()) with check (est_admin());
create policy a1 on abonnements for select using (client = moi() or est_admin());
create policy c1 on commandes for select using (client = moi() or equipe());
create policy c2 on commandes for insert to authenticated with check (equipe());
create policy c3 on commandes for update to authenticated using (client = moi() or equipe()) with check (client = moi() or equipe());
create policy l1 on livreurs for select using (id = moi() or est_admin());
create policy l2 on livreurs for update to authenticated using (est_admin()) with check (est_admin());
create policy t1 on tournees for select using (equipe() or livreur = moi() or (livreur = 'publie' and livreur_actif()));
create policy t2 on tournees for update to authenticated using (est_admin()) with check (est_admin());
create policy co1 on codes for select using (equipe() or exists (select 1 from commandes c where c.tournee = codes.tournee and c.client = moi() and c.etat between 1 and 5));
create policy pa1 on paiements for select using (client = moi() or est_admin());
create policy re1 on releves for select using (equipe());
create policy re2 on releves for insert to authenticated with check (equipe());
create policy m1 on messages for select using (client = moi() or est_admin());
create policy m2 on messages for insert to authenticated with check (est_admin() or (client = moi() and reponse is null and etat = 'ouvert'));
create policy m3 on messages for update to authenticated using (est_admin()) with check (est_admin());
create policy ac1 on actions for select using (est_admin());
create policy ac2 on actions for update to authenticated using (est_admin()) with check (est_admin());
create policy ah1 on achats for select using (equipe());
create policy ah2 on achats for update to authenticated using (equipe()) with check (equipe());
grant select on plats to anon;
create view cuisine_ouverte as select ouverte, delai from reglages where id = 'cuisine';
grant select on cuisine_ouverte to anon, authenticated;
grant select, insert, update on all tables in schema public to authenticated;
revoke all on evenements_stripe, lots from anon, authenticated;
grant usage on sequence numero_commande to authenticated;
grant all on all tables in schema public to service_role; grant all on all sequences in schema public to service_role;
revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function maintenant(), moi(), mon_role(), equipe(), est_admin(), livreur_actif(), serveur() to anon, authenticated;
grant execute on function slug(text), ecart(text), tarif(int,text), commander(jsonb,text), devenir_livreur(text), prendre_tournee(text), rendre_tournee(text), partir(text), remettre(text,text), offrir_admin(text) to authenticated;
grant execute on all functions in schema public to service_role;

-- Horloge : activer l'extension pg_cron dans Supabase (Database, Extensions), puis exécuter
-- select cron.schedule('magamel', '* * * * *', 'select public.chaque_minute(); select public.pilote()');
-- Réponses aux clients et SMS d'urgence : même écran (Integrations, Cron), appeler la fonction « assistant » chaque minute avec l'en-tête x-magamel = ta valeur ASSISTANT_SECRET
-- Premier administrateur : se connecter une fois dans l'application, puis exécuter
-- update public.profils set role = 'admin' where id = (select id from auth.users where email = 'ton@adresse.fr');
