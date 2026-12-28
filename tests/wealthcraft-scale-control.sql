begin;
do $$
declare u uuid:=gen_random_uuid();v uuid:=gen_random_uuid(); s uuid; t uuid; report jsonb; bad boolean; req uuid:=gen_random_uuid(); d date:=(now() at time zone 'Europe/Rome')::date;
begin
 if exists(select 1 from wc_business_private.admins) or exists(select 1 from wc_business_private.scale_sessions) then raise exception 'Fixture requires empty admin and scale data';end if;
 insert into auth.users(id,email,email_confirmed_at) values(u,'wc-scale-a@example.invalid',now()),(v,'wc-scale-b@example.invalid',now());
 perform set_config('request.jwt.claim.sub',v::text,true);
 bad:=false;begin perform public.pi_wc_control_report(d);exception when insufficient_privilege then bad:=true;end;if not bad then raise exception 'Unauthorized read';end if;
 bad:=false;begin perform public.pi_wc_record_control_expense(req,d,'hosting',100,'test fixture');exception when insufficient_privilege then bad:=true;end;if not bad then raise exception 'Unauthorized expense write';end if;
 bad:=false;begin perform wc_business_private.allocate_scale_seat(v,d);exception when insufficient_privilege then bad:=true;end;if not bad then raise exception 'Commercial allocator active';end if;
 insert into wc_business_private.admins values(u);perform set_config('request.jwt.claim.sub',u::text,true);
 perform public.pi_wc_record_control_expense(req,d,'hosting',1234,'synthetic expense');
 bad:=false;begin perform public.pi_wc_record_control_expense(req,d,'hosting',1234,'synthetic expense');exception when unique_violation then bad:=true;end;if not bad then raise exception 'Duplicate ledger';end if;
 report:=public.pi_wc_control_report(d);
 if (report->>'operating_expenses_cents')::bigint<>1234 or (report->>'admin_rule_cents')::bigint<>0 or (report->>'commercial_enabled')::boolean then raise exception 'Unexpected report %',report;end if;
 if wc_business_private.admin_compensation(499,9000000)<>0 or wc_business_private.admin_compensation(500,1000)<>80000 or wc_business_private.admin_compensation(500,1500000)<>150000 or wc_business_private.admin_compensation(500,9000000)<>250000 then raise exception 'Compensation';end if;
 if wc_business_private.alert_level(69,100)<>'normal' or wc_business_private.alert_level(70,100)<>'watch' or wc_business_private.alert_level(85,100)<>'high' or wc_business_private.alert_level(95,100)<>'critical' then raise exception 'Threshold';end if;
 -- All changes remain inside this rolled-back transaction. No payment or provider called.
 update wc_business_private.settings set commercial_enabled=true;
 s:=wc_business_private.allocate_scale_seat(u,d);t:=wc_business_private.allocate_scale_seat(v,d);
 if s is null or s<>t or (select opens_on from wc_business_private.scale_sessions where id=s)<>d+30 then raise exception 'Preopening';end if;
 if (select count(*) from wc_business_private.scale_members where session_id=s)<>2 or (select play_starts_on from wc_business_private.scale_members where user_id=u)<>d+30 then raise exception 'Preopening membership';end if;
 if wc_business_private.allocate_scale_seat(u,d)<>s then raise exception 'Duplicate seat';end if;
end $$;
rollback;
