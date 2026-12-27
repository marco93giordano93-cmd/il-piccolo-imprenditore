-- Candidate for isolated CAPITAL FORGE beta. Not applied to the live database.
begin;
create schema if not exists cf_quota_private;
revoke all on schema cf_quota_private from public,anon,authenticated;
grant usage on schema cf_quota_private to authenticated,service_role;

create table public.pi_cf_daily_questions (
 user_id uuid not null references auth.users(id) on delete cascade,
 usage_day date not null,
 used integer not null default 0 check(used between 0 and 10),
 primary key(user_id,usage_day)
);
create table public.pi_cf_question_requests (
 request_id uuid primary key,
 user_id uuid not null references auth.users(id) on delete cascade,
 usage_day date not null,
 created_at timestamptz not null default now()
);
alter table public.pi_cf_daily_questions enable row level security;
alter table public.pi_cf_question_requests enable row level security;
revoke all on public.pi_cf_daily_questions,public.pi_cf_question_requests from public,anon,authenticated,service_role;
grant select on public.pi_cf_daily_questions to authenticated;
create policy beta_question_count_self on public.pi_cf_daily_questions for select to authenticated using(user_id=(select auth.uid()));

-- Explicit server timezone. Client clocks do not determine the new allowance.
create function public.pi_cf_question_quota()
returns table(daily_limit integer, remaining integer, resets_at timestamptz)
language sql stable security invoker set search_path='' as $$
 select 10,10-coalesce((select used from public.pi_cf_daily_questions
 where user_id=auth.uid() and usage_day=(now() at time zone 'Europe/Rome')::date),0),
 (((now() at time zone 'Europe/Rome')::date+1)::timestamp at time zone 'Europe/Rome')
 where auth.uid() is not null
$$;
revoke all on function public.pi_cf_question_quota() from public,anon,authenticated;
grant execute on function public.pi_cf_question_quota() to authenticated;

-- Called solely by the server after it has validated the user's session.
-- Each accepted request consumes one slot; ambiguous network retries are not free.
-- The locked row prevents two devices from consuming the same last slot.
create function cf_quota_private.reserve(p_user uuid,p_request uuid)
returns table(accepted boolean,remaining integer,reason text)
language plpgsql security definer set search_path='' as $$
declare d date:=(clock_timestamp() at time zone 'Europe/Rome')::date; n integer;
begin
 if p_user is null or p_request is null or not exists(
  select 1 from auth.users u where u.id=p_user and u.email_confirmed_at is not null
 ) or not exists(select 1 from public.pi_game_members m join public.pi_games g on g.id=m.game_id
  where m.user_id=p_user and g.status in ('active','waiting'))
 then raise exception 'Access denied' using errcode='42501';end if;
 insert into public.pi_cf_daily_questions(user_id,usage_day,used) values(p_user,d,0)
 on conflict(user_id,usage_day) do nothing;
 select used into n from public.pi_cf_daily_questions where user_id=p_user and usage_day=d for update;
 if n>=10 then return query select false,0,'daily_limit'::text;return;end if;
 insert into public.pi_cf_question_requests(request_id,user_id,usage_day) values(p_request,p_user,d)
 on conflict(request_id) do nothing;
 if not found then return query select false,10-n,'duplicate'::text;return;end if;
 update public.pi_cf_daily_questions set used=used+1 where user_id=p_user and usage_day=d;
 return query select true,9-n,'reserved'::text;
end $$;
revoke all on function cf_quota_private.reserve(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function cf_quota_private.reserve(uuid,uuid) to service_role;
create function public.pi_cf_reserve_question(p_user uuid,p_request uuid)
returns table(accepted boolean,remaining integer,reason text)
language sql security invoker set search_path='' as $$
 select * from cf_quota_private.reserve(p_user,p_request)
$$;
revoke all on function public.pi_cf_reserve_question(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.pi_cf_reserve_question(uuid,uuid) to service_role;
commit;
