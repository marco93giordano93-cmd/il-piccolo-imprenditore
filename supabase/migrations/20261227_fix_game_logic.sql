-- Migrazione incrementale 2026-12-27
-- Corregge la lettura dei nickname tra concorrenti e la maturazione dei redditi ricorrenti.
-- Non cancella né modifica i movimenti già registrati.

create or replace function public.pi_can_read_profile(target_user_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$
  select exists (
    select 1
    from public.pi_game_members target_member
    join public.pi_game_members current_member
      on current_member.game_id = target_member.game_id
    where target_member.user_id = target_user_id
      and current_member.user_id = auth.uid()
  );
$$;

revoke all on function public.pi_can_read_profile(uuid) from public;
grant execute on function public.pi_can_read_profile(uuid) to authenticated;

drop policy if exists "pi_profiles_read_self" on public.pi_profiles;
drop policy if exists "pi_profiles_read_game_members" on public.pi_profiles;
create policy "pi_profiles_read_game_members"
on public.pi_profiles for select to authenticated
using (user_id = auth.uid() or public.pi_can_read_profile(user_id));

create unique index if not exists pi_transactions_recurring_day_unique
on public.pi_transactions(game_id, user_id, activity_id, game_day, movement_type)
where is_recurring = true;

create or replace function public.pi_accrue_daily_income(p_game_id uuid, p_game_day integer)
returns void language plpgsql security definer set search_path = public
as $$
declare current_game_day integer;
begin
  if auth.uid() is null or not public.pi_is_game_member(p_game_id) then
    raise exception 'Non sei membro di questa partita';
  end if;
  select current_day into current_game_day
  from public.pi_games where id = p_game_id for update;
  if current_game_day is null then raise exception 'Partita non trovata'; end if;
  if current_game_day <> p_game_day then
    raise exception 'Il giorno della partita non corrisponde al giorno da maturare';
  end if;
  if p_game_day < 1 or p_game_day > 180 then raise exception 'Giorno di gioco non valido'; end if;

  insert into public.pi_transactions (
    game_id, user_id, activity_id, game_day, movement_type, amount, description, is_recurring
  )
  select a.game_id, owners.user_id, a.id, p_game_day,
    movements.movement_type, round(movements.amount * owners.percentage / 100, 2),
    movements.description, true
  from public.pi_activities a
  cross join lateral (
    select sh.user_id, sh.percentage
    from public.pi_activity_shares sh where sh.activity_id = a.id
    union all
    select a.owner_user_id, 100::numeric
    where not exists (select 1 from public.pi_activity_shares sh where sh.activity_id = a.id)
  ) owners
  cross join lateral (
    values
      ('income'::text, a.daily_gross_income, 'Reddito ricorrente: ' || a.name),
      ('expense'::text, a.daily_cost, 'Costo ricorrente: ' || a.name)
  ) as movements(movement_type, amount, description)
  where a.game_id = p_game_id and a.is_active = true
    and a.start_day <= p_game_day and movements.amount > 0
    and round(movements.amount * owners.percentage / 100, 2) > 0
  on conflict (game_id, user_id, activity_id, game_day, movement_type)
    where is_recurring = true do nothing;
end;
$$;

revoke all on function public.pi_accrue_daily_income(uuid, integer) from public;
grant execute on function public.pi_accrue_daily_income(uuid, integer) to authenticated;

drop policy if exists "pi_share_offers_insert_member" on public.pi_share_offers;
create policy "pi_share_offers_insert_member"
on public.pi_share_offers for insert to authenticated
with check (
  public.pi_is_game_member(game_id)
  and (
    (offer_type = 'owner_selling' and seller_user_id = auth.uid())
    or
    (offer_type = 'player_offering' and buyer_user_id = auth.uid()
      and exists (
        select 1 from public.pi_activities a
        where a.id = activity_id and a.game_id = pi_share_offers.game_id
          and a.owner_user_id = seller_user_id
      ))
  )
);
