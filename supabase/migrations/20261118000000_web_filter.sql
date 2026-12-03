-- On-device web filter: new tamper kind "filter_disabled".
alter table public.tamper_events drop constraint if exists tamper_events_kind_check;
alter table public.tamper_events add constraint tamper_events_kind_check
  check (kind in ('authorization_revoked', 'monitoring_stopped', 'dns_disabled', 'filter_disabled'));

alter table public.protection_events drop constraint if exists protection_events_kind_check;
alter table public.protection_events add constraint protection_events_kind_check
  check (kind in (
    'enabled', 'changed', 'tightened', 'requested', 'approved', 'applied', 'cancelled',
    'pin_set', 'pin_failed', 'dns_disabled', 'filter_disabled', 'authorization_revoked', 'new_device', 'premium_lapsed'));
