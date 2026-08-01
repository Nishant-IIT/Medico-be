-- ============================================================================
-- Grant service_role access to public.profiles
-- ============================================================================
-- createServiceClient() (src/auth/client.ts) is documented as bypassing RLS
-- entirely, but RLS bypass only skips policy checks -- it does not imply
-- table grants. 20260731061432_auth_rbac_profiles.sql only granted select/
-- update to `authenticated` and select to `supabase_auth_admin`, leaving
-- `service_role` with no privileges on this table at all (confirmed via
-- information_schema.table_privileges: service_role only had the implicit
-- REFERENCES/TRIGGER/TRUNCATE grants, no SELECT/INSERT/UPDATE/DELETE).
-- ============================================================================

grant select, insert, update, delete on table public.profiles to service_role;
