-- Approved-websites-only mode for Adult Content Protection.
-- When on, every website is blocked except protection_settings.allowed_domains.
-- Turning it off weakens protection, so it goes through partner approval
-- (enforced by the protection-update edge function).
alter table public.protection_settings
  add column if not exists allowlist_only boolean not null default false;

-- Clients may only read listed columns of protection_settings; allow the new one.
grant select (allowlist_only) on public.protection_settings to authenticated;
