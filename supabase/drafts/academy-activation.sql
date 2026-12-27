-- Only for isolated CAPITAL FORGE Beta. No external API calls, schedule, or payments.
begin;
create schema cf_academy_private;
revoke all on schema cf_academy_private from public,anon,authenticated,service_role;
grant usage on schema cf_academy_private to authenticated,service_role;
create table cf_academy_private.settings (
 singleton boolean primary key default true check(singleton),
 enabled boolean not null default false,
 budget_microusd bigint not null default 0 check(budget_microusd between 0 and 1000000000),
 check(not enabled or budget_microusd>0)
);
alter table cf_academy_private.settings enable row level security;
revoke all on cf_academy_private.settings from public,anon,authenticated,service_role;
insert into cf_academy_private.settings(singleton) values(true);
create table cf_academy_private.spend (
 request_id uuid primary key,
 kind text not null check(kind in ('question','research')),
 user_id uuid,
 reserved_microusd bigint not null check(reserved_microusd>0),
 settled_microusd bigint check(settled_microusd>=0),
 created_at timestamptz not null default now(),
 check((kind='question')=(user_id is not null))
);
alter table cf_academy_private.spend enable row level security;
revoke all on cf_academy_private.spend from public,anon,authenticated,service_role;

create function cf_academy_private.quota_window() returns table(period_start date, period_end date, accrued integer)
language sql stable security definer set search_path='' as $$
 select start_day+30*((today-start_day)/30),least(start_day+30*((today-start_day)/30+1),end_day),
 4*least(30,((today-start_day)%30)+1)
 from (select (l.opens_at at time zone 'Europe/Rome')::date start_day,
 ((l.closes_at-interval '1 microsecond') at time zone 'Europe/Rome')::date+1 end_day,
 (now() at time zone 'Europe/Rome')::date today
 from cf_beta_private.launch l where now()>=l.opens_at and now()<l.closes_at) d
$$;
revoke all on function cf_academy_private.quota_window() from public,anon,authenticated,service_role;
alter table public.pi_opportunities add column cohort_replacement boolean not null default false;
alter table public.pi_opportunity_deliveries add column market_blocked_at timestamptz,
 add column market_blocked_reason text check(length(market_blocked_reason)<=1000),
 add column replacement_id uuid references public.pi_opportunities(id),
 add constraint cf_replacement_requires_loss check(replacement_id is null or market_blocked_at is not null);
-- Server-only eligibility, including invitations and an active game.
create function cf_academy_private.eligible(p_country text,p_category text,p_capital numeric) returns table(user_id uuid)
language sql stable security definer set search_path='' as $$
 select p.user_id from public.pi_opportunity_profiles p
 where p.country=p_country and p_category=any(p.interests) and p.budget_eur>=p_capital
 and cf_beta_private.invited(p.user_id)
 and exists(select 1 from public.pi_game_members m join public.pi_games g on g.id=m.game_id where m.user_id=p.user_id and g.status in('active','waiting'))
$$;
revoke all on function cf_academy_private.eligible(text,text,numeric) from public,anon,authenticated,service_role;
create function cf_academy_private.publication_gate() returns trigger
language plpgsql security definer set search_path='' as $$
declare w record; n integer;
begin
 perform pg_catalog.pg_advisory_xact_lock(61928402);
 select * into w from cf_academy_private.quota_window();
 if not found then raise exception 'Beta chiusa' using errcode='42501';end if;
 if new.market_status<>'available' or new.recheck_at<=now() or (new.verified_deadline is not null and new.verified_deadline<=now())
 or new.checked_at<now()-interval '24 hours' or new.checked_at>now()+interval '1 minute'
 then raise exception 'Opportunità non verificata o scaduta';end if;
 if not exists(select 1 from cf_academy_private.eligible(new.country,new.category,new.min_capital_eur)) then raise exception 'Nessun concorrente idoneo';end if;
 new.created_at:=now();
 select count(*) into n from public.pi_opportunities o where not o.cohort_replacement and (o.created_at at time zone 'Europe/Rome')::date>=w.period_start;
 new.cohort_replacement:=n>=w.accrued;
 if new.cohort_replacement and not exists(
 select 1 from public.pi_opportunity_deliveries d join cf_academy_private.eligible(new.country,new.category,new.min_capital_eur) e on e.user_id=d.user_id
 where d.market_blocked_at is not null and d.replacement_id is null) then raise exception 'Quota cumulativa raggiunta';end if;
 return new;
end $$;
revoke all on function cf_academy_private.publication_gate() from public,anon,authenticated,service_role;
create trigger cf_academy_publication_gate before insert on public.pi_opportunities for each row execute function cf_academy_private.publication_gate();

-- A newly delivered, suitable card can compensate one confirmed loss for each recipient.
-- Runs after the existing cf_distribute_catalog trigger (alphabetical order).
create function cf_academy_private.match_recovery() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 update public.pi_opportunity_deliveries prior
 set replacement_id=new.id
 where (prior.opportunity_id,prior.user_id) in (
  select distinct on (d.user_id) d.opportunity_id,d.user_id
  from public.pi_opportunity_deliveries d
  join public.pi_opportunity_deliveries recent on recent.user_id=d.user_id and recent.opportunity_id=new.id
  where d.market_blocked_at is not null and d.replacement_id is null
  order by d.user_id,d.market_blocked_at,d.opportunity_id
 );
 return new;
end $$;
revoke all on function cf_academy_private.match_recovery() from public,anon,authenticated,service_role;
create trigger zz_cf_academy_recovery after insert on public.pi_opportunities for each row execute function cf_academy_private.match_recovery();
-- Operator must review cause, not infer personal inactivity from the clock alone.
create function cf_academy_private.confirm_loss(p_opportunity uuid,p_user uuid,p_reason text) returns boolean
language plpgsql security definer set search_path='' as $$
begin
 perform pg_catalog.pg_advisory_xact_lock(61928402);
 if length(btrim(coalesce(p_reason,''))) not between 10 and 1000 then raise exception 'Motivazione verificata richiesta';end if;
 update public.pi_opportunity_deliveries d
 set market_blocked_at=now(),market_blocked_reason=btrim(p_reason)
 from public.pi_opportunities o
 where d.opportunity_id=p_opportunity and d.user_id=p_user and o.id=d.opportunity_id
 and o.market_status='expired' and d.decision not in('rejected','realized')
 and d.market_blocked_at is null;
 return found;
end $$;
revoke all on function cf_academy_private.confirm_loss(uuid,uuid,text) from public,anon,authenticated,service_role;
grant execute on function cf_academy_private.confirm_loss(uuid,uuid,text) to service_role;
create function public.pi_cf_confirm_market_loss(p_opportunity uuid,p_user uuid,p_reason text) returns boolean
language sql security invoker set search_path='' as $$select cf_academy_private.confirm_loss(p_opportunity,p_user,p_reason)$$;
revoke all on function public.pi_cf_confirm_market_loss(uuid,uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.pi_cf_confirm_market_loss(uuid,uuid,text) to service_role;

-- Only the player's own counts plus collective publication totals.
create function cf_academy_private.my_progress() returns jsonb
language sql stable security definer set search_path='' as $$
 select jsonb_build_object('target_today',w.accrued,'published',(select count(*) from public.pi_opportunities o where not o.cohort_replacement and (o.created_at at time zone 'Europe/Rome')::date>=w.period_start),
 'daily_target',4,'month_target',4*(w.period_end-w.period_start),
 'personal_received',(select count(*) from public.pi_opportunity_deliveries d where d.user_id=auth.uid() and d.market_blocked_at is null and (d.delivered_at at time zone 'Europe/Rome')::date>=w.period_start),
 'personal_recovery',(select count(*) from public.pi_opportunity_deliveries d where d.user_id=auth.uid() and d.market_blocked_at is not null and d.replacement_id is null),
 'period_start',w.period_start,'period_end',w.period_end)
 from cf_academy_private.quota_window() w where cf_beta_private.invited(auth.uid())
$$;
revoke all on function cf_academy_private.my_progress() from public,anon,authenticated,service_role;
grant execute on function cf_academy_private.my_progress() to authenticated;
create function public.pi_cf_opportunity_progress() returns jsonb language sql stable security invoker set search_path='' as $$select cf_academy_private.my_progress()$$;
revoke all on function public.pi_cf_opportunity_progress() from public,anon,authenticated,service_role;
grant execute on function public.pi_cf_opportunity_progress() to authenticated;

-- Research planning returns only coarse criteria (never personal names or IDs).
create function cf_academy_private.plan() returns jsonb
language sql stable security definer set search_path='' as $$
 with w as (select * from cf_academy_private.quota_window()),
 profiles as (
  select p.country,c.category,
  case when p.budget_eur>=2500 then 2500 when p.budget_eur>=1000 then 1000 when p.budget_eur>=500 then 500 when p.budget_eur>=250 then 250 when p.budget_eur>=100 then 100 when p.budget_eur>=50 then 50 when p.budget_eur>=25 then 25 else 0 end capital_eur,
  (select count(*) from public.pi_opportunity_deliveries d,w where d.user_id=p.user_id and d.market_blocked_at is null and (d.delivered_at at time zone 'Europe/Rome')::date>=w.period_start) received,
  (select count(*) from public.pi_opportunity_deliveries d where d.user_id=p.user_id and d.market_blocked_at is not null and d.replacement_id is null) recoveries
  from public.pi_opportunity_profiles p cross join lateral unnest(p.interests) c(category)
  where cf_beta_private.invited(p.user_id)
  and exists(select 1 from public.pi_game_members m join public.pi_games g on g.id=m.game_id where m.user_id=p.user_id and g.status in('active','waiting'))
 ), targets as (
 select country,category,capital_eur,min(received) fewest_received,sum(recoveries) recoveries,count(*) matching
 from profiles group by 1,2,3 order by min(received),sum(recoveries) desc,count(*) desc,country,category,capital_eur limit 40
 )
 select jsonb_build_object('open_slots',greatest(0,w.accrued-(select count(*) from public.pi_opportunities o where not o.cohort_replacement and (o.created_at at time zone 'Europe/Rome')::date>=w.period_start)),
 'targets',coalesce((select jsonb_agg(to_jsonb(t) order by t.fewest_received,t.recoveries desc,t.matching desc,t.country,t.category,t.capital_eur) from targets t),'[]'::jsonb)) from w
$$;
revoke all on function cf_academy_private.plan() from public,anon,authenticated,service_role;
grant execute on function cf_academy_private.plan() to service_role;
create function public.pi_cf_research_plan() returns jsonb language sql stable security invoker set search_path='' as $$select cf_academy_private.plan()$$;
revoke all on function public.pi_cf_research_plan() from public,anon,authenticated,service_role;
grant execute on function public.pi_cf_research_plan() to service_role;

-- Server-side budget gate: conservative reservation before any provider request,
-- atomic across research and questions. A timeout retains the reservation.
create function cf_academy_private.reserve(p_id uuid,p_kind text,p_user uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare cfg record; booked bigint; cost bigint; q record; remaining_slots integer;
begin
 if p_id is null or p_kind is null or p_kind not in('question','research') or ((p_kind='question')<>(p_user is not null)) then raise exception 'Invalid request';end if;
 select * into cfg from cf_academy_private.settings where singleton for update;
 if not cfg.enabled or not exists(select 1 from cf_academy_private.quota_window()) then return jsonb_build_object('accepted',false,'reason','disabled');end if;
 cost:=case when p_kind='question' then 15000 else 150000 end;
 select coalesce(sum(coalesce(settled_microusd,reserved_microusd)),0) into booked from cf_academy_private.spend;
 if booked+cost>cfg.budget_microusd then return jsonb_build_object('accepted',false,'reason','budget');end if;
 if exists(select 1 from cf_academy_private.spend where request_id=p_id) then return jsonb_build_object('accepted',false,'reason','duplicate');end if;
 if p_kind='question' then
  select * into q from cf_quota_private.reserve(p_user,p_id);
  if not q.accepted then return jsonb_build_object('accepted',false,'reason',q.reason,'remaining',q.remaining);end if;
  remaining_slots:=q.remaining;
 end if;
 insert into cf_academy_private.spend(request_id,kind,user_id,reserved_microusd) values(p_id,p_kind,p_user,cost);
 return jsonb_build_object('accepted',true,'remaining',remaining_slots);
end $$;
revoke all on function cf_academy_private.reserve(uuid,text,uuid) from public,anon,authenticated,service_role;
grant execute on function cf_academy_private.reserve(uuid,text,uuid) to service_role;
create function public.pi_cf_reserve_ai(p_id uuid,p_kind text,p_user uuid default null) returns jsonb
language sql security invoker set search_path='' as $$select cf_academy_private.reserve(p_id,p_kind,p_user)$$;
revoke all on function public.pi_cf_reserve_ai(uuid,text,uuid) from public,anon,authenticated,service_role;
grant execute on function public.pi_cf_reserve_ai(uuid,text,uuid) to service_role;
create function cf_academy_private.settle(p_id uuid,p_input bigint,p_output bigint,p_search integer) returns boolean
language plpgsql security definer set search_path='' as $$
declare cost bigint;
begin
 if p_input is null or p_output is null or p_search is null or p_input<0 or p_output<0 or p_input>2000000 or p_output>100000 or p_search not between 0 and 4 then return false;end if;
 perform 1 from cf_academy_private.settings where singleton for update;
 cost:=ceil(p_input*.75+p_output*4.5+p_search*10000);
 update cf_academy_private.spend set settled_microusd=cost where request_id=p_id and settled_microusd is null
 and (kind='research' or p_search=0);
 return found;
end $$;
revoke all on function cf_academy_private.settle(uuid,bigint,bigint,integer) from public,anon,authenticated,service_role;
grant execute on function cf_academy_private.settle(uuid,bigint,bigint,integer) to service_role;
create function public.pi_cf_settle_ai(p_id uuid,p_input bigint,p_output bigint,p_search integer) returns boolean
language sql security invoker set search_path='' as $$select cf_academy_private.settle(p_id,p_input,p_output,p_search)$$;
revoke all on function public.pi_cf_settle_ai(uuid,bigint,bigint,integer) from public,anon,authenticated,service_role;
grant execute on function public.pi_cf_settle_ai(uuid,bigint,bigint,integer) to service_role;
create function cf_academy_private.my_ai_status() returns boolean language sql stable security definer set search_path='' as $$
 select cf_beta_private.invited(auth.uid()) and s.enabled and s.budget_microusd>(select coalesce(sum(coalesce(settled_microusd,reserved_microusd)),0) from cf_academy_private.spend) from cf_academy_private.settings s where singleton
$$;
revoke all on function cf_academy_private.my_ai_status() from public,anon,authenticated,service_role;
grant execute on function cf_academy_private.my_ai_status() to authenticated;
create function public.pi_cf_ai_status() returns boolean language sql stable security invoker set search_path='' as $$select cf_academy_private.my_ai_status()$$;
revoke all on function public.pi_cf_ai_status() from public,anon,authenticated,service_role;
grant execute on function public.pi_cf_ai_status() to authenticated;
create or replace function public.pi_opportunity_feed() returns jsonb
language sql stable security invoker set search_path='' as $$
select coalesce(jsonb_agg(jsonb_build_object(
  'opportunity',to_jsonb(o)-'research_id'-'source_key',
  'decision',d.decision,'standby_until',d.standby_until,
  'delivered_at',d.delivered_at,'market_blocked_at',d.market_blocked_at,'market_blocked_reason',d.market_blocked_reason,'replacement_id',d.replacement_id,
  'eligible',exists(select 1 from public.pi_opportunity_profiles p where p.user_id=(select auth.uid()) and p.country=o.country and p.budget_eur>=o.min_capital_eur and o.category=any(p.interests)),
  'market_state',cf_opportunity_private.market_state(o.market_status,o.recheck_at,o.verified_deadline)
) order by d.delivered_at desc),'[]'::jsonb)
from public.pi_opportunity_deliveries d join public.pi_opportunities o on o.id=d.opportunity_id
where d.user_id=(select auth.uid()) and cf_beta_private.my_invitation()
$$;
revoke all on function public.pi_opportunity_feed() from public,anon;
grant execute on function public.pi_opportunity_feed() to authenticated;
commit;
