-- Crediti individuali Accademia AI: schema iniziale, senza attivare pagamenti o addebiti.
create table if not exists public.pi_ai_wallets (
  user_id uuid primary key references auth.users(id) on delete cascade,
  balance_credits bigint not null default 0 check (balance_credits >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.pi_ai_requests (
  request_id uuid primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'reserved'
    check (status in ('reserved', 'completed', 'failed')),
  reserved_credits bigint not null check (reserved_credits > 0),
  charged_credits bigint not null default 0 check (charged_credits >= 0),
  error_code text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint pi_ai_requests_charge_lte_reserve
    check (charged_credits <= reserved_credits)
);

create index if not exists pi_ai_requests_user_created_idx
  on public.pi_ai_requests(user_id, created_at desc);

create table if not exists public.pi_ai_credit_ledger (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  event_type text not null
    check (event_type in ('ai_reserve', 'ai_refund', 'purchase', 'manual_adjustment')),
  amount_credits bigint not null check (amount_credits <> 0),
  balance_after bigint not null check (balance_after >= 0),
  request_id uuid references public.pi_ai_requests(request_id) on delete restrict,
  payment_reference text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create unique index if not exists pi_ai_ledger_payment_reference_uidx
  on public.pi_ai_credit_ledger(payment_reference)
  where payment_reference is not null;

create index if not exists pi_ai_ledger_user_created_idx
  on public.pi_ai_credit_ledger(user_id, created_at desc);

alter table public.pi_ai_wallets enable row level security;
alter table public.pi_ai_requests enable row level security;
alter table public.pi_ai_credit_ledger enable row level security;

drop policy if exists pi_ai_wallets_read_self on public.pi_ai_wallets;
create policy pi_ai_wallets_read_self on public.pi_ai_wallets
  for select to authenticated using (user_id = auth.uid());

drop policy if exists pi_ai_requests_read_self on public.pi_ai_requests;
create policy pi_ai_requests_read_self on public.pi_ai_requests
  for select to authenticated using (user_id = auth.uid());

drop policy if exists pi_ai_ledger_read_self on public.pi_ai_credit_ledger;
create policy pi_ai_ledger_read_self on public.pi_ai_credit_ledger
  for select to authenticated using (user_id = auth.uid());

revoke all on public.pi_ai_wallets, public.pi_ai_requests, public.pi_ai_credit_ledger
  from public, anon, authenticated;
grant select on public.pi_ai_wallets, public.pi_ai_requests, public.pi_ai_credit_ledger
  to authenticated;

create or replace function public.pi_ai_get_wallet()
returns table(balance_credits bigint)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  insert into public.pi_ai_wallets(user_id) values (v_user_id)
    on conflict (user_id) do nothing;
  return query
    select w.balance_credits from public.pi_ai_wallets w
    where w.user_id = v_user_id;
end;
$$;

create or replace function public.pi_ai_reserve_credits(
  p_user_id uuid,
  p_request_id uuid,
  p_amount bigint
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_balance bigint;
  v_existing public.pi_ai_requests%rowtype;
begin
  if p_user_id is null or p_request_id is null or p_amount is null or p_amount <= 0 then
    raise exception 'invalid_reservation' using errcode = '22023';
  end if;

  insert into public.pi_ai_wallets(user_id) values (p_user_id)
    on conflict (user_id) do nothing;
  select w.balance_credits into v_balance
    from public.pi_ai_wallets w where w.user_id = p_user_id for update;

  select r.* into v_existing from public.pi_ai_requests r
    where r.request_id = p_request_id for update;
  if found then
    if v_existing.user_id <> p_user_id then
      raise exception 'request_owner_mismatch' using errcode = '42501';
    end if;
    return jsonb_build_object(
      'ok', true, 'duplicate', true, 'status', v_existing.status,
      'reserved_credits', v_existing.reserved_credits,
      'charged_credits', v_existing.charged_credits,
      'balance_credits', v_balance
    );
  end if;

  if v_balance < p_amount then
    return jsonb_build_object('ok', false, 'error', 'insufficient_credits',
      'balance_credits', v_balance, 'required_credits', p_amount);
  end if;

  insert into public.pi_ai_requests(request_id, user_id, reserved_credits)
    values (p_request_id, p_user_id, p_amount);
  update public.pi_ai_wallets
    set balance_credits = balance_credits - p_amount, updated_at = now()
    where user_id = p_user_id returning balance_credits into v_balance;
  insert into public.pi_ai_credit_ledger(
    user_id, event_type, amount_credits, balance_after, request_id
  ) values (p_user_id, 'ai_reserve', -p_amount, v_balance, p_request_id);

  return jsonb_build_object('ok', true, 'duplicate', false,
    'status', 'reserved', 'reserved_credits', p_amount,
    'balance_credits', v_balance);
end;
$$;

create or replace function public.pi_ai_finalize_request(
  p_request_id uuid,
  p_final_status text,
  p_final_charge bigint,
  p_error_code text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_request public.pi_ai_requests%rowtype;
  v_user_id uuid;
  v_balance bigint;
  v_refund bigint;
begin
  if p_request_id is null or p_final_status is null or p_final_status not in ('completed', 'failed')
     or p_final_charge is null or p_final_charge < 0 then
    raise exception 'invalid_finalization' using errcode = '22023';
  end if;

  -- Same lock order as reserve: wallet first, then request.
  select r.user_id into v_user_id from public.pi_ai_requests r
    where r.request_id = p_request_id;
  if not found then
    raise exception 'request_not_found' using errcode = 'P0002';
  end if;
  select w.balance_credits into v_balance from public.pi_ai_wallets w
    where w.user_id = v_user_id for update;
  if not found then
    raise exception 'wallet_not_found' using errcode = 'P0002';
  end if;
  select r.* into v_request from public.pi_ai_requests r
    where r.request_id = p_request_id for update;
  if not found or v_request.user_id <> v_user_id then
    raise exception 'request_not_found' using errcode = 'P0002';
  end if;

  if v_request.status <> 'reserved' then
    return jsonb_build_object('ok', true, 'duplicate', true,
      'status', v_request.status, 'charged_credits', v_request.charged_credits,
      'balance_credits', v_balance);
  end if;

  if p_final_charge > v_request.reserved_credits
     or (p_final_status = 'failed' and p_final_charge <> 0) then
    raise exception 'invalid_final_charge' using errcode = '22023';
  end if;

  v_refund := v_request.reserved_credits - p_final_charge;
  if v_refund > 0 then
    update public.pi_ai_wallets
      set balance_credits = balance_credits + v_refund, updated_at = now()
      where user_id = v_request.user_id returning balance_credits into v_balance;
    insert into public.pi_ai_credit_ledger(
      user_id, event_type, amount_credits, balance_after, request_id, metadata
    ) values (v_request.user_id, 'ai_refund', v_refund, v_balance,
      p_request_id, jsonb_build_object('reason', case when p_final_status = 'failed'
        then 'request_failed' else 'unused_reservation' end));
  end if;

  update public.pi_ai_requests
    set status = p_final_status, charged_credits = p_final_charge,
        error_code = p_error_code, updated_at = now()
    where request_id = p_request_id;

  return jsonb_build_object('ok', true, 'duplicate', false,
    'status', p_final_status, 'charged_credits', p_final_charge,
    'refunded_credits', v_refund, 'balance_credits', v_balance);
end;
$$;

create or replace function public.pi_ai_add_credits(
  p_user_id uuid,
  p_amount bigint,
  p_payment_reference text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_balance bigint;
  v_existing public.pi_ai_credit_ledger%rowtype;
begin
  if p_user_id is null or p_amount is null or p_amount <= 0
     or p_payment_reference is null or length(trim(p_payment_reference)) = 0 then
    raise exception 'invalid_credit_purchase' using errcode = '22023';
  end if;

  insert into public.pi_ai_wallets(user_id) values (p_user_id)
    on conflict (user_id) do nothing;
  -- Serialize same-wallet purchases before looking up the payment key.
  select w.balance_credits into v_balance from public.pi_ai_wallets w
    where w.user_id = p_user_id for update;
  select l.* into v_existing from public.pi_ai_credit_ledger l
    where l.payment_reference = p_payment_reference;
  if found then
    if v_existing.user_id <> p_user_id or v_existing.amount_credits <> p_amount
       or v_existing.event_type <> 'purchase' then
      raise exception 'payment_reference_conflict' using errcode = '23505';
    end if;
    return jsonb_build_object('ok', true, 'duplicate', true,
      'balance_credits', v_balance);
  end if;

  update public.pi_ai_wallets
    set balance_credits = balance_credits + p_amount, updated_at = now()
    where user_id = p_user_id returning balance_credits into v_balance;
  insert into public.pi_ai_credit_ledger(
    user_id, event_type, amount_credits, balance_after, payment_reference
  ) values (p_user_id, 'purchase', p_amount, v_balance, p_payment_reference);

  return jsonb_build_object('ok', true, 'duplicate', false,
    'balance_credits', v_balance);
end;
$$;

revoke all on function public.pi_ai_get_wallet() from public, anon;
grant execute on function public.pi_ai_get_wallet() to authenticated;
revoke all on function public.pi_ai_reserve_credits(uuid, uuid, bigint) from public, anon, authenticated;
revoke all on function public.pi_ai_finalize_request(uuid, text, bigint, text) from public, anon, authenticated;
revoke all on function public.pi_ai_add_credits(uuid, bigint, text) from public, anon, authenticated;
grant execute on function public.pi_ai_reserve_credits(uuid, uuid, bigint) to service_role;
grant execute on function public.pi_ai_finalize_request(uuid, text, bigint, text) to service_role;
grant execute on function public.pi_ai_add_credits(uuid, bigint, text) to service_role;
