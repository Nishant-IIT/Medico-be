-- ============================================================================
-- Extended profile fields for the user management UI (medico-fe)
-- ============================================================================
-- Adds the fields the admin/teacher user-list pages need beyond role/full_name:
-- contact info, teacher-specific (department/subjects), student-specific
-- (student_id/grade/enrollment_date), and an admin-togglable account status.
--
-- Follows the same column-grant pattern as role in
-- 20260731061432_auth_rbac_profiles.sql: phone_number is self-editable like
-- full_name, but department/subjects/student_id/grade/enrollment_date/status
-- are intentionally NOT granted to `authenticated` at all -- only the
-- SECURITY DEFINER admin_update_profile_details() RPC below can write them,
-- same reasoning as why only admin_set_user_role() can write role.
-- ============================================================================

create type public.profile_status as enum ('active', 'inactive');

alter table public.profiles
  add column phone_number    text,
  add column department      text,
  add column subjects        text[],
  add column student_id      text,
  add column grade           text,
  add column enrollment_date date,
  add column status          public.profile_status not null default 'active';

-- Self-editable, same as full_name; covered by the existing profiles_update_own policy.
grant update (phone_number) on table public.profiles to authenticated;

-- service_role needs explicit grants too (RLS bypass isn't a table grant --
-- see 20260801133741_grant_service_role_profiles.sql for the same fix on
-- the original columns).
grant select, insert, update, delete on table public.profiles to service_role;

-- ----------------------------------------------------------------------------
-- Admin-only RPC to update the extra profile fields on any user.
-- Deliberately excludes `role` (use admin_set_user_role for that) and
-- `full_name`/`phone_number` (self-editable via the existing UPDATE policy).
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
  if public.current_role_from_jwt() is distinct from 'ADMIN'::public.app_role then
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

  return updated_profile;
end;
$$;

revoke all on function public.admin_update_profile_details(
  uuid, text, text[], text, text, date, public.profile_status
) from public;

grant execute on function public.admin_update_profile_details(
  uuid, text, text[], text, text, date, public.profile_status
) to authenticated;
