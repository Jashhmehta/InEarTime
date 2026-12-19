alter publication supabase_realtime add table public.device_presence, public.sessions;
select cron.schedule('ineartime-close-stale', '* * * * *', $$select public.close_stale_sessions()$$);
