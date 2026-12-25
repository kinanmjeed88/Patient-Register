-- Bootstrap for PLAIN local Postgres only (docker/postgres, pgserver, etc.).
-- Do NOT run this on Supabase: roles anon/authenticated and the default
-- privileges already exist there.
--
-- Creates the two roles referenced by supabase/migrations/0001_init.sql and
-- grants the baseline privileges Supabase gives to `authenticated` by default
-- (the migration then revokes DELETE/TRUNCATE from authenticated and
-- everything from anon).
--
-- Run order on a fresh local database (as a superuser):
--   1. supabase/tests/bootstrap_local.sql
--   2. supabase/migrations/0001_init.sql through
--      0010_fail_closed_account_permissions.sql
--      (apply the numbered files in order; 0005/0006 are live-only legacy files)
--   3. supabase/tests/rls_check.sql   (optional; requires 0008/0009/0010)
--   4. supabase/tests/secondary_permissions_check.sql (optional)
--   5. supabase/seed.sql              (optional, dev data only)

do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then
    create role anon nologin;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then
    create role authenticated nologin;
  end if;
end $$;

grant usage on schema public to anon, authenticated;

-- Must run as the same role that will create the tables (superuser),
-- so the default privileges apply to objects created by that role.
alter default privileges in schema public grant all on tables to authenticated;
alter default privileges in schema public grant all on sequences to authenticated;
alter default privileges in schema public grant usage on types to authenticated;
alter default privileges in schema public grant execute on functions to authenticated;
