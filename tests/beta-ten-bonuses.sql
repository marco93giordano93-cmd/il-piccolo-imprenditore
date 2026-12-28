begin;
do $$
declare ids uuid[]:='{}';u uuid;g uuid;g2 uuid;oid uuid;rid uuid;bid uuid;replacement uuid;v jsonb;s jsonb;i int;quota int;failed boolean;
begin
 if exists(select 1 from public.pi_game_members) or exists(select 1 from cf_beta_private.invites) or exists(select 1 from public.pi_opportunities) then raise exception 'Test requires empty beta';end if;
 -- All data is synthetic, stays within a single transaction, and is rolled back.
 update cf_beta_private.launch set opens_at=now()-interval '1 day',closes_at=now()+interval '200 days';
 for i in 1..10 loop
   u:=gen_random_uuid();ids:=array_append(ids,u);
   insert into auth.users(id,email,email_confirmed_at) values(u,'wc-fixture-'||i||'@example.invalid',now());
   insert into cf_beta_private.invites(slot,email,user_id) values(i,'wc-fixture-'||i||'@example.invalid',u);
   perform set_config('request.jwt.claim.sub',u::text,true);
   g2:=public.pi_assign_game(g);
   if i=1 then g:=g2;elsif g2<>g then raise exception 'Cohort mismatch';end if;
   s:=public.pi_cf_training(g,'status','{}');
   if (s->>'balance')::numeric<>500 then raise exception 'Initial wallet wrong';end if;
   insert into public.pi_opportunity_profiles(user_id,country,budget_eur,interests) values(u,case when i=10 then 'FR' else 'IT' end,case when i=9 then 5 else 500 end,array['bonus']);
 end loop;
 if (select count(*) from public.pi_game_members where game_id=g)<>10 then raise exception 'Expected ten participants';end if;
 v:='{"remote_or_national":true,"official_domain":"fixture.example","terms_url":"https://fixture.example/terms","identity_url":"https://registry.example/fixture","provider":"SYNTHETIC TEST ONLY","eligibility":"Test","location":"Test","legal_basis":"Test","tax_note":"Test","payout_conditions":"Test","payout_timing":"Test","review_notes":"Test","reviewed_at":"2026-12-28T00:00:00Z","identity_checked":true,"terms_checked":true,"legality_checked":true,"availability_checked":true,"no_fraud_indicators":true,"location_checked":true,"costs_checked":true,"monetizable":true,"no_abuse":true,"payout_type":"cash","bonus_kind":"referral","gross_eur":50,"required_spend_eur":10,"other_cost_eur":2,"net_before_tax_eur":38,"payout_days":4}'::jsonb;
 insert into public.pi_opportunity_research(category,country,research_text,sources) values('bonus','IT','SYNTHETIC TEST ONLY','[{"url":"https://fixture.example/terms"}]') returning id into rid;
 -- DB-level rejection of an unreviewed item.
 failed:=false;
 begin
  insert into public.pi_opportunities(research_id,source_key,title,description,category,country,min_capital_eur,costs,risks,risk_level,source_url,sources,development_plan,scenario_down,scenario_base,scenario_up,assumptions,lesson,market_status,market_reason,market_evidence_url,checked_at,recheck_at)
  values(rid,'https://fixture.example/invalid','SYNTHETIC TEST ONLY','Test','bonus','IT',12,'Test','Test','medio','https://fixture.example/invalid','[{"url":"https://fixture.example/terms"}]','Test','Test','Test','Test','Test','Test','available','Test','https://fixture.example/terms',now(),now()+interval '12 hours');
 exception when check_violation then failed:=true;end;
 if not failed then raise exception 'Unreviewed offer accepted';end if;
 insert into public.pi_opportunities(research_id,source_key,title,description,category,country,min_capital_eur,costs,risks,risk_level,source_url,sources,development_plan,scenario_down,scenario_base,scenario_up,assumptions,lesson,market_status,market_reason,market_evidence_url,checked_at,recheck_at,verification)
 values(rid,'https://fixture.example/promo','SYNTHETIC TEST ONLY','Test','bonus','IT',12,'Test','Test','medio','https://fixture.example/promo','[{"url":"https://fixture.example/terms"}]','Test','Test','Test','Test','Test','Test','available','Test','https://fixture.example/terms',now(),now()+interval '12 hours',v) returning id into oid;
 if (select count(*) from public.pi_opportunity_deliveries where opportunity_id=oid)<>8 then raise exception 'Eligibility distribution failed';end if;
 -- The two ineligible users cannot open a bonus, even via direct RPC.
 perform set_config('request.jwt.claim.sub',ids[9]::text,true);failed:=false;
 begin perform public.pi_cf_training(g,'bonus_start',jsonb_build_object('opportunity_id',oid,'confirm',true));exception when others then failed:=true;end;
 if not failed then raise exception 'Ineligible simulation accepted';end if;
 for i in 1..8 loop
   perform set_config('request.jwt.claim.sub',ids[i]::text,true);
   s:=public.pi_cf_training(g,'bonus_start',jsonb_build_object('opportunity_id',oid,'confirm',true));
   if (s->>'balance')::numeric<>488 or jsonb_array_length(s->'bonuses')<>1 then raise exception 'Bonus opening balance or privacy failed';end if;
   if i=1 then bid:=(s->'bonuses'->0->>'id')::uuid;end if;
 end loop;
 perform set_config('request.jwt.claim.sub',ids[1]::text,true);
 failed:=false;begin perform public.pi_cf_training(g,'bonus_start',jsonb_build_object('opportunity_id',oid,'confirm',true));exception when unique_violation then failed:=true;end;
 if not failed then raise exception 'Duplicate accepted';end if;
 failed:=false;begin perform public.pi_cf_training(g,'bonus_close',jsonb_build_object('id',bid,'scenario','conditions_met'));exception when others then failed:=true;end;
 if not failed then raise exception 'Early settlement allowed';end if;
 update cf_training_private.bonuses set opened_at=now()-interval '5 days' where game_id=g;
 perform set_config('request.jwt.claim.sub',ids[2]::text,true);
 failed:=false;begin perform public.pi_cf_training(g,'bonus_close',jsonb_build_object('id',bid,'scenario','conditions_met'));exception when others then failed:=true;end;
 if not failed then raise exception 'Other user bonus access';end if;
 for i in 1..8 loop
   perform set_config('request.jwt.claim.sub',ids[i]::text,true);
   s:=public.pi_cf_training(g,'status','{}');
   s:=public.pi_cf_training(g,'bonus_close',jsonb_build_object('id',s->'bonuses'->0->>'id','scenario',case when i%2=1 then 'conditions_met' else 'conditions_failed' end));
   if (s->>'balance')::numeric<>(case when i%2=1 then 538 else 488 end) then raise exception 'Settlement amount wrong';end if;
 end loop;
 perform set_config('request.jwt.claim.sub',ids[1]::text,true);
 failed:=false;begin perform public.pi_cf_training(g,'bonus_close',jsonb_build_object('id',bid,'scenario','conditions_met'));exception when others then failed:=true;end;
 if not failed then raise exception 'Double credited';end if;
 -- Cumulative quota and replacement exercise; all fixture offers roll back.
 select accrued into quota from cf_academy_private.quota_window();
 if quota<>8 then raise exception 'Expected 4 per day cumulative for 2 days, found %',quota;end if;
 for i in 2..quota loop
   insert into public.pi_opportunities(research_id,source_key,title,description,category,country,min_capital_eur,costs,risks,risk_level,source_url,sources,development_plan,scenario_down,scenario_base,scenario_up,assumptions,lesson,market_status,market_reason,market_evidence_url,checked_at,recheck_at,verification)
   values(rid,'https://fixture.example/promo-'||i,'SYNTHETIC TEST ONLY','Test','bonus','IT',12,'Test','Test','medio','https://fixture.example/promo-'||i,'[{"url":"https://fixture.example/terms"}]','Test','Test','Test','Test','Test','Test','available','Test','https://fixture.example/terms',now(),now()+interval '12 hours',v);
 end loop;
 failed:=false;
 begin
  insert into public.pi_opportunities(research_id,source_key,title,description,category,country,min_capital_eur,costs,risks,risk_level,source_url,sources,development_plan,scenario_down,scenario_base,scenario_up,assumptions,lesson,market_status,market_reason,market_evidence_url,checked_at,recheck_at,verification)
  values(rid,'https://fixture.example/extra','SYNTHETIC TEST ONLY','Test','bonus','IT',12,'Test','Test','medio','https://fixture.example/extra','[{"url":"https://fixture.example/terms"}]','Test','Test','Test','Test','Test','Test','available','Test','https://fixture.example/terms',now(),now()+interval '12 hours',v);
 exception when others then failed:=true;end;
 if not failed then raise exception 'Daily cumulative quota bypassed';end if;
 update public.pi_opportunities set market_status='expired' where source_key='https://fixture.example/promo-2' returning id into replacement;
 if not cf_academy_private.confirm_loss(replacement,ids[1],'Synthetic market loss fixture') then raise exception 'Recovery not created';end if;
 insert into public.pi_opportunities(research_id,source_key,title,description,category,country,min_capital_eur,costs,risks,risk_level,source_url,sources,development_plan,scenario_down,scenario_base,scenario_up,assumptions,lesson,market_status,market_reason,market_evidence_url,checked_at,recheck_at,verification)
 values(rid,'https://fixture.example/recovery','SYNTHETIC TEST ONLY','Test','bonus','IT',12,'Test','Test','medio','https://fixture.example/recovery','[{"url":"https://fixture.example/terms"}]','Test','Test','Test','Test','Test','Test','available','Test','https://fixture.example/terms',now(),now()+interval '12 hours',v);
 if not exists(select 1 from public.pi_opportunity_deliveries d join public.pi_opportunities o on o.id=d.replacement_id and o.cohort_replacement where d.opportunity_id=replacement and d.user_id=ids[1]) then raise exception 'Recovery not allocated';end if;
 if (select count(*) from public.pi_opportunities where not cohort_replacement)<>quota then raise exception 'Recovery consumed regular quota';end if;
 if exists(select 1 from public.pi_transactions) then raise exception 'Real ledger contaminated';end if;
 if has_table_privilege('authenticated','cf_training_private.bonuses','select') or has_table_privilege('authenticated','cf_training_private.bonuses','insert') or has_function_privilege('anon','public.pi_cf_training(uuid,text,jsonb)','execute') then raise exception 'Direct privilege leak';end if;
 update public.pi_game_members set joined_at=now()-interval '30 days' where game_id=g and user_id=ids[1];
 update public.pi_games set created_at=now()-interval '30 days' where id=g;
 s:=public.pi_cf_training(g,'real','{"confirm":true,"capital":250}');
 if not (s->>'real')::boolean or (s->>'balance')::numeric<>538 or (s->>'real_capital')::numeric<>250 then raise exception 'Real transition not isolated';end if;
 failed:=false;begin perform public.pi_cf_training(g,'bonus_start',jsonb_build_object('opportunity_id',oid,'confirm',true));exception when others then failed:=true;end;
 if not failed then raise exception 'Virtual wallet not frozen';end if;
end $$;
select 'PASS: 10 players, 8 eligible, rejection of unreviewed offer, separate balances, no early or duplicate bonus, no cross-user access, no real ledger leakage, real capital isolation, cumulative quota, market replacement' as result;
rollback;
