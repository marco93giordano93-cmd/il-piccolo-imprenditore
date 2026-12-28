-- Wealthcraft: shared catalog economy, no paid calls.
create table cf_academy_private.research_claims (target text primary key, claimed_at timestamptz not null default now());
alter table cf_academy_private.research_claims enable row level security;
revoke all on cf_academy_private.research_claims from public,anon,authenticated;
create function public.pi_wc_research_claim(p_key text) returns boolean language plpgsql security definer set search_path='' as $$
begin
 if p_key is null or length(p_key)>2100 or length(p_key)<3 then return false; end if;
 insert into cf_academy_private.research_claims(target) values(p_key)
 on conflict(target) do update set claimed_at=now() where cf_academy_private.research_claims.claimed_at < now()-interval '30 minutes';
 return found;
end $$;
create function cf_academy_private.supply_open(p_id uuid,p_verification jsonb) returns boolean language sql stable security definer set search_path='' as $$
 select case when p_verification#>>'{supply_review,mode}'='repeatable' then true
 when p_verification#>>'{supply_review,mode}'='finite' and (p_verification#>>'{supply_review,units_available}') ~ '^[1-9][0-9]{0,8}$' then
 (select count(*) from public.pi_opportunity_deliveries where opportunity_id=p_id and decision in ('accepted','realized')) < (p_verification#>>'{supply_review,units_available}')::integer else false end
$$;
create function cf_academy_private.catalog_economics_gate() returns trigger language plpgsql security definer set search_path='' as $$
declare s jsonb; e jsonb; total numeric; gross numeric; k text; v numeric;
begin
 if new.market_status<>'available' then return new; end if;
 s:=new.verification->'supply_review'; e:=new.verification->'economics';
 if s is null or coalesce(s->>'mode','') not in ('finite','repeatable') or s->>'reviewed' is distinct from 'true'
 or coalesce(length(s->>'conditions'),0)<5 or not exists(select 1 from jsonb_array_elements(new.sources) x where x->>'url'=s->>'evidence_url')
 or (s->>'mode'='finite' and not coalesce((s->>'units_available') ~ '^[1-9][0-9]{0,8}$',false))
 then raise exception 'Disponibilità documentata obbligatoria';end if;
 if e is null then raise exception 'Dati economici obbligatori';end if;
 foreach k in array array['gross_cents','purchase_cents','other_cents','fees_cents','reserve_cents'] loop
  if jsonb_typeof(e->k) is distinct from 'number' or not coalesce((e->>k) ~ '^[0-9]{1,11}$',false) then raise exception 'Importo non valido: %',k;end if;
 end loop;
 total:=(e->>'purchase_cents')::numeric+(e->>'other_cents')::numeric+(e->>'fees_cents')::numeric+(e->>'reserve_cents')::numeric;
 gross:=(e->>'gross_cents')::numeric; 
 if gross<=total or new.min_capital_eur*100<total then raise exception 'Margine o capitale insufficiente';end if;
 if not exists(select 1 from jsonb_array_elements(new.sources) x where x->>'url'=e->>'evidence_url') then raise exception 'Fonte dati economici obbligatoria';end if;
 new.verification:=jsonb_set(new.verification,'{economics}',e||jsonb_build_object('total_cents',total,'margin_cents',gross-total,'margin_percent',round((gross-total)*100/gross,2)));
 return new;
end $$;
create trigger aa_wc_catalog_economics before insert or update on public.pi_opportunities for each row execute function cf_academy_private.catalog_economics_gate();
CREATE OR REPLACE FUNCTION cf_opportunity_private.decide(p_opportunity_id uuid, p_decision text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); d public.pi_opportunity_deliveries%rowtype; o public.pi_opportunities%rowtype;
begin
  if uid is null or not cf_beta_private.invited(uid) then raise exception 'Accesso richiesto'; end if;
  if p_decision is null or p_decision not in ('rejected','standby','accepted','realized') then raise exception 'Scelta non valida'; end if;
  -- Serialize acceptance across all sessions on the single catalog row.
  select * into o from public.pi_opportunities where id=p_opportunity_id for update;
  if not found then raise exception 'Opportunità non trovata'; end if;
  select * into d from public.pi_opportunity_deliveries where opportunity_id=p_opportunity_id and user_id=uid for update;
  if not found then raise exception 'Opportunità non assegnata'; end if;
  if d.decision in ('rejected','realized') then raise exception 'Scelta definitiva'; end if;
  if not coalesce((cf_academy_private.my_funds()->>'real')::boolean,false) and p_decision<>'rejected' then raise exception 'Scelta reale non consentita nel virtuale';end if;
  if p_decision='realized' then
    if d.decision<>'accepted' then raise exception 'Occorre aver accettato prima'; end if;
  elsif p_decision<>'rejected' then
    if cf_opportunity_private.market_state(o.market_status,o.recheck_at,o.verified_deadline)<>'available' then
      raise exception 'Opportunità non disponibile: verifica lo stato';
    end if;
    if not exists(select 1 from public.pi_game_members m join public.pi_games g on g.id=m.game_id where m.user_id=uid and g.status in ('waiting','active')) then raise exception 'Partita non attiva'; end if;
    if o.category='resale' and not cf_academy_private.spocket_allowed(uid,o.verification) then raise exception 'Spocket: primo accesso non ancora sbloccato (2.500 EUR di liquidita reale)'; end if;
    if not cf_academy_private.my_eligible(o.country,o.category,o.min_capital_eur) then raise exception 'Condizioni del profilo da aggiornare'; end if;
    if p_decision in ('accepted','standby') and not cf_academy_private.supply_open(o.id,o.verification) then raise exception 'Disponibilità già assegnata: attendere una nuova verifica';end if;
    if p_decision='standby' and d.decision='standby' then raise exception 'Standby già impostato: scegli Accetta o Rifiuta'; end if;
    if d.decision='accepted' then raise exception 'Opportunità già accettata'; end if;
  end if;
  update public.pi_opportunity_deliveries set decision=p_decision,decided_at=now(),
    standby_until=case when p_decision='standby' then now()+interval '7 days' else null end
  where opportunity_id=p_opportunity_id and user_id=uid;
end $function$
;
CREATE OR REPLACE FUNCTION cf_opportunity_private.refresh_mine()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid();
begin
  if uid is null or not cf_beta_private.invited(uid) then raise exception 'Accesso richiesto'; end if;
  if not exists(select 1 from public.pi_game_members m join public.pi_games g on g.id=m.game_id where m.user_id=uid and g.status in ('waiting','active')) then
    return;
  end if;
  insert into public.pi_opportunity_deliveries(opportunity_id,user_id)
  select o.id,uid from public.pi_opportunities o join public.pi_opportunity_profiles p on p.user_id=uid
  where cf_academy_private.my_eligible(o.country,o.category,o.min_capital_eur)
    and (o.category<>'resale' or cf_academy_private.spocket_allowed(uid,o.verification))
    and cf_opportunity_private.market_state(o.market_status,o.recheck_at,o.verified_deadline)='available' and cf_academy_private.supply_open(o.id,o.verification)
  on conflict do nothing;
end $function$
;
CREATE OR REPLACE FUNCTION cf_opportunity_private.distribute_catalog()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if cf_opportunity_private.market_state(new.market_status,new.recheck_at,new.verified_deadline)='available' and cf_academy_private.supply_open(new.id,new.verification) then
    insert into public.pi_opportunity_deliveries(opportunity_id,user_id)
    select new.id,p.user_id from public.pi_opportunity_profiles p
    where (new.category<>'resale' or cf_academy_private.spocket_allowed(p.user_id,new.verification))
      and exists(select 1 from cf_academy_private.eligible(new.country,new.category,new.min_capital_eur) e where e.user_id=p.user_id)
      and exists(select 1 from public.pi_game_members m join public.pi_games g on g.id=m.game_id
                 where m.user_id=p.user_id and g.status in ('waiting','active'))
    on conflict do nothing;
  end if;
  return new;
end $function$
;
CREATE OR REPLACE FUNCTION cf_academy_private.plan()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 with w as (select * from cf_academy_private.quota_window()),
 profiles as (
  select p.country,c.category,
  case when least(p.budget_eur,f.spendable)>=2500 then 2500 when least(p.budget_eur,f.spendable)>=1000 then 1000 when least(p.budget_eur,f.spendable)>=500 then 500 when least(p.budget_eur,f.spendable)>=250 then 250 when least(p.budget_eur,f.spendable)>=100 then 100 when least(p.budget_eur,f.spendable)>=50 then 50 when least(p.budget_eur,f.spendable)>=25 then 25 else 0 end capital_eur,
  (select count(*) from public.pi_opportunity_deliveries d,w where d.user_id=p.user_id and d.market_blocked_at is null and (d.delivered_at at time zone 'Europe/Rome')::date>=w.period_start) received,
  (select count(*) from public.pi_opportunity_deliveries d where d.user_id=p.user_id and d.market_blocked_at is not null and d.replacement_id is null) recoveries
  from public.pi_opportunity_profiles p cross join lateral cf_academy_private.wc_funds(p.user_id) f cross join lateral unnest(p.interests) c(category)
  where cf_beta_private.invited(p.user_id) and (c.category<>'bonus' or f.real_mode) and (least(p.budget_eur,f.spendable)>0 or f.real_mode and c.category='bonus')
  and exists(select 1 from public.pi_game_members m join public.pi_games g on g.id=m.game_id where m.user_id=p.user_id and g.status in('active','waiting'))
 ), targets as (
 select country,category,capital_eur,min(received) fewest_received,sum(recoveries) recoveries,count(*) matching
 from profiles group by 1,2,3 order by min(received),sum(recoveries) desc,count(*) desc,country,category,capital_eur limit 40
 )
 select jsonb_build_object('open_slots',greatest(0,floor(w.accrued*least(10,(select count(distinct e.user_id) from public.pi_opportunity_profiles p cross join lateral cf_academy_private.wc_funds(p.user_id) f cross join lateral (select p.user_id where exists(select 1 from public.pi_game_members m join public.pi_games g on g.id=m.game_id where m.user_id=p.user_id and g.status in ('active','waiting'))) e where cf_beta_private.invited(p.user_id) and (least(p.budget_eur,f.spendable)>0 or f.real_mode and 'bonus'=any(p.interests))))/10.0)-(select count(*) from public.pi_opportunities o where not o.cohort_replacement and (o.created_at at time zone 'Europe/Rome')::date>=w.period_start)),
 'targets',coalesce((select jsonb_agg(to_jsonb(t) order by t.fewest_received,t.recoveries desc,t.matching desc,t.country,t.category,t.capital_eur) from targets t),'[]'::jsonb)) from w
$function$
;
CREATE OR REPLACE FUNCTION public.pi_opportunity_feed()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
select coalesce(jsonb_agg(jsonb_build_object(
  'opportunity',to_jsonb(o)-'research_id'-'source_key',
  'decision',d.decision,'standby_until',d.standby_until,
  'delivered_at',d.delivered_at,'market_blocked_at',d.market_blocked_at,'market_blocked_reason',d.market_blocked_reason,'replacement_id',d.replacement_id,
  'eligible',cf_academy_private.my_eligible(o.country,o.category,o.min_capital_eur) and (o.category<>'resale' or not cf_academy_private.spocket_required(o.verification) or (cf_academy_private.my_spocket_unlocked() and (cf_academy_private.my_funds()->>'real')::boolean is true)),
  'market_state',case when coalesce(d.decision,'') not in ('accepted','realized') and not cf_academy_private.supply_open(o.id,o.verification) then 'recheck' else cf_opportunity_private.market_state(o.market_status,o.recheck_at,o.verified_deadline) end,
  'supply_limited',not cf_academy_private.supply_open(o.id,o.verification)
) order by d.delivered_at desc),'[]'::jsonb)
from public.pi_opportunity_deliveries d join public.pi_opportunities o on o.id=d.opportunity_id
where d.user_id=(select auth.uid()) and cf_beta_private.my_invitation() and (o.category<>'bonus' or (cf_academy_private.my_funds()->>'real')::boolean is true)
$function$
;
create function public.pi_wc_catalog_reuse() returns jsonb language plpgsql security definer set search_path='' as $$
declare n integer;
begin
 insert into public.pi_opportunity_deliveries(opportunity_id,user_id)
 select o.id,e.user_id from public.pi_opportunities o cross join lateral cf_academy_private.eligible(o.country,o.category,o.min_capital_eur) e
 where cf_opportunity_private.market_state(o.market_status,o.recheck_at,o.verified_deadline)='available'
 and cf_academy_private.supply_open(o.id,o.verification)
 and (o.category<>'resale' or cf_academy_private.spocket_allowed(e.user_id,o.verification))
 on conflict do nothing;
 get diagnostics n=row_count;
 return jsonb_build_object('new_deliveries',n,'review_required',coalesce((select jsonb_agg(jsonb_build_object('id',id,'source_url',source_url,'recheck_at',recheck_at,'state',cf_opportunity_private.market_state(market_status,recheck_at,verified_deadline))) from public.pi_opportunities where market_status<>'expired' and cf_opportunity_private.market_state(market_status,recheck_at,verified_deadline)<>'available'),'[]'::jsonb));
end $$;
create function public.pi_wc_reserve_faq(p_user uuid,p_request uuid) returns jsonb language sql security definer set search_path='' as $$
 select to_jsonb(r) from cf_quota_private.reserve(p_user,p_request) r
$$;
revoke all on function public.pi_wc_research_claim(text),public.pi_wc_catalog_reuse(),public.pi_wc_reserve_faq(uuid,uuid) from public,anon,authenticated;
grant execute on function public.pi_wc_research_claim(text),public.pi_wc_catalog_reuse(),public.pi_wc_reserve_faq(uuid,uuid) to service_role;
revoke all on function cf_academy_private.supply_open(uuid,jsonb),cf_academy_private.catalog_economics_gate() from public,anon,authenticated;
