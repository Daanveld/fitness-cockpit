-- Fitness Cockpit — schema versie 2
-- * kv: instellingen en app-status per sleutel (profiel, favorieten, planning,
--   persoonlijke teksten). Append-only zoals de rest: nieuwe versie per wijziging.
-- * app_data: de originele app-invoer (JSON) naast de nette kolommen, zodat de
--   app zijn eigen gegevens 1-op-1 terugkrijgt.

begin;

create table public.kv (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null default auth.uid() references auth.users(id) on delete cascade,
  key        text not null check (length(key) between 1 and 100),
  value      jsonb,
  is_deleted boolean not null default false,
  device     text,
  created_at timestamptz not null default now()
);
create index kv_key_idx on public.kv (user_id, key, created_at desc);

alter table public.kv enable row level security;
create policy "eigen kv lezen"     on public.kv for select to authenticated using (user_id = (select auth.uid()));
create policy "eigen kv toevoegen" on public.kv for insert to authenticated with check (user_id = (select auth.uid()));
revoke all on public.kv from anon, authenticated;
grant select, insert on public.kv to authenticated;

create view public.kv_current with (security_invoker = true) as
  select * from (
    select distinct on (user_id, key) * from public.kv
    order by user_id, key, created_at desc, id
  ) latest where not is_deleted;
revoke all on public.kv_current from anon, authenticated;
grant select on public.kv_current to authenticated;

alter table public.workouts add column app_data jsonb;
alter table public.weights  add column app_data jsonb;
alter table public.meals    add column app_data jsonb;

-- Views opnieuw opbouwen zodat ze de nieuwe kolom meenemen
create or replace view public.workouts_current with (security_invoker = true) as
  select * from (select distinct on (user_id, entry_id) * from public.workouts
                 order by user_id, entry_id, created_at desc, id) latest where not is_deleted;
create or replace view public.weights_current with (security_invoker = true) as
  select * from (select distinct on (user_id, entry_id) * from public.weights
                 order by user_id, entry_id, created_at desc, id) latest where not is_deleted;
create or replace view public.meals_current with (security_invoker = true) as
  select * from (select distinct on (user_id, entry_id) * from public.meals
                 order by user_id, entry_id, created_at desc, id) latest where not is_deleted;

alter publication supabase_realtime add table public.kv;

insert into public.schema_meta (version, description)
values (2, 'kv-tabel + app_data-kolommen');

commit;
