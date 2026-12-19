create extension if not exists pg_cron;
create extension if not exists pgcrypto with schema extensions;

create table public.ear_events (
  id uuid primary key,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  device text not null check (device in ('mac','iphone')),
  source text not null check (source in ('ble','motion','connection','manual')),
  state text not null check (state in ('in_ear','out_of_case','in_case','unknown')),
  buds_in_ear smallint check (buds_in_ear between 0 and 2),
  buds_in_case smallint check (buds_in_case between 0 and 2),
  observed_at timestamptz not null,
  received_at timestamptz not null default now(),
  meta jsonb not null default '{}'::jsonb
);
create index ear_events_user_time on public.ear_events (user_id, observed_at desc);

create table public.device_presence (
  user_id uuid not null references auth.users(id) on delete cascade,
  device text not null check (device in ('mac','iphone')),
  source text not null,
  state text not null check (state in ('in_ear','out_of_case','in_case','unknown')),
  buds_in_ear smallint,
  buds_in_case smallint,
  since timestamptz not null,
  last_heartbeat timestamptz not null,
  primary key (user_id, device)
);

create table public.sessions (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('in_ear','out_of_case')),
  started_at timestamptz not null,
  ended_at timestamptz,
  last_evidence_at timestamptz not null,
  sources text[] not null default '{}',
  estimated boolean not null default false,
  close_reason text,
  check (ended_at is null or ended_at >= started_at)
);
create unique index sessions_one_open_per_kind on public.sessions (user_id, kind) where ended_at is null;
create index sessions_user_start on public.sessions (user_id, started_at desc);

create table public.widget_tokens (
  token_hash text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

alter table public.ear_events enable row level security;
alter table public.device_presence enable row level security;
alter table public.sessions enable row level security;
alter table public.widget_tokens enable row level security;

create policy "read own events" on public.ear_events for select to authenticated using (user_id = (select auth.uid()));
create policy "read own presence" on public.device_presence for select to authenticated using (user_id = (select auth.uid()));
create policy "read own sessions" on public.sessions for select to authenticated using (user_id = (select auth.uid()));
-- widget_tokens: no policies (only reachable through security definer functions);
