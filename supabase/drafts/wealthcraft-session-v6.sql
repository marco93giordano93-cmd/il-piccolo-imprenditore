CREATE OR REPLACE FUNCTION cf_beta_private.pi_assign_game(p_preferred_game_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); target uuid;
begin
 if u is null or not exists(select 1 from auth.users a where a.id=u and a.email_confirmed_at is not null)
 then raise exception 'Confirmed email required' using errcode='42501';end if;
 perform pg_catalog.pg_advisory_xact_lock(61928401);
 if not cf_beta_private.invited(u) then raise exception 'Beta solo su invito' using errcode='42501';end if;
 update cf_beta_private.invites i set user_id=u
 where i.enabled and i.email=(select lower(btrim(a.email)) from auth.users a where a.id=u)
 and (i.user_id is null or i.user_id=u);
 if not found then raise exception 'Invito non valido' using errcode='42501';end if;
 select g.id into target from public.pi_games g
 join public.pi_game_members m on m.game_id=g.id and m.user_id=u
 where g.status in('waiting','active') order by (g.id=p_preferred_game_id) desc nulls last,g.created_at,g.id limit 1;
 if found then return target;end if;
 if not exists(select 1 from cf_beta_private.launch l where (now() at time zone 'Europe/Rome')::date-(l.opens_at at time zone 'Europe/Rome')::date between 0 and 39) then raise exception 'Iscrizioni alla partita chiuse (giorno 40)' using errcode='42501';end if;
 select g.id into target from public.pi_games g where g.status in('waiting','active')
 and (select count(*) from public.pi_game_members m where m.game_id=g.id)<10
 order by g.created_at,g.id limit 1;
 if target is null then
 if exists(select 1 from public.pi_games) then raise exception 'Partita beta non disponibile o completa' using errcode='42501';end if;
 insert into public.pi_games(code,name,owner_id,status,current_day,starting_capital,created_at)
 values(replace(pg_catalog.gen_random_uuid()::text,'-',''),'WEALTHCRAFT',u,'active',1,500,(select opens_at from cf_beta_private.launch))
 returning id into target;
 end if;
 insert into public.pi_game_members(game_id,user_id,role) values(target,u,'player')
 on conflict(game_id,user_id) do nothing;
 return target;
end $function$;

create schema if not exists wc_schedule_private;
revoke all on schema wc_schedule_private from public,anon,authenticated;
grant usage on schema wc_schedule_private to anon,authenticated;
create or replace function wc_schedule_private.phase() returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce((select jsonb_build_object('phase',case when l.opens_at is null or now()<l.opens_at-interval '30 days' then 'waiting' when now()<l.opens_at then 'preopen' when now()>=l.closes_at then 'closed' when (now() at time zone 'Europe/Rome')::date-(l.opens_at at time zone 'Europe/Rome')::date>=40 then 'registration_closed' else 'open' end,'lesson_day',case when l.opens_at is null then 0 else greatest(0,31+(now() at time zone 'Europe/Rome')::date-(l.opens_at at time zone 'Europe/Rome')::date) end) from cf_beta_private.launch l),'{"phase":"waiting","lesson_day":0}'::jsonb)
$$;
revoke all on function wc_schedule_private.phase() from public;
grant execute on function wc_schedule_private.phase() to anon,authenticated;
create or replace function public.pi_wc_session_phase() returns jsonb language sql stable set search_path='' as $$select wc_schedule_private.phase()$$;
revoke all on function public.pi_wc_session_phase() from public;
grant execute on function public.pi_wc_session_phase() to anon,authenticated;
alter table cf_training_private.positions add column if not exists offer_listed_at timestamptz;
alter table cf_training_private.positions add column if not exists market_review_at timestamptz;
alter table cf_training_private.positions add column if not exists consumer_sale boolean not null default false;
CREATE OR REPLACE FUNCTION cf_training_private.api(p_game uuid, p_action text, p_data jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); day_no int; game_day int; due_day int; real_allowed boolean; a cf_training_private.players%rowtype;
 pos cf_training_private.positions%rowtype; other cf_training_private.players%rowtype;
 coll cf_training_private.collaborations%rowtype; off public.pi_opportunities%rowtype;
 x numeric; y numeric; z numeric; h integer; label text; src text; cmp text; oid uuid; target uuid;
 mid uuid; v_outcome numeric; scenario text; buy_id uuid; rating int; m integer; pct numeric; part_price numeric; part_cost numeric; part_benchmark numeric; sold_id uuid; b cf_training_private.bonuses%rowtype;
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
 real_allowed:=day_no between 31 and 180 and a.real_at is null and exists(select 1 from public.pi_games g where g.id=p_game and g.status='active' and (now() at time zone 'Europe/Rome')::date-(g.created_at at time zone 'Europe/Rome')::date<219);
 due_day:=case when real_allowed and day_no between 31 and 150 then case when day_no=150 then 150 else 31+10*((day_no-31)/10) end else null end;
 if p_action='real' then
   if day_no not between 31 and 180 or p_data->>'confirm' is distinct from 'true' or not exists(select 1 from public.pi_games g where g.id=p_game and g.status='active' and (now() at time zone 'Europe/Rome')::date-(g.created_at at time zone 'Europe/Rome')::date<219) then raise exception 'La modalità reale si sblocca dopo 30 giorni, su scelta esplicita.';end if;
   if not real_allowed then raise exception 'Il capitale iniziale non può essere modificato';end if;
   if jsonb_typeof(p_data->'capital') is distinct from 'number' then raise exception 'Indica un capitale reale tra 250 e 1000 euro';end if;
   x:=(p_data->>'capital')::numeric;
   if x is null or not (x between 250 and 1000) or round(x,2)<>x then raise exception 'Capitale non valido: da 250 a 1000 euro, massimo due decimali';end if;
   update cf_training_private.players set real_at=now(),real_capital=x where game_id=p_game and user_id=u;
   update cf_training_private.positions set offer_price=null,offer_pct=null where game_id=p_game and user_id=u;
 elsif p_action='prompt_dismiss' then
   if due_day is null or (p_data->>'milestone') is distinct from due_day::text then raise exception 'Promemoria non disponibile';end if;
   update cf_training_private.players set last_prompt_day=greatest(last_prompt_day,due_day) where game_id=p_game and user_id=u;
 elsif p_action<>'status' then
   if a.real_at is not null or day_no>180 or not exists(select 1 from public.pi_games g where g.id=p_game and g.status='active' and (now() at time zone 'Europe/Rome')::date-(g.created_at at time zone 'Europe/Rome')::date<219) then raise exception 'Sessione virtuale conclusa';end if;
   if p_action in ('bonus_start','bonus_close') then raise exception 'Bonus esclusi dalla modalità virtuale';
   elsif p_action='buy' then
     label:=btrim(p_data->>'title');src:=p_data->>'source';cmp:=p_data->>'comparable';x:=(p_data->>'price')::numeric;y:=(p_data->>'costs')::numeric;z:=(p_data->>'benchmark')::numeric;h:=(p_data->>'horizon')::integer;oid:=nullif(p_data->>'opportunity_id','')::uuid;
     if label is null or length(label) not between 1 and 120 or not cf_training_private.url_ok(src) or not cf_training_private.url_ok(cmp) or src=cmp or x is null or y is null or z is null or h is null or x not between .01 and 1000000 or y not between 0 and 1000000 or z not between 0 and 1000000 or round(x,2)<>x or round(y,2)<>y or round(z,2)<>z or h not between 1 and 180 or x+y>a.balance then raise exception 'Dati, fonti o capitale virtuale non validi';end if;
     if oid is not null then
       select o.* into off from public.pi_opportunities o join public.pi_opportunity_deliveries d on d.opportunity_id=o.id and d.user_id=u where o.id=oid and cf_opportunity_private.market_state(o.market_status,o.recheck_at,o.verified_deadline)='available';
       if not found or off.category='bonus' or src<>off.source_url then raise exception 'Fonte del radar non disponibile; aggiornare la scheda';end if;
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
         rating:=get_byte(decode(md5(pos.scenario_seed::text),'hex'),0)%4;
         v_outcome:=round(pos.benchmark*(case rating when 0 then 0 when 1 then .70 when 2 then .90 else 1 end),2);
         update cf_training_private.positions set status='closed',closed_at=now(),outcome=v_outcome,offer_price=null,offer_pct=null where id=mid;
         update cf_training_private.players set balance=balance+v_outcome where game_id=p_game and user_id=u;
         insert into cf_training_private.movements(game_id,user_id,position_id,kind,amount) values(p_game,u,mid,'esito simulato',v_outcome);
       elsif p_action='offer' then
         x:=(p_data->>'price')::numeric;pct:=coalesce((p_data->>'share')::numeric,pos.share_pct);
         if pct is null or pct<=0 or pct>pos.share_pct or round(pct,4)<>pct or x is null or x<.01 or x>round(greatest(pos.price,pos.benchmark)*pct/pos.share_pct,2) or round(x,2)<>x then raise exception 'Prezzo o quota oltre il comparabile dichiarato';end if;
         if pct<pos.share_pct and (round(pos.price*pct/pos.share_pct,2)<=0 or round(pos.price*pct/pos.share_pct,2)>=pos.price) then raise exception 'Quota troppo piccola per la precisione contabile';end if;
         update cf_training_private.positions set offer_listed_at=case when offer_price=x and offer_pct=pct then coalesce(offer_listed_at,now()) else now() end,offer_price=x,offer_pct=pct where id=mid;
       elsif p_action='withdraw' then update cf_training_private.positions set offer_price=null,offer_pct=null where id=mid;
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
     x:=pos.offer_price;pct:=coalesce(pos.offer_pct,pos.share_pct);
     if coalesce((p_data->>'share')::numeric,pct) is distinct from pct then raise exception 'Quota cambiata: aggiorna';end if;
     part_price:=round(pos.price*pct/pos.share_pct,2);part_cost:=round(pos.costs*pct/pos.share_pct,2);part_benchmark:=round(pos.benchmark*pct/pos.share_pct,2);
     if pct=pos.share_pct then
       update cf_training_private.positions set status='transferred',closed_at=now(),outcome=x,offer_price=null,offer_pct=null,reviewed_input=false where id=mid;
       sold_id:=mid;
     else
       if (select count(*) from cf_training_private.positions where game_id=p_game and user_id=pos.user_id)>=300 then raise exception 'Limite posizioni venditore';end if;
       update cf_training_private.positions set share_pct=share_pct-pct,price=price-part_price,costs=costs-part_cost,benchmark=benchmark-part_benchmark,offer_price=null,offer_pct=null where id=mid;
       insert into cf_training_private.positions(game_id,user_id,title,source_url,comparable_url,opportunity_id,price,costs,benchmark,horizon,opened_at,closed_at,outcome,status,share_pct,scenario_seed)
       values(p_game,pos.user_id,pos.title,pos.source_url,pos.comparable_url,pos.opportunity_id,part_price,part_cost,part_benchmark,pos.horizon,pos.opened_at,now(),x,'transferred',pct,pos.scenario_seed) returning id into sold_id;
     end if;
     insert into cf_training_private.positions(game_id,user_id,title,source_url,comparable_url,opportunity_id,price,costs,benchmark,horizon,opened_at,share_pct,scenario_seed) values(p_game,u,pos.title,pos.source_url,pos.comparable_url,pos.opportunity_id,x,0,part_benchmark,pos.horizon,pos.opened_at,pct,pos.scenario_seed) returning id into buy_id;
     update cf_training_private.players set balance=balance-x where game_id=p_game and user_id=u;
     update cf_training_private.players set balance=balance+x where game_id=p_game and user_id=pos.user_id;
     insert into cf_training_private.movements(game_id,user_id,position_id,kind,amount) values(p_game,u,buy_id,'acquisto quota virtuale',-x),(p_game,pos.user_id,sold_id,'cessione quota virtuale',x);
   elsif p_action='collab_reply' then
     mid:=(p_data->>'id')::uuid;scenario:=p_data->>'decision';
     select * into coll from cf_training_private.collaborations where id=mid and game_id=p_game and partner=u and status='pending' for update;
     if not found or scenario not in ('accepted','rejected') or scenario is null then raise exception 'Proposta non disponibile';end if;
     if scenario='accepted' and not exists(select 1 from cf_training_private.positions p join cf_training_private.players a2 on a2.game_id=p.game_id and a2.user_id=p.user_id where p.id=coll.position_id and p.status='open' and a2.real_at is null and cf_beta_private.invited(a2.user_id)) then raise exception 'Progetto non più disponibile';end if;
     update cf_training_private.collaborations set status=scenario where id=mid;
   elsif p_action='mission' then
     m:=(p_data->>'mission')::int;
     if m is null or m not between 1 and 6 or day_no<1+(m-1)*5 or p_data->>'answer' is distinct from (array['b','c','a','b','c','a'])[m] then raise exception 'Missione non disponibile o risposta da rivedere';end if;
     update cf_training_private.players set completed=case when m=any(completed) then completed else array_append(completed,m) end where game_id=p_game and user_id=u;
   else raise exception 'Azione non supportata';
   end if;
 end if;
 if p_action='status' and a.real_at is null and day_no<=180 and exists(select 1 from public.pi_games g where g.id=p_game and g.status='active') then
 for pos in select * from cf_training_private.positions q where q.game_id=p_game and q.user_id=u and q.status='open' and q.reviewed_input and q.market_review_at>=now()-interval '7 days' and q.offer_listed_at<=now()-interval '48 hours' and q.offer_pct=q.share_pct and q.offer_price=q.benchmark and q.offer_price>0 and get_byte(decode(md5(q.id::text||((now() at time zone 'Europe/Rome')::date)::text),'hex'),0)%4=0 for update loop
 update cf_training_private.positions set status='closed',closed_at=now(),outcome=pos.offer_price,consumer_sale=true,offer_price=null,offer_pct=null where id=pos.id;
 update cf_training_private.players set balance=balance+pos.offer_price where game_id=p_game and user_id=u;
 insert into cf_training_private.movements(game_id,user_id,position_id,kind,amount) values(p_game,u,pos.id,'cessione virtuale a consumatore simulato',pos.offer_price);
 end loop;
 end if;
 select * into a from cf_training_private.players where game_id=p_game and user_id=u;
 return jsonb_build_object('day',least(day_no,180),'ended',day_no>180 or not exists(select 1 from public.pi_games g where g.id=p_game and g.status='active' and (now() at time zone 'Europe/Rome')::date-(g.created_at at time zone 'Europe/Rome')::date<219),'real',a.real_at is not null,'can_real',day_no between 31 and 180 and a.real_at is null and exists(select 1 from public.pi_games g where g.id=p_game and g.status='active' and (now() at time zone 'Europe/Rome')::date-(g.created_at at time zone 'Europe/Rome')::date<219),'balance',a.balance,'completed',a.completed,'real_capital',a.real_capital,'prompt_due',case when a.real_at is null and due_day>a.last_prompt_day then due_day else null end,
 'bonuses',coalesce((select jsonb_agg(to_jsonb(bn)-'source_key'-'user_id'-'game_id' order by bn.opened_at desc) from cf_training_private.bonuses bn where bn.game_id=p_game and bn.user_id=u),'[]'::jsonb),
 'positions',coalesce((select jsonb_agg(to_jsonb(p) order by p.opened_at desc) from cf_training_private.positions p where p.game_id=p_game and p.user_id=u),'[]'::jsonb),
 'movements',coalesce((select jsonb_agg(to_jsonb(mv) order by mv.created_at desc) from (select * from cf_training_private.movements where game_id=p_game and user_id=u order by created_at desc limit 100) mv),'[]'::jsonb),
 'reviews',coalesce((select jsonb_agg(to_jsonb(r)) from cf_training_private.reviews r where game_id=p_game and user_id=u),'[]'::jsonb),
 'offers',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'title',p.title,'price',p.offer_price,'share',coalesce(p.offer_pct,p.share_pct),'benchmark',round(p.benchmark*coalesce(p.offer_pct,p.share_pct)/p.share_pct,2),'source_url',p.source_url,'comparable_url',p.comparable_url,'nickname',coalesce(pr.display_name,'Concorrente'))) from cf_training_private.positions p join cf_training_private.players a2 on a2.game_id=p.game_id and a2.user_id=p.user_id left join public.pi_profiles pr on pr.user_id=p.user_id where p.game_id=p_game and p.user_id<>u and p.status='open' and p.offer_price is not null and a2.real_at is null and cf_beta_private.invited(a2.user_id)),'[]'::jsonb),
 'partners',coalesce((select jsonb_agg(jsonb_build_object('id',p.user_id,'nickname',coalesce(pr.display_name,'Concorrente'))) from cf_training_private.players p left join public.pi_profiles pr on pr.user_id=p.user_id where p.game_id=p_game and p.user_id<>u and p.real_at is null and cf_beta_private.invited(p.user_id)),'[]'::jsonb),
 'collaborations',coalesce((select jsonb_agg(to_jsonb(c)||jsonb_build_object('title',p.title,'other',coalesce(pr.display_name,'Concorrente'))) from cf_training_private.collaborations c join cf_training_private.positions p on p.id=c.position_id left join public.pi_profiles pr on pr.user_id=case when c.proposer=u then c.partner else c.proposer end where c.game_id=p_game and (c.proposer=u or c.partner=u)),'[]'::jsonb),
 'virtual_ranking',coalesce((select jsonb_agg(jsonb_build_object('nickname',r.nickname,'me',r.user_id=u,'net',r.net,'verified_net',r.verified_net,'score',r.score) order by r.score desc,r.verified_net desc,r.nickname) from (select p.user_id,coalesce(pr.display_name,'Concorrente') nickname,coalesce((select sum(pos2.outcome-pos2.price-pos2.costs) from cf_training_private.positions pos2 where pos2.game_id=p_game and pos2.user_id=p.user_id and pos2.status in ('closed','transferred')),0) net,coalesce((select sum(pos2.outcome-pos2.price-pos2.costs) from cf_training_private.positions pos2 where pos2.game_id=p_game and pos2.user_id=p.user_id and pos2.status in ('closed','transferred') and pos2.reviewed_input),0) verified_net,cardinality(p.completed) score from cf_training_private.players p left join public.pi_profiles pr on pr.user_id=p.user_id where p.game_id=p_game and p.real_at is null and cf_beta_private.invited(p.user_id)) r),'[]'::jsonb),
 'real_capitals',coalesce((select jsonb_agg(jsonb_build_object('player_id',p.user_id,'capital',p.real_capital)) from cf_training_private.players p where p.game_id=p_game and p.real_at is not null and cf_beta_private.invited(p.user_id)),'[]'::jsonb),
 'real_ids',coalesce((select jsonb_agg(p.user_id) from cf_training_private.players p where p.game_id=p_game and p.real_at is not null),'[]'::jsonb));
end $function$;
CREATE OR REPLACE FUNCTION cf_training_private.real_allowed(p_game uuid, p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select coalesce(p_user is not null and cf_beta_private.invited(p_user) and exists(
 select 1 from cf_training_private.players p join public.pi_games g on g.id=p.game_id
 where p.game_id=p_game and p.user_id=p_user and p.real_at is not null
 and cf_training_private.day_for(p_game,p_user) between 31 and 180 and g.status='active'
 and (now() at time zone 'Europe/Rome')::date-(g.created_at at time zone 'Europe/Rome')::date<219),false)
$function$;

create or replace function cf_academy_private.wc_funds(p_user uuid) returns table(real_mode boolean,spendable numeric,total_capital numeric) language sql stable security definer set search_path='' as $$
 select p.real_at is not null,
 greatest(0,case when p.real_at is null then p.balance else p.real_capital+coalesce((select sum(case when t.movement_type='income' then t.amount else -t.amount end) from public.pi_transactions t where t.game_id=p.game_id and t.user_id=p.user_id and t.confirmation_state='confirmed'),0) end),
 greatest(0,case when p.real_at is null then p.balance else p.real_capital+coalesce((select sum(case when t.movement_type='income' then t.amount else -t.amount end) from public.pi_transactions t where t.game_id=p.game_id and t.user_id=p.user_id and t.confirmation_state='confirmed'),0)+coalesce((select sum(a.estimated_value*coalesce(s.percentage,case when a.owner_user_id=p.user_id then 100-coalesce((select sum(ss.percentage) from public.pi_activity_shares ss where ss.activity_id=a.id and ss.user_id<>p.user_id),0) else 0 end)/100) from public.pi_activities a left join public.pi_activity_shares s on s.activity_id=a.id and s.user_id=p.user_id where a.game_id=p.game_id and (a.owner_user_id=p.user_id or s.user_id=p.user_id)),0) end)
 from cf_training_private.players p join public.pi_games g on g.id=p.game_id where p.user_id=p_user and g.status='active' and cf_training_private.day_for(p.game_id,p.user_id)<=180 order by g.created_at desc limit 1
$$;
revoke all on function cf_academy_private.wc_funds(uuid) from public,anon,authenticated;
create or replace function cf_academy_private.my_funds() returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce((select jsonb_build_object('real',real_mode,'spendable',round(spendable,2),'capital',round(total_capital,2),'virtual',true,'essential',true,'plus',real_mode,'pro',real_mode and total_capital>=300,'ultra',real_mode and total_capital>=500) from cf_academy_private.wc_funds(auth.uid()) where auth.uid() is not null),'{"virtual":true,"essential":true,"plus":false,"pro":false,"ultra":false}'::jsonb)
$$;
revoke all on function cf_academy_private.my_funds() from public,anon;
grant execute on function cf_academy_private.my_funds() to authenticated;
create or replace function public.pi_wc_plan_eligibility() returns jsonb language sql stable set search_path='' as $$select cf_academy_private.my_funds()$$;
revoke all on function public.pi_wc_plan_eligibility() from public,anon;
grant execute on function public.pi_wc_plan_eligibility() to authenticated;
CREATE OR REPLACE FUNCTION cf_academy_private.eligible(p_country text, p_category text, p_capital numeric)
 RETURNS TABLE(user_id uuid)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select p.user_id from public.pi_opportunity_profiles p cross join lateral cf_academy_private.wc_funds(p.user_id) f
 where p.country=p_country and p_category=any(p.interests) and least(p.budget_eur,f.spendable)>=p_capital and (p_category<>'bonus' or f.real_mode)
 and cf_beta_private.invited(p.user_id)
 and exists(select 1 from public.pi_game_members m join public.pi_games g on g.id=m.game_id where m.user_id=p.user_id and g.status in('active','waiting'))
$function$;
CREATE OR REPLACE FUNCTION cf_academy_private.plan()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 with w as (select * from cf_academy_private.quota_window()),
 profiles as (
  select p.country,c.category,
  case when least(p.budget_eur,f.spendable)>=2500 then 2500 when least(p.budget_eur,f.spendable)>=1000 then 1000 when least(p.budget_eur,f.spendable)>=500 then 500 when least(p.budget_eur,f.spendable)>=250 then 250 when least(p.budget_eur,f.spendable)>=100 then 100 when least(p.budget_eur,f.spendable)>=50 then 50 when least(p.budget_eur,f.spendable)>=25 then 25 else 0 end capital_eur,
  (select count(*) from public.pi_opportunity_deliveries d,w where d.user_id=p.user_id and d.market_blocked_at is null and (d.delivered_at at time zone 'Europe/Rome')::date>=w.period_start) received,
  (select count(*) from public.pi_opportunity_deliveries d where d.user_id=p.user_id and d.market_blocked_at is not null and d.replacement_id is null) recoveries
  from public.pi_opportunity_profiles p cross join lateral cf_academy_private.wc_funds(p.user_id) f cross join lateral unnest(p.interests) c(category)
  where cf_beta_private.invited(p.user_id) and (c.category<>'bonus' or f.real_mode) and (f.spendable>0 or f.real_mode and c.category='bonus')
  and exists(select 1 from public.pi_game_members m join public.pi_games g on g.id=m.game_id where m.user_id=p.user_id and g.status in('active','waiting'))
 ), targets as (
 select country,category,capital_eur,min(received) fewest_received,sum(recoveries) recoveries,count(*) matching
 from profiles group by 1,2,3 order by min(received),sum(recoveries) desc,count(*) desc,country,category,capital_eur limit 40
 )
 select jsonb_build_object('open_slots',greatest(0,floor(w.accrued*least(10,(select count(distinct p.user_id) from public.pi_opportunity_profiles p cross join lateral cf_academy_private.wc_funds(p.user_id) f where cf_beta_private.invited(p.user_id) and (f.spendable>0 or f.real_mode)))/10.0)-(select count(*) from public.pi_opportunities o where not o.cohort_replacement and (o.created_at at time zone 'Europe/Rome')::date>=w.period_start)),
 'targets',coalesce((select jsonb_agg(to_jsonb(t) order by t.fewest_received,t.recoveries desc,t.matching desc,t.country,t.category,t.capital_eur) from targets t),'[]'::jsonb)) from w
$function$;

create or replace function cf_academy_private.my_eligible(p_country text,p_category text,p_capital numeric) returns boolean language sql stable security definer set search_path='' as $$select exists(select 1 from cf_academy_private.eligible(p_country,p_category,p_capital) e where e.user_id=auth.uid())$$;
revoke all on function cf_academy_private.my_eligible(text,text,numeric) from public,anon;
grant execute on function cf_academy_private.my_eligible(text,text,numeric) to authenticated;
CREATE OR REPLACE FUNCTION public.pi_opportunity_feed()
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
select coalesce(jsonb_agg(jsonb_build_object(
  'opportunity',to_jsonb(o)-'research_id'-'source_key',
  'decision',d.decision,'standby_until',d.standby_until,
  'delivered_at',d.delivered_at,'market_blocked_at',d.market_blocked_at,'market_blocked_reason',d.market_blocked_reason,'replacement_id',d.replacement_id,
  'eligible',cf_academy_private.my_eligible(o.country,o.category,o.min_capital_eur),
  'market_state',cf_opportunity_private.market_state(o.market_status,o.recheck_at,o.verified_deadline)
) order by d.delivered_at desc),'[]'::jsonb)
from public.pi_opportunity_deliveries d join public.pi_opportunities o on o.id=d.opportunity_id
where d.user_id=(select auth.uid()) and cf_beta_private.my_invitation() and (o.category<>'bonus' or (cf_academy_private.my_funds()->>'real')::boolean is true)
$function$;

CREATE OR REPLACE FUNCTION cf_beta_private.pi_cf_record(p_game_id uuid, p_request_id uuid, p_type text, p_amount numeric, p_description text, p_activity_id uuid, p_recurring boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); d integer; existing public.pi_transactions%rowtype;
begin
 if u is null or not public.pi_is_game_member(p_game_id) then raise exception 'Access denied' using errcode='42501';end if;
 if p_request_id is null or p_type is null or p_type not in ('income','expense')
 or p_amount is null or p_amount<=0 or p_amount>100000000 or round(p_amount,2)<>p_amount
 or p_description is null or length(btrim(p_description)) not between 1 and 500
 or p_recurring is null then raise exception 'Invalid movement' using errcode='22023';end if;
 select cf_training_private.day_for(p_game_id,u) into d from public.pi_games where id=p_game_id and status<>'finished' for update;
 if not cf_training_private.real_allowed(p_game_id,u) or d is null or d not between 1 and 180 then raise exception 'Game unavailable';end if;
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
end $function$
;

CREATE OR REPLACE FUNCTION cf_opportunity_private.refresh_mine()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid();
begin
  if uid is null or not cf_beta_private.invited(uid) then raise exception 'Accesso richiesto'; end if;
  if not exists(select 1 from public.pi_game_members m join public.pi_games g on g.id=m.game_id where m.user_id=uid and g.status in ('waiting','active')) then
    return;
  end if;
  insert into public.pi_opportunity_deliveries(opportunity_id,user_id)
  select o.id,uid from public.pi_opportunities o join public.pi_opportunity_profiles p on p.user_id=uid
  where cf_academy_private.my_eligible(o.country,o.category,o.min_capital_eur)
    and cf_opportunity_private.market_state(o.market_status,o.recheck_at,o.verified_deadline)='available'
  on conflict do nothing;
end $function$;
CREATE OR REPLACE FUNCTION cf_opportunity_private.distribute_catalog()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if cf_opportunity_private.market_state(new.market_status,new.recheck_at,new.verified_deadline)='available' then
    insert into public.pi_opportunity_deliveries(opportunity_id,user_id)
    select new.id,p.user_id from public.pi_opportunity_profiles p
    where exists(select 1 from cf_academy_private.eligible(new.country,new.category,new.min_capital_eur) e where e.user_id=p.user_id)
      and exists(select 1 from public.pi_game_members m join public.pi_games g on g.id=m.game_id
                 where m.user_id=p.user_id and g.status in ('waiting','active'))
    on conflict do nothing;
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION cf_opportunity_private.decide(p_opportunity_id uuid, p_decision text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); d public.pi_opportunity_deliveries%rowtype; o public.pi_opportunities%rowtype;
begin
  if uid is null or not cf_beta_private.invited(uid) then raise exception 'Accesso richiesto'; end if;
  if p_decision is null or p_decision not in ('rejected','standby','accepted','realized') then raise exception 'Scelta non valida'; end if;
  select * into d from public.pi_opportunity_deliveries where opportunity_id=p_opportunity_id and user_id=uid for update;
  if not found then raise exception 'Opportunità non assegnata'; end if;
  if d.decision in ('rejected','realized') then raise exception 'Scelta definitiva'; end if;
  select * into o from public.pi_opportunities where id=p_opportunity_id;
  if not coalesce((cf_academy_private.my_funds()->>'real')::boolean,false) and p_decision<>'rejected' then raise exception 'Scelta reale non consentita nel virtuale';end if;
  if p_decision='realized' then
    if d.decision<>'accepted' then raise exception 'Occorre aver accettato prima'; end if;
  elsif p_decision<>'rejected' then
    if cf_opportunity_private.market_state(o.market_status,o.recheck_at,o.verified_deadline)<>'available' then
      raise exception 'Opportunità non disponibile: verifica lo stato';
    end if;
    if not exists(select 1 from public.pi_game_members m join public.pi_games g on g.id=m.game_id where m.user_id=uid and g.status in ('waiting','active')) then raise exception 'Partita non attiva'; end if;
    if not cf_academy_private.my_eligible(o.country,o.category,o.min_capital_eur) then raise exception 'Condizioni del profilo da aggiornare'; end if;
    if p_decision='standby' and d.decision='standby' then raise exception 'Standby già impostato: scegli Accetta o Rifiuta'; end if;
    if d.decision='accepted' then raise exception 'Opportunità già accettata'; end if;
  end if;
  update public.pi_opportunity_deliveries set decision=p_decision,decided_at=now(),
    standby_until=case when p_decision='standby' then now()+interval '7 days' else null end
  where opportunity_id=p_opportunity_id and user_id=uid;
end $function$;
CREATE OR REPLACE FUNCTION cf_beta_private.pi_cf_advance_day(p_game_id uuid, p_expected_day integer)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d integer;
begin
 if auth.uid() is null or not cf_beta_private.member(p_game_id) then raise exception 'Access denied' using errcode='42501';end if;
 d:=cf_training_private.cohort_day(p_game_id);
 update public.pi_games set current_day=d where id=p_game_id and status='active';
 return cf_training_private.day_for(p_game_id,auth.uid());
end $function$;

create table if not exists cf_academy_private.wc_monthly_review (
 user_id uuid not null references auth.users(id), personal_month integer not null check(personal_month between 1 and 6),
 plan text not null check(plan in ('virtual','essential','plus','pro','ultra')),
 target_eur numeric generated always as (case plan when 'virtual' then 39.90 when 'essential' then 99.90 when 'plus' then 149.90 when 'pro' then 249.90 else 499.90 end) stored,
 opportunity_ids uuid[] not null default '{}', jointly_feasible_net_eur numeric(12,2) not null default 0 check(jointly_feasible_net_eur>=0),
 evidence text not null check(length(btrim(evidence))>=20), reviewed_at timestamptz not null default now(),
 primary key(user_id,personal_month)
);
alter table cf_academy_private.wc_monthly_review enable row level security;
revoke all on cf_academy_private.wc_monthly_review from public,anon,authenticated;
create or replace function cf_academy_private.wc_review_guard() returns trigger language plpgsql set search_path='' as $$
begin
 if new.jointly_feasible_net_eur>0 and (cardinality(new.opportunity_ids)=0 or exists(select 1 from unnest(new.opportunity_ids) i where not exists(select 1 from public.pi_opportunities o join public.pi_opportunity_deliveries d on d.opportunity_id=o.id and d.user_id=new.user_id where o.id=i and d.market_blocked_at is null and cf_opportunity_private.market_state(o.market_status,o.recheck_at,o.verified_deadline)='available'))) then raise exception 'Schede assegnate, verificate e disponibili richieste';end if;
 return new;
end $$;
create trigger wc_monthly_review_guard before insert or update on cf_academy_private.wc_monthly_review for each row execute function cf_academy_private.wc_review_guard();
