grant usage on schema wc_business_private to service_role;
grant execute on function wc_business_private.spocket_publication_valid(jsonb,jsonb,numeric), wc_business_private.resale_valid(jsonb,jsonb,numeric), cf_academy_private.spocket_required(jsonb) to service_role;
