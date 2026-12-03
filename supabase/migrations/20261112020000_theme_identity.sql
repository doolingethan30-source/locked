-- Visual identity (Original / Women's Mode). Cosmetic only: no feature,
-- limit, protection or price depends on it.
alter table public.profiles
  add column if not exists theme_identity text not null default 'original'
  check (theme_identity in ('original', 'women'));

grant update (theme_identity) on public.profiles to authenticated;
