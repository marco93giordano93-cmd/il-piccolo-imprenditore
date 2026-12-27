-- CAPITAL FORGE isolated beta only. Deploy into a NEW project, never the existing game.
begin;
create schema cf_beta_private;
revoke all on schema cf_beta_private from public,anon,authenticated;
grant usage on schema cf_beta_private to authenticated;
-- Launch dates are controlled by the owner; an unscheduled beta is closed.
create table cf_beta_private.launch (
 singleton boolean primary key default true check(singleton),
 opens_at timestamptz,
 closes_at timestamptz,
 check ((opens_at is null and closes_at is null) or
        (opens_at is not null and closes_at is not null and closes_at>opens_at))
);
alter table cf_beta_private.launch enable row level security;
revoke all on cf_beta_private.launch from public,anon,authenticated;
insert into cf_beta_private.launch(singleton) values(true);
-- Ten invitation slots, administered only by the project owner. No self-enrollment.
create table cf_beta_private.invites (
 slot smallint primary key check(slot between 1 and 10),
 email text not null unique check(email=lower(btrim(email)) and length(email) between 3 and 254),
 user_id uuid unique references auth.users(id),
 enabled boolean not null default true
);
alter table cf_beta_private.invites enable row level security;
revoke all on cf_beta_private.invites from public,anon,authenticated;
create function cf_beta_private.invited(p_user uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select exists(select 1 from cf_beta_private.invites i join auth.users u
 on u.id=p_user and lower(btrim(u.email))=i.email
 where i.enabled and u.email_confirmed_at is not null and (i.user_id is null or i.user_id=p_user)
 and exists(select 1 from cf_beta_private.launch l where now()>=l.opens_at and now()<l.closes_at))
$$;
revoke all on function cf_beta_private.invited(uuid) from public,anon,authenticated;
-- A self-check only; callers cannot inspect the invitation list or other emails.
create function cf_beta_private.my_invitation() returns boolean language sql stable security definer set search_path='' as $$
 select cf_beta_private.invited(auth.uid())
$$;
revoke all on function cf_beta_private.my_invitation() from public,anon,authenticated;
grant execute on function cf_beta_private.my_invitation() to authenticated;

create table public.pi_games (
 id uuid primary key default gen_random_uuid(), code text unique not null,
 name text not null, owner_id uuid not null references auth.users(id),
 status text not null default 'active' check(status in ('waiting','active','finished')),
 current_day integer not null default 1 check(current_day between 1 and 180),
 starting_capital numeric(14,2) not null default 500 check(starting_capital=500),
 created_at timestamptz not null default now()
);
create table public.pi_game_members (
 id uuid primary key default gen_random_uuid(), game_id uuid not null references public.pi_games(id),
 user_id uuid not null references auth.users(id), role text not null check(role in ('owner','player')),
 joined_at timestamptz not null default now(), unique(game_id,user_id)
);
create index pi_members_user on public.pi_game_members(user_id,game_id);
create table public.pi_profiles (
 user_id uuid primary key references auth.users(id), display_name text not null check(length(btrim(display_name)) between 1 and 30), created_at timestamptz not null default now()
);
create table public.pi_activities (
 id uuid primary key default gen_random_uuid(), game_id uuid not null references public.pi_games(id),
 owner_user_id uuid not null references auth.users(id), name text not null check(length(btrim(name)) between 1 and 100),
 description text not null default '' check(length(description)<=2000),
 daily_gross_income numeric(14,2) not null check(daily_gross_income between 0 and 100000000),
 daily_cost numeric(14,2) not null check(daily_cost between 0 and 100000000),
 estimated_value numeric(14,2) not null default 0 check(estimated_value between 0 and 100000000),
 start_day integer not null check(start_day between 1 and 180), is_active boolean not null default true,
 created_at timestamptz not null default now(), unique(game_id,id)
);
create table public.pi_activity_shares (
 activity_id uuid not null references public.pi_activities(id),
 user_id uuid not null references auth.users(id), percentage numeric(5,2) not null check(percentage>0 and percentage<=100),
 primary key(activity_id,user_id)
);
create table public.pi_transactions (
 id uuid primary key, game_id uuid not null references public.pi_games(id), user_id uuid not null references auth.users(id),
 activity_id uuid references public.pi_activities(id), game_day integer not null check(game_day between 1 and 180),
 movement_type text not null check(movement_type in ('income','expense')), amount numeric(14,2) not null check(amount>0 and amount<=100000000),
 description text not null check(length(btrim(description)) between 1 and 500), is_recurring boolean not null default false,
 created_at timestamptz not null default now()
);
create index pi_transaction_user_day on public.pi_transactions(game_id,user_id,game_day,id);
create table public.pi_share_offers (
 id uuid primary key default gen_random_uuid(), game_id uuid not null references public.pi_games(id),
 activity_id uuid not null, seller_user_id uuid not null references auth.users(id), buyer_user_id uuid references auth.users(id),
 percentage numeric(5,2) not null check(percentage>0 and percentage<=100), asking_price numeric(14,2) check(asking_price>=0 and asking_price<=100000000),
 offer_type text not null check(offer_type in ('owner_selling','player_offering')),
 status text not null default 'open' check(status in ('open','agreed','confirmed','cancelled')),
 seller_confirmed boolean not null default false, buyer_confirmed boolean not null default false,
 created_at timestamptz not null default now(), foreign key(game_id,activity_id) references public.pi_activities(game_id,id),
 check(buyer_user_id is null or seller_user_id<>buyer_user_id)
);
create table public.pi_partnerships (
 id uuid primary key default gen_random_uuid(), game_id uuid not null references public.pi_games(id),
 activity_id uuid, proposer_user_id uuid not null references auth.users(id), partner_user_id uuid not null references auth.users(id),
 description text not null check(length(btrim(description)) between 1 and 2000),
 status text not null default 'proposed' check(status in ('proposed','active','declined')),
 created_at timestamptz not null default now(), foreign key(game_id,activity_id) references public.pi_activities(game_id,id),
 check(proposer_user_id<>partner_user_id)
);
alter table public.pi_games enable row level security;
alter table public.pi_game_members enable row level security;
alter table public.pi_profiles enable row level security;
alter table public.pi_activities enable row level security;
alter table public.pi_activity_shares enable row level security;
alter table public.pi_transactions enable row level security;
alter table public.pi_share_offers enable row level security;
alter table public.pi_partnerships enable row level security;
revoke all on public.pi_games,public.pi_game_members,public.pi_profiles,public.pi_activities,public.pi_activity_shares,public.pi_transactions,public.pi_share_offers,public.pi_partnerships from public,anon,authenticated;
grant select on public.pi_games,public.pi_game_members,public.pi_profiles,public.pi_activities,public.pi_activity_shares,public.pi_transactions,public.pi_share_offers,public.pi_partnerships to authenticated;
grant insert,update on public.pi_profiles to authenticated;
grant insert on public.pi_activities to authenticated;
create function cf_beta_private.member(p_game uuid) returns boolean language sql stable security definer set search_path='' as $$
 select cf_beta_private.invited(auth.uid()) and exists(select 1 from public.pi_game_members where game_id=p_game and user_id=auth.uid())
$$;
revoke all on function cf_beta_private.member(uuid) from public,anon,authenticated;
grant execute on function cf_beta_private.member(uuid) to authenticated;
create function public.pi_is_game_member(p_game uuid) returns boolean language sql stable security invoker set search_path='' as $$
 select cf_beta_private.member(p_game)
$$;
revoke all on function public.pi_is_game_member(uuid) from public,anon,authenticated;
grant execute on function public.pi_is_game_member(uuid) to authenticated;
create function cf_beta_private.shared_profile(p_user uuid) returns boolean language sql stable security definer set search_path='' as $$
 select cf_beta_private.invited(auth.uid()) and (p_user=auth.uid() or exists(select 1 from public.pi_game_members x join public.pi_game_members y on x.game_id=y.game_id where x.user_id=auth.uid() and y.user_id=p_user))
$$;
revoke all on function cf_beta_private.shared_profile(uuid) from public,anon,authenticated;
grant execute on function cf_beta_private.shared_profile(uuid) to authenticated;
create policy beta_games_read on public.pi_games for select to authenticated using(cf_beta_private.member(id));
create policy beta_members_read on public.pi_game_members for select to authenticated using(cf_beta_private.member(game_id));
create policy beta_profiles_read on public.pi_profiles for select to authenticated using(cf_beta_private.shared_profile(user_id));
create policy beta_profiles_insert on public.pi_profiles for insert to authenticated with check(user_id=auth.uid() and cf_beta_private.my_invitation());
create policy beta_profiles_update on public.pi_profiles for update to authenticated using(user_id=auth.uid() and cf_beta_private.my_invitation()) with check(user_id=auth.uid() and cf_beta_private.my_invitation());
create policy beta_activities_read on public.pi_activities for select to authenticated using(cf_beta_private.member(game_id));
create policy beta_activities_insert on public.pi_activities for insert to authenticated with check(owner_user_id=auth.uid() and cf_beta_private.member(game_id) and exists(select 1 from public.pi_games g where g.id=game_id and g.status='active' and g.current_day=start_day));
create policy beta_shares_read on public.pi_activity_shares for select to authenticated using(exists(select 1 from public.pi_activities a where a.id=activity_id and cf_beta_private.member(a.game_id)));
create policy pi_transactions_read_members on public.pi_transactions for select to authenticated using(cf_beta_private.member(game_id));
create policy beta_offers_read on public.pi_share_offers for select to authenticated using(cf_beta_private.member(game_id));
create policy beta_partnerships_read on public.pi_partnerships for select to authenticated using(cf_beta_private.member(game_id) and (proposer_user_id=auth.uid() or partner_user_id=auth.uid()));
create function cf_beta_private.seed_owner() returns trigger language plpgsql security definer set search_path='' as $$
begin insert into public.pi_game_members(game_id,user_id,role) values(new.id,new.owner_id,'owner'); return new; end $$;
revoke all on function cf_beta_private.seed_owner() from public,anon,authenticated;
create trigger beta_seed_owner after insert on public.pi_games for each row execute function cf_beta_private.seed_owner();
create function cf_beta_private.seed_share() returns trigger language plpgsql security definer set search_path='' as $$
begin insert into public.pi_activity_shares(activity_id,user_id,percentage) values(new.id,new.owner_user_id,100); return new; end $$;
revoke all on function cf_beta_private.seed_share() from public,anon,authenticated;
create trigger beta_seed_share after insert on public.pi_activities for each row execute function cf_beta_private.seed_share();
commit;
-- CANDIDATE ONLY. Test with disposable database and multiple identities.
-- Applying this draft without matching frontend would break older clients.
begin;
alter table public.pi_transactions add column confirmation_state text not null default 'legacy'
 check (confirmation_state in ('legacy','pending','confirmed'));
alter table public.pi_transactions alter column confirmation_state set default 'pending';

-- No direct transaction mutation by clients. Historical rows are preserved.
revoke insert,update,delete on public.pi_transactions from public,anon,authenticated;
-- Trigger entry points not intended as API.
revoke execute on function public.pi_is_game_member(uuid) from public,anon;
grant execute on function public.pi_is_game_member(uuid) to authenticated;


-- Private transaction details: only the owner. Competitor totals via aggregate RPC.
drop policy pi_transactions_read_members on public.pi_transactions;
create policy pi_transactions_read_self on public.pi_transactions for select to authenticated
using (user_id=(select auth.uid()) and public.pi_is_game_member(game_id));

-- Audit records exclude descriptions and payment details. Clients cannot rewrite them.
create table public.pi_cf_ledger_audit (
 id bigint generated always as identity primary key,
 transaction_id uuid not null, player_id uuid not null, changed_by uuid,
 occurred_at timestamptz not null default now(), operation text not null,
 previous_state text, next_state text not null
);
alter table public.pi_cf_ledger_audit enable row level security;
revoke all on public.pi_cf_ledger_audit from public,anon,authenticated;
grant select on public.pi_cf_ledger_audit to authenticated;
create policy pi_cf_audit_self on public.pi_cf_ledger_audit for select to authenticated
using(player_id=(select auth.uid()));
create or replace function cf_beta_private.pi_cf_audit_trigger() returns trigger
 language plpgsql security definer set search_path='' as $$
begin
 insert into public.pi_cf_ledger_audit(transaction_id,player_id,changed_by,operation,previous_state,next_state)
 values(new.id,new.user_id,auth.uid(),tg_op,case when tg_op='UPDATE' then old.confirmation_state end,new.confirmation_state);
 return new;
end $$;
revoke all on function cf_beta_private.pi_cf_audit_trigger() from public,anon,authenticated;
create trigger pi_cf_audit after insert or update on public.pi_transactions
 for each row execute function cf_beta_private.pi_cf_audit_trigger();

-- Only explicit declarations by a signed-in game member; server sets user/day.
-- UUID request key guards against replays of the same request.
create function cf_beta_private.pi_cf_record(p_game_id uuid,p_request_id uuid,p_type text,p_amount numeric,
 p_description text,p_activity_id uuid,p_recurring boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); d integer; existing public.pi_transactions%rowtype;
begin
 if u is null or not public.pi_is_game_member(p_game_id) then raise exception 'Access denied' using errcode='42501';end if;
 if p_request_id is null or p_type is null or p_type not in ('income','expense')
 or p_amount is null or p_amount<=0 or p_amount>100000000 or round(p_amount,2)<>p_amount
 or p_description is null or length(btrim(p_description)) not between 1 and 500
 or p_recurring is null then raise exception 'Invalid movement' using errcode='22023';end if;
 select current_day into d from public.pi_games where id=p_game_id and status<>'finished' for update;
 if d is null or d not between 1 and 180 then raise exception 'Game unavailable';end if;
 if p_activity_id is not null and not exists(
 select 1 from public.pi_activities a where a.id=p_activity_id and a.game_id=p_game_id
 and (a.owner_user_id=u or exists(select 1 from public.pi_activity_shares s where s.activity_id=a.id and s.user_id=u and s.percentage>0))
 ) then raise exception 'Invalid activity' using errcode='42501';end if;
 insert into public.pi_transactions(id,game_id,user_id,activity_id,game_day,movement_type,amount,description,is_recurring,confirmation_state)
 values(p_request_id,p_game_id,u,p_activity_id,d,p_type,p_amount,btrim(p_description),p_recurring,'confirmed')
 on conflict(id) do nothing;
 select * into existing from public.pi_transactions where id=p_request_id;
 if existing.user_id is distinct from u or existing.game_id is distinct from p_game_id
 or existing.amount is distinct from p_amount or existing.movement_type is distinct from p_type
 or existing.activity_id is distinct from p_activity_id or existing.description is distinct from btrim(p_description)
 or existing.is_recurring is distinct from p_recurring or existing.confirmation_state<>'confirmed'
 then raise exception 'Conflicting request' using errcode='23505';end if;
 return p_request_id;
end $$;
revoke all on function cf_beta_private.pi_cf_record(uuid,uuid,text,numeric,text,uuid,boolean) from public,anon,authenticated;
grant execute on function cf_beta_private.pi_cf_record(uuid,uuid,text,numeric,text,uuid,boolean) to authenticated;

create function cf_beta_private.pi_cf_confirm(p_id uuid) returns uuid
 language plpgsql security definer set search_path='' as $$
declare r public.pi_transactions%rowtype;
begin
 if auth.uid() is null then raise exception 'Access denied' using errcode='42501';end if;
 select * into r from public.pi_transactions where id=p_id and user_id=auth.uid() for update;
 if not found or not public.pi_is_game_member(r.game_id) then raise exception 'Access denied' using errcode='42501';end if;
 if r.amount<=0 or r.movement_type not in('income','expense') then raise exception 'Invalid movement';end if;
 if r.confirmation_state<>'confirmed' then
 update public.pi_transactions set confirmation_state='confirmed' where id=p_id;
 end if;
 return p_id;
end $$;
revoke all on function cf_beta_private.pi_cf_confirm(uuid) from public,anon,authenticated;
grant execute on function cf_beta_private.pi_cf_confirm(uuid) to authenticated;

-- Marketplace transfers need a separate two-party confirmation flow. Freeze mutations
-- on the upgraded schema until that flow has passed staging; existing records preserved.
revoke insert,update,delete on public.pi_share_offers from public,anon,authenticated;
revoke insert,update,delete on public.pi_partnerships from public,anon,authenticated;

-- Automatic assignment, preserving an existing active membership. All entry
-- routes use one server-side lock so clients cannot exceed the 10-member invitation cap.
revoke insert on public.pi_games from public,anon,authenticated;
revoke insert,update,delete on public.pi_game_members from public,anon,authenticated;
create function cf_beta_private.pi_assign_game(p_preferred_game_id uuid default null) returns uuid
 language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); target uuid;
begin
 if u is null or not exists(select 1 from auth.users a where a.id=u and a.email_confirmed_at is not null)
 then raise exception 'Confirmed email required' using errcode='42501';end if;
 perform pg_catalog.pg_advisory_xact_lock(61928401);
 if not cf_beta_private.invited(u) then raise exception 'Beta solo su invito' using errcode='42501';end if;
 update cf_beta_private.invites i set user_id=u
 where i.enabled and i.email=(select lower(btrim(a.email)) from auth.users a where a.id=u)
 and (i.user_id is null or i.user_id=u);
 if not found then raise exception 'Invito non valido' using errcode='42501';end if;
 select g.id into target from public.pi_games g
 join public.pi_game_members m on m.game_id=g.id and m.user_id=u
 where g.status in('waiting','active') order by (g.id=p_preferred_game_id) desc nulls last,g.created_at,g.id limit 1;
 if found then return target;end if;
 select g.id into target from public.pi_games g where g.status in('waiting','active')
 and (select count(*) from public.pi_game_members m where m.game_id=g.id)<10
 order by g.created_at,g.id limit 1;
 if target is null then
 if exists(select 1 from public.pi_games) then raise exception 'Partita beta non disponibile o completa' using errcode='42501';end if;
 insert into public.pi_games(code,name,owner_id,status,current_day,starting_capital)
 values(replace(pg_catalog.gen_random_uuid()::text,'-',''),'Capital Forge',u,'active',1,500)
 returning id into target;
 end if;
 insert into public.pi_game_members(game_id,user_id,role) values(target,u,'player')
 on conflict(game_id,user_id) do nothing;
 return target;
end $$;
revoke all on function cf_beta_private.pi_assign_game(uuid) from public,anon,authenticated;
grant execute on function cf_beta_private.pi_assign_game(uuid) to authenticated;

-- No owner can manipulate starting capital or day with arbitrary direct UPDATE.
revoke update on public.pi_games from public,anon,authenticated;
create function cf_beta_private.pi_cf_advance_day(p_game_id uuid,p_expected_day integer) returns integer
 language plpgsql security definer set search_path='' as $$
declare next_day integer;
begin
 if auth.uid() is null or not cf_beta_private.member(p_game_id) then raise exception 'Access denied' using errcode='42501';end if;
 update public.pi_games set current_day=current_day+1
 where id=p_game_id and owner_id=auth.uid() and current_day=p_expected_day
 and current_day between 1 and 179 and status<>'finished'
 returning current_day into next_day;
 if next_day is null then raise exception 'Not authorized or outdated day' using errcode='42501';end if;
 return next_day;
end $$;
revoke all on function cf_beta_private.pi_cf_advance_day(uuid,integer) from public,anon,authenticated;
grant execute on function cf_beta_private.pi_cf_advance_day(uuid,integer) to authenticated;

create function cf_beta_private.pi_cf_score_inputs(p_game_id uuid)
 returns table(player_id uuid,game_month integer,actual_net numeric,recurring_net numeric)
 language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.pi_is_game_member(p_game_id) then raise exception 'Access denied' using errcode='42501';end if;
 return query select t.user_id,((t.game_day-1)/30+1),
 sum(case when t.movement_type='income' then t.amount else -t.amount end),
 sum(case when not t.is_recurring then 0 when t.movement_type='income' then t.amount else -t.amount end)
 from public.pi_transactions t join public.pi_games g on g.id=t.game_id
 where t.game_id=p_game_id and t.confirmation_state='confirmed' and t.game_day between 1 and g.current_day
 group by t.user_id,((t.game_day-1)/30+1);
end $$;
revoke all on function cf_beta_private.pi_cf_score_inputs(uuid) from public,anon,authenticated;
grant execute on function cf_beta_private.pi_cf_score_inputs(uuid) to authenticated;
create function public.pi_cf_record(p_game_id uuid,p_request_id uuid,p_type text,p_amount numeric,p_description text,p_activity_id uuid,p_recurring boolean) returns uuid language sql security invoker set search_path='' as $$ select cf_beta_private.pi_cf_record(p_game_id,p_request_id,p_type,p_amount,p_description,p_activity_id,p_recurring) $$;
revoke all on function public.pi_cf_record(uuid,uuid,text,numeric,text,uuid,boolean) from public,anon,authenticated;
grant execute on function public.pi_cf_record(uuid,uuid,text,numeric,text,uuid,boolean) to authenticated;
create function public.pi_cf_confirm(p_id uuid) returns uuid language sql security invoker set search_path='' as $$ select cf_beta_private.pi_cf_confirm(p_id) $$;
revoke all on function public.pi_cf_confirm(uuid) from public,anon,authenticated;
grant execute on function public.pi_cf_confirm(uuid) to authenticated;
create function public.pi_assign_game(p_preferred_game_id uuid default null) returns uuid language sql security invoker set search_path='' as $$ select cf_beta_private.pi_assign_game(p_preferred_game_id) $$;
revoke all on function public.pi_assign_game(uuid) from public,anon,authenticated;
grant execute on function public.pi_assign_game(uuid) to authenticated;
create function public.pi_cf_advance_day(p_game_id uuid,p_expected_day integer) returns integer language sql security invoker set search_path='' as $$ select cf_beta_private.pi_cf_advance_day(p_game_id,p_expected_day) $$;
revoke all on function public.pi_cf_advance_day(uuid,integer) from public,anon,authenticated;
grant execute on function public.pi_cf_advance_day(uuid,integer) to authenticated;
create function public.pi_cf_score_inputs(p_game_id uuid) returns table(player_id uuid,game_month integer,actual_net numeric,recurring_net numeric) language sql security invoker set search_path='' as $$ select * from cf_beta_private.pi_cf_score_inputs(p_game_id) $$;
revoke all on function public.pi_cf_score_inputs(uuid) from public,anon,authenticated;
grant execute on function public.pi_cf_score_inputs(uuid) to authenticated;
commit;
-- Capital Forge: draft additive SQL. Apply only to an isolated Supabase test
-- project first. This file is not an applied migration.
begin;
create schema if not exists cf_opportunity_private;
revoke all on schema cf_opportunity_private from public, anon, authenticated;
grant usage on schema cf_opportunity_private to authenticated;

create table public.pi_opportunity_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  country text not null check (country ~ '^[A-Z]{2}$'),
  budget_eur numeric(14,2) not null check (budget_eur >= 0),
  interests text[] not null check (cardinality(interests) between 1 and 7 and interests <@ array['asset','digital','business','property','partnership','resale','licensing']::text[]),
  updated_at timestamptz not null default now()
);
create table public.pi_opportunity_research (
  id uuid primary key default gen_random_uuid(),
  category text not null check (category in ('asset','digital','business','property','partnership','resale','licensing')),
  country text not null check (country ~ '^[A-Z]{2}$'),
  research_text text not null check (length(research_text) between 1 and 30000),
  sources jsonb not null check (jsonb_typeof(sources)='array' and jsonb_array_length(sources)>0),
  checked_at timestamptz not null default now()
);
create table public.pi_opportunities (
  id uuid primary key default gen_random_uuid(),
  research_id uuid not null references public.pi_opportunity_research(id),
  source_key text not null unique check (length(source_key) between 8 and 1000),
  title text not null check (length(title) between 1 and 200),
  description text not null check (length(description) between 1 and 6000),
  category text not null check (category in ('asset','digital','business','property','partnership','resale','licensing')),
  country text not null check (country ~ '^[A-Z]{2}$'),
  min_capital_eur numeric(14,2) not null check (min_capital_eur >= 0),
  costs text not null check (length(costs) between 1 and 6000),
  risks text not null check (length(risks) between 1 and 6000),
  risk_level text not null check (risk_level in ('basso','medio','alto')),
  source_url text not null check (source_url ~ '^https://'),
  sources jsonb not null check (jsonb_typeof(sources)='array' and jsonb_array_length(sources)>0),
  development_plan text not null check (length(development_plan) between 1 and 10000),
  scenario_down text not null check (length(scenario_down) between 1 and 6000),
  scenario_base text not null check (length(scenario_base) between 1 and 6000),
  scenario_up text not null check (length(scenario_up) between 1 and 6000),
  assumptions text not null check (length(assumptions) between 1 and 6000),
  lesson text not null check (length(lesson) between 1 and 12000),
  market_status text not null check (market_status in ('available','recheck','expired')),
  market_reason text not null check (length(market_reason) between 1 and 4000),
  market_evidence_url text not null check (market_evidence_url ~ '^https://'),
  checked_at timestamptz not null,
  recheck_at timestamptz not null check (recheck_at > checked_at),
  verified_deadline timestamptz,
  created_at timestamptz not null default now()
);
create table public.pi_opportunity_deliveries (
  opportunity_id uuid not null references public.pi_opportunities(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete cascade,
  delivered_at timestamptz not null default now(),
  decision text not null default 'proposed' check (decision in ('proposed','rejected','standby','accepted','realized')),
  standby_until timestamptz,
  decided_at timestamptz,
  primary key (opportunity_id,user_id),
  check ((decision='standby') = (standby_until is not null))
);
create index pi_opportunities_matching_idx on public.pi_opportunities(country,category,min_capital_eur) where market_status='available';
create index pi_opportunity_profiles_matching_idx on public.pi_opportunity_profiles(country,budget_eur);
create index pi_opportunity_delivery_user_idx on public.pi_opportunity_deliveries(user_id,delivered_at desc);

alter table public.pi_opportunity_profiles enable row level security;
alter table public.pi_opportunity_research enable row level security;
alter table public.pi_opportunities enable row level security;
alter table public.pi_opportunity_deliveries enable row level security;
revoke all on public.pi_opportunity_profiles,public.pi_opportunity_research,public.pi_opportunities,public.pi_opportunity_deliveries from public,anon,authenticated;
grant select,insert,update on public.pi_opportunity_profiles to authenticated;
grant select on public.pi_opportunities,public.pi_opportunity_deliveries to authenticated;
grant select,insert,update on public.pi_opportunity_research,public.pi_opportunities to service_role;
grant select on public.pi_opportunity_profiles,public.pi_opportunity_deliveries to service_role;

create policy cf_profile_read on public.pi_opportunity_profiles for select to authenticated using (user_id=(select auth.uid()) and cf_beta_private.my_invitation());
create policy cf_profile_insert on public.pi_opportunity_profiles for insert to authenticated with check (
  user_id=(select auth.uid()) and cf_beta_private.my_invitation() and exists(select 1 from public.pi_game_members m where m.user_id=(select auth.uid()))
);
create policy cf_profile_update on public.pi_opportunity_profiles for update to authenticated
using (user_id=(select auth.uid()) and cf_beta_private.my_invitation()) with check (
  user_id=(select auth.uid()) and cf_beta_private.my_invitation() and exists(select 1 from public.pi_game_members m where m.user_id=(select auth.uid()))
);
create policy cf_delivery_read on public.pi_opportunity_deliveries for select to authenticated using (user_id=(select auth.uid()) and cf_beta_private.my_invitation());
create policy cf_catalog_read on public.pi_opportunities for select to authenticated using (
  cf_beta_private.my_invitation() and exists(select 1 from public.pi_opportunity_deliveries d where d.opportunity_id=pi_opportunities.id and d.user_id=(select auth.uid()))
);

-- A deadline is only set by the project operator after reviewing primary evidence.
-- Stale verification does NOT establish exhaustion.
create function cf_opportunity_private.market_state(p_status text,p_recheck timestamptz,p_deadline timestamptz)
returns text language sql stable set search_path='' as $$
  select case when p_status='expired' or (p_deadline is not null and p_deadline<=now()) then 'expired'
  when p_status='recheck' or p_recheck<=now() then 'recheck' else 'available' end
$$;
revoke all on function cf_opportunity_private.market_state(text,timestamptz,timestamptz) from public,anon;
grant execute on function cf_opportunity_private.market_state(text,timestamptz,timestamptz) to authenticated;

-- Private trigger: the market record is writable only by the service operator.
-- Deliver to every matching active participant, across independent games.
create function cf_opportunity_private.distribute_catalog() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if cf_opportunity_private.market_state(new.market_status,new.recheck_at,new.verified_deadline)='available' then
    insert into public.pi_opportunity_deliveries(opportunity_id,user_id)
    select new.id,p.user_id from public.pi_opportunity_profiles p
    where cf_beta_private.invited(p.user_id) and p.country=new.country and p.budget_eur>=new.min_capital_eur and new.category=any(p.interests)
      and exists(select 1 from public.pi_game_members m join public.pi_games g on g.id=m.game_id
                 where m.user_id=p.user_id and g.status in ('waiting','active'))
    on conflict do nothing;
  end if;
  return new;
end $$;
revoke all on function cf_opportunity_private.distribute_catalog() from public,anon,authenticated;
create trigger cf_distribute_catalog after insert or update on public.pi_opportunities
for each row execute function cf_opportunity_private.distribute_catalog();

-- Re-evaluate only the authenticated player's declared profile; no impersonation.
create function cf_opportunity_private.refresh_mine() returns void
language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid();
begin
  if uid is null or not cf_beta_private.invited(uid) then raise exception 'Accesso richiesto'; end if;
  if not exists(select 1 from public.pi_game_members m join public.pi_games g on g.id=m.game_id where m.user_id=uid and g.status in ('waiting','active')) then
    return;
  end if;
  insert into public.pi_opportunity_deliveries(opportunity_id,user_id)
  select o.id,uid from public.pi_opportunities o join public.pi_opportunity_profiles p on p.user_id=uid
  where p.country=o.country and p.budget_eur>=o.min_capital_eur and o.category=any(p.interests)
    and cf_opportunity_private.market_state(o.market_status,o.recheck_at,o.verified_deadline)='available'
  on conflict do nothing;
end $$;
revoke all on function cf_opportunity_private.refresh_mine() from public,anon;
grant execute on function cf_opportunity_private.refresh_mine() to authenticated;
create function public.pi_opportunity_refresh() returns void
language sql security invoker set search_path='' as $$ select cf_opportunity_private.refresh_mine() $$;
revoke all on function public.pi_opportunity_refresh() from public,anon;
grant execute on function public.pi_opportunity_refresh() to authenticated;

-- Row lock serializes decisions; no action can change the market record.
create function cf_opportunity_private.decide(p_opportunity_id uuid,p_decision text) returns void
language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); d public.pi_opportunity_deliveries%rowtype; o public.pi_opportunities%rowtype;
begin
  if uid is null or not cf_beta_private.invited(uid) then raise exception 'Accesso richiesto'; end if;
  if p_decision is null or p_decision not in ('rejected','standby','accepted','realized') then raise exception 'Scelta non valida'; end if;
  select * into d from public.pi_opportunity_deliveries where opportunity_id=p_opportunity_id and user_id=uid for update;
  if not found then raise exception 'Opportunità non assegnata'; end if;
  if d.decision in ('rejected','realized') then raise exception 'Scelta definitiva'; end if;
  select * into o from public.pi_opportunities where id=p_opportunity_id;
  if p_decision='realized' then
    if d.decision<>'accepted' then raise exception 'Occorre aver accettato prima'; end if;
  elsif p_decision<>'rejected' then
    if cf_opportunity_private.market_state(o.market_status,o.recheck_at,o.verified_deadline)<>'available' then
      raise exception 'Opportunità non disponibile: verifica lo stato';
    end if;
    if not exists(select 1 from public.pi_game_members m join public.pi_games g on g.id=m.game_id where m.user_id=uid and g.status in ('waiting','active')) then raise exception 'Partita non attiva'; end if;
    if not exists(select 1 from public.pi_opportunity_profiles p where p.user_id=uid and p.country=o.country and p.budget_eur>=o.min_capital_eur and o.category=any(p.interests)) then raise exception 'Condizioni del profilo da aggiornare'; end if;
    if p_decision='standby' and d.decision='standby' then raise exception 'Standby già impostato: scegli Accetta o Rifiuta'; end if;
    if d.decision='accepted' then raise exception 'Opportunità già accettata'; end if;
  end if;
  update public.pi_opportunity_deliveries set decision=p_decision,decided_at=now(),
    standby_until=case when p_decision='standby' then now()+interval '7 days' else null end
  where opportunity_id=p_opportunity_id and user_id=uid;
end $$;
revoke all on function cf_opportunity_private.decide(uuid,text) from public,anon;
grant execute on function cf_opportunity_private.decide(uuid,text) to authenticated;
create function public.pi_opportunity_decide(p_opportunity_id uuid,p_decision text) returns void
language sql security invoker set search_path='' as $$ select cf_opportunity_private.decide(p_opportunity_id,p_decision) $$;
revoke all on function public.pi_opportunity_decide(uuid,text) from public,anon;
grant execute on function public.pi_opportunity_decide(uuid,text) to authenticated;

-- Return the authoritative effective market state from the server clock.
create function public.pi_opportunity_feed() returns jsonb
language sql stable security invoker set search_path='' as $$
select coalesce(jsonb_agg(jsonb_build_object(
  'opportunity',to_jsonb(o)-'research_id'-'source_key',
  'decision',d.decision,'standby_until',d.standby_until,
  'delivered_at',d.delivered_at,
  'eligible',exists(select 1 from public.pi_opportunity_profiles p where p.user_id=(select auth.uid()) and p.country=o.country and p.budget_eur>=o.min_capital_eur and o.category=any(p.interests)),
  'market_state',cf_opportunity_private.market_state(o.market_status,o.recheck_at,o.verified_deadline)
) order by d.delivered_at desc),'[]'::jsonb)
from public.pi_opportunity_deliveries d join public.pi_opportunities o on o.id=d.opportunity_id
where d.user_id=(select auth.uid()) and cf_beta_private.my_invitation()
$$;
revoke all on function public.pi_opportunity_feed() from public,anon;
grant execute on function public.pi_opportunity_feed() to authenticated;
commit;
-- Candidate for isolated CAPITAL FORGE beta. Not applied to the live database.
begin;
create schema if not exists cf_quota_private;
revoke all on schema cf_quota_private from public,anon,authenticated;
grant usage on schema cf_quota_private to authenticated,service_role;

create table public.pi_cf_daily_questions (
 user_id uuid not null references auth.users(id) on delete cascade,
 usage_day date not null,
 used integer not null default 0 check(used between 0 and 10),
 primary key(user_id,usage_day)
);
create table public.pi_cf_question_requests (
 request_id uuid primary key,
 user_id uuid not null references auth.users(id) on delete cascade,
 usage_day date not null,
 created_at timestamptz not null default now()
);
alter table public.pi_cf_daily_questions enable row level security;
alter table public.pi_cf_question_requests enable row level security;
revoke all on public.pi_cf_daily_questions,public.pi_cf_question_requests from public,anon,authenticated,service_role;
grant select on public.pi_cf_daily_questions to authenticated;
create policy beta_question_count_self on public.pi_cf_daily_questions for select to authenticated using(user_id=(select auth.uid()) and cf_beta_private.my_invitation());

-- Explicit server timezone. Client clocks do not determine the new allowance.
create function public.pi_cf_question_quota()
returns table(daily_limit integer, remaining integer, resets_at timestamptz)
language sql stable security invoker set search_path='' as $$
 select 10,10-coalesce((select used from public.pi_cf_daily_questions
 where user_id=auth.uid() and usage_day=(now() at time zone 'Europe/Rome')::date),0),
 (((now() at time zone 'Europe/Rome')::date+1)::timestamp at time zone 'Europe/Rome')
 where cf_beta_private.my_invitation()
$$;
revoke all on function public.pi_cf_question_quota() from public,anon,authenticated;
grant execute on function public.pi_cf_question_quota() to authenticated;

-- Called solely by the server after it has validated the user's session.
-- Each accepted request consumes one slot; ambiguous network retries are not free.
-- The locked row prevents two devices from consuming the same last slot.
create function cf_quota_private.reserve(p_user uuid,p_request uuid)
returns table(accepted boolean,remaining integer,reason text)
language plpgsql security definer set search_path='' as $$
declare d date:=(clock_timestamp() at time zone 'Europe/Rome')::date; n integer;
begin
 if p_user is null or p_request is null or not cf_beta_private.invited(p_user) or not exists(
  select 1 from auth.users u where u.id=p_user and u.email_confirmed_at is not null
 ) or not exists(select 1 from public.pi_game_members m join public.pi_games g on g.id=m.game_id
  where m.user_id=p_user and g.status in ('active','waiting'))
 then raise exception 'Access denied' using errcode='42501';end if;
 insert into public.pi_cf_daily_questions(user_id,usage_day,used) values(p_user,d,0)
 on conflict(user_id,usage_day) do nothing;
 select used into n from public.pi_cf_daily_questions where user_id=p_user and usage_day=d for update;
 if n>=10 then return query select false,0,'daily_limit'::text;return;end if;
 insert into public.pi_cf_question_requests(request_id,user_id,usage_day) values(p_request,p_user,d)
 on conflict(request_id) do nothing;
 if not found then return query select false,10-n,'duplicate'::text;return;end if;
 update public.pi_cf_daily_questions set used=used+1 where user_id=p_user and usage_day=d;
 return query select true,9-n,'reserved'::text;
end $$;
revoke all on function cf_quota_private.reserve(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function cf_quota_private.reserve(uuid,uuid) to service_role;
create function public.pi_cf_reserve_question(p_user uuid,p_request uuid)
returns table(accepted boolean,remaining integer,reason text)
language sql security invoker set search_path='' as $$
 select * from cf_quota_private.reserve(p_user,p_request)
$$;
revoke all on function public.pi_cf_reserve_question(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.pi_cf_reserve_question(uuid,uuid) to service_role;
commit;
