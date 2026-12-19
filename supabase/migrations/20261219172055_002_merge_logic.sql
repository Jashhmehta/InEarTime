-- Open/extend/close one session kind for a user
create or replace function public._apply_session(p_user uuid, p_kind text, p_active boolean, p_since timestamptz, p_device text)
returns void language plpgsql security definer set search_path = '' as $$
declare s public.sessions%rowtype;
begin
  select * into s from public.sessions
   where user_id = p_user and kind = p_kind and ended_at is null for update;
  if p_active then
    if not found then
      insert into public.sessions (user_id, kind, started_at, last_evidence_at, sources)
      values (p_user, p_kind, least(p_since, now()), now(), array[p_device]);
    else
      update public.sessions set
        estimated = estimated or (s.last_evidence_at < now() - interval '3 minutes'),
        last_evidence_at = now(),
        sources = case when p_device = any(s.sources) then s.sources else s.sources || p_device end
      where id = s.id;
    end if;
  elsif found then
    update public.sessions set
      ended_at = greatest(s.started_at, least(p_since, now())),
      close_reason = 'state_change'
    where id = s.id;
  end if;
end $$;

-- Merge device claims: freshest (<3 min) non-unknown claim wins, Mac before iPhone
create or replace function public._recompute(p_user uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare m public.device_presence%rowtype;
begin
  select * into m from public.device_presence
   where user_id = p_user and state <> 'unknown'
     and last_heartbeat > now() - interval '3 minutes'
   order by case device when 'mac' then 0 else 1 end
   limit 1;
  if not found then
    return; -- no live evidence: open sessions stay open but stop accruing
  end if;
  perform public._apply_session(p_user, 'in_ear', m.state = 'in_ear', m.since, m.device);
  perform public._apply_session(p_user, 'out_of_case', m.state in ('in_ear','out_of_case'), m.since, m.device);
end $$;

-- Today's totals for one user (shared by app RPC and widget RPC)
create or replace function public._summary_for(p_user uuid, p_tz text default 'Asia/Kolkata')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare d0 timestamptz; d1 timestamptz; r jsonb;
begin
  d0 := date_trunc('day', now() at time zone p_tz) at time zone p_tz;
  d1 := d0 + interval '1 day';
  with s as (
    select kind, started_at, ended_at,
      coalesce(ended_at, case when last_evidence_at > now() - interval '3 minutes' then now() else last_evidence_at end) as eff_end,
      (ended_at is null and last_evidence_at > now() - interval '3 minutes') as live,
      estimated
    from public.sessions
    where user_id = p_user and started_at < d1 and coalesce(ended_at, now()) > d0
  )
  select jsonb_build_object(
    'day_start', d0,
    'server_now', now(),
    'in_ear_seconds', coalesce(sum(extract(epoch from greatest(least(eff_end, d1) - greatest(started_at, d0), interval '0'))) filter (where kind = 'in_ear'), 0)::bigint,
    'out_of_case_seconds', coalesce(sum(extract(epoch from greatest(least(eff_end, d1) - greatest(started_at, d0), interval '0'))) filter (where kind = 'out_of_case'), 0)::bigint,
    'estimated_in_ear_seconds', coalesce(sum(extract(epoch from greatest(least(eff_end, d1) - greatest(started_at, d0), interval '0'))) filter (where kind = 'in_ear' and estimated), 0)::bigint,
    'is_in_ear', coalesce(bool_or(live) filter (where kind = 'in_ear'), false),
    'is_out_of_case', coalesce(bool_or(live) filter (where kind = 'out_of_case'), false),
    'current_in_ear_started_at', max(started_at) filter (where kind = 'in_ear' and ended_at is null)
  ) into r from s;
  r := r || jsonb_build_object(
    'tracker_live', exists (select 1 from public.device_presence where user_id = p_user and last_heartbeat > now() - interval '3 minutes'),
    'last_heartbeat', (select max(last_heartbeat) from public.device_presence where user_id = p_user),
    'devices', coalesce((select jsonb_agg(jsonb_build_object(
        'device', device, 'state', state, 'buds_in_ear', buds_in_ear, 'buds_in_case', buds_in_case,
        'since', since, 'last_heartbeat', last_heartbeat) order by device)
      from public.device_presence where user_id = p_user), '[]'::jsonb)
  );
  return r;
end $$;

-- Main write RPC. Call on every debounced state change (with a new p_event_id)
-- and every 60 s as a heartbeat (p_event_id = null, same current state).
create or replace function public.report_state(
  p_device text, p_source text, p_state text,
  p_buds_in_ear smallint default null, p_buds_in_case smallint default null,
  p_observed_at timestamptz default now(), p_event_id uuid default null,
  p_meta jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  cur public.device_presence%rowtype;
  obs timestamptz := least(coalesce(p_observed_at, now()), now());
begin
  if uid is null then raise exception 'not authenticated'; end if;

  if p_event_id is not null then
    insert into public.ear_events (id, user_id, device, source, state, buds_in_ear, buds_in_case, observed_at, meta)
    values (p_event_id, uid, p_device, p_source, p_state, p_buds_in_ear, p_buds_in_case, obs, coalesce(p_meta, '{}'::jsonb))
    on conflict (id) do nothing;
  end if;

  select * into cur from public.device_presence where user_id = uid and device = p_device for update;
  if not found then
    insert into public.device_presence (user_id, device, source, state, buds_in_ear, buds_in_case, since, last_heartbeat)
    values (uid, p_device, p_source, p_state, p_buds_in_ear, p_buds_in_case, obs, obs);
  elsif obs >= cur.last_heartbeat then
    update public.device_presence set
      source = p_source, state = p_state,
      buds_in_ear = p_buds_in_ear, buds_in_case = p_buds_in_case,
      since = case when cur.state = p_state then cur.since else obs end,
      last_heartbeat = obs
    where user_id = uid and device = p_device;
  end if; -- older replayed events are kept as history only

  perform public._recompute(uid);
  return public._summary_for(uid);
end $$;

create or replace function public.today_summary(p_tz text default 'Asia/Kolkata')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  return public._summary_for(auth.uid(), p_tz);
end $$;

-- Widget reads with a long-lived personal token (no login inside the widget)
create or replace function public.widget_summary(p_token text, p_tz text default 'Asia/Kolkata')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare uid uuid;
begin
  select user_id into uid from public.widget_tokens
   where token_hash = encode(extensions.digest(p_token, 'sha256'), 'hex');
  if uid is null then raise exception 'invalid token'; end if;
  return public._summary_for(uid, p_tz);
end $$;

-- Admin-only: run in the SQL editor to mint a widget token for an account
create or replace function public.issue_widget_token(p_email text)
returns text language plpgsql security definer set search_path = '' as $$
declare uid uuid; tok text;
begin
  select id into uid from auth.users where email = p_email;
  if uid is null then raise exception 'no user with that email'; end if;
  tok := encode(extensions.gen_random_bytes(24), 'hex');
  insert into public.widget_tokens (token_hash, user_id)
  values (encode(extensions.digest(tok, 'sha256'), 'hex'), uid);
  return tok;
end $$;

create or replace function public.daily_totals(p_days integer default 30, p_tz text default 'Asia/Kolkata')
returns table (day date, in_ear_seconds bigint, out_of_case_seconds bigint)
language sql stable security definer set search_path = '' as $$
  with days as (
    select d::date as day, (d at time zone p_tz) as d0, ((d + interval '1 day') at time zone p_tz) as d1
    from generate_series(
      date_trunc('day', now() at time zone p_tz) - make_interval(days => greatest(p_days, 1) - 1),
      date_trunc('day', now() at time zone p_tz),
      interval '1 day') as d
  ), s as (
    select kind, started_at,
      coalesce(ended_at, case when last_evidence_at > now() - interval '3 minutes' then now() else last_evidence_at end) as eff_end
    from public.sessions where user_id = auth.uid()
  )
  select days.day,
    coalesce(sum(extract(epoch from greatest(least(s.eff_end, days.d1) - greatest(s.started_at, days.d0), interval '0'))) filter (where s.kind = 'in_ear'), 0)::bigint,
    coalesce(sum(extract(epoch from greatest(least(s.eff_end, days.d1) - greatest(s.started_at, days.d0), interval '0'))) filter (where s.kind = 'out_of_case'), 0)::bigint
  from days left join s on s.started_at < days.d1 and s.eff_end > days.d0
  group by days.day order by days.day;
$$;

-- Cron: close sessions with no evidence for 3 h, ending them at the last evidence
create or replace function public.close_stale_sessions()
returns integer language plpgsql security definer set search_path = '' as $$
declare n integer;
begin
  update public.sessions set
    ended_at = greatest(started_at, last_evidence_at),
    close_reason = 'stale_cap', estimated = true
  where ended_at is null and last_evidence_at < now() - interval '3 hours';
  get diagnostics n = row_count;
  return n;
end $$;

-- Privileges
revoke execute on function public._apply_session(uuid, text, boolean, timestamptz, text) from public, anon, authenticated;
revoke execute on function public._recompute(uuid) from public, anon, authenticated;
revoke execute on function public._summary_for(uuid, text) from public, anon, authenticated;
revoke execute on function public.issue_widget_token(text) from public, anon, authenticated;
revoke execute on function public.close_stale_sessions() from public, anon, authenticated;
revoke execute on function public.report_state(text, text, text, smallint, smallint, timestamptz, uuid, jsonb) from public, anon;
revoke execute on function public.today_summary(text) from public, anon;
revoke execute on function public.daily_totals(integer, text) from public, anon;
grant execute on function public.report_state(text, text, text, smallint, smallint, timestamptz, uuid, jsonb) to authenticated;
grant execute on function public.today_summary(text) to authenticated;
grant execute on function public.daily_totals(integer, text) to authenticated;
revoke execute on function public.widget_summary(text, text) from public;
grant execute on function public.widget_summary(text, text) to anon, authenticated;
