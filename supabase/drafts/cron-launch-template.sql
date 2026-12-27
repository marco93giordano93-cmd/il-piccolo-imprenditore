-- OPTIONAL: to be run only AFTER the owner approves a date, money, secure configuration,
-- and a successful end-to-end staging test. NOT applied. Do not execute blindly.
-- Enable the free Supabase Cron/pg_net features only within the verified free project.
-- Create secrets via the Vault dashboard first:
-- cf_beta_research_url = the isolated project's /functions/v1/opportunity-research URL
-- cf_beta_research_token = the SAME strong secret as CF_OPPORTUNITY_ADMIN_TOKEN
-- Use the dashboard UI rather than putting secrets into SQL editor history.
-- Review https://supabase.com/docs/guides/functions/schedule-functions
-- Schedule attempts up to eight times/day to recover unpaid/unfulfilled daily slots.
-- The endpoint will skip if no verified profile/slot, sufficient fresh drafts, closed, disabled or budget exhausted.
-- Every generated draft still needs human review. Research calls are not publication.
select cron.schedule('cf-beta-research','15 */3 * * *', $job$
 select net.http_post(
 url:=(select decrypted_secret from vault.decrypted_secrets where name='cf_beta_research_url'),
 headers:=jsonb_build_object('Content-Type','application/json','x-cf-admin-token',(select decrypted_secret from vault.decrypted_secrets where name='cf_beta_research_token')),
 body:=jsonb_build_object('action','research_next','request_id',gen_random_uuid(),'rotation',extract(hour from now())::integer/3)
 )
 where exists(select 1 from cf_academy_private.settings where singleton and enabled and budget_microusd>0)
 and exists(select 1 from cf_academy_private.quota_window())
 and exists(select 1 from vault.decrypted_secrets where name='cf_beta_research_url')
 and exists(select 1 from vault.decrypted_secrets where name='cf_beta_research_token');
$job$);
-- Stop immediately: select cron.unschedule('cf-beta-research');
