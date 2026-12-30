-- Magamel, essai partagé : comptes par code d'invitation et paiements fictifs. À ne PAS installer sur la base de production.
create schema if not exists prive;
revoke all on schema prive from public;
create table if not exists prive.invitations (code text primary key, role text not null check (role in ('client','cuisine','livreur','admin')), ouverte boolean not null default true);
create table if not exists prive.comptes (code text not null references prive.invitations, prenom text not null, id uuid not null references auth.users on delete cascade, primary key (code, prenom));
create table if not exists prive.essais (jour date primary key default current_date, rates int not null default 0);

-- appelée par la fonction « entrer » : rend le profil ouvert par ce code, et le compte déjà créé avec ce prénom
create or replace function public.essai_code(p_code text, p_prenom text) returns jsonb language plpgsql security definer set search_path = public as $$
declare h text := encode(sha256(convert_to(upper(regexp_replace(p_code, '[^A-Za-z0-9]', '', 'g')), 'UTF8')), 'hex'); r text; u uuid;
begin
  if (select rates from prive.essais where jour = current_date) > 200 then return jsonb_build_object('trop', true); end if;
  select role into r from prive.invitations where code = h and ouverte;
  if r is null then insert into prive.essais (rates) values (1) on conflict (jour) do update set rates = prive.essais.rates + 1; return jsonb_build_object('role', null); end if;
  if (select count(*) from prive.comptes) >= 60 then return jsonb_build_object('trop', true); end if;
  select id into u from prive.comptes where code = h and prenom = slug(p_prenom);
  return jsonb_build_object('role', r, 'code', h, 'id', u);
end $$;
create or replace function public.essai_inscrit(p_code text, p_prenom text, p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare r text;
begin
  select role into r from prive.invitations where code = p_code and ouverte; if r is null then raise exception 'Code inconnu'; end if;
  insert into prive.comptes values (p_code, slug(p_prenom), p_id);
  update profils set role = r, nom = p_prenom, donnees = jsonb_build_object('sub', jsonb_build_object('pre', p_prenom)) where id = p_id;
  if r = 'livreur' then insert into livreurs (id, nom, etat) values (p_id::text, p_prenom, 'actif'); end if;
end $$;

-- mêmes demandes que la fonction Stripe, sans argent
create or replace function public.essai_paiement(a jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u text := moi(); q text := a->>'action'; m int; n text; p paiements; l livreurs; l_ uuid;
begin
  if u is null then raise exception 'Connecte-toi d''abord'; end if;
  select coalesce(nom, 'Client') into n from profils where id = auth.uid();
  if q in ('relancer','rembourser','verser') and not est_admin() then raise exception 'Réservé à l''administrateur'; end if;
  case q
  when 'abonnement' then
    m := case when a->>'taille' in ('S','M','L','XL') then tarif((a->>'plan')::int, a->>'taille') end; if m is null then raise exception 'Formule inconnue'; end if;
    insert into abonnements (client, nom, plan, taille, montant, etat, renouvelle, cree) values (u, n, (a->>'plan')::int, a->>'taille', m, 'actif', maintenant() + 2592000000, maintenant())
      on conflict (client) do update set nom = excluded.nom, plan = excluded.plan, taille = excluded.taille, montant = excluded.montant, etat = 'actif', renouvelle = excluded.renouvelle;
    insert into paiements (id, client, nom, montant, objet, type, etat) values ('essai_'||gen_random_uuid(), u, n, m, 'Abonnement (essai)', 'abonnement', 'paye');
  when 'supplement' then
    l_ := (a->>'lot')::uuid; m := montant_lot(l_, u); if m is null then raise exception 'Ce panier a expiré, confirme-le à nouveau'; end if;
    insert into paiements (id, client, nom, montant, objet, type, etat, lot) values ('essai_'||l_, u, n, m, 'Supplément de commande (essai)', 'supplement', 'paye', l_) on conflict do nothing;
    perform set_config('magamel.interne','1',true); perform valider_lot(l_); perform set_config('magamel.interne','',true);
  when 'pause' then update abonnements set etat = 'pause' where client = u;
  when 'reprise' then update abonnements set etat = 'actif' where client = u;
  when 'resilier' then update abonnements set etat = 'resilie' where client = u;
  when 'relancer', 'compte_livreur', 'portail' then null;
  when 'rembourser' then
    m := (a->>'montant')::int; select * into p from paiements where id = a->>'paiement' for update;
    if p.id is null or p.etat <> 'paye' or m <= 0 or m > p.montant - p.rendu then raise exception 'Remboursement impossible'; end if;
    update paiements set rendu = rendu + m, etat = case when rendu + m >= montant then 'rembourse' else 'paye' end where id = p.id;
    insert into paiements (id, client, nom, montant, objet, type, etat) values ('essai_r'||gen_random_uuid(), p.client, p.nom, -m, 'Remboursement : '||coalesce(a->>'motif', p.objet), 'remboursement', 'paye');
  when 'verser' then
    select * into l from livreurs where id = a->>'livreur'; m := vider_solde(l.id); if m = 0 then raise exception 'Rien à verser'; end if;
    insert into paiements (id, client, nom, montant, objet, type, etat, moyen) values ('essai_v'||gen_random_uuid(), l.id, l.nom, -m, 'Gains du livreur (essai)', 'versement', 'paye', 'virement');
  when 'supprimer' then
    perform set_config('magamel.interne','1',true); perform effacer_client(u); perform set_config('magamel.interne','',true); delete from auth.users where id = u::uuid;
  else raise exception 'Demande inconnue';
  end case;
  return jsonb_build_object('ok', true);
end $$;

revoke execute on function public.essai_code(text,text), public.essai_inscrit(text,text,uuid), public.essai_paiement(jsonb) from public, anon, authenticated;
grant execute on function public.essai_code(text,text), public.essai_inscrit(text,text,uuid) to service_role;
grant execute on function public.essai_paiement(jsonb) to authenticated;
-- pendant l'essai, une commande part en cuisine tout de suite, même si le repas est prévu dans plusieurs jours
update public.reglages set delai = 336 where id = 'cuisine';
