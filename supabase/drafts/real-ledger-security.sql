-- CANDIDATE ONLY. Test with disposable database and multiple identities.
-- Applying this draft without matching frontend would break older clients.
begin;
alter table public.pi_transactions add column confirmation_state text not null default 'legacy'
 check (confirmation_state in ('legacy','pending','confirmed'));
alter table public.pi_transactions alter column confirmation_state set default 'pending';

-- No direct transaction mutation by clients. Historical rows are preserved.
revoke insert,update,delete on public.pi_transactions from public,anon,authenticated;
revoke execute on function public.pi_accrue_daily_income(uuid,integer) from public,anon,authenticated;
-- Trigger entry points not intended as API.
revoke execute on function public.pi_create_owner_membership() from public,anon,authenticated;
revoke execute on function public.add_game_creator_as_member() from public,anon,authenticated;
revoke execute on function public.handle_new_user() from public,anon,authenticated;
revoke execute on function public.pi_is_game_member(uuid) from public,anon;
grant execute on function public.pi_is_game_member(uuid) to authenticated;
revoke execute on function public.is_game_member(uuid) from public,anon;
grant execute on function public.is_game_member(uuid) to authenticated;

-- Private transaction details: only the owner. Competitor totals via aggregate RPC.
drop policy pi_transactions_read_members on public.pi_transactions;
create policy pi_transactions_read_self on public.pi_transactions for select to authenticated
using (user_id=(select auth.uid()) and public.pi_is_game_member(game_id));

-- Audit records exclude descriptions and payment details. Clients cannot rewrite them.
create table public.pi_cf_ledger_audit (
 id bigint generated always as identity primary key,
 transaction_id uuid not null, player_id uuid not null, changed_by uuid,
 occurred_at timestamptz not null default now(), operation text not null,
 previous_state text, next_state text not null
);
alter table public.pi_cf_ledger_audit enable row level security;
revoke all on public.pi_cf_ledger_audit from public,anon,authenticated;
grant select on public.pi_cf_ledger_audit to authenticated;
create policy pi_cf_audit_self on public.pi_cf_ledger_audit for select to authenticated
using(player_id=(select auth.uid()));
create or replace function public.pi_cf_audit_trigger() returns trigger
 language plpgsql security definer set search_path='' as $$
begin
 insert into public.pi_cf_ledger_audit(transaction_id,player_id,changed_by,operation,previous_state,next_state)
 values(new.id,new.user_id,auth.uid(),tg_op,case when tg_op='UPDATE' then old.confirmation_state end,new.confirmation_state);
 return new;
end $$;
revoke all on function public.pi_cf_audit_trigger() from public,anon,authenticated;
create trigger pi_cf_audit after insert or update on public.pi_transactions
 for each row execute function public.pi_cf_audit_trigger();

-- Only explicit declarations by a signed-in game member; server sets user/day.
-- UUID request key guards against replays of the same request.
create function public.pi_cf_record(p_game_id uuid,p_request_id uuid,p_type text,p_amount numeric,
 p_description text,p_activity_id uuid,p_recurring boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); d integer; existing public.pi_transactions%rowtype;
begin
 if u is null or not public.pi_is_game_member(p_game_id) then raise exception 'Access denied' using errcode='42501';end if;
 if p_request_id is null or p_type is null or p_type not in ('income','expense')
 or p_amount is null or p_amount<=0 or p_amount>100000000 or round(p_amount,2)<>p_amount
 or p_description is null or length(btrim(p_description)) not between 1 and 500
 or p_recurring is null then raise exception 'Invalid movement' using errcode='22023';end if;
 select current_day into d from public.pi_games where id=p_game_id and status<>'finished' for update;
 if d is null or d not between 1 and 180 then raise exception 'Game unavailable';end if;
 if p_activity_id is not null and not exists(
 select 1 from public.pi_activities a where a.id=p_activity_id and a.game_id=p_game_id
 and (a.owner_user_id=u or exists(select 1 from public.pi_activity_shares s where s.activity_id=a.id and s.user_id=u and s.percentage>0))
 ) then raise exception 'Invalid activity' using errcode='42501';end if;
 insert into public.pi_transactions(id,game_id,user_id,activity_id,game_day,movement_type,amount,description,is_recurring,confirmation_state)
 values(p_request_id,p_game_id,u,p_activity_id,d,p_type,p_amount,btrim(p_description),p_recurring,'confirmed')
 on conflict(id) do nothing;
 select * into existing from public.pi_transactions where id=p_request_id;
 if existing.user_id is distinct from u or existing.game_id is distinct from p_game_id
 or existing.amount is distinct from p_amount or existing.movement_type is distinct from p_type
 or existing.activity_id is distinct from p_activity_id or existing.description is distinct from btrim(p_description)
 or existing.is_recurring is distinct from p_recurring or existing.confirmation_state<>'confirmed'
 then raise exception 'Conflicting request' using errcode='23505';end if;
 return p_request_id;
end $$;
revoke all on function public.pi_cf_record(uuid,uuid,text,numeric,text,uuid,boolean) from public,anon,authenticated;
grant execute on function public.pi_cf_record(uuid,uuid,text,numeric,text,uuid,boolean) to authenticated;

create function public.pi_cf_confirm(p_id uuid) returns uuid
 language plpgsql security definer set search_path='' as $$
declare r public.pi_transactions%rowtype;
begin
 if auth.uid() is null then raise exception 'Access denied' using errcode='42501';end if;
 select * into r from public.pi_transactions where id=p_id and user_id=auth.uid() for update;
 if not found or not public.pi_is_game_member(r.game_id) then raise exception 'Access denied' using errcode='42501';end if;
 if r.amount<=0 or r.movement_type not in('income','expense') then raise exception 'Invalid movement';end if;
 if r.confirmation_state<>'confirmed' then
 update public.pi_transactions set confirmation_state='confirmed' where id=p_id;
 end if;
 return p_id;
end $$;
revoke all on function public.pi_cf_confirm(uuid) from public,anon,authenticated;
grant execute on function public.pi_cf_confirm(uuid) to authenticated;

-- Marketplace transfers need a separate two-party confirmation flow. Freeze mutations
-- on the upgraded schema until that flow has passed staging; existing records preserved.
revoke execute on function public.pi_accept_share_offer(uuid) from public,anon,authenticated;
revoke insert,update,delete on public.pi_share_offers from public,anon,authenticated;
revoke insert,update,delete on public.pi_partnerships from public,anon,authenticated;

-- Automatic assignment, preserving an existing active membership. All entry
-- routes use one server-side lock so clients cannot exceed the 100-member cap.
revoke insert on public.pi_games from public,anon,authenticated;
revoke insert,update,delete on public.pi_game_members from public,anon,authenticated;
revoke execute on function public.pi_join_game(text) from public,anon,authenticated;
create function public.pi_assign_game(p_preferred_game_id uuid default null) returns uuid
 language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); target uuid;
begin
 if u is null or not exists(select 1 from auth.users a where a.id=u and a.email_confirmed_at is not null)
 then raise exception 'Confirmed email required' using errcode='42501';end if;
 perform pg_catalog.pg_advisory_xact_lock(61928401);
 select g.id into target from public.pi_games g
 join public.pi_game_members m on m.game_id=g.id and m.user_id=u
 where g.status in('waiting','active') order by (g.id=p_preferred_game_id) desc nulls last,g.created_at,g.id limit 1;
 if found then return target;end if;
 select g.id into target from public.pi_games g where g.status in('waiting','active')
 and (select count(*) from public.pi_game_members m where m.game_id=g.id)<100
 order by g.created_at,g.id limit 1;
 if target is null then
 insert into public.pi_games(code,name,owner_id,status,current_day,starting_capital)
 values(replace(pg_catalog.gen_random_uuid()::text,'-',''),'Capital Forge',u,'active',1,500)
 returning id into target;
 end if;
 insert into public.pi_game_members(game_id,user_id,role) values(target,u,'player')
 on conflict(game_id,user_id) do nothing;
 return target;
end $$;
revoke all on function public.pi_assign_game(uuid) from public,anon,authenticated;
grant execute on function public.pi_assign_game(uuid) to authenticated;

-- No owner can manipulate starting capital or day with arbitrary direct UPDATE.
revoke update on public.pi_games from public,anon,authenticated;
create function public.pi_cf_advance_day(p_game_id uuid,p_expected_day integer) returns integer
 language plpgsql security definer set search_path='' as $$
declare next_day integer;
begin
 if auth.uid() is null then raise exception 'Access denied' using errcode='42501';end if;
 update public.pi_games set current_day=current_day+1
 where id=p_game_id and owner_id=auth.uid() and current_day=p_expected_day
 and current_day between 1 and 179 and status<>'finished'
 returning current_day into next_day;
 if next_day is null then raise exception 'Not authorized or outdated day' using errcode='42501';end if;
 return next_day;
end $$;
revoke all on function public.pi_cf_advance_day(uuid,integer) from public,anon,authenticated;
grant execute on function public.pi_cf_advance_day(uuid,integer) to authenticated;

create function public.pi_cf_score_inputs(p_game_id uuid)
 returns table(player_id uuid,game_month integer,actual_net numeric,recurring_net numeric)
 language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.pi_is_game_member(p_game_id) then raise exception 'Access denied' using errcode='42501';end if;
 return query select t.user_id,((t.game_day-1)/30+1),
 sum(case when t.movement_type='income' then t.amount else -t.amount end),
 sum(case when not t.is_recurring then 0 when t.movement_type='income' then t.amount else -t.amount end)
 from public.pi_transactions t join public.pi_games g on g.id=t.game_id
 where t.game_id=p_game_id and t.confirmation_state='confirmed' and t.game_day between 1 and g.current_day
 group by t.user_id,((t.game_day-1)/30+1);
end $$;
revoke all on function public.pi_cf_score_inputs(uuid) from public,anon,authenticated;
grant execute on function public.pi_cf_score_inputs(uuid) to authenticated;
commit;
