create table if not exists wc_business_private.activity_days(user_id uuid not null references auth.users(id) on delete cascade,active_on date not null, primary key(user_id,active_on));
alter table wc_business_private.activity_days enable row level security;
revoke all on wc_business_private.activity_days from public,anon,authenticated;
create or replace function wc_business_private.mark_active() returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not cf_beta_private.invited(auth.uid()) or not exists(select 1 from public.pi_game_members m where m.user_id=auth.uid() and cf_training_private.day_for(m.game_id,m.user_id)<=180) then return;end if;
 insert into wc_business_private.activity_days values(auth.uid(),(now() at time zone 'Europe/Rome')::date) on conflict do nothing;
end $$;
revoke all on function wc_business_private.mark_active() from public,anon;
grant execute on function wc_business_private.mark_active() to authenticated;
create or replace function public.pi_wc_mark_active() returns void language sql set search_path='' as $$select wc_business_private.mark_active()$$;
revoke all on function public.pi_wc_mark_active() from public,anon;
grant execute on function public.pi_wc_mark_active() to authenticated;
CREATE OR REPLACE FUNCTION wc_business_private.admin_report(p_month date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); start_day date; end_day date;
begin
 if u is null or not exists(select 1 from wc_business_private.admins a where a.user_id=u) then raise exception 'Accesso amministratore richiesto' using errcode='42501';end if;
 start_day:=date_trunc('month',coalesce(p_month,current_date))::date;end_day:=(start_day+interval '1 month')::date;
 return jsonb_build_object('month',start_day,'commercial_enabled',false,
 'participants',(select count(distinct user_id) from public.pi_game_members),
 'monthly_active',(select count(distinct user_id) from wc_business_private.activity_days where active_on>=start_day and active_on<end_day),
 'matured_30',(select count(distinct m.user_id) from public.pi_game_members m where (m.joined_at at time zone 'Europe/Rome')::date+30<=current_date),
 'active_day_30',(select count(distinct m.user_id) from public.pi_game_members m join wc_business_private.activity_days a on a.user_id=m.user_id and a.active_on between (m.joined_at at time zone 'Europe/Rome')::date+29 and (m.joined_at at time zone 'Europe/Rome')::date+35 where (m.joined_at at time zone 'Europe/Rome')::date+30<=current_date),
 'opportunities',(select count(*) from public.pi_opportunities),'archived_checks',(select count(*) from wc_business_private.archive),
 'delivery_count',(select count(*) from public.pi_opportunity_deliveries),
 'declared_outcomes',(select count(*) from wc_business_private.outcomes),'verified_outcomes',(select count(*) from wc_business_private.outcomes where verified),
 'feedback_count',(select count(*) from wc_business_private.profile where feedback_score is not null),
 'feedback_average',(select round(avg(feedback_score),2) from wc_business_private.profile),
 'willing_to_pay',(select count(*) from wc_business_private.profile where would_pay is true),
 'referrals',(select count(*) from wc_business_private.referrals),
 'unallocated_cost_cents',coalesce((select sum(amount_cents) from wc_business_private.expenses where plan is null and incurred_on>=start_day and incurred_on<end_day),0),
 'recorded_expense_count',(select count(*) from wc_business_private.expenses where incurred_on>=start_day and incurred_on<end_day),
 'ai_usd_settled_micros',coalesce((select sum(settled_microusd) from cf_academy_private.spend where created_at>=start_day and created_at<end_day),0),
 'ai_usd_reserved_unsettled_micros',coalesce((select sum(reserved_microusd) from cf_academy_private.spend where settled_microusd is null and created_at>=start_day and created_at<end_day),0),
 'plans',(select jsonb_agg(jsonb_build_object('plan',p.code,'price',p.monthly_cents,'semester',p.semester_cents,
 'payers',(select count(distinct user_id) from wc_business_private.payments x where x.plan=p.code and x.term<>'credit' and x.state='settled' and x.confirmed_at>=start_day and x.confirmed_at<end_day),
 'net_receipts',coalesce((select sum(gross_cents-vat_cents-fee_cents) from wc_business_private.payments x where x.plan=p.code and x.state='settled' and x.confirmed_at>=start_day and x.confirmed_at<end_day),0),
 'assigned_costs',coalesce((select sum(amount_cents) from wc_business_private.expenses x where x.plan=p.code and x.incurred_on>=start_day and x.incurred_on<end_day),0)) order by p.monthly_cents) from wc_business_private.plans p));
end $function$
;