-- Wealthcraft business v1. Beta remains free. No external API or payment is invoked.
create schema if not exists wc_business_private;
revoke all on schema wc_business_private from public,anon,authenticated;
grant usage on schema wc_business_private to authenticated;
create table if not exists wc_business_private.settings (
 singleton boolean primary key default true check(singleton), commercial_enabled boolean not null default false
);
insert into wc_business_private.settings(singleton) values(true) on conflict do nothing;
create table if not exists wc_business_private.plans(
 code text primary key, monthly_cents int not null check(monthly_cents>=0), semester_cents int not null check(semester_cents>=0),
 daily_questions int not null check(daily_questions>=0)
);
insert into wc_business_private.plans values
 ('free',0,0,0),('virtual',399,2199,3),('essential',999,5499,5),('plus',1499,8299,7),('pro',2499,13999,10),('ultra',4999,27999,25)
 on conflict(code) do nothing;
create table if not exists wc_business_private.admins(user_id uuid primary key references auth.users(id) on delete cascade);
-- Only the operator can record provider-confirmed payments (no browser-facing writer).
create table if not exists wc_business_private.payments(
 id uuid primary key default gen_random_uuid(), provider_reference text unique not null, user_id uuid not null references auth.users(id),
 plan text not null references wc_business_private.plans(code), term text not null check(term in ('month','semester','credit')),
 gross_cents int not null check(gross_cents>0), vat_cents int not null check(vat_cents>=0 and vat_cents<=gross_cents),
 fee_cents int not null default 0 check(fee_cents>=0), state text not null check(state in ('pending','settled','refunded','disputed')),
 confirmed_at timestamptz, refundable_until timestamptz, created_at timestamptz not null default now(),
 check(state<>'settled' or (confirmed_at is not null and refundable_until is not null and refundable_until>=confirmed_at))
);
create table if not exists wc_business_private.expenses(
 id uuid primary key default gen_random_uuid(), incurred_on date not null, category text not null check(category in ('ai','review','hosting','support','maintenance','marketing','legal','accounting','insurance','administrator','contributions','tax','other')),
 plan text references wc_business_private.plans(code), user_id uuid references auth.users(id), amount_cents int not null check(amount_cents>=0),
 evidence text not null check(length(btrim(evidence))>=3), created_at timestamptz not null default now()
);
create table if not exists wc_business_private.referral_codes(
 user_id uuid primary key references auth.users(id) on delete cascade,
 code text unique not null default replace(gen_random_uuid()::text,'-','') check(code~'^[0-9a-f]{32}$')
);
create table if not exists wc_business_private.referrals(
 referred_id uuid primary key references auth.users(id) on delete cascade, referrer_id uuid not null references auth.users(id) on delete cascade,
 created_at timestamptz not null default now(), check(referred_id<>referrer_id)
);
create table if not exists wc_business_private.credit_events(
 id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id),
 payment_id uuid references wc_business_private.payments(id), referred_id uuid references auth.users(id),
 reason text not null check(reason in ('purchase','referral','refund','usage','adjustment')),
 delta_cents int not null check(delta_cents<>0), event_key text unique not null, created_at timestamptz not null default now()
);
create unique index if not exists wc_one_referral_reward on wc_business_private.credit_events(referred_id) where reason='referral';
create table if not exists wc_business_private.profile(
 user_id uuid primary key references auth.users(id) on delete cascade,
 goal text not null default '' check(length(goal)<=300),
 preference text not null default 'unsure' check(preference in ('virtual','real','unsure')),
 feedback_score smallint check(feedback_score between 1 and 10), would_pay boolean,
 feedback_at timestamptz, updated_at timestamptz not null default now()
);
create table if not exists wc_business_private.growth(
 user_id uuid primary key references auth.users(id) on delete cascade,
 goal text not null check(length(btrim(goal)) between 1 and 300),
 action_plan text not null check(length(btrim(action_plan)) between 1 and 1500),
 review_on date not null, updated_at timestamptz not null default now()
);
create table if not exists wc_business_private.archive(
 id bigint generated always as identity primary key, opportunity_id uuid not null references public.pi_opportunities(id) on delete cascade,
 event text not null, snapshot jsonb not null, captured_at timestamptz not null default now()
);
create index if not exists wc_archive_offer_idx on wc_business_private.archive(opportunity_id,captured_at);
create table if not exists wc_business_private.outcomes(
 user_id uuid not null references auth.users(id) on delete cascade, opportunity_id uuid not null references public.pi_opportunities(id) on delete cascade,
 gross_cents bigint not null check(gross_cents between 0 and 10000000000),
 cost_cents bigint not null check(cost_cents between 0 and 10000000000),
 elapsed_days int not null check(elapsed_days between 0 and 3650), lesson text not null check(length(btrim(lesson)) between 1 and 500),
 verified boolean not null default false, reported_at timestamptz not null default now(), primary key(user_id,opportunity_id)
);
-- Quality is a human review, never a return probability. All dimensions and evidence must be present.
alter table public.pi_opportunities add column if not exists wc_quality jsonb;
create or replace function wc_business_private.quality_valid(v jsonb) returns boolean language plpgsql immutable set search_path='' as $$
declare k text; n numeric;
begin
 if v is null then return true;end if;
 if jsonb_typeof(v)<>'object' or length(coalesce(v->>'evidence','')) not between 20 and 2000 then return false;end if;
 foreach k in array array['sources','feasibility','margin','liquidity','automation','risk_control'] loop
 if jsonb_typeof(v->k) is distinct from 'number' then return false;end if;
 n:=(v->>k)::numeric;if n not between 0 and 100 or round(n)<>n then return false;end if;
 end loop;
 return true;
end $$;
revoke all on function wc_business_private.quality_valid(jsonb) from public,anon,authenticated;
alter table public.pi_opportunities add constraint wc_quality_valid check(wc_business_private.quality_valid(wc_quality));
create or replace function wc_business_private.archive_capture() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if tg_op='UPDATE' and (to_jsonb(new)-'created_at')=(to_jsonb(old)-'created_at') then return new;end if;
 insert into wc_business_private.archive(opportunity_id,event,snapshot) values(new.id,lower(tg_op),to_jsonb(new)-'research_id');
 return new;
end $$;
revoke all on function wc_business_private.archive_capture() from public,anon,authenticated;
create trigger wc_archive_capture after insert or update on public.pi_opportunities for each row execute function wc_business_private.archive_capture();
insert into wc_business_private.archive(opportunity_id,event,snapshot) select id,'initial',to_jsonb(o)-'research_id' from public.pi_opportunities o where not exists(select 1 from wc_business_private.archive a where a.opportunity_id=o.id);
-- Dedicated private schema, no direct client access; only scoped RPCs below.
do $$ declare t text;begin
 foreach t in array array['settings','plans','admins','payments','expenses','referral_codes','referrals','credit_events','profile','growth','archive','outcomes'] loop
 execute format('alter table wc_business_private.%I enable row level security',t);
 execute format('revoke all on wc_business_private.%I from public,anon,authenticated',t);
 end loop;
end $$;
create or replace function wc_business_private.my_business() returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); p wc_business_private.profile%rowtype; g wc_business_private.growth%rowtype; c text; ended boolean; admin boolean;
begin
 if u is null or not exists(select 1 from auth.users a where a.id=u and a.email_confirmed_at is not null) then raise exception 'Accesso confermato richiesto' using errcode='42501';end if;
 select exists(select 1 from wc_business_private.admins a where a.user_id=u) into admin;
 -- No persistent side-effect during public preview. Referral code only for eligible invited accounts.
 if cf_beta_private.invited(u) then insert into wc_business_private.referral_codes(user_id) values(u) on conflict do nothing;end if;
 select code into c from wc_business_private.referral_codes where user_id=u;
 select * into p from wc_business_private.profile where user_id=u;
 select * into g from wc_business_private.growth where user_id=u;
 select exists(select 1 from public.pi_game_members m where m.user_id=u and cf_training_private.day_for(m.game_id,u)>=181) into ended;
 return jsonb_build_object('commercial_enabled',false,'admin',admin,'goal',coalesce(p.goal,''),'preference',coalesce(p.preference,'unsure'),
 'feedback_score',p.feedback_score,'would_pay',p.would_pay,'referral_code',c,'referral_claimed',exists(select 1 from wc_business_private.referrals r where r.referred_id=u),
 'referral_count',(select count(*) from wc_business_private.referrals r where r.referrer_id=u),
 'credit_cents',coalesce((select sum(delta_cents) from wc_business_private.credit_events where user_id=u),0),
 'growth_allowed',ended,'growth',case when g.user_id is null then null else jsonb_build_object('goal',g.goal,'action_plan',g.action_plan,'review_on',g.review_on) end);
end $$;
create or replace function wc_business_private.save_profile(p_goal text,p_preference text,p_score integer default null,p_would_pay boolean default null) returns void language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();
begin
 if u is null or not exists(select 1 from auth.users a where a.id=u and a.email_confirmed_at is not null) then raise exception 'Accesso confermato richiesto' using errcode='42501';end if;
 if p_goal is null or length(p_goal)>300 or p_preference is null or p_preference not in ('virtual','real','unsure') or (p_score is not null and p_score not between 1 and 10) then raise exception 'Dati non validi';end if;
 if (p_score is not null or p_would_pay is not null) and not cf_beta_private.invited(u) then raise exception 'Feedback riservato ai beta tester';end if;
 insert into wc_business_private.profile(user_id,goal,preference,feedback_score,would_pay,feedback_at) values(u,btrim(p_goal),p_preference,p_score,p_would_pay,case when p_score is not null or p_would_pay is not null then now() end)
 on conflict(user_id) do update set goal=excluded.goal,preference=excluded.preference,
 feedback_score=coalesce(excluded.feedback_score,wc_business_private.profile.feedback_score),would_pay=coalesce(excluded.would_pay,wc_business_private.profile.would_pay),
 feedback_at=coalesce(excluded.feedback_at,wc_business_private.profile.feedback_at),updated_at=now();
end $$;
create or replace function wc_business_private.claim_referral(p_code text) returns void language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); r uuid;
begin
 if u is null or not cf_beta_private.invited(u) then raise exception 'Accesso beta richiesto';end if;
 if p_code is null or p_code!~'^[0-9a-f]{32}$' then raise exception 'Codice non valido';end if;
 perform pg_advisory_xact_lock(hashtextextended(u::text,0));
 select user_id into r from wc_business_private.referral_codes where code=p_code;
 if r is null or r=u or not cf_beta_private.invited(r) then raise exception 'Codice non valido';end if;
 if exists(select 1 from wc_business_private.payments where user_id=u and state='settled') then raise exception 'Segnalazione solo prima del primo acquisto';end if;
 if exists(select 1 from wc_business_private.referrals where referred_id=r and referrer_id=u) then raise exception 'Segnalazione reciproca non ammessa';end if;
 insert into wc_business_private.referrals(referred_id,referrer_id) values(u,r) on conflict(referred_id) do nothing;
 if not found then raise exception 'Segnalazione già registrata';end if;
end $$;
create or replace function wc_business_private.save_growth(p_goal text,p_action text,p_review date) returns void language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();
begin
 if u is null or not exists(select 1 from public.pi_game_members m where m.user_id=u and cf_training_private.day_for(m.game_id,u)>=181) then raise exception 'Growth disponibile dopo il percorso';end if;
 if p_goal is null or length(btrim(p_goal)) not between 1 and 300 or p_action is null or length(btrim(p_action)) not between 1 and 1500 or p_review is null or p_review<current_date or p_review>current_date+365 then raise exception 'Dati non validi';end if;
 insert into wc_business_private.growth(user_id,goal,action_plan,review_on) values(u,btrim(p_goal),btrim(p_action),p_review)
 on conflict(user_id) do update set goal=excluded.goal,action_plan=excluded.action_plan,review_on=excluded.review_on,updated_at=now();
end $$;
create or replace function wc_business_private.report_outcome(p_opportunity uuid,p_gross bigint,p_cost bigint,p_days integer,p_lesson text) returns void language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();
begin
 if u is null or not cf_beta_private.invited(u) or not exists(select 1 from public.pi_opportunity_deliveries d where d.user_id=u and d.opportunity_id=p_opportunity and d.decision='realized') or not exists(select 1 from cf_training_private.players p where p.user_id=u and p.real_at is not null) then raise exception 'Esito reale non disponibile';end if;
 if p_gross is null or p_cost is null or p_days is null or p_lesson is null then raise exception 'Dati incompleti';end if;
 insert into wc_business_private.outcomes(user_id,opportunity_id,gross_cents,cost_cents,elapsed_days,lesson) values(u,p_opportunity,p_gross,p_cost,p_days,btrim(p_lesson))
 on conflict(user_id,opportunity_id) do update set gross_cents=excluded.gross_cents,cost_cents=excluded.cost_cents,elapsed_days=excluded.elapsed_days,lesson=excluded.lesson,verified=false,reported_at=now();
end $$;
-- Aggregated report: no participant names, amounts, private goals or conversations.
create or replace function wc_business_private.admin_report(p_month date) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); start_day date; end_day date;
begin
 if u is null or not exists(select 1 from wc_business_private.admins a where a.user_id=u) then raise exception 'Accesso amministratore richiesto' using errcode='42501';end if;
 start_day:=date_trunc('month',coalesce(p_month,current_date))::date;end_day:=(start_day+interval '1 month')::date;
 return jsonb_build_object('month',start_day,'commercial_enabled',false,
 'participants',(select count(distinct user_id) from public.pi_game_members),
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
end $$;
-- The browser receives a limited wrapper; no service credentials, no direct table grants.
revoke all on function wc_business_private.my_business(),wc_business_private.save_profile(text,text,integer,boolean),wc_business_private.claim_referral(text),wc_business_private.save_growth(text,text,date),wc_business_private.report_outcome(uuid,bigint,bigint,integer,text),wc_business_private.admin_report(date) from public,anon;
grant execute on function wc_business_private.my_business(),wc_business_private.save_profile(text,text,integer,boolean),wc_business_private.claim_referral(text),wc_business_private.save_growth(text,text,date),wc_business_private.report_outcome(uuid,bigint,bigint,integer,text),wc_business_private.admin_report(date) to authenticated;
create or replace function public.pi_wc_my_business() returns jsonb language sql set search_path='' as $$select wc_business_private.my_business()$$;
create or replace function public.pi_wc_save_business_profile(p_goal text,p_preference text,p_score integer default null,p_would_pay boolean default null) returns void language sql set search_path='' as $$select wc_business_private.save_profile(p_goal,p_preference,p_score,p_would_pay)$$;
create or replace function public.pi_wc_claim_referral(p_code text) returns void language sql set search_path='' as $$select wc_business_private.claim_referral(p_code)$$;
create or replace function public.pi_wc_save_growth(p_goal text,p_action text,p_review date) returns void language sql set search_path='' as $$select wc_business_private.save_growth(p_goal,p_action,p_review)$$;
create or replace function public.pi_wc_report_outcome(p_opportunity uuid,p_gross bigint,p_cost bigint,p_days integer,p_lesson text) returns void language sql set search_path='' as $$select wc_business_private.report_outcome(p_opportunity,p_gross,p_cost,p_days,p_lesson)$$;
create or replace function public.pi_wc_admin_report(p_month date) returns jsonb language sql set search_path='' as $$select wc_business_private.admin_report(p_month)$$;
revoke all on function public.pi_wc_my_business(),public.pi_wc_save_business_profile(text,text,integer,boolean),public.pi_wc_claim_referral(text),public.pi_wc_save_growth(text,text,date),public.pi_wc_report_outcome(uuid,bigint,bigint,integer,text),public.pi_wc_admin_report(date) from public,anon;
grant execute on function public.pi_wc_my_business(),public.pi_wc_save_business_profile(text,text,integer,boolean),public.pi_wc_claim_referral(text),public.pi_wc_save_growth(text,text,date),public.pi_wc_report_outcome(uuid,bigint,bigint,integer,text),public.pi_wc_admin_report(date) to authenticated;
-- Future payment integration must explicitly set the commercial switch and use verified provider webhooks.
-- Ledger grants are operator-only; the current beta switch is false.
create or replace function wc_business_private.commercial_guard() returns trigger language plpgsql set search_path='' as $$
begin
 if not exists(select 1 from wc_business_private.settings where singleton and commercial_enabled) then raise exception 'Commercializzazione disattivata';end if;
 return new;
end $$;
revoke all on function wc_business_private.commercial_guard() from public,anon,authenticated;
create trigger wc_pay_guard before insert or update on wc_business_private.payments for each row execute function wc_business_private.commercial_guard();
create trigger wc_credit_guard before insert on wc_business_private.credit_events for each row execute function wc_business_private.commercial_guard();
create or replace function wc_business_private.release_credits(p_payment uuid) returns void language plpgsql security definer set search_path='' as $$
declare p wc_business_private.payments%rowtype; r wc_business_private.referrals%rowtype;
begin
 if not exists(select 1 from wc_business_private.settings where singleton and commercial_enabled) then raise exception 'Commercializzazione disattivata';end if;
 select * into p from wc_business_private.payments where id=p_payment for update;
 if not found or p.state<>'settled' or p.confirmed_at>now() or p.refundable_until>now() then raise exception 'Pagamento non definitivo';end if;
 if p.term='credit' then
 insert into wc_business_private.credit_events(user_id,payment_id,reason,delta_cents,event_key) values(p.user_id,p.id,'purchase',p.gross_cents-p.vat_cents,'purchase:'||p.id::text) on conflict(event_key) do nothing;
 else
 select * into r from wc_business_private.referrals where referred_id=p.user_id for update;
 if found and r.created_at<p.confirmed_at and p.gross_cents-p.vat_cents-p.fee_cents>=100 and not exists(select 1 from wc_business_private.payments x where x.user_id=p.user_id and x.term<>'credit' and x.state='settled' and (x.confirmed_at,x.id)<(p.confirmed_at,p.id)) then
 insert into wc_business_private.credit_events(user_id,payment_id,referred_id,reason,delta_cents,event_key) values(r.referrer_id,p.id,r.referred_id,'referral',100,'referral:'||r.referred_id::text) on conflict do nothing;
 end if;
 end if;
end $$;
revoke all on function wc_business_private.release_credits(uuid) from public,anon,authenticated;
-- A later refund/dispute cancels earlier credit grants; negative balance blocks future usage.
create or replace function wc_business_private.reverse_credits() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.state in ('refunded','disputed') and old.state not in ('refunded','disputed') then
 insert into wc_business_private.credit_events(user_id,payment_id,referred_id,reason,delta_cents,event_key)
 select user_id,new.id,referred_id,'refund',-delta_cents,'reversal:'||id::text from wc_business_private.credit_events where payment_id=new.id and reason in ('purchase','referral') on conflict(event_key) do nothing;
 end if;
 return new;
end $$;
revoke all on function wc_business_private.reverse_credits() from public,anon,authenticated;
create trigger wc_payment_reverse after update of state on wc_business_private.payments for each row execute function wc_business_private.reverse_credits();
