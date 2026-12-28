-- Wealthcraft: dormant commercial scale preparation. No external API or payment.
create table if not exists wc_business_private.owner_pending (
 singleton boolean primary key default true check(singleton),
 target_email text not null check(length(target_email) between 3 and 254),
 configured_at timestamptz not null default now()
);
alter table wc_business_private.owner_pending enable row level security;
revoke all on wc_business_private.owner_pending from public,anon,authenticated;
-- The pending owner is seeded separately (never commit personal email to source).
create table if not exists wc_business_private.scale_config (
 singleton boolean primary key default true check(singleton),
 planned_db_bytes bigint not null default 500000000 check(planned_db_bytes>0),
 planned_seat_capacity int not null default 100 check(planned_seat_capacity between 10 and 1000)
);
insert into wc_business_private.scale_config(singleton) values(true) on conflict do nothing;
alter table wc_business_private.scale_config enable row level security;
revoke all on wc_business_private.scale_config from public,anon,authenticated;
create or replace function wc_business_private.alert_level(p_used numeric,p_limit numeric) returns text
language sql immutable set search_path='' as $$
 select case when p_limit is null or p_limit<=0 then 'not_configured' when p_used/p_limit>=.95 then 'critical' when p_used/p_limit>=.85 then 'high' when p_used/p_limit>=.70 then 'watch' else 'normal' end
$$;
create or replace function wc_business_private.admin_compensation(p_active bigint,p_margin_cents bigint) returns bigint
language sql immutable set search_path='' as $$
 select case when p_active<500 then 0::bigint else least(250000::bigint,greatest(80000::bigint,round(p_margin_cents::numeric/10)::bigint)) end
$$;
revoke all on function wc_business_private.alert_level(numeric,numeric),wc_business_private.admin_compensation(bigint,bigint) from public,anon,authenticated;
-- Separate season roster; not connected to the existing private beta.
create table if not exists wc_business_private.scale_sessions(
 id uuid primary key default gen_random_uuid(), opens_on date not null, capacity int not null check(capacity between 10 and 1000),
 created_at timestamptz not null default now()
);
create table if not exists wc_business_private.scale_members(
 session_id uuid not null references wc_business_private.scale_sessions(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 joined_on date not null, play_starts_on date not null check(play_starts_on>=joined_on), primary key(session_id,user_id)
);
alter table wc_business_private.scale_sessions enable row level security;
alter table wc_business_private.scale_members enable row level security;
revoke all on wc_business_private.scale_sessions,wc_business_private.scale_members from public,anon,authenticated;
-- Private future allocator, no browser execution grant. Session windows are checked
-- under a single transaction lock so concurrent requests cannot exceed capacity.
create or replace function wc_business_private.allocate_scale_seat(p_user uuid,p_day date) returns uuid
language plpgsql security definer set search_path='' as $$
declare s uuid; cap int; starts date; today date:=(now() at time zone 'Europe/Rome')::date;
begin
 if not exists(select 1 from wc_business_private.settings where singleton and commercial_enabled) then raise exception 'Commercializzazione disattivata' using errcode='42501';end if;
 if p_day is distinct from today or p_user is null or not exists(select 1 from auth.users where id=p_user and email_confirmed_at is not null) then raise exception 'Utente o data non validi';end if;
 perform pg_catalog.pg_advisory_xact_lock(61928402);
 select session_id into s from wc_business_private.scale_members where user_id=p_user and today<play_starts_on+180 order by play_starts_on desc limit 1;
 if found then return s;end if;
 select id,opens_on into s,starts from wc_business_private.scale_sessions q where today-q.opens_on between -30 and 39
 and (select count(*) from wc_business_private.scale_members m where m.session_id=q.id)<q.capacity order by q.opens_on,q.id limit 1;
 if s is null then
 -- Create a new waiting session with a 30-day pre-opening.
 select planned_seat_capacity into cap from wc_business_private.scale_config where singleton;
 insert into wc_business_private.scale_sessions(opens_on,capacity) values(today+30,cap) returning id,opens_on into s,starts;
 end if;
 insert into wc_business_private.scale_members values(s,p_user,today,greatest(today,starts));return s;
end $$;
revoke all on function wc_business_private.allocate_scale_seat(uuid,date) from public,anon,authenticated;
-- Expense ledger only: no money movement. Duplicate request IDs are rejected.
create or replace function wc_business_private.record_control_expense(p_id uuid,p_date date,p_category text,p_amount int,p_evidence text) returns uuid
language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();
begin
 if u is null or not exists(select 1 from wc_business_private.admins a join auth.users q on q.id=a.user_id where a.user_id=u and q.email_confirmed_at is not null) then raise exception 'Accesso amministratore richiesto' using errcode='42501';end if;
 if p_id is null or p_date is null or p_date>(now() at time zone 'Europe/Rome')::date or p_amount is null or p_amount<1 or p_amount>100000000 or p_evidence is null or length(btrim(p_evidence)) not between 3 and 500 or (p_category is null or p_category not in ('ai','review','hosting','support','maintenance','marketing','legal','accounting','insurance','administrator','contributions','tax','other')) then raise exception 'Dati non validi';end if;
 insert into wc_business_private.expenses(id,incurred_on,category,amount_cents,evidence) values(p_id,p_date,p_category,p_amount,btrim(p_evidence));
 return p_id;
end $$;
-- Current month/previous snapshots. Payment periods are estimated from confirmed date
-- until a real subscription provider supplies entitlement intervals. No revenue from
-- unused prepaid credits. Expenses are manually recorded, not bank-verified.
create or replace function wc_business_private.control_report(p_month date) returns jsonb
language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); d date; e date; cutoff date; today date:=(now() at time zone 'Europe/Rome')::date;
 active bigint; registered bigint; rev bigint; cash bigint; op_cost bigint; admin_paid bigint; tax_paid bigint; ai_used bigint; ai_pending bigint; budget bigint; ai_on boolean; commercial boolean; db_bytes bigint; db_limit bigint; size_limit int; comp bigint;
begin
 if u is null or not exists(select 1 from wc_business_private.admins a join auth.users q on q.id=a.user_id where a.user_id=u and q.email_confirmed_at is not null) then raise exception 'Accesso amministratore richiesto' using errcode='42501';end if;
 d:=date_trunc('month',coalesce(p_month,today))::date;e:=(d+interval '1 month')::date;
 if d>today or d<date '2020-01-01' then raise exception 'Mese non valido';end if;
 cutoff:=least(e,today+1);
 select count(*) into registered from auth.users where email_confirmed_at is not null;
 with settled as (
 select user_id,(confirmed_at at time zone 'Europe/Rome')::date a,
 ((confirmed_at at time zone 'Europe/Rome')::date + case term when 'semester' then interval '6 months' else interval '1 month' end)::date b,
 (gross_cents::bigint-vat_cents-fee_cents) net from wc_business_private.payments where state='settled' and term in ('month','semester')
 )
 select count(distinct user_id) filter(where a<cutoff and b>=cutoff),
 coalesce(round(sum(net::numeric*greatest(0,least(b,cutoff)-greatest(a,d))/greatest(1,b-a))),0)::bigint into active,rev from settled where a<cutoff and b>d;
 select coalesce(sum(gross_cents::bigint-vat_cents-fee_cents),0) into cash from wc_business_private.payments where state='settled' and confirmed_at >= (d::timestamp at time zone 'Europe/Rome') and confirmed_at < (cutoff::timestamp at time zone 'Europe/Rome');
 select coalesce(sum(amount_cents) filter(where category not in ('administrator','tax')),0),coalesce(sum(amount_cents) filter(where category='administrator'),0),coalesce(sum(amount_cents) filter(where category='tax'),0) into op_cost,admin_paid,tax_paid from wc_business_private.expenses where incurred_on>=d and incurred_on<cutoff;
 select coalesce(sum(settled_microusd),0),coalesce(sum(reserved_microusd) filter(where settled_microusd is null),0) into ai_used,ai_pending from cf_academy_private.spend where created_at >= (d::timestamp at time zone 'Europe/Rome') and created_at < (cutoff::timestamp at time zone 'Europe/Rome');
 select enabled,budget_microusd into ai_on,budget from cf_academy_private.settings where singleton;
 select commercial_enabled into commercial from wc_business_private.settings where singleton;
 select planned_db_bytes,planned_seat_capacity into db_limit,size_limit from wc_business_private.scale_config where singleton;
 db_bytes:=pg_database_size(current_database());comp:=wc_business_private.admin_compensation(active,rev-op_cost);
 return jsonb_build_object('month',d,'as_of',cutoff-1,'registered_confirmed_now',registered,'participants_now',(select count(distinct user_id) from public.pi_game_members),
 'monthly_active',(select count(distinct user_id) from wc_business_private.activity_days where active_on>=d and active_on<cutoff),
 'payer_estimate',active,'net_cash_cents',cash,'allocated_net_revenue_cents',rev,'operating_expenses_cents',op_cost,'margin_before_admin_cents',rev-op_cost,'admin_rule_cents',comp,'admin_recorded_cents',admin_paid,'tax_recorded_cents',tax_paid,'projected_after_admin_cents',rev-op_cost-comp,
 'commercial_enabled',commercial,'ai_enabled',ai_on,'ai_budget_micro',budget,'ai_used_micro',ai_used,'ai_pending_micro',ai_pending,'ai_alert',wc_business_private.alert_level(ai_used+ai_pending,budget),
 'database_bytes',db_bytes,'planned_db_bytes',db_limit,'db_alert',wc_business_private.alert_level(db_bytes,db_limit),
 'scale_capacity',size_limit,'scale_sessions',(select count(*) from wc_business_private.scale_sessions),'scale_members',(select count(*) from wc_business_private.scale_members),
 'expenses_count',(select count(*) from wc_business_private.expenses where incurred_on>=d and incurred_on<cutoff));
end $$;
revoke all on function wc_business_private.control_report(date),wc_business_private.record_control_expense(uuid,date,text,int,text) from public,anon,authenticated;
grant execute on function wc_business_private.control_report(date),wc_business_private.record_control_expense(uuid,date,text,int,text) to authenticated;
create or replace function public.pi_wc_control_report(p_month date) returns jsonb language sql set search_path='' as $$select wc_business_private.control_report(p_month)$$;
create or replace function public.pi_wc_record_control_expense(p_id uuid,p_date date,p_category text,p_amount int,p_evidence text) returns uuid language sql set search_path='' as $$select wc_business_private.record_control_expense(p_id,p_date,p_category,p_amount,p_evidence)$$;
revoke all on function public.pi_wc_control_report(date),public.pi_wc_record_control_expense(uuid,date,text,int,text) from public,anon,authenticated;
grant execute on function public.pi_wc_control_report(date),public.pi_wc_record_control_expense(uuid,date,text,int,text) to authenticated;
