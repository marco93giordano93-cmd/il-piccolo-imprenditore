-- Capital Forge: private, server-authoritative training ledger.
create schema if not exists cf_training_private;
revoke all on schema cf_training_private from public, anon, authenticated;
grant usage on schema cf_training_private to authenticated;
create table cf_training_private.players (
 game_id uuid not null references public.pi_games(id),
 user_id uuid not null references auth.users(id),
 real_at timestamptz,
 balance numeric(16,2) not null default 500 check(balance >= 0),
 completed integer[] not null default '{}',
 primary key(game_id,user_id)
);
create table cf_training_private.positions (
 id uuid primary key default gen_random_uuid(),
 game_id uuid not null, user_id uuid not null,
 title text not null check(length(title) between 1 and 120),
 source_url text not null, comparable_url text not null,
 opportunity_id uuid references public.pi_opportunities(id),
 price numeric(16,2) not null check(price>0),
 costs numeric(16,2) not null check(costs>=0),
 benchmark numeric(16,2) not null check(benchmark>=0),
 horizon integer not null check(horizon between 1 and 180),
 opened_at timestamptz not null default now(), closed_at timestamptz,
 outcome numeric(16,2), status text not null default 'open' check(status in ('open','closed','transferred')),
 offer_price numeric(16,2) check(offer_price>=0),
 foreign key(game_id,user_id) references cf_training_private.players(game_id,user_id)
);
create table cf_training_private.movements(
 id uuid primary key default gen_random_uuid(),game_id uuid not null,user_id uuid not null,
 position_id uuid references cf_training_private.positions(id),kind text not null,
 amount numeric(16,2) not null,created_at timestamptz not null default now(),
 foreign key(game_id,user_id) references cf_training_private.players(game_id,user_id)
);
create table cf_training_private.collaborations(
 id uuid primary key default gen_random_uuid(),game_id uuid not null,
 proposer uuid not null,partner uuid not null,
 position_id uuid not null references cf_training_private.positions(id),
 share numeric(5,2) not null check(share>0 and share<100),
 terms text not null check(length(terms) between 1 and 400),
 status text not null default 'pending' check(status in ('pending','accepted','rejected')),
 created_at timestamptz not null default now(),
 foreign key(game_id,proposer) references cf_training_private.players(game_id,user_id),
 foreign key(game_id,partner) references cf_training_private.players(game_id,user_id),
 check(proposer<>partner)
);
create table cf_training_private.reviews(
 game_id uuid not null,user_id uuid not null,position_id uuid not null references cf_training_private.positions(id),
 lesson text not null check(length(lesson) between 1 and 500),created_at timestamptz not null default now(),
 primary key(game_id,user_id,position_id),foreign key(game_id,user_id) references cf_training_private.players(game_id,user_id)
);
alter table cf_training_private.players enable row level security;
alter table cf_training_private.positions enable row level security;
alter table cf_training_private.movements enable row level security;
alter table cf_training_private.collaborations enable row level security;
alter table cf_training_private.reviews enable row level security;
revoke all on all tables in schema cf_training_private from public, anon, authenticated;

create function cf_training_private.day_for(p_game uuid,p_user uuid) returns integer
language sql stable set search_path='' as $$
 select greatest(1,least(181,1+((now() at time zone 'Europe/Rome')::date-(m.joined_at at time zone 'Europe/Rome')::date)))
 from public.pi_game_members m where game_id=p_game and user_id=p_user
$$;
create function cf_training_private.cohort_day(p_game uuid) returns integer
language sql stable set search_path='' as $$
 select greatest(1,least(180,1+((now() at time zone 'Europe/Rome')::date-(g.created_at at time zone 'Europe/Rome')::date)))
 from public.pi_games g where g.id=p_game
$$;
create function cf_training_private.real_allowed(p_game uuid,p_user uuid) returns boolean
language sql stable set search_path='' as $$
 select coalesce(p_user is not null and cf_beta_private.invited(p_user) and exists(
 select 1 from cf_training_private.players p join public.pi_games g on g.id=p.game_id
 where p.game_id=p_game and p.user_id=p_user and p.real_at is not null
 and cf_training_private.day_for(p_game,p_user) between 31 and 180 and g.status='active'
 and (now() at time zone 'Europe/Rome')::date-(g.created_at at time zone 'Europe/Rome')::date<180),false)
$$;
create function cf_training_private.url_ok(s text) returns boolean language sql immutable set search_path='' as $$
 select coalesce(length(s) between 12 and 1500 and s ~ '^https://[A-Za-z0-9][A-Za-z0-9.-]*\.[A-Za-z]{2,}([/:?#][^[:space:]]*)?$' and s !~ '[[:space:]\\]',false)
$$;
-- All writes serialized per beta cohort; no browser can assign balances or dates.
create function cf_training_private.api(p_game uuid,p_action text,p_data jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); day_no int; game_day int; a cf_training_private.players%rowtype;
 pos cf_training_private.positions%rowtype; other cf_training_private.players%rowtype;
 coll cf_training_private.collaborations%rowtype; off public.pi_opportunities%rowtype;
 x numeric; y numeric; z numeric; h integer; label text; src text; cmp text; oid uuid; target uuid;
 mid uuid; v_outcome numeric; scenario text; buy_id uuid; ceiling numeric; rating int; m integer;
begin
 if u is null or not cf_beta_private.member(p_game) then raise exception 'Accesso beta richiesto' using errcode='42501';end if;
 if jsonb_typeof(p_data)<>'object' or length(p_data::text)>10000 then raise exception 'Dati non validi';end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_game::text,0));
 day_no:=cf_training_private.day_for(p_game,u);
 game_day:=cf_training_private.cohort_day(p_game);
 if day_no is null then raise exception 'Partita non trovata';end if;
 update public.pi_games set current_day=game_day where id=p_game and current_day is distinct from game_day and status='active';
 insert into cf_training_private.players(game_id,user_id) values(p_game,u) on conflict do nothing;
 select * into a from cf_training_private.players where game_id=p_game and user_id=u for update;
 if p_action='real' then
   if day_no not between 31 and 180 or p_data->>'confirm' is distinct from 'true' or not exists(select 1 from public.pi_games g where g.id=p_game and g.status='active' and (now() at time zone 'Europe/Rome')::date-(g.created_at at time zone 'Europe/Rome')::date<180) then raise exception 'La modalità reale si sblocca dopo 30 giorni, su scelta esplicita.';end if;
   update cf_training_private.players set real_at=coalesce(real_at,now()) where game_id=p_game and user_id=u;
   update cf_training_private.positions set offer_price=null where game_id=p_game and user_id=u;
 elsif p_action<>'status' then
   if a.real_at is not null or day_no>180 or not exists(select 1 from public.pi_games g where g.id=p_game and g.status='active' and (now() at time zone 'Europe/Rome')::date-(g.created_at at time zone 'Europe/Rome')::date<180) then raise exception 'Sessione virtuale conclusa';end if;
   if p_action='buy' then
     label:=btrim(p_data->>'title');src:=p_data->>'source';cmp:=p_data->>'comparable';x:=(p_data->>'price')::numeric;y:=(p_data->>'costs')::numeric;z:=(p_data->>'benchmark')::numeric;h:=(p_data->>'horizon')::integer;oid:=nullif(p_data->>'opportunity_id','')::uuid;
     if label is null or length(label) not between 1 and 120 or not cf_training_private.url_ok(src) or not cf_training_private.url_ok(cmp) or src=cmp or x is null or y is null or z is null or h is null or x not between .01 and 1000000 or y not between 0 and 1000000 or z not between 0 and 1000000 or round(x,2)<>x or round(y,2)<>y or round(z,2)<>z or h not between 1 and 180 or x+y>a.balance then raise exception 'Dati, fonti o capitale virtuale non validi';end if;
     if oid is not null then
       select o.* into off from public.pi_opportunities o join public.pi_opportunity_deliveries d on d.opportunity_id=o.id and d.user_id=u where o.id=oid and cf_opportunity_private.market_state(o.market_status,o.recheck_at,o.verified_deadline)='available';
       if not found or src<>off.source_url then raise exception 'Fonte del radar non disponibile; aggiornare la scheda';end if;
     end if;
     if (select count(*) from cf_training_private.positions where game_id=p_game and user_id=u)>=300 then raise exception 'Limite posizioni beta raggiunto';end if;
     insert into cf_training_private.positions(game_id,user_id,title,source_url,comparable_url,opportunity_id,price,costs,benchmark,horizon) values(p_game,u,label,src,cmp,oid,x,y,z,h) returning id into mid;
     update cf_training_private.players set balance=balance-x-y where game_id=p_game and user_id=u;
     insert into cf_training_private.movements(game_id,user_id,position_id,kind,amount) values(p_game,u,mid,'acquisto virtuale',-x-y);
   elsif p_action in ('close','offer','withdraw','delegate','review','collaborate') then
     mid:=(p_data->>'id')::uuid;
     select * into pos from cf_training_private.positions where id=mid and game_id=p_game and user_id=u for update;
     if not found then raise exception 'Posizione non tua';end if;
     if p_action='review' then
       label:=btrim(p_data->>'lesson');
       if pos.status='open' or label is null or length(label) not between 1 and 500 then raise exception 'Scrivi una riflessione su un esito concluso';end if;
       insert into cf_training_private.reviews(game_id,user_id,position_id,lesson) values(p_game,u,mid,label) on conflict(game_id,user_id,position_id) do update set lesson=excluded.lesson;
     else
       if pos.status<>'open' then raise exception 'Posizione già conclusa';end if;
       if p_action='close' then
         if now()<pos.opened_at+pos.horizon*interval '1 day' then raise exception 'Attendi l’orizzonte simulato';end if;
         -- Deterministic stress scenario; no claim of actual sale. Comparable ceiling is participant declared.
         rating:=get_byte(decode(md5(pos.id::text),'hex'),0)%4;
         v_outcome:=round(pos.benchmark*(case rating when 0 then 0 when 1 then .70 when 2 then .90 else 1 end),2);
         update cf_training_private.positions set status='closed',closed_at=now(),outcome=v_outcome,offer_price=null where id=mid;
         update cf_training_private.players set balance=balance+v_outcome where game_id=p_game and user_id=u;
         insert into cf_training_private.movements(game_id,user_id,position_id,kind,amount) values(p_game,u,mid,'esito simulato',v_outcome);
       elsif p_action='offer' then
         x:=(p_data->>'price')::numeric;
         if x is null or x<.01 or x>greatest(pos.price,pos.benchmark) or round(x,2)<>x then raise exception 'Prezzo oltre il comparabile dichiarato';end if;
         update cf_training_private.positions set offer_price=x where id=mid;
       elsif p_action='withdraw' then update cf_training_private.positions set offer_price=null where id=mid;
       elsif p_action='delegate' then
         x:=(p_data->>'cost')::numeric;src:=p_data->>'source';
         if x is null or x<.01 or x>a.balance or round(x,2)<>x or not cf_training_private.url_ok(src) then raise exception 'Costo o fonte non validi';end if;
         update cf_training_private.positions set costs=costs+x where id=mid;
         update cf_training_private.players set balance=balance-x where game_id=p_game and user_id=u;
         insert into cf_training_private.movements(game_id,user_id,position_id,kind,amount) values(p_game,u,mid,'delega simulata · '||src,-x);
       else
         target:=(p_data->>'partner')::uuid;x:=(p_data->>'share')::numeric;label:=btrim(p_data->>'terms');
         if target=u or x is null or x<=0 or x>=100 or round(x,2)<>x or label is null or length(label) not between 1 and 400 or not exists(select 1 from cf_training_private.players p where p.game_id=p_game and p.user_id=target and p.real_at is null and cf_training_private.day_for(p_game,target)<=180 and cf_beta_private.invited(target)) then raise exception 'Partner o proposta non validi';end if;
         if (select count(*) from cf_training_private.collaborations where game_id=p_game and proposer=u)>=100 then raise exception 'Limite proposte raggiunto';end if;
         insert into cf_training_private.collaborations(game_id,proposer,partner,position_id,share,terms) values(p_game,u,target,mid,x,label);
       end if;
     end if;
   elsif p_action='take_offer' then
     mid:=(p_data->>'id')::uuid;
     select * into pos from cf_training_private.positions where id=mid and game_id=p_game for update;
     if not found or pos.user_id=u or pos.status<>'open' or pos.offer_price is null or pos.offer_price>a.balance or not exists(select 1 from cf_training_private.players p where p.game_id=p_game and p.user_id=pos.user_id and p.real_at is null and cf_training_private.day_for(p_game,p.user_id)<=180 and cf_beta_private.invited(p.user_id)) then raise exception 'Offerta non disponibile';end if;
     if (p_data->>'price')::numeric is distinct from pos.offer_price then raise exception 'Prezzo cambiato: aggiorna';end if;
     if (select count(*) from cf_training_private.positions where game_id=p_game and user_id=u)>=300 then raise exception 'Limite posizioni beta raggiunto';end if;
     x:=pos.offer_price;
     update cf_training_private.positions set status='transferred',closed_at=now(),outcome=x,offer_price=null where id=mid;
     insert into cf_training_private.positions(game_id,user_id,title,source_url,comparable_url,opportunity_id,price,costs,benchmark,horizon) values(p_game,u,pos.title,pos.source_url,pos.comparable_url,pos.opportunity_id,x,0,pos.benchmark,pos.horizon) returning id into buy_id;
     update cf_training_private.players set balance=balance-x where game_id=p_game and user_id=u;
     update cf_training_private.players set balance=balance+x where game_id=p_game and user_id=pos.user_id;
     insert into cf_training_private.movements(game_id,user_id,position_id,kind,amount) values(p_game,u,buy_id,'acquisto virtuale da concorrente',-x),(p_game,pos.user_id,mid,'cessione virtuale a concorrente',x);
   elsif p_action='collab_reply' then
     mid:=(p_data->>'id')::uuid;scenario:=p_data->>'decision';
     select * into coll from cf_training_private.collaborations where id=mid and game_id=p_game and partner=u and status='pending' for update;
     if not found or scenario not in ('accepted','rejected') or scenario is null then raise exception 'Proposta non disponibile';end if;
     if scenario='accepted' and not exists(select 1 from cf_training_private.positions p join cf_training_private.players a2 on a2.game_id=p.game_id and a2.user_id=p.user_id where p.id=coll.position_id and p.status='open' and a2.real_at is null and cf_beta_private.invited(a2.user_id)) then raise exception 'Progetto non più disponibile';end if;
     update cf_training_private.collaborations set status=scenario where id=mid;
   elsif p_action='mission' then
     m:=(p_data->>'mission')::int;
     if m not between 1 and 6 or day_no<1+(m-1)*5 or p_data->>'answer' is distinct from (array['b','c','a','b','c','a'])[m] then raise exception 'Missione non disponibile o risposta da rivedere';end if;
     update cf_training_private.players set completed=case when m=any(completed) then completed else array_append(completed,m) end where game_id=p_game and user_id=u;
   else raise exception 'Azione non supportata';
   end if;
 end if;
 select * into a from cf_training_private.players where game_id=p_game and user_id=u;
 return jsonb_build_object('day',least(day_no,180),'ended',day_no>180 or not exists(select 1 from public.pi_games g where g.id=p_game and g.status='active' and (now() at time zone 'Europe/Rome')::date-(g.created_at at time zone 'Europe/Rome')::date<180),'real',a.real_at is not null,'can_real',day_no between 31 and 180 and a.real_at is null and exists(select 1 from public.pi_games g where g.id=p_game and g.status='active' and (now() at time zone 'Europe/Rome')::date-(g.created_at at time zone 'Europe/Rome')::date<180),'balance',a.balance,'completed',a.completed,
 'positions',coalesce((select jsonb_agg(to_jsonb(p) order by p.opened_at desc) from cf_training_private.positions p where p.game_id=p_game and p.user_id=u),'[]'::jsonb),
 'movements',coalesce((select jsonb_agg(to_jsonb(mv) order by mv.created_at desc) from (select * from cf_training_private.movements where game_id=p_game and user_id=u order by created_at desc limit 100) mv),'[]'::jsonb),
 'reviews',coalesce((select jsonb_agg(to_jsonb(r)) from cf_training_private.reviews r where game_id=p_game and user_id=u),'[]'::jsonb),
 'offers',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'title',p.title,'price',p.offer_price,'benchmark',p.benchmark,'source_url',p.source_url,'comparable_url',p.comparable_url,'nickname',coalesce(pr.display_name,'Concorrente'))) from cf_training_private.positions p join cf_training_private.players a2 on a2.game_id=p.game_id and a2.user_id=p.user_id left join public.pi_profiles pr on pr.user_id=p.user_id where p.game_id=p_game and p.user_id<>u and p.status='open' and p.offer_price is not null and a2.real_at is null and cf_beta_private.invited(a2.user_id)),'[]'::jsonb),
 'partners',coalesce((select jsonb_agg(jsonb_build_object('id',p.user_id,'nickname',coalesce(pr.display_name,'Concorrente'))) from cf_training_private.players p left join public.pi_profiles pr on pr.user_id=p.user_id where p.game_id=p_game and p.user_id<>u and p.real_at is null and cf_beta_private.invited(p.user_id)),'[]'::jsonb),
 'collaborations',coalesce((select jsonb_agg(to_jsonb(c)||jsonb_build_object('title',p.title,'other',coalesce(pr.display_name,'Concorrente'))) from cf_training_private.collaborations c join cf_training_private.positions p on p.id=c.position_id left join public.pi_profiles pr on pr.user_id=case when c.proposer=u then c.partner else c.proposer end where c.game_id=p_game and (c.proposer=u or c.partner=u)),'[]'::jsonb),
 'virtual_ranking',coalesce((select jsonb_agg(jsonb_build_object('nickname',r.nickname,'me',r.user_id=u,'net',r.net,'score',r.score) order by r.score desc,r.net desc) from (select p.user_id,coalesce(pr.display_name,'Concorrente') nickname,coalesce((select sum(pos2.outcome-pos2.price-pos2.costs) from cf_training_private.positions pos2 where pos2.game_id=p_game and pos2.user_id=p.user_id and pos2.status in ('closed','transferred')),0) net,cardinality(p.completed) score from cf_training_private.players p left join public.pi_profiles pr on pr.user_id=p.user_id where p.game_id=p_game and p.real_at is null and cf_beta_private.invited(p.user_id)) r),'[]'::jsonb),
 'real_ids',coalesce((select jsonb_agg(p.user_id) from cf_training_private.players p where p.game_id=p_game and p.real_at is not null),'[]'::jsonb));
end $$;
create function public.pi_cf_training(p_game uuid,p_action text,p_data jsonb default '{}'::jsonb) returns jsonb
language sql set search_path='' as $$select cf_training_private.api(p_game,p_action,p_data)$$;
revoke all on all functions in schema cf_training_private from public, anon, authenticated;
revoke all on function public.pi_cf_training(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function cf_training_private.api(uuid,text,jsonb) to authenticated;
grant execute on function public.pi_cf_training(uuid,text,jsonb) to authenticated;

-- Enforcement for legacy PWA/API paths as well as current frontend.
create function cf_training_private.guard_real() returns trigger
language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); gid uuid;
begin
 if u is null then return new;end if;
 gid:=new.game_id;
 if not cf_training_private.real_allowed(gid,u) then raise exception 'Registro reale bloccato: completa i 30 giorni e scegli modalità reale' using errcode='42501';end if;
 return new;
end $$;
create trigger forge_real_guard_tx before insert or update on public.pi_transactions for each row execute function cf_training_private.guard_real();
create trigger forge_real_guard_activity before insert or update on public.pi_activities for each row execute function cf_training_private.guard_real();
create function cf_training_private.guard_decision() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is not null and new.user_id=auth.uid() and new.decision is distinct from old.decision and new.decision in ('accepted','standby','realized','rejected') and not exists(select 1 from cf_training_private.players p where p.user_id=auth.uid() and cf_training_private.real_allowed(p.game_id,p.user_id)) then raise exception 'La simulazione non modifica le decisioni reali' using errcode='42501';end if;
 return new;
end $$;
create trigger forge_real_guard_decision before update on public.pi_opportunity_deliveries for each row execute function cf_training_private.guard_decision();
create or replace function cf_beta_private.pi_cf_advance_day(p_game_id uuid,p_expected_day integer) returns integer
language plpgsql security definer set search_path='' as $$
declare d integer;
begin
 if auth.uid() is null or not cf_beta_private.member(p_game_id) then raise exception 'Access denied' using errcode='42501';end if;
 d:=cf_training_private.cohort_day(p_game_id);
 update public.pi_games set current_day=d where id=p_game_id and status='active';
 return d;
end $$;
revoke all on function cf_training_private.guard_real() from public,anon,authenticated;
revoke all on function cf_training_private.guard_decision() from public,anon,authenticated;
