-- ============================================================================
-- LOCKED — Adult Content Protection (Premium)
-- Settings are server-authoritative: clients can READ them but every change
-- goes through edge functions, which require partner approval (or a cooling-off
-- period) for anything that weakens protection, and notify partners.
-- ============================================================================

create table public.protection_settings (
  user_id                uuid primary key references public.profiles(id) on delete cascade,
  enabled                boolean not null default true,     -- on by default
  strict                 boolean not null default false,
  safe_search            boolean not null default true,     -- filtered DNS + SafeSearch
  app_rating_max         int not null default 1000 check (app_rating_max in (100, 200, 300, 600, 1000)),
  block_app_installs     boolean not null default false,
  extra_blocked_domains  text[] not null default '{}',
  allowed_domains        text[] not null default '{}',
  high_risk_count        int not null default 0 check (high_risk_count between 0 and 200),
  pin_hash               text,
  pin_holder             text check (pin_holder in ('user', 'partner')),
  pin_attempts           int not null default 0,
  pin_locked_until       timestamptz,
  updated_at             timestamptz not null default now(),
  check (cardinality(extra_blocked_domains) <= 300),
  check (cardinality(allowed_domains) <= 50)
);
create trigger protection_settings_touch before update on public.protection_settings
  for each row execute function public.touch_updated_at();

-- Every account gets a row (protection is active by default once Premium).
insert into public.protection_settings (user_id) select id from public.profiles on conflict do nothing;

create or replace function public.handle_new_profile_protection()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.protection_settings (user_id) values (new.id) on conflict do nothing;
  return new;
end $$;
create trigger on_profile_created_protection after insert on public.profiles
  for each row execute function public.handle_new_profile_protection();

create table public.protection_change_requests (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references public.profiles(id) on delete cascade,
  change        jsonb not null,
  summary       text not null check (char_length(summary) between 1 and 600),
  requires_code boolean not null,
  code_hash     text,
  attempts      int not null default 0,
  status        text not null default 'pending'
                check (status in ('pending', 'approved', 'applied', 'cancelled', 'expired', 'superseded')),
  effective_at  timestamptz not null default now(),   -- cooling-off end
  expires_at    timestamptz not null,
  approved_at   timestamptz,
  applied_at    timestamptz,
  created_at    timestamptz not null default now()
);
create index protection_requests_user_idx on public.protection_change_requests(user_id, created_at desc);

create table public.protection_events (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.profiles(id) on delete cascade,
  kind        text not null check (kind in (
                'enabled', 'changed', 'tightened', 'requested', 'approved', 'applied', 'cancelled',
                'pin_set', 'pin_failed', 'dns_disabled', 'authorization_revoked', 'new_device', 'premium_lapsed')),
  detail      text,
  created_at  timestamptz not null default now()
);
create index protection_events_user_idx on public.protection_events(user_id, created_at desc);

-- Curated, remotely-updatable domain list (supplements Apple's built-in filter).
create table public.blocklist_domains (
  domain      text primary key check (domain = lower(domain) and domain ~ '^[a-z0-9.-]+\.[a-z]{2,}$'),
  category    text not null default 'adult' check (category in ('adult', 'proxy', 'image_host')),
  priority    int not null default 100,
  added_at    timestamptz not null default now()
);

-- Tamper kinds used by report-tamper
alter table public.tamper_events drop constraint if exists tamper_events_kind_check;
alter table public.tamper_events add constraint tamper_events_kind_check
  check (kind in ('authorization_revoked', 'monitoring_stopped', 'dns_disabled'));

-- RLS: read-only for owners; writes only via service role (edge functions)
alter table public.protection_settings        enable row level security;
alter table public.protection_change_requests enable row level security;
alter table public.protection_events          enable row level security;
alter table public.blocklist_domains          enable row level security;

create policy protection_settings_select on public.protection_settings
  for select to authenticated using (user_id = auth.uid());
create policy protection_requests_select on public.protection_change_requests
  for select to authenticated using (user_id = auth.uid());
create policy protection_events_select on public.protection_events
  for select to authenticated using (user_id = auth.uid());
create policy blocklist_select on public.blocklist_domains
  for select to authenticated using (true);

revoke insert, update, delete on public.protection_settings, public.protection_change_requests,
  public.protection_events, public.blocklist_domains from authenticated, anon;

-- Never expose secrets to clients.
revoke select on public.protection_settings from authenticated, anon;
grant select (user_id, enabled, strict, safe_search, app_rating_max, block_app_installs,
              extra_blocked_domains, allowed_domains, high_risk_count, pin_holder, updated_at)
  on public.protection_settings to authenticated;
revoke select on public.protection_change_requests from authenticated, anon;
grant select (id, user_id, change, summary, requires_code, status, effective_at, expires_at,
              approved_at, applied_at, created_at)
  on public.protection_change_requests to authenticated;

-- Seed: high-traffic adult domains. Apple's built-in filter covers the long tail;
-- extend this table from the dashboard without shipping an app update.
insert into public.blocklist_domains (domain, priority) values
  ('pornhub.com', 1), ('xvideos.com', 1), ('xnxx.com', 1), ('xhamster.com', 1), ('onlyfans.com', 1),
  ('chaturbate.com', 2), ('stripchat.com', 2), ('youporn.com', 2), ('redtube.com', 2), ('spankbang.com', 2),
  ('eporner.com', 3), ('tnaflix.com', 3), ('youjizz.com', 3), ('motherless.com', 3), ('bongacams.com', 3),
  ('livejasmin.com', 3), ('cam4.com', 3), ('camsoda.com', 3), ('fansly.com', 3), ('manyvids.com', 3),
  ('rule34.xxx', 4), ('e-hentai.org', 4), ('nhentai.net', 4), ('hentaihaven.xxx', 4), ('literotica.com', 4),
  ('brazzers.com', 4), ('realitykings.com', 4), ('naughtyamerica.com', 4), ('bangbros.com', 4), ('xart.com', 4),
  ('porn.com', 5), ('sex.com', 5), ('beeg.com', 5), ('hclips.com', 5), ('txxx.com', 5),
  ('porntrex.com', 5), ('thumbzilla.com', 5), ('tube8.com', 5), ('drtuber.com', 5), ('sunporno.com', 5)
on conflict do nothing;
