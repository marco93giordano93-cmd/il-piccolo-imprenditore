-- Verified aggregate observations only. No public accusations, fabricated ratings,
-- or effects on gameplay. Store no customer identifying data.
create table wc_business_private.consumer_reputation (
 user_id uuid primary key references auth.users(id) on delete cascade,
 satisfied int not null, reviewed int not null check(reviewed between 5 and 1000000 and satisfied between 0 and reviewed),
 ontime int not null, delivered int not null check(delivered between 5 and 1000000 and ontime between 0 and delivered),
 correct int not null, checked int not null check(checked between 5 and 1000000 and correct between 0 and checked),
 resolved int not null, complaints int not null check(complaints between 0 and 1000000 and resolved between 0 and complaints),
 evidence text not null check(length(btrim(evidence)) between 10 and 500),
 reviewed_by uuid not null references auth.users(id), reviewed_at timestamptz not null default now()
);
alter table wc_business_private.consumer_reputation enable row level security;
revoke all on wc_business_private.consumer_reputation from public,anon,authenticated;
create or replace function wc_business_private.consumer_score(a int,b int,c int,d int,e int,f int,g int,h int) returns numeric
language sql immutable set search_path='' as $$
 select case when b<5 or d<5 or f<5 or h<0 or a<0 or c<0 or e<0 or g<0 or a>b or c>d or e>f or g>h then null else round((30*a::numeric/b+25*c::numeric/d+25*e::numeric/f+case when h>0 then 20*g::numeric/h else 0 end)*100/(case when h>0 then 100 else 80 end),1) end
$$;
revoke all on function wc_business_private.consumer_score(int,int,int,int,int,int,int,int) from public,anon,authenticated;
create or replace function wc_business_private.consumer_reputation_list() returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();
begin
 if u is null or not exists(select 1 from wc_business_private.admins a join auth.users q on q.id=a.user_id where a.user_id=u and q.email_confirmed_at is not null) then raise exception 'Accesso amministratore richiesto' using errcode='42501';end if;
 return coalesce((select jsonb_agg(to_jsonb(x)) from (select m.user_id,coalesce(p.display_name,'Concorrente') nickname,r.reviewed_at,
 wc_business_private.consumer_score(r.satisfied,r.reviewed,r.ontime,r.delivered,r.correct,r.checked,r.resolved,r.complaints) score,r.evidence
 from (select distinct user_id from public.pi_game_members) m left join public.pi_profiles p on p.user_id=m.user_id left join wc_business_private.consumer_reputation r on r.user_id=m.user_id order by nickname,m.user_id limit 100) x),'[]'::jsonb);
end $$;
create or replace function wc_business_private.consumer_reputation_set(p_user uuid,p_satisfied int,p_reviewed int,p_ontime int,p_delivered int,p_correct int,p_checked int,p_resolved int,p_complaints int,p_evidence text) returns void language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();
begin
 if u is null or not exists(select 1 from wc_business_private.admins a join auth.users q on q.id=a.user_id where a.user_id=u and q.email_confirmed_at is not null) then raise exception 'Accesso amministratore richiesto' using errcode='42501';end if;
 if not exists(select 1 from public.pi_game_members where user_id=p_user) or not exists(select 1 from cf_training_private.players p where p.user_id=p_user and p.real_at is not null) then raise exception 'Solo concorrenti in modalità reale';end if;
 if p_evidence is null or length(btrim(p_evidence)) not between 10 and 500 or wc_business_private.consumer_score(p_satisfied,p_reviewed,p_ontime,p_delivered,p_correct,p_checked,p_resolved,p_complaints) is null then raise exception 'Campione documentato insufficiente o non valido';end if;
 insert into wc_business_private.consumer_reputation(user_id,satisfied,reviewed,ontime,delivered,correct,checked,resolved,complaints,evidence,reviewed_by) values(p_user,p_satisfied,p_reviewed,p_ontime,p_delivered,p_correct,p_checked,p_resolved,p_complaints,btrim(p_evidence),u)
 on conflict(user_id) do update set satisfied=excluded.satisfied,reviewed=excluded.reviewed,ontime=excluded.ontime,delivered=excluded.delivered,correct=excluded.correct,checked=excluded.checked,resolved=excluded.resolved,complaints=excluded.complaints,evidence=excluded.evidence,reviewed_by=u,reviewed_at=now();
end $$;
create or replace function wc_business_private.consumer_my_score() returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();r wc_business_private.consumer_reputation%rowtype;
begin
 if u is null then raise exception 'Accesso richiesto' using errcode='42501';end if;
 select * into r from wc_business_private.consumer_reputation where user_id=u;
 if not found then return jsonb_build_object('score',null);end if;
 return jsonb_build_object('score',wc_business_private.consumer_score(r.satisfied,r.reviewed,r.ontime,r.delivered,r.correct,r.checked,r.resolved,r.complaints),'reviewed_at',r.reviewed_at,'reviewed',r.reviewed,'delivered',r.delivered,'checked',r.checked,'complaints',r.complaints);
end $$;
revoke all on function wc_business_private.consumer_reputation_list(),wc_business_private.consumer_reputation_set(uuid,int,int,int,int,int,int,int,int,text),wc_business_private.consumer_my_score() from public,anon,authenticated;
grant execute on function wc_business_private.consumer_reputation_list(),wc_business_private.consumer_reputation_set(uuid,int,int,int,int,int,int,int,int,text),wc_business_private.consumer_my_score() to authenticated;
create or replace function public.pi_wc_consumer_reputation_list() returns jsonb language sql set search_path='' as $$select wc_business_private.consumer_reputation_list()$$;
create or replace function public.pi_wc_consumer_reputation_set(p_user uuid,p_satisfied int,p_reviewed int,p_ontime int,p_delivered int,p_correct int,p_checked int,p_resolved int,p_complaints int,p_evidence text) returns void language sql set search_path='' as $$select wc_business_private.consumer_reputation_set(p_user,p_satisfied,p_reviewed,p_ontime,p_delivered,p_correct,p_checked,p_resolved,p_complaints,p_evidence)$$;
create or replace function public.pi_wc_consumer_my_score() returns jsonb language sql set search_path='' as $$select wc_business_private.consumer_my_score()$$;
revoke all on function public.pi_wc_consumer_reputation_list(),public.pi_wc_consumer_reputation_set(uuid,int,int,int,int,int,int,int,int,text),public.pi_wc_consumer_my_score() from public,anon,authenticated;
grant execute on function public.pi_wc_consumer_reputation_list(),public.pi_wc_consumer_reputation_set(uuid,int,int,int,int,int,int,int,int,text),public.pi_wc_consumer_my_score() to authenticated;
