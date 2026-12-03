-- Partner approval for weakening changes to core LOCKED settings
-- (daily limit, blocked apps, essentials, schedules, Focus, partners, Strict Mode).
-- Requests are created and resolved only by the settings-guard edge function.

create table if not exists public.guard_requests (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references auth.users(id) on delete cascade,
  kind        text not null,
  summary     text not null,
  code_hash   text not null,
  status      text not null default 'pending'
              check (status in ('pending', 'applied', 'cancelled', 'expired', 'superseded')),
  attempts    int not null default 0,
  expires_at  timestamptz not null,
  created_at  timestamptz not null default now(),
  applied_at  timestamptz
);

create index if not exists guard_requests_user_idx on public.guard_requests (user_id, created_at desc);

alter table public.guard_requests enable row level security;

create policy guard_requests_select on public.guard_requests
  for select to authenticated using (user_id = auth.uid());

revoke insert, update, delete on public.guard_requests from anon, authenticated;
