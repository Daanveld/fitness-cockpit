-- Fitness Cockpit — databaseschema versie 1
-- Uitvoeren in Supabase: SQL Editor -> New query -> plakken -> Run.
--
-- Principes:
--  * Alles is "append-only": rijen worden nooit aangepast of verwijderd.
--    Een correctie is een nieuwe versie met dezelfde entry_id.
--    Verwijderen = nieuwe versie met is_deleted = true.
--  * id         = unieke id van deze versie (UUID, maakt de app zelf aan,
--                 zodat offline invoer later zonder dubbelingen synct)
--    entry_id   = vaste id van de invoer over alle versies heen
--  * Tijden zijn timestamptz (opgeslagen in UTC, app toont Europe/Amsterdam).
--  * Row Level Security: je ziet en schrijft alleen je eigen rijen.
--  * Views "*_current" geven per invoer de laatste, niet-verwijderde versie.

begin;

-- ---------------------------------------------------------------
-- Schemaversie
-- ---------------------------------------------------------------
create table public.schema_meta (
  version     int primary key,
  applied_at  timestamptz not null default now(),
  description text
);
insert into public.schema_meta (version, description)
values (1, 'Init: workouts, weights, meals, events (append-only, RLS)');

-- ---------------------------------------------------------------
-- Gedeelde kolommen (per tabel herhaald, Postgres kent geen overerving
-- die met RLS lekker samenwerkt)
-- ---------------------------------------------------------------

-- Trainingen: één rij = één complete sessie (alle oefeningen en sets als
-- JSON), net als één bestand in inbox\workouts\.
-- exercises: [{ "exercise_title": "Pull Up", "notes": "",
--               "sets": [{ "set_index":0, "set_type":"normal",
--                          "weight_kg":null, "reps":8, "rpe":null }] }]
create table public.workouts (
  id             uuid primary key default gen_random_uuid(),
  entry_id       uuid not null default gen_random_uuid(),
  user_id        uuid not null default auth.uid() references auth.users(id) on delete cascade,
  title          text not null,
  started_at     timestamptz not null,
  ended_at       timestamptz,
  notes          text,
  exercises      jsonb not null default '[]'::jsonb
                 check (jsonb_typeof(exercises) = 'array'),
  source         text not null default 'app'
                 check (source in ('app','hevy-import','renpho-import','apple-health')),
  device         text,
  is_deleted     boolean not null default false,
  schema_version smallint not null default 1,
  created_at     timestamptz not null default now(),
  check (ended_at is null or ended_at >= started_at)
);

create table public.weights (
  id             uuid primary key default gen_random_uuid(),
  entry_id       uuid not null default gen_random_uuid(),
  user_id        uuid not null default auth.uid() references auth.users(id) on delete cascade,
  measured_at    timestamptz not null,
  weight_kg      numeric(5,2) not null check (weight_kg between 30 and 250),
  notes          text,
  source         text not null default 'app'
                 check (source in ('app','hevy-import','renpho-import','apple-health')),
  device         text,
  is_deleted     boolean not null default false,
  schema_version smallint not null default 1,
  created_at     timestamptz not null default now()
);

-- Voeding is altijd een schatting, tenzij expliciet anders.
create table public.meals (
  id             uuid primary key default gen_random_uuid(),
  entry_id       uuid not null default gen_random_uuid(),
  user_id        uuid not null default auth.uid() references auth.users(id) on delete cascade,
  eaten_at       timestamptz not null,
  moment         text check (moment in ('ontbijt','lunch','avondeten','snack','shake','overig')),
  name           text not null,
  kcal           int check (kcal between 0 and 10000),
  protein_g      numeric(6,1) check (protein_g between 0 and 1000),
  is_estimate    boolean not null default true,
  items          jsonb not null default '[]'::jsonb
                 check (jsonb_typeof(items) = 'array'),
  source         text not null default 'app'
                 check (source in ('app','hevy-import','renpho-import','apple-health')),
  device         text,
  is_deleted     boolean not null default false,
  schema_version smallint not null default 1,
  created_at     timestamptz not null default now()
);

-- Blessures, vakanties, ziekte: analyses houden hier rekening mee.
create table public.events (
  id                    uuid primary key default gen_random_uuid(),
  entry_id              uuid not null default gen_random_uuid(),
  user_id               uuid not null default auth.uid() references auth.users(id) on delete cascade,
  kind                  text not null check (kind in ('blessure','vakantie','ziek','overig')),
  title                 text not null,
  starts_on             date not null,
  ends_on               date,
  exclude_from_analysis boolean not null default true,
  notes                 text,
  source                text not null default 'app'
                        check (source in ('app','hevy-import','renpho-import','apple-health')),
  device                text,
  is_deleted            boolean not null default false,
  schema_version        smallint not null default 1,
  created_at            timestamptz not null default now(),
  check (ends_on is null or ends_on >= starts_on)
);

-- ---------------------------------------------------------------
-- Indexen (snel "laatste versie per invoer" en tijdlijnen)
-- ---------------------------------------------------------------
create index workouts_entry_idx on public.workouts (user_id, entry_id, created_at desc);
create index workouts_time_idx  on public.workouts (user_id, started_at desc);
create index weights_entry_idx  on public.weights  (user_id, entry_id, created_at desc);
create index weights_time_idx   on public.weights  (user_id, measured_at desc);
create index meals_entry_idx    on public.meals    (user_id, entry_id, created_at desc);
create index meals_time_idx     on public.meals    (user_id, eaten_at desc);
create index events_entry_idx   on public.events   (user_id, entry_id, created_at desc);

-- ---------------------------------------------------------------
-- Row Level Security: alleen lezen en toevoegen, alleen eigen rijen.
-- Er zijn bewust GEEN update- of delete-regels: niets wordt overschreven.
-- ---------------------------------------------------------------
alter table public.schema_meta enable row level security;
alter table public.workouts    enable row level security;
alter table public.weights     enable row level security;
alter table public.meals       enable row level security;
alter table public.events      enable row level security;

create policy "ingelogd mag schemaversie lezen" on public.schema_meta
  for select to authenticated using (true);

create policy "eigen workouts lezen"    on public.workouts for select to authenticated using (user_id = (select auth.uid()));
create policy "eigen workouts toevoegen" on public.workouts for insert to authenticated with check (user_id = (select auth.uid()));
create policy "eigen gewicht lezen"     on public.weights  for select to authenticated using (user_id = (select auth.uid()));
create policy "eigen gewicht toevoegen" on public.weights  for insert to authenticated with check (user_id = (select auth.uid()));
create policy "eigen maaltijden lezen"     on public.meals for select to authenticated using (user_id = (select auth.uid()));
create policy "eigen maaltijden toevoegen" on public.meals for insert to authenticated with check (user_id = (select auth.uid()));
create policy "eigen events lezen"     on public.events for select to authenticated using (user_id = (select auth.uid()));
create policy "eigen events toevoegen" on public.events for insert to authenticated with check (user_id = (select auth.uid()));

-- Rechten: niet-ingelogd (anon) krijgt niets; ingelogd alleen select + insert.
revoke all on public.schema_meta, public.workouts, public.weights, public.meals, public.events from anon, authenticated;
grant select         on public.schema_meta to authenticated;
grant select, insert on public.workouts, public.weights, public.meals, public.events to authenticated;

-- ---------------------------------------------------------------
-- Views: actuele stand (laatste versie per entry_id, verwijderd = weg).
-- security_invoker zorgt dat de RLS-regels hierboven ook hier gelden.
-- ---------------------------------------------------------------
create view public.workouts_current with (security_invoker = true) as
  select * from (
    select distinct on (user_id, entry_id) * from public.workouts
    order by user_id, entry_id, created_at desc, id
  ) latest where not is_deleted;

create view public.weights_current with (security_invoker = true) as
  select * from (
    select distinct on (user_id, entry_id) * from public.weights
    order by user_id, entry_id, created_at desc, id
  ) latest where not is_deleted;

create view public.meals_current with (security_invoker = true) as
  select * from (
    select distinct on (user_id, entry_id) * from public.meals
    order by user_id, entry_id, created_at desc, id
  ) latest where not is_deleted;

create view public.events_current with (security_invoker = true) as
  select * from (
    select distinct on (user_id, entry_id) * from public.events
    order by user_id, entry_id, created_at desc, id
  ) latest where not is_deleted;

revoke all on public.workouts_current, public.weights_current, public.meals_current, public.events_current from anon, authenticated;
grant select on public.workouts_current, public.weights_current, public.meals_current, public.events_current to authenticated;

-- ---------------------------------------------------------------
-- Realtime: laptop en telefoon krijgen nieuwe rijen direct binnen.
-- ---------------------------------------------------------------
alter publication supabase_realtime add table public.workouts, public.weights, public.meals, public.events;

commit;
