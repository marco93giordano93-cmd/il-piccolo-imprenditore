-- Only resale publication gate and consumer protection; no changes to game rules or spending.
create or replace function wc_business_private.resale_valid(r jsonb,src jsonb,capital numeric) returns boolean
language plpgsql immutable set search_path='' as $$
declare k text; v text; n numeric; total numeric:=0;
begin
 if jsonb_typeof(r) is distinct from 'object' or jsonb_typeof(src) is distinct from 'array' or capital is null then return false;end if;
 foreach k in array array['standard_access_checked','no_negotiation_required','channel_compatibility_checked','product_orderable_checked','provenance_checked','authenticity_checked','product_safety_checked','recalls_checked','inventory_checked','logistics_checked','delivery_checked','returns_checked','warranty_checked','secure_payment_checked','price_disclosure_checked','seller_identity_checked','marketplace_rules_checked','privacy_checked'] loop
 if r->k is distinct from 'true'::jsonb then return false;end if;end loop;
 foreach k in array array['supplier_terms_url','sales_channel_url','channel_compatibility_url','product_evidence_url','market_comparable_url','logistics_url','sales_channel_terms_url','returns_url','payment_url','safety_gate_url'] loop
 v:=r->>k;
 if jsonb_typeof(r->k) is distinct from 'string' or v !~ '^https://[a-zA-Z0-9][a-zA-Z0-9.-]*\.[a-zA-Z]{2,}([/?#]|$)' or v ~* 'xn--|[?&](ref|referral|invite|aff|affiliate|promo_code|friend_code|codice_amico)=' or not src @> jsonb_build_array(jsonb_build_object('url',v)) then return false;end if;end loop;
 if coalesce(r->>'safety_gate_url','') !~* '^https://(ec\.europa\.eu|commission\.europa\.eu)/[^?#]*safety[-_]?gate' then return false;end if;
 if coalesce(r->>'logistics_model','') not in ('stock_owned_fulfillment','wholesale_direct') or r->>'comparable_kind' is distinct from 'completed_sale' or coalesce(r->>'condition','') not in ('new','used','refurbished') then return false;end if;
 foreach k in array array['purchase_channel','sales_channel','execution_steps','product_identifier','supplier_details','safety_review','delivery_plan','returns_plan','warranty_plan','payment_plan','price_vat_basis','market_comparable_details'] loop
 if jsonb_typeof(r->k) is distinct from 'string' or length(btrim(r->>k)) not between 1 and 1500 then return false;end if;end loop;
 foreach k in array array['channel_fixed_cents','acquisition_cents','inbound_cents','fulfillment_cents','selling_fees_cents','refund_reserve_cents','expected_revenue_cents','capital_cents','margin_cents'] loop
 if jsonb_typeof(r->k) is distinct from 'number' then return false;end if;
 n:=(r->>k)::numeric;if n<0 or n>10000000000 or trunc(n)<>n then return false;end if;end loop;
 total:=(r->>'channel_fixed_cents')::numeric+(r->>'acquisition_cents')::numeric+(r->>'inbound_cents')::numeric+(r->>'fulfillment_cents')::numeric+(r->>'selling_fees_cents')::numeric+(r->>'refund_reserve_cents')::numeric;
 return (r->>'acquisition_cents')::numeric>0 and (r->>'refund_reserve_cents')::numeric>0 and (r->>'expected_revenue_cents')::numeric>total
 and (r->>'capital_cents')::numeric=total and (r->>'margin_cents')::numeric=(r->>'expected_revenue_cents')::numeric-total and capital*100>=total;
exception when others then return false;
end $$;
revoke all on function wc_business_private.resale_valid(jsonb,jsonb,numeric) from public,anon,authenticated;

update public.pi_opportunities set market_status='recheck',market_reason='Percorso acquisto-vendita da verificare' where category='resale' and market_status='available' and not wc_business_private.resale_valid(verification->'resale_review',sources,min_capital_eur);
