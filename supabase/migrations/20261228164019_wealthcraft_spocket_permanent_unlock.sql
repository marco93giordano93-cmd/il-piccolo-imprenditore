-- Permanent personal access after a first qualification with real liquidity.
create table cf_academy_private.spocket_unlocks (
 user_id uuid primary key references auth.users(id) on delete cascade,
 unlocked_at timestamptz not null default now(),
 qualifying_liquidity numeric(14,2) not null check(qualifying_liquidity>=2500)
);
alter table cf_academy_private.spocket_unlocks enable row level security;
revoke all on table cf_academy_private.spocket_unlocks from public,anon,authenticated,service_role;
create or replace function cf_academy_private.spocket_funds_ok(p_real boolean,p_spendable numeric) returns boolean language sql immutable set search_path='' as $$
 select coalesce(p_real and p_spendable>=2500,false)
$$;
create or replace function cf_academy_private.spocket_grant(p_user uuid) returns void language plpgsql volatile set search_path='' as $$
begin
 if p_user is null or not cf_beta_private.invited(p_user) then return;end if;
 if exists(select 1 from cf_academy_private.spocket_unlocks u where u.user_id=p_user) then return;end if;
 insert into cf_academy_private.spocket_unlocks(user_id,qualifying_liquidity)
 select p_user,round(f.spendable,2) from cf_academy_private.wc_funds(p_user) f
 where cf_academy_private.spocket_funds_ok(f.real_mode,f.spendable)
 on conflict(user_id) do nothing;
end $$;
revoke all on function cf_academy_private.spocket_grant(uuid) from public,anon,authenticated,service_role;
create or replace function cf_academy_private.spocket_check_income() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.confirmation_state='confirmed' and new.movement_type='income' then perform cf_academy_private.spocket_grant(new.user_id);end if;
 return new;
end $$;
revoke all on function cf_academy_private.spocket_check_income() from public,anon,authenticated,service_role;
create trigger wc_spocket_income_unlock after insert or update of confirmation_state,amount,movement_type on public.pi_transactions for each row execute function cf_academy_private.spocket_check_income();
create or replace function cf_academy_private.my_spocket_unlocked() returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and cf_beta_private.invited(auth.uid()) and exists(select 1 from cf_academy_private.spocket_unlocks u where u.user_id=auth.uid())
$$;
revoke all on function cf_academy_private.my_spocket_unlocked() from public,anon,service_role;
grant execute on function cf_academy_private.my_spocket_unlocked() to authenticated;
create or replace function cf_academy_private.my_spocket_access() returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare uid uuid:=auth.uid(); f jsonb; opened timestamptz;
begin
 if uid is null or not cf_beta_private.invited(uid) then return jsonb_build_object('channel','spocket_empire','minimum_eur',2500,'real',false,'spendable_eur',null,'unlocked',false);end if;
 perform cf_academy_private.spocket_grant(uid);
 select u.unlocked_at into opened from cf_academy_private.spocket_unlocks u where u.user_id=uid;
 f:=cf_academy_private.my_funds();
 return jsonb_build_object('channel','spocket_empire','minimum_eur',2500,'real',coalesce((f->>'real')::boolean,false),'spendable_eur',case when (f->>'real')::boolean is true then (f->>'spendable')::numeric else null end,'unlocked',opened is not null,'unlocked_at',opened);
end $$;
revoke all on function cf_academy_private.my_spocket_access() from public,anon,service_role;
grant execute on function cf_academy_private.my_spocket_access() to authenticated;
create or replace function public.pi_wc_channel_access() returns jsonb language sql volatile set search_path='' as $$
 select cf_academy_private.my_spocket_access()
$$;
create or replace function cf_academy_private.spocket_allowed(p_user uuid,v jsonb) returns boolean language sql stable set search_path='' as $$
 select not cf_academy_private.spocket_required(v) or (exists(select 1 from cf_academy_private.spocket_unlocks u where u.user_id=p_user) and exists(select 1 from cf_academy_private.wc_funds(p_user) f where f.real_mode))
$$;
CREATE OR REPLACE FUNCTION wc_business_private.spocket_publication_valid(v jsonb, src jsonb, capital numeric)
 RETURNS boolean
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare r jsonb:=v->'resale_review'; u text;
begin
 if not cf_academy_private.spocket_required(v) then return true;end if;
 if capital is null or capital<=0 or r->>'channel_plan' is distinct from 'spocket_empire' or jsonb_typeof(r->'monthly_margin_before_channel_cents') is distinct from 'number' or (r->>'monthly_margin_before_channel_cents')::numeric<30000 or trunc((r->>'monthly_margin_before_channel_cents')::numeric)<>(r->>'monthly_margin_before_channel_cents')::numeric or (r->>'monthly_margin_before_channel_cents')::numeric>10000000000 or coalesce((r->>'channel_fixed_cents')::numeric,0)<=0 or (r->>'monthly_margin_before_channel_cents')::numeric<=(r->>'channel_fixed_cents')::numeric then return false;end if;
 if jsonb_typeof(r->'monthly_margin_basis') is distinct from 'string' or length(btrim(r->>'monthly_margin_basis')) not between 1 and 1500 then return false;end if;
 u:=r->>'monthly_margin_evidence_url';
 return coalesce(u ~ '^https://[a-zA-Z0-9][a-zA-Z0-9.-]*\.[a-zA-Z]{2,}([/?#]|$)' and u !~* 'xn--|[?&](ref|referral|invite|aff|affiliate|promo_code|friend_code|codice_amico)=' and src @> jsonb_build_array(jsonb_build_object('url',u)),false);
exception when others then return false;
end $function$;
CREATE OR REPLACE FUNCTION public.pi_opportunity_feed()
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
select coalesce(jsonb_agg(jsonb_build_object(
  'opportunity',to_jsonb(o)-'research_id'-'source_key',
  'decision',d.decision,'standby_until',d.standby_until,
  'delivered_at',d.delivered_at,'market_blocked_at',d.market_blocked_at,'market_blocked_reason',d.market_blocked_reason,'replacement_id',d.replacement_id,
  'eligible',cf_academy_private.my_eligible(o.country,o.category,o.min_capital_eur) and (o.category<>'resale' or not cf_academy_private.spocket_required(o.verification) or (cf_academy_private.my_spocket_unlocked() and (cf_academy_private.my_funds()->>'real')::boolean is true)),
  'market_state',cf_opportunity_private.market_state(o.market_status,o.recheck_at,o.verified_deadline)
) order by d.delivered_at desc),'[]'::jsonb)
from public.pi_opportunity_deliveries d join public.pi_opportunities o on o.id=d.opportunity_id
where d.user_id=(select auth.uid()) and cf_beta_private.my_invitation() and (o.category<>'bonus' or (cf_academy_private.my_funds()->>'real')::boolean is true)
$function$;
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
  select * into d from public.pi_opportunity_deliveries where opportunity_id=p_opportunity_id and user_id=uid for update;
  if not found then raise exception 'Opportunità non assegnata'; end if;
  if d.decision in ('rejected','realized') then raise exception 'Scelta definitiva'; end if;
  select * into o from public.pi_opportunities where id=p_opportunity_id;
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
    if p_decision='standby' and d.decision='standby' then raise exception 'Standby già impostato: scegli Accetta o Rifiuta'; end if;
    if d.decision='accepted' then raise exception 'Opportunità già accettata'; end if;
  end if;
  update public.pi_opportunity_deliveries set decision=p_decision,decided_at=now(),
    standby_until=case when p_decision='standby' then now()+interval '7 days' else null end
  where opportunity_id=p_opportunity_id and user_id=uid;
end $function$;

