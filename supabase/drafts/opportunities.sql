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

create policy cf_profile_read on public.pi_opportunity_profiles for select to authenticated using (user_id=(select auth.uid()));
create policy cf_profile_insert on public.pi_opportunity_profiles for insert to authenticated with check (
  user_id=(select auth.uid()) and exists(select 1 from public.pi_game_members m where m.user_id=(select auth.uid()))
);
create policy cf_profile_update on public.pi_opportunity_profiles for update to authenticated
using (user_id=(select auth.uid())) with check (
  user_id=(select auth.uid()) and exists(select 1 from public.pi_game_members m where m.user_id=(select auth.uid()))
);
create policy cf_delivery_read on public.pi_opportunity_deliveries for select to authenticated using (user_id=(select auth.uid()));
create policy cf_catalog_read on public.pi_opportunities for select to authenticated using (
  exists(select 1 from public.pi_opportunity_deliveries d where d.opportunity_id=pi_opportunities.id and d.user_id=(select auth.uid()))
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
    where p.country=new.country and p.budget_eur>=new.min_capital_eur and new.category=any(p.interests)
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
  if uid is null then raise exception 'Accesso richiesto'; end if;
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
  if uid is null then raise exception 'Accesso richiesto'; end if;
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
where d.user_id=(select auth.uid())
$$;
revoke all on function public.pi_opportunity_feed() from public,anon;
grant execute on function public.pi_opportunity_feed() to authenticated;
commit;
