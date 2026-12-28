begin;
do $$
declare u uuid:=gen_random_uuid(); late uuid:=gen_random_uuid(); g uuid; s jsonb; fail boolean; pos uuid; k int;
begin
 if exists(select 1 from public.pi_game_members) or exists(select 1 from cf_beta_private.invites) then raise exception 'empty beta required';end if;
 update cf_beta_private.launch set opens_at=now()+interval '20 days',closes_at=now()+interval '239 days';
 if public.pi_wc_session_phase()->>'phase'<>'preopen' then raise exception 'preopen failed';end if;
 insert into auth.users(id,email,email_confirmed_at) values(u,'wc-fixture-a@example.invalid',now()),(late,'wc-fixture-b@example.invalid',now());
 insert into cf_beta_private.invites(slot,email,user_id) values(1,'wc-fixture-a@example.invalid',u),(2,'wc-fixture-b@example.invalid',late);
 perform set_config('request.jwt.claim.sub',u::text,true);
 fail:=false;begin perform public.pi_assign_game(null);exception when others then fail:=true;end;if not fail then raise exception 'preopen allowed game';end if;
 update cf_beta_private.launch set opens_at=now()-interval '39 days',closes_at=now()+interval '180 days';
 g:=public.pi_assign_game(null);
 s:=public.pi_cf_training(g,'status','{}');
 if (s->>'day')::int<>1 or (s->>'balance')::numeric<>500 then raise exception 'personal calendar';end if;
 fail:=false;begin perform public.pi_cf_training(g,'bonus_start','{}');exception when others then fail:=true;end;if not fail then raise exception 'virtual bonus permitted';end if;
 insert into public.pi_opportunity_profiles(user_id,country,budget_eur,interests) values(u,'IT',1000,array['bonus','resale']);
 if exists(select 1 from cf_academy_private.eligible('IT','bonus',0)) then raise exception 'virtual bonus eligible';end if;
 if not exists(select 1 from cf_academy_private.eligible('IT','resale',500)) or exists(select 1 from cf_academy_private.eligible('IT','resale',501)) then raise exception 'cash limit';end if;
 s:=public.pi_cf_training(g,'buy','{"title":"TEST ONLY","source":"https://example.invalid/a","comparable":"https://example.invalid/b","price":100,"costs":0,"benchmark":120,"horizon":10}');
 pos:=(s->'positions'->0->>'id')::uuid;
 s:=public.pi_cf_training(g,'offer',jsonb_build_object('id',pos,'price',120,'share',100));
 s:=public.pi_cf_training(g,'status','{}');
 if (s->>'balance')::numeric<>400 then raise exception 'NPC premature';end if;
 update cf_training_private.positions set offer_listed_at=now()-interval '3 days',reviewed_input=true,market_review_at=now() where id=pos;
 -- Deterministic probability: verify sale when date hash matches, independent of ID.
 if get_byte(decode(md5(pos::text||((now() at time zone 'Europe/Rome')::date)::text),'hex'),0)%4=0 then
 s:=public.pi_cf_training(g,'status','{}');
 if (s->>'balance')::numeric<>520 or not (s->'positions'->0->>'consumer_sale')::boolean then raise exception 'NPC settlement';end if;
 end if;
 if exists(select 1 from public.pi_transactions where game_id=g) then raise exception 'real contamination';end if;
 update cf_beta_private.launch set opens_at=now()-interval '40 days';
 perform set_config('request.jwt.claim.sub',late::text,true);
 fail:=false;begin perform public.pi_assign_game(null);exception when others then fail:=true;end;if not fail then raise exception 'day 41 admission';end if;
 perform set_config('request.jwt.claim.sub',u::text,true);
 if public.pi_assign_game(null)<>g then raise exception 'existing enrollment closed';end if;
 update public.pi_game_members set joined_at=now()-interval '30 days' where game_id=g and user_id=u;
 s:=public.pi_cf_training(g,'real','{"confirm":true,"capital":300}');
 if not (public.pi_wc_plan_eligibility()->>'pro')::boolean or (public.pi_wc_plan_eligibility()->>'ultra')::boolean then raise exception 'plan thresholds';end if;
 if not exists(select 1 from cf_academy_private.eligible('IT','bonus',10)) then raise exception 'real bonus unavailable';end if;
 raise notice 'PASS calendar, bonus exclusion, cash, NPC embargo, separation and plan eligibility';
end $$;
rollback;