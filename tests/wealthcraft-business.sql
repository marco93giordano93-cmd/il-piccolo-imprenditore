begin;
do $$
declare u uuid:=gen_random_uuid();v uuid:=gen_random_uuid();s jsonb;code text;bad boolean; g uuid; pay uuid; req uuid:=gen_random_uuid();
begin
 if exists(select 1 from public.pi_game_members) or exists(select 1 from cf_beta_private.invites) then raise exception 'Empty beta required';end if;
 insert into auth.users(id,email,email_confirmed_at) values(u,'wc-biz-a@example.invalid',now()),(v,'wc-biz-b@example.invalid',now());
 update cf_beta_private.launch set opens_at=now()+interval '10 days',closes_at=now()+interval '229 days';
 perform set_config('request.jwt.claim.sub',u::text,true);
 perform public.pi_wc_save_business_profile('Obiettivo test','virtual',null,null);
 s:=public.pi_wc_my_business();
 if s->>'goal'<>'Obiettivo test' or (s->>'commercial_enabled')::boolean then raise exception 'Preview profile'; end if;
 bad:=false;begin perform public.pi_wc_admin_report(current_date);exception when insufficient_privilege then bad:=true;end;if not bad then raise exception 'Unauthorized admin';end if;
 bad:=false;begin perform public.pi_wc_save_growth('test','test',current_date);exception when others then bad:=true;end;if not bad then raise exception 'Growth premature';end if;
 update cf_beta_private.launch set opens_at=now()-interval '1 day';
 insert into cf_beta_private.invites(slot,email,user_id) values(1,'wc-biz-a@example.invalid',u),(2,'wc-biz-b@example.invalid',v);
 s:=public.pi_wc_my_business();code:=s->>'referral_code';
 bad:=false;begin perform public.pi_wc_claim_referral(code);exception when others then bad:=true;end;if not bad then raise exception 'Self referral';end if;
 perform set_config('request.jwt.claim.sub',v::text,true);
 perform public.pi_wc_claim_referral(code);s:=public.pi_wc_my_business();
 if not (s->>'referral_claimed')::boolean or (s->>'credit_cents')::int<>0 then raise exception 'Referral incorrectly rewarded';end if;
 bad:=false;begin insert into wc_business_private.payments(provider_reference,user_id,plan,term,gross_cents,vat_cents,state,confirmed_at,refundable_until) values('TEST',v,'essential','month',999,180,'settled',now(),now());exception when others then bad:=true;end;if not bad then raise exception 'Payment allowed in beta';end if;
 bad:=false;begin perform wc_business_private.reserve_credit(v,req,1);exception when others then bad:=true;end;if not bad then raise exception 'Credit consumption allowed';end if;
 -- All financial tests below are synthetic, local to the rolled-back transaction. No provider request.
 update wc_business_private.settings set commercial_enabled=true;
 insert into wc_business_private.payments(provider_reference,user_id,plan,term,gross_cents,vat_cents,state,confirmed_at,refundable_until) values('TEST',v,'essential','month',999,180,'settled',now()+interval '1 millisecond',now()+interval '1 millisecond') returning id into pay;
 -- Set a past refund window strictly after referral registration; wall clock tests use an adjusted fixture.
 update wc_business_private.referrals set created_at=now()-interval '3 days' where referred_id=v;
 update wc_business_private.payments set confirmed_at=now()-interval '2 days',refundable_until=now()-interval '1 day' where id=pay;
 perform wc_business_private.release_credits(pay);perform wc_business_private.release_credits(pay);
 if (select coalesce(sum(delta_cents),0) from wc_business_private.credit_events where user_id=u)<>100 then raise exception 'Reward not idempotent';end if;
 perform wc_business_private.reserve_credit(u,req,60);
 bad:=false;begin perform wc_business_private.reserve_credit(u,gen_random_uuid(),41);exception when others then bad:=true;end;if not bad then raise exception 'Overcommit allowed';end if;
 perform wc_business_private.settle_credit(req,30);perform wc_business_private.settle_credit(req,30);
 if (select sum(delta_cents) from wc_business_private.credit_events where user_id=u)<>70 then raise exception 'Settlement incorrect';end if;
 update wc_business_private.payments set state='refunded' where id=pay;
 if (select sum(delta_cents) from wc_business_private.credit_events where user_id=u)<>-30 then raise exception 'Refund not reversed';end if;
 insert into wc_business_private.admins values(u);
 perform set_config('request.jwt.claim.sub',u::text,true);s:=public.pi_wc_admin_report(current_date);
 if (s->>'referrals')::int<>1 then raise exception 'Report wrong';end if;
 if not wc_business_private.quality_valid('{"sources":80,"feasibility":70,"margin":60,"liquidity":50,"automation":40,"risk_control":90,"evidence":"Synthetic example for unit test"}') or wc_business_private.quality_valid('{"sources":101}') then raise exception 'Quality validation';end if;
 g:=public.pi_assign_game(null);
 update public.pi_game_members set joined_at=now()-interval '180 days' where user_id=u and game_id=g;
 perform public.pi_wc_save_growth('Test obiettivo','Test piano',current_date+1);
 if not (public.pi_wc_my_business()->>'growth_allowed')::boolean then raise exception 'Growth not available';end if;
end $$;
rollback;
