alter table public.pi_activities
add column if not exists estimated_value numeric(12,2) not null default 0
check (estimated_value >= 0);
