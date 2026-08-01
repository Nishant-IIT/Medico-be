-- ============================================================================
-- Tighter revocation for inactive users
-- ============================================================================
-- 20260802100000_block_inactive_login.sql only blocks *new* token issuance
-- (sign-in and refresh) via custom_access_token_hook. Two gaps remain:
--
--   1. A still-unexpired access token issued before deactivation keeps
--      working for as long as it's valid (up to the JWT's exp) -- nothing
--      re-checks profiles.status on ordinary reads/writes, since RLS reads
--      the role off the token claim, not off a fresh table lookup.
--   2. The user's existing refresh token isn't invalidated the moment an
--      admin flips their status -- they simply fail the *next* refresh
--      attempt (which may not happen until the access token is close to
--      expiring).
--
-- This closes both: (1) profiles RLS now also requires the CALLER's own
-- profile to be active, checked fresh against the table on every request,
-- so a live-but-unexpired token can no longer read/write anything the
-- instant status flips; (2) admin_update_profile_details deletes the
-- target's auth.sessions rows when deactivating them, which cascades to
-- auth.refresh_tokens (session_id references auth.sessions(id) on delete
-- cascade) and forces their next refresh attempt to fail immediately
-- instead of whenever their current token happens to expire.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Fresh (non-JWT-claim) active-status check, used by RLS below.
--    SECURITY DEFINER is required here: this runs as `postgres`, which has
--    rolbypassrls, so its internal read of public.profiles skips RLS
--    entirely. Without that, calling this from inside profiles' own RLS
--    policy would re-trigger that same policy on its internal query,
--    recursing infinitely (confirmed empirically -- "stack depth limit
--    exceeded" -- before this was added). This mirrors why
--    current_role_from_jwt() reads the JWT claim instead of the table:
--    querying the protected table from its own policy is unsafe unless
--    the query itself bypasses RLS.
-- ----------------------------------------------------------------------------
create or replace function public.current_user_is_active()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select status = 'active'::public.profile_status from public.profiles where id = (select auth.uid())),
    false
  );
$$;

-- ----------------------------------------------------------------------------
-- 2. Gate profiles RLS on the caller being active, independent of role.
-- ----------------------------------------------------------------------------
drop policy if exists "profiles_select" on public.profiles;

create policy "profiles_select"
on public.profiles
for select
to authenticated
using (
  public.current_user_is_active()
  and (
    id = (select auth.uid())
    or public.current_role_from_jwt() = 'ADMIN'
    or (public.current_role_from_jwt() = 'TEACHER' and role = 'STUDENT')
  )
);

drop policy if exists "profiles_update_own" on public.profiles;

create policy "profiles_update_own"
on public.profiles
for update
to authenticated
using (id = (select auth.uid()) and public.current_user_is_active())
with check (id = (select auth.uid()) and public.current_user_is_active());

-- ----------------------------------------------------------------------------
-- 3. Admin-only RPCs currently trust the ADMIN claim baked into the
--    caller's JWT, not a fresh table check -- so a just-deactivated admin's
--    still-live token could keep calling them until it expires/refreshes.
--    Require the caller to be active too, matching the RLS change above.
-- ----------------------------------------------------------------------------
create or replace function public.admin_set_user_role(
  target_user_id uuid,
  new_role public.app_role
)
returns public.profiles
language plpgsql
security definer
set search_path = ''
as $$
declare
  remaining_admins int;
  updated_profile public.profiles;
begin
  if public.current_role_from_jwt() is distinct from 'ADMIN'::public.app_role
      or not public.current_user_is_active() then
    raise exception 'insufficient_privilege: only admins may change user roles'
      using errcode = '42501';
  end if;

  if not exists (select 1 from public.profiles where id = target_user_id) then
    raise exception 'not_found: target user does not exist'
      using errcode = 'P0002';
  end if;

  if new_role <> 'ADMIN'::public.app_role then
    select count(*) into remaining_admins from public.profiles where role = 'ADMIN'::public.app_role;

    if remaining_admins <= 1
        and exists (select 1 from public.profiles where id = target_user_id and role = 'ADMIN'::public.app_role) then
      raise exception 'invalid_operation: cannot demote the last remaining admin'
        using errcode = '23514';
    end if;
  end if;

  update public.profiles
  set role = new_role
  where id = target_user_id
  returning * into updated_profile;

  return updated_profile;
end;
$$;

-- ----------------------------------------------------------------------------
-- 4. Kill live sessions the moment an admin deactivates a user.
-- ----------------------------------------------------------------------------
create or replace function public.admin_update_profile_details(
  target_user_id uuid,
  new_department text,
  new_subjects text[],
  new_student_id text,
  new_grade text,
  new_enrollment_date date,
  new_status public.profile_status
)
returns public.profiles
language plpgsql
security definer
set search_path = ''
as $$
declare
  updated_profile public.profiles;
begin
  if public.current_role_from_jwt() is distinct from 'ADMIN'::public.app_role
      or not public.current_user_is_active() then
    raise exception 'insufficient_privilege: only admins may update profile details'
      using errcode = '42501';
  end if;

  if not exists (select 1 from public.profiles where id = target_user_id) then
    raise exception 'not_found: target user does not exist'
      using errcode = 'P0002';
  end if;

  update public.profiles
  set
    department      = new_department,
    subjects        = new_subjects,
    student_id      = new_student_id,
    grade           = new_grade,
    enrollment_date = new_enrollment_date,
    status          = new_status
  where id = target_user_id
  returning * into updated_profile;

  if new_status = 'inactive'::public.profile_status then
    delete from auth.sessions where user_id = target_user_id;
  end if;

  return updated_profile;
end;
$$;
