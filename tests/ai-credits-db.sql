-- Run ONLY against a disposable test Supabase database after the migration:
-- psql "$TEST_DATABASE_URL" -v ON_ERROR_STOP=1 -f tests/ai-credits-db.sql
-- Requires a test database administrator; all fixture data is rolled back.
begin;
do $$
declare
  u uuid := gen_random_uuid();
  other_user uuid := gen_random_uuid();
  r uuid := gen_random_uuid();
  failed_request uuid := gen_random_uuid();
  insufficient uuid := gen_random_uuid();
  payment text := 'test-' || gen_random_uuid()::text;
  result jsonb;
  actual bigint;
begin
  insert into auth.users(id) values (u), (other_user);
  result := public.pi_ai_add_credits(u, 100, payment);
  if result->>'balance_credits' is distinct from '100' then
    raise exception 'purchase did not credit 100: %', result;
  end if;
  result := public.pi_ai_add_credits(u, 100, payment);
  if result->>'duplicate' is distinct from 'true'
      or result->>'balance_credits' is distinct from '100' then
    raise exception 'duplicate purchase changed balance: %', result;
  end if;
  begin
    perform public.pi_ai_add_credits(other_user, 100, payment);
    raise exception 'other user reused a payment reference';
  exception when unique_violation then null;
  end;
  result := public.pi_ai_reserve_credits(u, r, 80);
  if result->>'balance_credits' is distinct from '20' then
    raise exception 'reservation did not hold credits: %', result;
  end if;
  result := public.pi_ai_reserve_credits(u, r, 80);
  if result->>'duplicate' is distinct from 'true'
      or result->>'balance_credits' is distinct from '20' then
    raise exception 'duplicate reservation changed balance: %', result;
  end if;
  result := public.pi_ai_reserve_credits(u, insufficient, 21);
  if result->>'error' is distinct from 'insufficient_credits' then
    raise exception 'insufficient credits accepted: %', result;
  end if;
  begin
    perform public.pi_ai_reserve_credits(other_user, r, 80);
    raise exception 'other user reused a request ID';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.pi_ai_finalize_request(r, 'completed', 81, null);
    raise exception 'charge above reservation accepted';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.pi_ai_finalize_request(r, null, 0, null);
    raise exception 'null status accepted';
  exception when invalid_parameter_value then null;
  end;
  result := public.pi_ai_finalize_request(r, 'completed', 30, null);
  if result->>'balance_credits' is distinct from '70'
      or result->>'refunded_credits' is distinct from '50' then
    raise exception 'incorrect finalization: %', result;
  end if;
  result := public.pi_ai_finalize_request(r, 'completed', 30, null);
  if result->>'duplicate' is distinct from 'true'
      or result->>'balance_credits' is distinct from '70' then
    raise exception 'duplicate finalization changed balance: %', result;
  end if;
  perform public.pi_ai_reserve_credits(u, failed_request, 40);
  result := public.pi_ai_finalize_request(failed_request, 'failed', 0, 'test_error');
  if result->>'balance_credits' is distinct from '70'
      or result->>'refunded_credits' is distinct from '40' then
    raise exception 'failed request not refunded: %', result;
  end if;
  select coalesce(sum(amount_credits),0) into actual
    from public.pi_ai_credit_ledger where user_id=u;
  if actual <> 70 then raise exception 'ledger mismatch: %', actual; end if;
  if has_function_privilege('authenticated','public.pi_ai_add_credits(uuid,bigint,text)','EXECUTE')
    or has_function_privilege('authenticated','public.pi_ai_reserve_credits(uuid,uuid,bigint)','EXECUTE')
    or has_function_privilege('authenticated','public.pi_ai_finalize_request(uuid,text,bigint,text)','EXECUTE')
    or has_table_privilege('authenticated','public.pi_ai_wallets','UPDATE')
    or has_table_privilege('authenticated','public.pi_ai_credit_ledger','INSERT') then
    raise exception 'client may modify trusted accounting data';
  end if;
  raise notice 'AI credit database checks passed';
end;
$$;
rollback;
