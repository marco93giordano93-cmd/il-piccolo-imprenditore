-- Assegnazione automatica alle partite con limite rigoroso di 100 partecipanti.
-- La funzione serializza le assegnazioni, così due accessi simultanei non superano il limite.

begin;

create or replace function public.pi_assign_game(p_preferred_game_id uuid default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid;
  v_game_id uuid;
  v_game_number bigint;
  v_code text;
  v_attempt integer := 0;
  v_email_confirmed boolean := false;
begin
  v_user_id := auth.uid();
  if v_user_id is null then
    raise exception 'Devi effettuare l’accesso per entrare in una partita.';
  end if;

  select (u.email_confirmed_at is not null)
    into v_email_confirmed
  from auth.users as u
  where u.id = v_user_id;

  if not coalesce(v_email_confirmed, false) then
    raise exception 'Conferma il tuo indirizzo email prima di entrare in una partita.';
  end if;

  -- Un unico lock globale rende atomico il controllo dei posti e l'assegnazione.
  perform pg_catalog.pg_advisory_xact_lock(1732050807, 100);

  -- Se il browser ricorda una partita a cui l'utente appartiene, la mantiene.
  if p_preferred_game_id is not null then
    select m.game_id
      into v_game_id
    from public.pi_game_members as m
    join public.pi_games as g on g.id = m.game_id
    where m.user_id = v_user_id
      and m.game_id = p_preferred_game_id
      and g.status in ('waiting', 'active')
    limit 1;

    if v_game_id is not null then
      return v_game_id;
    end if;
  end if;

  -- Altrimenti mantiene la sua assegnazione attiva più vecchia, se esiste.
  select m.game_id
    into v_game_id
  from public.pi_game_members as m
  join public.pi_games as g on g.id = m.game_id
  where m.user_id = v_user_id
    and g.status in ('waiting', 'active')
  order by m.joined_at desc, g.created_at desc
  limit 1;

  if v_game_id is not null then
    return v_game_id;
  end if;

  -- Assegna il primo tavolo non terminato che abbia ancora posti disponibili.
  select g.id
    into v_game_id
  from public.pi_games as g
  left join public.pi_game_members as m on m.game_id = g.id
  where g.status in ('waiting', 'active')
  group by g.id, g.created_at
  having count(m.user_id) < 100
  order by g.created_at asc, g.id asc
  limit 1;

  if v_game_id is not null then
    insert into public.pi_game_members (game_id, user_id, role)
    select v_game_id, v_user_id,
           case when g.owner_id = v_user_id then 'owner' else 'player' end
    from public.pi_games as g
    where g.id = v_game_id
    on conflict (game_id, user_id) do nothing;
    return v_game_id;
  end if;

  -- Tutte le partite disponibili sono piene: crea un nuovo tavolo indipendente.
  select count(*) + 1 into v_game_number from public.pi_games;

  loop
    v_attempt := v_attempt + 1;
    v_code := pg_catalog.upper(pg_catalog.substr(pg_catalog.md5(pg_catalog.gen_random_uuid()::text), 1, 8));

    insert into public.pi_games (code, name, owner_id)
    values (v_code, 'Il Piccolo Imprenditore — Partita ' || v_game_number::text, v_user_id)
    on conflict (code) do nothing
    returning id into v_game_id;

    exit when v_game_id is not null or v_attempt >= 5;
  end loop;

  if v_game_id is null then
    raise exception 'Non è stato possibile creare una nuova partita. Riprova.';
  end if;

  -- Il trigger pi_game_owner_membership registra automaticamente il creatore come owner.
  return v_game_id;
end;
$function$;

revoke all on function public.pi_assign_game(uuid) from public;
revoke all on function public.pi_assign_game(uuid) from anon;
grant execute on function public.pi_assign_game(uuid) to authenticated;

-- Disattiva il vecchio ingresso tramite codice: non deve restare un percorso alternativo.
revoke all on function public.pi_join_game(text) from public;
revoke all on function public.pi_join_game(text) from anon;
revoke all on function public.pi_join_game(text) from authenticated;

-- Le partite possono essere create soltanto dalla funzione controllata qui sopra.
drop policy if exists pi_games_create_owner on public.pi_games;
revoke insert on public.pi_games from authenticated;

commit;
