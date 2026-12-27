-- AGGIORNAMENTO COMPLETO "IL PICCOLO IMPRENDITORE"
-- Eseguire una sola volta nel Supabase SQL Editor sul progetto esistente.
-- Script incrementale: non elimina tabelle o movimenti già registrati.
-- Ordine necessario: valore asset, logica giornaliera/profili, quote e proprietà.

alter table public.pi_activities
add column if not exists estimated_value numeric(12,2) not null default 0
check (estimated_value >= 0);

-- Migrazione incrementale 2026-12-27
-- Corregge la lettura dei nickname tra concorrenti e la maturazione dei redditi ricorrenti.
-- Non cancella né modifica i movimenti già registrati.

create or replace function public.pi_can_read_profile(target_user_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$
  select exists (
    select 1
    from public.pi_game_members target_member
    join public.pi_game_members current_member
      on current_member.game_id = target_member.game_id
    where target_member.user_id = target_user_id
      and current_member.user_id = auth.uid()
  );
$$;

revoke all on function public.pi_can_read_profile(uuid) from public;
grant execute on function public.pi_can_read_profile(uuid) to authenticated;

drop policy if exists "pi_profiles_read_self" on public.pi_profiles;
drop policy if exists "pi_profiles_read_game_members" on public.pi_profiles;
create policy "pi_profiles_read_game_members"
on public.pi_profiles for select to authenticated
using (user_id = auth.uid() or public.pi_can_read_profile(user_id));

create unique index if not exists pi_transactions_recurring_day_unique
on public.pi_transactions(game_id, user_id, activity_id, game_day, movement_type)
where is_recurring = true;

create or replace function public.pi_accrue_daily_income(p_game_id uuid, p_game_day integer)
returns void language plpgsql security definer set search_path = public
as $$
declare current_game_day integer;
begin
  if auth.uid() is null or not public.pi_is_game_member(p_game_id) then
    raise exception 'Non sei membro di questa partita';
  end if;
  select current_day into current_game_day
  from public.pi_games where id = p_game_id for update;
  if current_game_day is null then raise exception 'Partita non trovata'; end if;
  if current_game_day <> p_game_day then
    raise exception 'Il giorno della partita non corrisponde al giorno da maturare';
  end if;
  if p_game_day < 1 or p_game_day > 180 then raise exception 'Giorno di gioco non valido'; end if;

  insert into public.pi_transactions (
    game_id, user_id, activity_id, game_day, movement_type, amount, description, is_recurring
  )
  select a.game_id, owners.user_id, a.id, p_game_day,
    movements.movement_type, round(movements.amount * owners.percentage / 100, 2),
    movements.description, true
  from public.pi_activities a
  cross join lateral (
    select sh.user_id, sh.percentage
    from public.pi_activity_shares sh where sh.activity_id = a.id
    union all
    select a.owner_user_id, 100::numeric
    where not exists (select 1 from public.pi_activity_shares sh where sh.activity_id = a.id)
  ) owners
  cross join lateral (
    values
      ('income'::text, a.daily_gross_income, 'Reddito ricorrente: ' || a.name),
      ('expense'::text, a.daily_cost, 'Costo ricorrente: ' || a.name)
  ) as movements(movement_type, amount, description)
  where a.game_id = p_game_id and a.is_active = true
    and a.start_day <= p_game_day and movements.amount > 0
    and round(movements.amount * owners.percentage / 100, 2) > 0
  on conflict (game_id, user_id, activity_id, game_day, movement_type)
    where is_recurring = true do nothing;
end;
$$;

revoke all on function public.pi_accrue_daily_income(uuid, integer) from public;
grant execute on function public.pi_accrue_daily_income(uuid, integer) to authenticated;

drop policy if exists "pi_share_offers_insert_member" on public.pi_share_offers;
create policy "pi_share_offers_insert_member"
on public.pi_share_offers for insert to authenticated
with check (
  public.pi_is_game_member(game_id)
  and (
    (offer_type = 'owner_selling' and seller_user_id = auth.uid())
    or
    (offer_type = 'player_offering' and buyer_user_id = auth.uid()
      and exists (
        select 1 from public.pi_activities a
        where a.id = activity_id and a.game_id = pi_share_offers.game_id
          and a.owner_user_id = seller_user_id
      ))
  )
);

-- Mercato quote: proprietà percentuali, offerte bilaterali e trasferimento effettivo.
create table if not exists public.pi_activity_shares (
  id uuid primary key default gen_random_uuid(),
  activity_id uuid not null references public.pi_activities(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  percentage numeric(7,4) not null check (percentage > 0 and percentage <= 100),
  created_at timestamptz not null default now(),
  unique (activity_id, user_id)
);
alter table public.pi_activity_shares enable row level security;
drop policy if exists "pi_activity_shares_read_members" on public.pi_activity_shares;
create policy "pi_activity_shares_read_members" on public.pi_activity_shares
for select to authenticated using (
  exists (select 1 from public.pi_activities a
    where a.id = activity_id and public.pi_is_game_member(a.game_id))
);
grant select on public.pi_activity_shares to authenticated;

-- Inizializza la proprietà delle attività già esistenti.
insert into public.pi_activity_shares(activity_id,user_id,percentage)
select a.id,a.owner_user_id,100
from public.pi_activities a
where not exists (
  select 1 from public.pi_activity_shares s where s.activity_id=a.id
);

create or replace function public.pi_initialize_activity_shares()
returns trigger language plpgsql security definer set search_path=public
as $$
begin
  insert into public.pi_activity_shares(activity_id,user_id,percentage)
  values(new.id,new.owner_user_id,100)
  on conflict(activity_id,user_id) do nothing;
  return new;
end;
$$;
drop trigger if exists pi_activity_shares_initialize on public.pi_activities;
create trigger pi_activity_shares_initialize after insert on public.pi_activities
for each row execute function public.pi_initialize_activity_shares();

-- L'accettazione avviene solo tramite questa funzione, che trasferisce la quota
-- e registra il prezzo come movimento per entrambe le parti.
create or replace function public.pi_accept_share_offer(p_offer_id uuid)
returns void language plpgsql security definer set search_path=public
as $$
declare
  offer_row public.pi_share_offers%rowtype;
  activity_owner uuid;
  game_day integer;
  buyer uuid;
  seller_balance numeric(7,4);
  purchase_price numeric(12,2);
begin
  select * into offer_row from public.pi_share_offers
  where id=p_offer_id for update;
  if offer_row.id is null or offer_row.status <> 'open' then
    raise exception 'Offerta non disponibile';
  end if;
  if not public.pi_is_game_member(offer_row.game_id) then
    raise exception 'Non sei membro della partita';
  end if;
  select owner_user_id into activity_owner from public.pi_activities
  where id=offer_row.activity_id and game_id=offer_row.game_id;
  if activity_owner is null then raise exception 'Attività non trovata'; end if;

  if offer_row.offer_type='owner_selling' then
    buyer := auth.uid();
    if buyer=offer_row.seller_user_id then raise exception 'Non puoi acquistare la tua stessa offerta'; end if;
    if offer_row.buyer_user_id is not null then raise exception 'Offerta già riservata'; end if;
  else
    buyer := offer_row.buyer_user_id;
    if auth.uid() <> offer_row.seller_user_id then
      raise exception 'Solo il proprietario indicato può accettare questa proposta';
    end if;
  end if;

  select percentage into seller_balance from public.pi_activity_shares
  where activity_id=offer_row.activity_id and user_id=offer_row.seller_user_id
  for update;
  if seller_balance is null or seller_balance < offer_row.percentage then
    raise exception 'Il venditore non possiede una quota sufficiente';
  end if;

  select current_day into game_day from public.pi_games where id=offer_row.game_id;
  purchase_price := coalesce(offer_row.asking_price,0);

  update public.pi_activity_shares
  set percentage=percentage-offer_row.percentage
  where activity_id=offer_row.activity_id and user_id=offer_row.seller_user_id;

  insert into public.pi_activity_shares(activity_id,user_id,percentage)
  values(offer_row.activity_id,buyer,offer_row.percentage)
  on conflict(activity_id,user_id) do update
    set percentage=public.pi_activity_shares.percentage+excluded.percentage;

  delete from public.pi_activity_shares
  where activity_id=offer_row.activity_id and percentage <= 0;

  update public.pi_share_offers
  set status='accepted', buyer_user_id=buyer
  where id=p_offer_id;

  if purchase_price > 0 then
    insert into public.pi_transactions(game_id,user_id,activity_id,game_day,movement_type,amount,description,is_recurring)
    values
      (offer_row.game_id,buyer,offer_row.activity_id,game_day,'expense',purchase_price,
       'Acquisto quota attività',false),
      (offer_row.game_id,offer_row.seller_user_id,offer_row.activity_id,game_day,'income',purchase_price,
       'Vendita quota attività',false);
  end if;
end;
$$;
revoke all on function public.pi_accept_share_offer(uuid) from public;
grant execute on function public.pi_accept_share_offer(uuid) to authenticated;

-- Un partecipante può accettare una vendita aperta; il proprietario può
-- accettare una proposta di acquisto indirizzata a lui.
drop policy if exists "pi_share_offers_update_participants" on public.pi_share_offers;
create policy "pi_share_offers_update_participants" on public.pi_share_offers
for update to authenticated
using (
  seller_user_id=auth.uid() or buyer_user_id=auth.uid()
  or (status='open' and public.pi_is_game_member(game_id))
)
with check (seller_user_id=auth.uid() or buyer_user_id=auth.uid());

-- Verifica che chi vende possieda davvero la quota e che le proposte
-- di acquisto siano indirizzate a un azionista che la possiede.
drop policy if exists "pi_share_offers_insert_member" on public.pi_share_offers;
create policy "pi_share_offers_insert_member" on public.pi_share_offers
for insert to authenticated with check (
  public.pi_is_game_member(game_id)
  and (
    (offer_type='owner_selling' and seller_user_id=auth.uid()
      and exists (select 1 from public.pi_activity_shares s
        where s.activity_id=pi_share_offers.activity_id
          and s.user_id=auth.uid() and s.percentage>=pi_share_offers.percentage))
    or
    (offer_type='player_offering' and buyer_user_id=auth.uid()
      and exists (select 1 from public.pi_activity_shares s
        where s.activity_id=pi_share_offers.activity_id
          and s.user_id=pi_share_offers.seller_user_id
          and s.percentage>=pi_share_offers.percentage))
  )
);


-- Le offerte possono essere concluse soltanto tramite la funzione atomica
-- pi_accept_share_offer, che aggiorna anche le percentuali di proprietà.
revoke update on public.pi_share_offers from authenticated;
