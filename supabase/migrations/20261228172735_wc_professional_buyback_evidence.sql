CREATE OR REPLACE FUNCTION wc_business_private.resale_valid(r jsonb, src jsonb, capital numeric)
 RETURNS boolean
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare k text; v text; n numeric; total numeric:=0;
begin
 if jsonb_typeof(r) is distinct from 'object' or jsonb_typeof(src) is distinct from 'array' or capital is null then return false;end if;
 foreach k in array array['standard_access_checked','no_negotiation_required','channel_compatibility_checked','product_orderable_checked','provenance_checked','authenticity_checked','product_safety_checked','recalls_checked','inventory_checked','logistics_checked','delivery_checked','returns_checked','warranty_checked','secure_payment_checked','price_disclosure_checked','seller_identity_checked','marketplace_rules_checked','privacy_checked'] loop
 if r->k is distinct from 'true'::jsonb then return false;end if;end loop;
 foreach k in array array['supplier_terms_url','sales_channel_url','channel_compatibility_url','product_evidence_url','market_comparable_url','logistics_url','sales_channel_terms_url','returns_url','payment_url','safety_gate_url'] loop
 v:=r->>k;
 if jsonb_typeof(r->k) is distinct from 'string' or v !~ '^https://[a-zA-Z0-9][a-zA-Z0-9.-]*\.[a-zA-Z]{2,}([/?#]|$)' or v ~* 'xn--|[?&](ref|referral|invite|aff|affiliate|promo_code|friend_code|codice_amico)=' or not src @> jsonb_build_array(jsonb_build_object('url',v)) then return false;end if;end loop;
 if coalesce(r->>'safety_gate_url','') !~* '^https://(ec\.europa\.eu|commission\.europa\.eu)/[^?#]*safety[-_]?gate' then return false;end if;
 if coalesce(r->>'condition','') not in ('new','used','refurbished') then return false; end if;
 if r->>'logistics_model'='professional_buyback' then
 if r->>'comparable_kind' is distinct from 'buyer_quote' then return false; end if;
 foreach k in array array['professional_eligibility_checked','quote_conditions_checked','no_customer_search','fulfillment_prearranged'] loop
 if r->k is distinct from 'true'::jsonb then return false; end if; end loop;
 foreach k in array array['cash_cycle_days','quote_cents'] loop
 if jsonb_typeof(r->k) is distinct from 'number' then return false; end if;
 n:=(r->>k)::numeric; if n<>trunc(n) or n<1 then return false; end if; end loop;
 if (r->>'cash_cycle_days')::numeric>30 or (r->>'quote_cents')::numeric is distinct from (r->>'expected_revenue_cents')::numeric then return false; end if;
 foreach k in array array['quote_conditions','cash_cycle_evidence','quote_valid_until'] loop
 if jsonb_typeof(r->k) is distinct from 'string' or length(btrim(r->>k)) not between 1 and 1500 then return false; end if; end loop;
 v:=r->>'buyer_quote_url';
 if jsonb_typeof(r->'buyer_quote_url') is distinct from 'string' or v !~ '^https://[a-zA-Z0-9][a-zA-Z0-9.-]*\.[a-zA-Z]{2,}([/?#]|$)' or v ~* 'xn--|[?&](ref|referral|invite|aff|affiliate|promo_code|friend_code|codice_amico)=' or not src @> jsonb_build_array(jsonb_build_object('url',v)) then return false; end if;
 if split_part(v,'/',3) is distinct from split_part(r->>'sales_channel_url','/',3) or split_part(v,'/',3)=split_part(r->>'product_evidence_url','/',3) then return false;end if;
 elsif coalesce(r->>'logistics_model','') not in ('stock_owned_fulfillment','wholesale_direct') or r->>'comparable_kind' is distinct from 'completed_sale' then return false; end if;
 foreach k in array array['purchase_channel','sales_channel','execution_steps','product_identifier','supplier_details','safety_review','delivery_plan','returns_plan','warranty_plan','payment_plan','price_vat_basis','market_comparable_details'] loop
 if jsonb_typeof(r->k) is distinct from 'string' or length(btrim(r->>k)) not between 1 and 1500 then return false;end if;end loop;
 foreach k in array array['channel_fixed_cents','acquisition_cents','inbound_cents','fulfillment_cents','selling_fees_cents','refund_reserve_cents','expected_revenue_cents','capital_cents','margin_cents'] loop
 if jsonb_typeof(r->k) is distinct from 'number' then return false;end if;
 n:=(r->>k)::numeric;if n<0 or n>10000000000 or trunc(n)<>n then return false;end if;end loop;
 total:=(r->>'channel_fixed_cents')::numeric+(r->>'acquisition_cents')::numeric+(r->>'inbound_cents')::numeric+(r->>'fulfillment_cents')::numeric+(r->>'selling_fees_cents')::numeric+(r->>'refund_reserve_cents')::numeric;
 return (r->>'acquisition_cents')::numeric>0 and (r->>'refund_reserve_cents')::numeric>0 and (r->>'expected_revenue_cents')::numeric>total
 and (r->>'capital_cents')::numeric=total and (r->>'margin_cents')::numeric=(r->>'expected_revenue_cents')::numeric-total and capital*100>=total;
exception when others then return false;
end $function$
;
alter table public.pi_opportunities add constraint wc_buyback_quote_expiry check (market_status <> 'available' or category <> 'resale' or verification->'resale_review'->>'logistics_model' is distinct from 'professional_buyback' or coalesce((verification->'resale_review'->>'quote_valid_until')::timestamptz >= recheck_at,false));