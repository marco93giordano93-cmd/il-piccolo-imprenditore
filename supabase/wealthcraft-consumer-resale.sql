-- Only resale publication gate and consumer protection; no changes to game rules or spending.
create or replace function wc_business_private.resale_valid(r jsonb,src jsonb,capital numeric) returns boolean
language plpgsql immutable set search_path='' as $$
declare k text; v text; n numeric; total numeric:=0;
begin
 if jsonb_typeof(r) is distinct from 'object' or jsonb_typeof(src) is distinct from 'array' or capital is null then return false;end if;
 foreach k in array array['provenance_checked','authenticity_checked','product_safety_checked','recalls_checked','inventory_checked','logistics_checked','delivery_checked','returns_checked','warranty_checked','secure_payment_checked','price_disclosure_checked','seller_identity_checked','marketplace_rules_checked','privacy_checked'] loop
 if r->k is distinct from 'true'::jsonb then return false;end if;end loop;
 foreach k in array array['product_evidence_url','market_comparable_url','logistics_url','sales_channel_terms_url','returns_url','payment_url','safety_gate_url'] loop
 v:=r->>k;
 if jsonb_typeof(r->k) is distinct from 'string' or v !~ '^https://[a-zA-Z0-9][a-zA-Z0-9.-]*\.[a-zA-Z]{2,}([/?#]|$)' or v ~* 'xn--|[?&](ref|referral|invite|aff|affiliate|promo_code|friend_code|codice_amico)=' or not src @> jsonb_build_array(jsonb_build_object('url',v)) then return false;end if;end loop;
 if coalesce(r->>'safety_gate_url','') !~* '^https://(ec\.europa\.eu|commission\.europa\.eu)/[^?#]*safety[-_]?gate' then return false;end if;
 if coalesce(r->>'logistics_model','') not in ('stock_owned_fulfillment','wholesale_direct') or r->>'comparable_kind' is distinct from 'completed_sale' or coalesce(r->>'condition','') not in ('new','used','refurbished') then return false;end if;
 foreach k in array array['product_identifier','supplier_details','safety_review','delivery_plan','returns_plan','warranty_plan','payment_plan','price_vat_basis','market_comparable_details'] loop
 if jsonb_typeof(r->k) is distinct from 'string' or length(btrim(r->>k)) not between 1 and 1500 then return false;end if;end loop;
 foreach k in array array['acquisition_cents','inbound_cents','fulfillment_cents','selling_fees_cents','refund_reserve_cents','expected_revenue_cents','capital_cents','margin_cents'] loop
 if jsonb_typeof(r->k) is distinct from 'number' then return false;end if;
 n:=(r->>k)::numeric;if n<0 or n>10000000000 or trunc(n)<>n then return false;end if;end loop;
 total:=(r->>'acquisition_cents')::numeric+(r->>'inbound_cents')::numeric+(r->>'fulfillment_cents')::numeric+(r->>'selling_fees_cents')::numeric+(r->>'refund_reserve_cents')::numeric;
 return (r->>'acquisition_cents')::numeric>0 and (r->>'refund_reserve_cents')::numeric>0 and (r->>'expected_revenue_cents')::numeric>total
 and (r->>'capital_cents')::numeric=total and (r->>'margin_cents')::numeric=(r->>'expected_revenue_cents')::numeric-total and capital*100>=total;
exception when others then return false;
end $$;
revoke all on function wc_business_private.resale_valid(jsonb,jsonb,numeric) from public,anon,authenticated;
-- Noncompliant records, if any, must be independently reviewed before republication.
update public.pi_opportunities set market_status='recheck',market_reason='Verifica consumeristica aggiuntiva necessaria' where category='resale' and market_status='available' and not wc_business_private.resale_valid(verification->'resale_review',sources,min_capital_eur);
alter table public.pi_opportunities add constraint wc_resale_consumer_gate check(category<>'resale' or market_status<>'available' or wc_business_private.resale_valid(verification->'resale_review',sources,min_capital_eur));
create table wc_business_private.consumer_reports(
 id uuid primary key default gen_random_uuid(), opportunity_id uuid not null references public.pi_opportunities(id),
 reporter_id uuid references auth.users(id) on delete set null, reason text not null check(reason in ('authenticity','safety','availability','delivery','refund','payment','misleading','other')),
 details text not null check(length(btrim(details)) between 10 and 500), state text not null default 'pending' check(state in ('pending','dismissed','confirmed')),
 resolution text check(length(resolution)<=500), reviewed_by uuid references auth.users(id), reviewed_at timestamptz, created_at timestamptz not null default now()
);
create unique index wc_consumer_single_pending on wc_business_private.consumer_reports(reporter_id,opportunity_id) where state='pending' and reporter_id is not null;
alter table wc_business_private.consumer_reports enable row level security;
revoke all on wc_business_private.consumer_reports from public,anon,authenticated;
create or replace function wc_business_private.consumer_report(p_opportunity uuid,p_reason text,p_details text) returns uuid
language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); rid uuid;
begin
 if u is null or not cf_beta_private.invited(u) or not exists(select 1 from public.pi_opportunity_deliveries d join public.pi_opportunities o on o.id=d.opportunity_id where d.user_id=u and o.id=p_opportunity and o.category='resale') then raise exception 'Accesso non autorizzato' using errcode='42501';end if;
 if p_reason is null or p_reason not in ('authenticity','safety','availability','delivery','refund','payment','misleading','other') or p_details is null or length(btrim(p_details)) not between 10 and 500 then raise exception 'Dati non validi';end if;
 if (select count(*) from wc_business_private.consumer_reports where reporter_id=u and created_at>=now()-interval '24 hours')>=5 then raise exception 'Limite segnalazioni giornaliere';end if;
 insert into wc_business_private.consumer_reports(opportunity_id,reporter_id,reason,details) values(p_opportunity,u,p_reason,btrim(p_details)) returning id into rid;return rid;
end $$;
create or replace function wc_business_private.consumer_queue() returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();
begin
 if u is null or not exists(select 1 from wc_business_private.admins a join auth.users q on q.id=a.user_id where a.user_id=u and q.email_confirmed_at is not null) then raise exception 'Accesso amministratore richiesto' using errcode='42501';end if;
 return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select r.id,r.opportunity_id,o.title,r.reason,r.details,r.state,r.resolution,r.created_at from wc_business_private.consumer_reports r join public.pi_opportunities o on o.id=r.opportunity_id order by (r.state='pending') desc,r.created_at desc limit 100) x),'[]'::jsonb);
end $$;
create or replace function wc_business_private.consumer_resolve(p_id uuid,p_confirm boolean,p_resolution text) returns void language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();o uuid;
begin
 if u is null or not exists(select 1 from wc_business_private.admins a join auth.users q on q.id=a.user_id where a.user_id=u and q.email_confirmed_at is not null) then raise exception 'Accesso amministratore richiesto' using errcode='42501';end if;
 if p_confirm is null or p_resolution is null or length(btrim(p_resolution)) not between 10 and 500 then raise exception 'Motivazione documentata richiesta';end if;
 update wc_business_private.consumer_reports set state=case when p_confirm then 'confirmed' else 'dismissed' end,resolution=btrim(p_resolution),reviewed_by=u,reviewed_at=now() where id=p_id and state='pending' returning opportunity_id into o;
 if not found then raise exception 'Segnalazione già esaminata o non trovata';end if;
 -- A confirmed safety issue suspends the offer, never automatically penalizes the player.
 if p_confirm then update public.pi_opportunities set market_status='recheck',market_reason='Sospesa per revisione della tutela dei consumatori' where id=o and market_status='available';end if;
end $$;
-- Privileged review of a complaint tied to a known offer from an external consumer.
-- No buyer names, addresses, payment details or contact data should be recorded here.
create or replace function wc_business_private.consumer_external(p_opportunity uuid,p_reason text,p_details text) returns uuid language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();rid uuid;
begin
 if u is null or not exists(select 1 from wc_business_private.admins a join auth.users q on q.id=a.user_id where a.user_id=u and q.email_confirmed_at is not null) then raise exception 'Accesso amministratore richiesto' using errcode='42501';end if;
 if p_reason is null or p_reason not in ('authenticity','safety','availability','delivery','refund','payment','misleading','other') or p_details is null or length(btrim(p_details)) not between 10 and 500 or not exists(select 1 from public.pi_opportunities where id=p_opportunity and category='resale') then raise exception 'Dati non validi';end if;
 insert into wc_business_private.consumer_reports(opportunity_id,reporter_id,reason,details) values(p_opportunity,null,p_reason,btrim(p_details)) returning id into rid;return rid;
end $$;
revoke all on function wc_business_private.consumer_report(uuid,text,text),wc_business_private.consumer_queue(),wc_business_private.consumer_resolve(uuid,boolean,text),wc_business_private.consumer_external(uuid,text,text) from public,anon,authenticated;
grant execute on function wc_business_private.consumer_report(uuid,text,text),wc_business_private.consumer_queue(),wc_business_private.consumer_resolve(uuid,boolean,text),wc_business_private.consumer_external(uuid,text,text) to authenticated;
create or replace function public.pi_wc_consumer_report(p_opportunity uuid,p_reason text,p_details text) returns uuid language sql set search_path='' as $$select wc_business_private.consumer_report(p_opportunity,p_reason,p_details)$$;
create or replace function public.pi_wc_consumer_queue() returns jsonb language sql set search_path='' as $$select wc_business_private.consumer_queue()$$;
create or replace function public.pi_wc_consumer_resolve(p_id uuid,p_confirm boolean,p_resolution text) returns void language sql set search_path='' as $$select wc_business_private.consumer_resolve(p_id,p_confirm,p_resolution)$$;
create or replace function public.pi_wc_consumer_external(p_opportunity uuid,p_reason text,p_details text) returns uuid language sql set search_path='' as $$select wc_business_private.consumer_external(p_opportunity,p_reason,p_details)$$;
revoke all on function public.pi_wc_consumer_report(uuid,text,text),public.pi_wc_consumer_queue(),public.pi_wc_consumer_resolve(uuid,boolean,text),public.pi_wc_consumer_external(uuid,text,text) from public,anon,authenticated;
grant execute on function public.pi_wc_consumer_report(uuid,text,text),public.pi_wc_consumer_queue(),public.pi_wc_consumer_resolve(uuid,boolean,text),public.pi_wc_consumer_external(uuid,text,text) to authenticated;
