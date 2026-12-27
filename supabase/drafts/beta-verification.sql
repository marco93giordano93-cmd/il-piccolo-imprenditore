-- Disposable identities, no emails sent; transaction rolls back every record.
begin;
insert into auth.users(id,email,aud,role,email_confirmed_at,created_at,updated_at)
select md5('cf-isolated-beta-check-'||n)::uuid,'cf-test-'||n||'@example.invalid','authenticated','authenticated',now(),now(),now()
from generate_series(1,11) n;
insert into cf_beta_private.invites(slot,email)
select n,'cf-test-'||n||'@example.invalid' from generate_series(1,10) n;
do $$
declare u uuid:=md5('cf-isolated-beta-check-1')::uuid;
begin
 if cf_beta_private.invited(u) then raise exception 'Unscheduled beta allowed access';end if;
 if has_function_privilege('anon','public.pi_assign_game(uuid)','EXECUTE') then raise exception 'Anon can assign game';end if;
 if has_function_privilege('authenticated','public.pi_cf_reserve_question(uuid,uuid)','EXECUTE') then raise exception 'Client can reserve as another user';end if;
end $$;
update cf_beta_private.launch set opens_at=now()-interval '1 hour',closes_at=now()+interval '30 days';
do $$
declare n integer; u uuid; g uuid; first_game uuid; q record; request_id uuid; tx uuid;
begin
 for n in 1..10 loop
  u:=md5('cf-isolated-beta-check-'||n)::uuid;
  perform set_config('request.jwt.claim.sub',u::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated')::text,true);
  execute 'set local role authenticated';
  g:=public.pi_assign_game(null);
  if n=1 then first_game:=g; elsif first_game<>g then raise exception 'More than one game created';end if;
  if public.pi_assign_game(null)<>g then raise exception 'Assignment not idempotent';end if;
  if n=1 then
   tx:=gen_random_uuid();
   if public.pi_cf_record(g,tx,'income',20,'Test ledger',null,false)<>tx then raise exception 'Ledger not recorded';end if;
   if public.pi_cf_record(g,tx,'income',20,'Test ledger',null,false)<>tx then raise exception 'Ledger retry failed';end if;
  elsif exists(select 1 from public.pi_transactions where id=tx) then raise exception 'Ledger privacy violation';end if;
  execute 'reset role';
 end loop;
 if (select count(*) from public.pi_game_members)<>10 then raise exception 'Membership count wrong';end if;
 if (select count(*) from public.pi_transactions)<>1 then raise exception 'Duplicate ledger';end if;
 u:=md5('cf-isolated-beta-check-11')::uuid;
 perform set_config('request.jwt.claim.sub',u::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated')::text,true);
 execute 'set local role authenticated';
 begin
  perform public.pi_assign_game(null);
  raise exception 'Non-invited account admitted';
 exception when insufficient_privilege then null;
 end;
 if exists(select 1 from public.pi_games) then raise exception 'Outsider can read game';end if;
 execute 'reset role';
 u:=md5('cf-isolated-beta-check-1')::uuid;
 execute 'set local role service_role';
 for n in 1..10 loop
  request_id:=gen_random_uuid();
  select * into q from public.pi_cf_reserve_question(u,request_id);
  if q.accepted is distinct from true or q.remaining<>10-n then raise exception 'Quota calculation failed';end if;
 end loop;
 select * into q from public.pi_cf_reserve_question(u,gen_random_uuid());
 if q.accepted is distinct from false or q.remaining<>0 then raise exception 'Quota exceeded';end if;
 execute 'reset role';
end $$;
select 'PASS: closed launch, ten invites, outsider blocked, private transactions, idempotency, question quota' as verification;
rollback;
