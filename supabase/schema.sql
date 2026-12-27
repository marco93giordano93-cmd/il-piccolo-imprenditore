-- Il Piccolo Imprenditore: schema condiviso Supabase
-- Eseguire nel SQL Editor del progetto Supabase.

create extension if not exists pgcrypto;

create table if not exists public.games (
  id uuid primary key default gen_random_uuid(),
  name text not null default 'Il Piccolo Imprenditore',
  created_by uuid not null references auth.users(id) on delete cascade,
  current_day integer not null default 1 check (current_day between 1 and 180),
  status text not null default 'active' check (status in ('active','completed')),
  created_at timestamptz not null default now()
);

create table if not exists public.game_members (
  id uuid primary key default gen_random_uuid(),
  game_id uuid not null references public.games(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  display_name text not null,
  starting_capital numeric(14,2) not null default 500 check (starting_capital >= 0),
  joined_at timestamptz not null default now(),
  unique (game_id, user_id),
  unique (game_id, id)
);

-- Garantisce la chiave univoca richiesta dalle chiavi esterne, anche se game_members esisteva già.
create unique index if not exists game_members_game_id_id_uidx
  on public.game_members (game_id, id);

create table if not exists public.activities (
  id uuid primary key default gen_random_uuid(),
  game_id uuid not null references public.games(id) on delete cascade,
  owner_id uuid not null references auth.users(id) on delete cascade,
  name text not null,
  description text not null default '',
  daily_income numeric(14,2) not null default 0 check (daily_income >= 0),
  daily_cost numeric(14,2) not null default 0 check (daily_cost >= 0),
  start_day integer not null default 1 check (start_day between 1 and 180),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.transactions (
  id uuid primary key default gen_random_uuid(),
  game_id uuid not null references public.games(id) on delete cascade,
  member_id uuid not null,
  activity_id uuid references public.activities(id) on delete set null,
  movement_type text not null check (movement_type in ('income','expense')),
  amount numeric(14,2) not null check (amount > 0),
  description text not null,
  game_day integer not null check (game_day between 1 and 180),
  is_recurring boolean not null default false,
  created_at timestamptz not null default now(),
  constraint transactions_member_game_fk
    foreign key (game_id, member_id)
    references public.game_members(game_id, id) on delete cascade
);

create table if not exists public.partnerships (
  id uuid primary key default gen_random_uuid(),
  game_id uuid not null references public.games(id) on delete cascade,
  proposer_id uuid not null references auth.users(id) on delete cascade,
  partner_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  description text not null default '',
  terms text not null default '',
  status text not null default 'pending'
    check (status in ('pending','accepted','rejected','ended')),
  created_at timestamptz not null default now(),
  check (proposer_id <> partner_id)
);

create table if not exists public.share_offers (
  id uuid primary key default gen_random_uuid(),
  game_id uuid not null references public.games(id) on delete cascade,
  activity_id uuid references public.activities(id) on delete set null,
  owner_id uuid not null references auth.users(id) on delete cascade,
  buyer_id uuid references auth.users(id) on delete cascade,
  offer_type text not null check (offer_type in ('sell','buy')),
  share_percent numeric(6,3) not null check (share_percent > 0 and share_percent <= 100),
  proposed_price numeric(14,2) not null check (proposed_price >= 0),
  message text not null default '',
  status text not null default 'pending'
    check (status in ('pending','accepted','rejected','withdrawn')),
  created_at timestamptz not null default now(),
  check (buyer_id is null or buyer_id <> owner_id)
);

create table if not exists public.performance_snapshots (
  id uuid primary key default gen_random_uuid(),
  game_id uuid not null references public.games(id) on delete cascade,
  member_id uuid not null,
  game_day integer not null check (game_day between 1 and 180),
  monthly_cashflow numeric(14,2) not null default 0,
  net_wealth numeric(14,2) not null default 0,
  cumulative_net_income numeric(14,2) not null default 0,
  recorded_at timestamptz not null default now(),
  constraint performance_member_game_fk
    foreign key (game_id, member_id)
    references public.game_members(game_id, id) on delete cascade,
  unique (game_id, member_id, game_day)
);

-- Adegua le tabelle preesistenti create nelle prime prove dell'app.
-- La colonna resta nullable per non bloccare i vecchi record.
alter table public.activities
  add column if not exists owner_id uuid references auth.users(id) on delete cascade;

create index if not exists idx_members_game on public.game_members(game_id);
create index if not exists idx_activities_game_owner on public.activities(game_id, owner_id);
create index if not exists idx_transactions_game_member_day on public.transactions(game_id, member_id, game_day);
create index if not exists idx_partnerships_game_status on public.partnerships(game_id, status);
create index if not exists idx_share_offers_game_status on public.share_offers(game_id, status);
create index if not exists idx_snapshots_game_member_day on public.performance_snapshots(game_id, member_id, game_day);


-- Crea una partita e iscrive automaticamente il creatore come primo concorrente.
create or replace function public.create_game_with_creator(player_display_name text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  new_game_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Devi effettuare l’accesso per creare una partita.';
  end if;
  if length(trim(coalesce(player_display_name, ''))) < 2 then
    raise exception 'Inserisci un nome concorrente di almeno 2 caratteri.';
  end if;

  insert into public.games (created_by)
  values (auth.uid())
  returning id into new_game_id;

  insert into public.game_members (game_id, user_id, display_name, starting_capital)
  values (new_game_id, auth.uid(), trim(player_display_name), 500);

  return new_game_id;
end;
$$;

-- Funzione di supporto alle policy: verifica che l'utente autenticato
-- appartenga alla partita. SECURITY DEFINER evita ricorsione nelle policy.
create or replace function public.is_game_member(target_game_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.game_members gm
    where gm.game_id = target_game_id
      and gm.user_id = auth.uid()
  );
$$;

create or replace function public.is_game_creator(target_game_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.games g
    where g.id = target_game_id
      and g.created_by = auth.uid()
  );
$$;

alter table public.games enable row level security;
alter table public.game_members enable row level security;
alter table public.activities enable row level security;
alter table public.transactions enable row level security;
alter table public.partnerships enable row level security;
alter table public.share_offers enable row level security;
alter table public.performance_snapshots enable row level security;

drop policy if exists "games_select_members" on public.games;
create policy "games_select_members" on public.games
for select to authenticated
using (created_by = auth.uid() or public.is_game_member(id));

drop policy if exists "games_insert_creator" on public.games;
create policy "games_insert_creator" on public.games
for insert to authenticated
with check (created_by = auth.uid());

drop policy if exists "games_update_creator" on public.games;
create policy "games_update_creator" on public.games
for update to authenticated
using (created_by = auth.uid())
with check (created_by = auth.uid());

drop policy if exists "members_select_game" on public.game_members;
create policy "members_select_game" on public.game_members
for select to authenticated
using (public.is_game_member(game_id) or public.is_game_creator(game_id));

drop policy if exists "members_insert_self_or_creator" on public.game_members;
create policy "members_insert_self_or_creator" on public.game_members
for insert to authenticated
with check (
  (user_id = auth.uid() and public.is_game_creator(game_id))
  or public.is_game_creator(game_id)
);

drop policy if exists "members_update_self" on public.game_members;
create policy "members_update_self" on public.game_members
for update to authenticated
using (user_id = auth.uid() or public.is_game_creator(game_id))
with check (user_id = auth.uid() or public.is_game_creator(game_id));

drop policy if exists "activities_select_members" on public.activities;
create policy "activities_select_members" on public.activities
for select to authenticated using (public.is_game_member(game_id));

drop policy if exists "activities_insert_owner" on public.activities;
create policy "activities_insert_owner" on public.activities
for insert to authenticated
with check (owner_id = auth.uid() and public.is_game_member(game_id));

drop policy if exists "activities_update_owner" on public.activities;
create policy "activities_update_owner" on public.activities
for update to authenticated
using (owner_id = auth.uid() and public.is_game_member(game_id))
with check (owner_id = auth.uid() and public.is_game_member(game_id));

drop policy if exists "transactions_select_members" on public.transactions;
create policy "transactions_select_members" on public.transactions
for select to authenticated using (public.is_game_member(game_id));

drop policy if exists "transactions_insert_self" on public.transactions;
create policy "transactions_insert_self" on public.transactions
for insert to authenticated
with check (
  public.is_game_member(game_id)
  and exists (
    select 1 from public.game_members gm
    where gm.id = member_id and gm.game_id = transactions.game_id and gm.user_id = auth.uid()
  )
);

drop policy if exists "partnerships_select_members" on public.partnerships;
create policy "partnerships_select_members" on public.partnerships
for select to authenticated using (public.is_game_member(game_id));

drop policy if exists "partnerships_insert_proposer" on public.partnerships;
create policy "partnerships_insert_proposer" on public.partnerships
for insert to authenticated
with check (proposer_id = auth.uid() and public.is_game_member(game_id));

drop policy if exists "partnerships_update_parties" on public.partnerships;
create policy "partnerships_update_parties" on public.partnerships
for update to authenticated
using (proposer_id = auth.uid() or partner_id = auth.uid())
with check (proposer_id = auth.uid() or partner_id = auth.uid());

drop policy if exists "share_offers_select_members" on public.share_offers;
create policy "share_offers_select_members" on public.share_offers
for select to authenticated using (public.is_game_member(game_id));

drop policy if exists "share_offers_insert_participant" on public.share_offers;
create policy "share_offers_insert_participant" on public.share_offers
for insert to authenticated
with check (
  public.is_game_member(game_id)
  and (owner_id = auth.uid() or buyer_id = auth.uid())
);

drop policy if exists "share_offers_update_participant" on public.share_offers;
create policy "share_offers_update_participant" on public.share_offers
for update to authenticated
using (owner_id = auth.uid() or buyer_id = auth.uid())
with check (owner_id = auth.uid() or buyer_id = auth.uid());

drop policy if exists "snapshots_select_members" on public.performance_snapshots;
create policy "snapshots_select_members" on public.performance_snapshots
for select to authenticated using (public.is_game_member(game_id));

drop policy if exists "snapshots_insert_self" on public.performance_snapshots;
create policy "snapshots_insert_self" on public.performance_snapshots
for insert to authenticated
with check (
  public.is_game_member(game_id)
  and exists (
    select 1 from public.game_members gm
    where gm.id = member_id and gm.game_id = performance_snapshots.game_id and gm.user_id = auth.uid()
  )
);
