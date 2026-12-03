-- ============================================================================
-- LOCKED — initial schema
-- Accountability, lockouts, one-time unlock codes, partners, premium features.
-- Usage data (Screen Time) never leaves the device; only lockout events sync.
-- ============================================================================

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
create or replace function public.touch_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end $$;

-- ---------------------------------------------------------------------------
-- Profiles
-- ---------------------------------------------------------------------------
create table public.profiles (
  id                         uuid primary key references auth.users(id) on delete cascade,
  display_name               text check (display_name is null or char_length(display_name) between 1 and 60),
  daily_limit_minutes        int  not null default 60  check (daily_limit_minutes between 5 and 720),
  relock_allowance_minutes   int  not null default 15  check (relock_allowance_minutes between 5 and 120),
  strict_mode                boolean not null default false,
  blocked_domains            text[] not null default '{}',
  timezone                   text not null default 'UTC',
  onboarding_completed_at    timestamptz,
  -- Server-managed (never writable by clients)
  is_premium                 boolean not null default false,
  premium_product_id         text,
  premium_expires_at         timestamptz,
  premium_environment        text,
  app_account_token          uuid not null default gen_random_uuid() unique,
  created_at                 timestamptz not null default now(),
  updated_at                 timestamptz not null default now()
);

create trigger profiles_touch before update on public.profiles
  for each row execute function public.touch_updated_at();

create or replace function public.has_premium(uid uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(
    (select p.is_premium and (p.premium_expires_at is null or p.premium_expires_at > now())
       from public.profiles p where p.id = uid),
    false);
$$;

-- Auto-create profile on sign-up
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, display_name)
  values (new.id, nullif(trim(coalesce(new.raw_user_meta_data->>'display_name', '')), ''))
  on conflict (id) do nothing;
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- Premium-only profile fields are enforced server-side.
create or replace function public.guard_profile_premium_fields()
returns trigger language plpgsql as $$
begin
  if not public.has_premium(new.id) then
    if new.strict_mode and not coalesce(old.strict_mode, false) then
      raise exception 'Strict Mode requires LOCKED Premium' using errcode = 'P0001';
    end if;
    if cardinality(new.blocked_domains) > 0 and new.blocked_domains is distinct from old.blocked_domains then
      raise exception 'Website blocking requires LOCKED Premium' using errcode = 'P0001';
    end if;
  end if;
  if cardinality(new.blocked_domains) > 50 then
    raise exception 'A maximum of 50 domains can be blocked' using errcode = 'P0001';
  end if;
  return new;
end $$;

create trigger profiles_guard_premium before update on public.profiles
  for each row execute function public.guard_profile_premium_fields();

-- ---------------------------------------------------------------------------
-- Devices (long-lived, revocable keys used by Screen Time extensions, which
-- cannot safely share the rotating Supabase refresh token with the app)
-- ---------------------------------------------------------------------------
create table public.device_keys (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references public.profiles(id) on delete cascade,
  device_id    text not null check (char_length(device_id) between 8 and 128),
  device_name  text,
  key_hash     text not null unique,
  created_at   timestamptz not null default now(),
  last_used_at timestamptz,
  revoked_at   timestamptz
);
create index device_keys_user_idx on public.device_keys(user_id);

-- Encoded FamilyActivitySelection blobs (tokens are device-scoped, stored so a
-- reinstall on the same device restores the configuration).
create table public.device_configs (
  user_id              uuid not null references public.profiles(id) on delete cascade,
  device_id            text not null,
  social_selection     text,
  essential_selection  text,
  updated_at           timestamptz not null default now(),
  primary key (user_id, device_id)
);
create trigger device_configs_touch before update on public.device_configs
  for each row execute function public.touch_updated_at();

-- ---------------------------------------------------------------------------
-- Accountability partners
-- ---------------------------------------------------------------------------
create table public.partners (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references public.profiles(id) on delete cascade,
  name          text not null check (char_length(name) between 1 and 80),
  email         text not null check (email = lower(email) and email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  status        text not null default 'pending' check (status in ('pending','active','declined')),
  invited_at    timestamptz,
  responded_at  timestamptz,
  created_at    timestamptz not null default now(),
  unique (user_id, email)
);
create index partners_user_idx on public.partners(user_id);

-- Invite tokens live in their own table so clients can never read them.
create table public.partner_invites (
  token       uuid primary key default gen_random_uuid(),
  partner_id  uuid not null references public.partners(id) on delete cascade,
  created_at  timestamptz not null default now()
);

create or replace function public.enforce_partner_limit()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  existing int;
  max_allowed int;
begin
  select count(*) into existing from public.partners where user_id = new.user_id;
  max_allowed := case when public.has_premium(new.user_id) then 5 else 1 end;
  if existing >= max_allowed then
    raise exception 'Partner limit reached (% allowed on your plan)', max_allowed using errcode = 'P0001';
  end if;
  return new;
end $$;

create trigger partners_limit before insert on public.partners
  for each row execute function public.enforce_partner_limit();

-- ---------------------------------------------------------------------------
-- Blocking schedules
-- ---------------------------------------------------------------------------
create table public.schedules (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references public.profiles(id) on delete cascade,
  name          text not null check (char_length(name) between 1 and 40),
  kind          text not null default 'block' check (kind in ('block','sleep')),
  start_minute  int  not null check (start_minute between 0 and 1439),
  end_minute    int  not null check (end_minute between 0 and 1439),
  weekdays      smallint[] not null default '{1,2,3,4,5,6,7}',
  enabled       boolean not null default true,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  check (start_minute <> end_minute),
  check (cardinality(weekdays) between 1 and 7 and weekdays <@ '{1,2,3,4,5,6,7}'::smallint[])
);
create index schedules_user_idx on public.schedules(user_id);
create trigger schedules_touch before update on public.schedules
  for each row execute function public.touch_updated_at();

create or replace function public.enforce_schedule_rules()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  premium boolean := public.has_premium(new.user_id);
  existing int;
begin
  if not premium then
    if new.kind = 'sleep' then
      raise exception 'Sleep Mode requires LOCKED Premium' using errcode = 'P0001';
    end if;
    if cardinality(new.weekdays) <> 7 then
      raise exception 'Custom weekdays are an advanced schedule (Premium)' using errcode = 'P0001';
    end if;
  end if;
  if tg_op = 'INSERT' then
    select count(*) into existing from public.schedules where user_id = new.user_id;
    if existing >= (case when premium then 8 else 1 end) then
      raise exception 'Schedule limit reached for your plan' using errcode = 'P0001';
    end if;
  end if;
  return new;
end $$;

create trigger schedules_rules before insert or update on public.schedules
  for each row execute function public.enforce_schedule_rules();

-- ---------------------------------------------------------------------------
-- Lockouts & one-time unlock codes
-- ---------------------------------------------------------------------------
create table public.lockouts (
  id                 uuid primary key,                -- generated on device (idempotency key)
  user_id            uuid not null references public.profiles(id) on delete cascade,
  device_id          text,
  stage              int  not null default 0 check (stage between 0 and 64),
  started_at         timestamptz not null,
  auto_unlock_at     timestamptz not null,
  ended_at           timestamptz,
  end_reason         text check (end_reason in ('code','timeout')),
  code_sent_at       timestamptz,
  partners_notified  int not null default 0,
  created_at         timestamptz not null default now(),
  check (auto_unlock_at > started_at and auto_unlock_at <= started_at + interval '61 minutes'),
  check ((ended_at is null) = (end_reason is null))
);
create index lockouts_user_started_idx on public.lockouts(user_id, started_at desc);

create table public.unlock_codes (
  id          uuid primary key default gen_random_uuid(),
  lockout_id  uuid not null references public.lockouts(id) on delete cascade,
  user_id     uuid not null references public.profiles(id) on delete cascade,
  code_hash   text not null,
  attempts    int not null default 0,
  expires_at  timestamptz not null,
  used_at     timestamptz,
  created_at  timestamptz not null default now()
);
create index unlock_codes_lockout_idx on public.unlock_codes(lockout_id, created_at desc);
create index unlock_codes_user_day_idx on public.unlock_codes(user_id, created_at desc);

-- Offline history sync: lockouts that ended by timeout while the device could
-- not reach the server. Code unlocks can ONLY be recorded by verify-unlock-code.
create or replace function public.record_lockout_timeout(
  p_id uuid, p_device_id text, p_stage int,
  p_started_at timestamptz, p_auto_unlock_at timestamptz)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then
    raise exception 'Not authenticated' using errcode = '42501';
  end if;
  if p_auto_unlock_at > now() + interval '1 minute' then
    raise exception 'Lockout has not timed out yet' using errcode = 'P0001';
  end if;

  insert into public.lockouts (id, user_id, device_id, stage, started_at, auto_unlock_at, ended_at, end_reason)
  values (p_id, auth.uid(), p_device_id, p_stage, p_started_at, p_auto_unlock_at, p_auto_unlock_at, 'timeout')
  on conflict (id) do update
    set ended_at = coalesce(public.lockouts.ended_at, excluded.ended_at),
        end_reason = coalesce(public.lockouts.end_reason, excluded.end_reason)
    where public.lockouts.user_id = auth.uid();
end $$;

-- ---------------------------------------------------------------------------
-- Premium: challenges & AI coach
-- ---------------------------------------------------------------------------
create table public.challenges (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null references public.profiles(id) on delete cascade,
  title           text not null check (char_length(title) between 1 and 60),
  kind            text not null check (kind in ('limit','lockout_free','strict','custom')),
  target_minutes  int check (target_minutes is null or target_minutes between 5 and 720),
  duration_days   int not null check (duration_days between 1 and 90),
  start_date      date not null default current_date,
  status          text not null default 'active' check (status in ('active','completed','failed','abandoned')),
  created_at      timestamptz not null default now()
);
create index challenges_user_idx on public.challenges(user_id);

create or replace function public.enforce_challenge_premium()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not public.has_premium(new.user_id) then
    raise exception 'Custom challenges require LOCKED Premium' using errcode = 'P0001';
  end if;
  return new;
end $$;
create trigger challenges_premium before insert on public.challenges
  for each row execute function public.enforce_challenge_premium();

create table public.coach_messages (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.profiles(id) on delete cascade,
  role        text not null check (role in ('user','assistant')),
  content     text not null check (char_length(content) between 1 and 8000),
  created_at  timestamptz not null default now()
);
create index coach_messages_user_idx on public.coach_messages(user_id, created_at desc);

-- Accountability alerts when protection is switched off.
create table public.tamper_events (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.profiles(id) on delete cascade,
  kind        text not null check (kind in ('authorization_revoked','monitoring_stopped')),
  created_at  timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------------
alter table public.profiles        enable row level security;
alter table public.device_keys     enable row level security;
alter table public.device_configs  enable row level security;
alter table public.partners        enable row level security;
alter table public.partner_invites enable row level security;
alter table public.schedules       enable row level security;
alter table public.lockouts        enable row level security;
alter table public.unlock_codes    enable row level security;
alter table public.challenges      enable row level security;
alter table public.coach_messages  enable row level security;
alter table public.tamper_events   enable row level security;

-- profiles: read/update own row; premium columns are not client-writable
create policy profiles_select on public.profiles for select to authenticated using (id = auth.uid());
create policy profiles_update on public.profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());
revoke update on public.profiles from authenticated, anon;
grant update (display_name, daily_limit_minutes, relock_allowance_minutes, strict_mode,
              blocked_domains, timezone, onboarding_completed_at)
  on public.profiles to authenticated;

-- device configs
create policy device_configs_all on public.device_configs for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- partners: clients add/remove/read; status is server-managed
create policy partners_select on public.partners for select to authenticated using (user_id = auth.uid());
create policy partners_insert on public.partners for insert to authenticated with check (user_id = auth.uid() and status = 'pending');
create policy partners_delete on public.partners for delete to authenticated using (user_id = auth.uid());
revoke update on public.partners from authenticated, anon;

-- schedules
create policy schedules_all on public.schedules for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- lockouts: read-only for clients (writes via edge functions / RPC)
create policy lockouts_select on public.lockouts for select to authenticated using (user_id = auth.uid());

-- challenges
create policy challenges_select on public.challenges for select to authenticated using (user_id = auth.uid());
create policy challenges_insert on public.challenges for insert to authenticated with check (user_id = auth.uid());
create policy challenges_update on public.challenges for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy challenges_delete on public.challenges for delete to authenticated using (user_id = auth.uid());

-- coach messages: read own; inserts via edge function only
create policy coach_select on public.coach_messages for select to authenticated using (user_id = auth.uid());

-- device_keys, partner_invites, unlock_codes, tamper_events: no client policies (service role only)

revoke execute on function public.record_lockout_timeout(uuid, text, int, timestamptz, timestamptz) from public, anon;
grant execute on function public.record_lockout_timeout(uuid, text, int, timestamptz, timestamptz) to authenticated;
