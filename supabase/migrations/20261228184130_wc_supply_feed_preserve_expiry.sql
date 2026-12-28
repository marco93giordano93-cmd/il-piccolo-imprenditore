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
  'market_state',case when cf_opportunity_private.market_state(o.market_status,o.recheck_at,o.verified_deadline)='available' and coalesce(d.decision,'') not in ('accepted','realized') and not cf_academy_private.supply_open(o.id,o.verification) then 'recheck' else cf_opportunity_private.market_state(o.market_status,o.recheck_at,o.verified_deadline) end,
  'supply_limited',not cf_academy_private.supply_open(o.id,o.verification)
) order by d.delivered_at desc),'[]'::jsonb)
from public.pi_opportunity_deliveries d join public.pi_opportunities o on o.id=d.opportunity_id
where d.user_id=(select auth.uid()) and cf_beta_private.my_invitation() and (o.category<>'bonus' or (cf_academy_private.my_funds()->>'real')::boolean is true)
$function$
;
