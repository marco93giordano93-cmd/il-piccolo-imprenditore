-- Prepaid reservation engine, dormant until separately authorized.
-- All amounts integer EUR cents; future backend must estimate upper bound including FX and fees.
create table if not exists wc_business_private.credit_holds(
 request_id uuid primary key,user_id uuid not null references auth.users(id),reserved_cents int not null check(reserved_cents between 1 and 100000),
 settled_cents int check(settled_cents>=0 and settled_cents<=reserved_cents),created_at timestamptz not null default now(),settled_at timestamptz
);
alter table wc_business_private.credit_holds enable row level security;
revoke all on wc_business_private.credit_holds from public,anon,authenticated;
create or replace function wc_business_private.reserve_credit(p_user uuid,p_request uuid,p_max int) returns void language plpgsql security definer set search_path='' as $$
declare available bigint; h wc_business_private.credit_holds%rowtype;
begin
 if not exists(select 1 from wc_business_private.settings where singleton and commercial_enabled) then raise exception 'Commercializzazione disattivata';end if;
 if p_user is null or p_request is null or p_max is null or p_max not between 1 and 100000 then raise exception 'Richiesta non valida';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_user::text,42));
 select * into h from wc_business_private.credit_holds where request_id=p_request;
 if found then if h.user_id=p_user and h.reserved_cents=p_max and h.settled_cents is null then return;else raise exception 'Richiesta in conflitto';end if;end if;
 select coalesce((select sum(delta_cents) from wc_business_private.credit_events where user_id=p_user),0)-coalesce((select sum(reserved_cents) from wc_business_private.credit_holds where user_id=p_user and settled_cents is null),0) into available;
 if available<p_max then raise exception 'Credito insufficiente';end if;
 insert into wc_business_private.credit_holds(request_id,user_id,reserved_cents) values(p_request,p_user,p_max);
end $$;
create or replace function wc_business_private.settle_credit(p_request uuid,p_actual int) returns void language plpgsql security definer set search_path='' as $$
declare h wc_business_private.credit_holds%rowtype;
begin
 if not exists(select 1 from wc_business_private.settings where singleton and commercial_enabled) then raise exception 'Commercializzazione disattivata';end if;
 select * into h from wc_business_private.credit_holds where request_id=p_request;
 if not found or p_actual is null or p_actual<0 or p_actual>h.reserved_cents then raise exception 'Consumo non valido';end if;
 perform pg_advisory_xact_lock(hashtextextended(h.user_id::text,42));
 select * into h from wc_business_private.credit_holds where request_id=p_request for update;
 if h.settled_cents is not null then if h.settled_cents=p_actual then return;else raise exception 'Consumo già chiuso';end if;end if;
 if p_actual>0 then insert into wc_business_private.credit_events(user_id,reason,delta_cents,event_key) values(h.user_id,'usage',-p_actual,'usage:'||p_request::text);end if;
 update wc_business_private.credit_holds set settled_cents=p_actual,settled_at=now() where request_id=p_request;
end $$;
revoke all on function wc_business_private.reserve_credit(uuid,uuid,int),wc_business_private.settle_credit(uuid,int) from public,anon,authenticated;
