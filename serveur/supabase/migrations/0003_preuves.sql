-- V9.2.1 : historique des courses livrées, avec la preuve de remise. Écrit par le serveur, personne ne peut le modifier.
alter table public.tournees add column if not exists pris bigint;
create table if not exists public.preuves (id text primary key, tournee text not null, livreur text, livreur_nom text not null default '', lieu text, depot text, prevu bigint, pris bigint, parti bigint, remis bigint not null, mode text not null check (mode in ('code','admin')), par text not null default '', essais int not null default 0, gain int not null default 0, nb int not null default 0, repas jsonb not null default '[]');
create index if not exists preuves_remis on public.preuves (remis desc); create index if not exists preuves_livreur on public.preuves (livreur, remis desc);
alter table public.preuves enable row level security;
revoke all on public.preuves from anon, authenticated; grant select on public.preuves to authenticated; grant all on public.preuves to service_role;
drop policy if exists pr1 on public.preuves;
create policy pr1 on public.preuves for select to authenticated using (livreur = moi() or est_admin());
create or replace function public.garde_preuve() returns trigger language plpgsql security definer set search_path = public as $$
declare c_ boolean := new.livreur is not distinct from moi() and old.etat = 'route';
begin
  if new.etat = 'prise' and old.etat <> 'prise' then new.pris := maintenant(); end if;
  if new.etat = 'livree' and old.etat <> 'livree' then
    insert into preuves (id, tournee, livreur, livreur_nom, lieu, depot, prevu, pris, parti, remis, mode, par, essais, gain, nb, repas)
    select 'pv-'||gen_random_uuid(), new.id, new.livreur, coalesce(new.livreur_nom,''), new.lieu, new.depot, new.prevu, new.pris, new.parti, coalesce(new.livre, maintenant()), case when c_ then 'code' else 'admin' end, coalesce((select nom from profils where id::text = moi()), ''), new.essais, new.gain, new.nb,
      coalesce((select jsonb_agg(jsonb_build_object('n', c.numero, 'client', c.client, 'nom', c.client_nom, 'plat', c.plat, 'taille', c.taille) order by c.numero) from commandes c where c.tournee = new.id and c.etat between 4 and 6), '[]');
  end if;
  return new;
end $$;
drop trigger if exists garde_preuve on public.tournees;
create trigger garde_preuve before update on public.tournees for each row execute function public.garde_preuve();
create or replace function public.effacer_client(p_client text) returns void language sql security definer set search_path = public as $$
  update commandes set etat = 9 where client = p_client and etat < 2;
  update commandes set client_nom = 'Compte supprimé', allergies = '[]', note = '' where client = p_client and etat >= 6;
  update preuves set repas = (select jsonb_agg(case when e->>'client' = p_client then e || '{"nom":"Compte supprimé"}' else e end) from jsonb_array_elements(repas) e) where repas @> jsonb_build_array(jsonb_build_object('client', p_client));
  update preuves set livreur_nom = 'Compte supprimé' where livreur = p_client;
  delete from messages where client = p_client; delete from abonnements where client = p_client; delete from livreurs where id = p_client $$;
revoke execute on function public.garde_preuve(), public.effacer_client(text) from public, anon, authenticated;
grant execute on function public.garde_preuve(), public.effacer_client(text) to service_role;
