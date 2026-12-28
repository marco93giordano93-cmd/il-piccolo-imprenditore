-- Applied only to the isolated beta; require operator review before public availability.
begin;
alter table public.pi_opportunity_profiles drop constraint pi_opportunity_profiles_interests_check,
 add constraint pi_opportunity_profiles_interests_check check (cardinality(interests) between 1 and 8 and interests <@ array['asset','digital','business','property','partnership','resale','licensing','bonus']::text[]);
alter table public.pi_opportunity_research drop constraint pi_opportunity_research_category_check,
 add constraint pi_opportunity_research_category_check check (category in ('asset','digital','business','property','partnership','resale','licensing','bonus'));
alter table public.pi_opportunities drop constraint pi_opportunities_category_check,
 add constraint pi_opportunities_category_check check (category in ('asset','digital','business','property','partnership','resale','licensing','bonus')),
 add column verification jsonb;
-- Existing entries (if any) remain archived until independently reviewed again.
update public.pi_opportunities set market_status='recheck' where market_status='available';
alter table public.pi_opportunities add constraint wc_review_required check (
 market_status <> 'available' OR (
 coalesce(jsonb_typeof(verification)='object' AND verification @> '{"identity_checked":true,"terms_checked":true,"legality_checked":true,"availability_checked":true,"no_fraud_indicators":true,"location_checked":true,"costs_checked":true}'::jsonb
 AND verification ?& array['official_domain','terms_url','identity_url','provider','eligibility','location','legal_basis','tax_note','payout_conditions','payout_timing','review_notes','reviewed_at']
 AND length(verification->>'official_domain')>3
 AND verification->>'terms_url' like 'https://%'
 AND verification->>'identity_url' like 'https://%'
 AND recheck_at<=checked_at+interval '24 hours',false)
 AND (category<>'bonus' OR coalesce(
 verification @> '{"monetizable":true,"no_abuse":true}'::jsonb
 AND verification->>'payout_type' in ('cash','withdrawable_credit')
 AND jsonb_typeof(verification->'gross_eur')='number'
 AND jsonb_typeof(verification->'required_spend_eur')='number'
 AND jsonb_typeof(verification->'other_cost_eur')='number'
 AND jsonb_typeof(verification->'net_before_tax_eur')='number'
 AND (verification->>'required_spend_eur')::numeric>=0
 AND (verification->>'other_cost_eur')::numeric>=0
 AND (verification->>'net_before_tax_eur')::numeric>0
 AND (verification->>'net_before_tax_eur')::numeric=(verification->>'gross_eur')::numeric-(verification->>'required_spend_eur')::numeric-(verification->>'other_cost_eur')::numeric
 AND min_capital_eur >= (verification->>'required_spend_eur')::numeric+(verification->>'other_cost_eur')::numeric,false))
 ));
commit;
