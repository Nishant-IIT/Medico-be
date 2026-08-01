-- ============================================================================
-- Auth & RBAC module: roles, profiles, auto-provisioning, JWT claims, RLS
-- ============================================================================
-- Roles are fixed to three values. New users are always provisioned as
-- STUDENT; only the admin_set_user_role() RPC (admin-only) may change a
-- role afterwards. Role is exposed to RLS via a JWT claim injected by
-- custom_access_token_hook, not by querying profiles inside every policy.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Role enum
-- ----------------------------------------------------------------------------
create type public.app_role as enum ('ADMIN', 'TEACHER', 'STUDENT');

-- ----------------------------------------------------------------------------
-- 2. profiles table
-- ----------------------------------------------------------------------------
create table public.profiles (
  id         uuid primary key references auth.users (id) on delete cascade,
  email      text,
  full_name  text,
  role       public.app_role not null default 'STUDENT',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.profiles is 'Public profile + role for each auth.users row. Row is created automatically on signup; role defaults to STUDENT and can only be changed via admin_set_user_role().';

create unique index profiles_email_key on public.profiles (email) where email is not null;
create index profiles_role_idx on public.profiles (role);

alter table public.profiles enable row level security;

-- ----------------------------------------------------------------------------
-- 3. Auto-provision profile on signup (always STUDENT, ignores client input)
-- ----------------------------------------------------------------------------
-- SECURITY DEFINER is required here: this trigger fires as part of the
-- auth.users insert performed by supabase_auth_admin, which has no RLS
-- grant on public.profiles. It is safe because it is a trigger-only
-- function (Postgres refuses to execute trigger functions outside a
-- trigger context) and it never reads a role from client-supplied data.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, email, full_name, role)
  values (
    new.id,
    new.email,
    new.raw_user_meta_data ->> 'full_name',
    'STUDENT'
  )
  on conflict (id) do nothing;

  return new;
end;
$$;

create trigger on_auth_user_created
after insert on auth.users
for each row
execute function public.handle_new_user();

-- Keep profiles.email in sync when a user changes their login email via
-- Supabase Auth (auth.updateUser), so the profile never silently goes stale.
create or replace function public.handle_user_email_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.email is distinct from old.email then
    update public.profiles set email = new.email where id = new.id;
  end if;
  return new;
end;
$$;

create trigger on_auth_user_email_updated
after update of email on auth.users
for each row
execute function public.handle_user_email_update();

-- ----------------------------------------------------------------------------
-- 4. Role claim in the JWT (RBAC via custom access token hook)
-- ----------------------------------------------------------------------------
-- Runs as supabase_auth_admin (granted below), not SECURITY DEFINER, per
-- the documented Supabase RBAC pattern: least privilege via an explicit
-- grant + RLS policy rather than bypassing RLS altogether.
create or replace function public.custom_access_token_hook(event jsonb)
returns jsonb
language plpgsql
stable
set search_path = ''
as $$
declare
  claims jsonb;
  user_role public.app_role;
begin
  select role into user_role
  from public.profiles
  where id = (event ->> 'user_id')::uuid;

  claims := event -> 'claims';
  claims := jsonb_set(claims, '{user_role}', to_jsonb(coalesce(user_role, 'STUDENT'::public.app_role)));
  event := jsonb_set(event, '{claims}', claims);

  return event;
end;
$$;

grant usage on schema public to supabase_auth_admin;

grant execute on function public.custom_access_token_hook to supabase_auth_admin;
revoke execute on function public.custom_access_token_hook from authenticated, anon, public;

grant select on table public.profiles to supabase_auth_admin;

create policy "auth_admin_read_profiles"
on public.profiles
as permissive
for select
to supabase_auth_admin
using (true);

-- Reads the current request's role claim. Fails closed to null (no
-- privilege match) if the hook above is not enabled for this project.
create or replace function public.current_role_from_jwt()
returns public.app_role
language sql
stable
set search_path = ''
as $$
  select nullif(auth.jwt() ->> 'user_role', '')::public.app_role;
$$;

-- ----------------------------------------------------------------------------
-- 5. Row Level Security policies
-- ----------------------------------------------------------------------------
-- SELECT: a user may always read their own row; ADMIN reads every row;
-- TEACHER additionally reads STUDENT rows.
create policy "profiles_select"
on public.profiles
for select
to authenticated
using (
  id = (select auth.uid())
  or public.current_role_from_jwt() = 'ADMIN'
  or (public.current_role_from_jwt() = 'TEACHER' and role = 'STUDENT')
);

-- UPDATE: a user may only update their own row. The `role` column is not
-- grantable to `authenticated` (see grants below) so it can never be set
-- through this policy by anyone, including admins -- role changes go
-- exclusively through admin_set_user_role(). A trigger still double-checks
-- this server-side as defense in depth in case grants are ever loosened.
create policy "profiles_update_own"
on public.profiles
for update
to authenticated
using (id = (select auth.uid()))
with check (id = (select auth.uid()));

create or replace function public.protect_profile_role_and_touch()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  -- auth.jwt() is null for connections with no PostgREST request context
  -- (direct psql/CLI/migrations/seed scripts) -- those are trusted by
  -- definition since reaching them already requires database credentials.
  if new.role is distinct from old.role
      and public.current_role_from_jwt() is distinct from 'ADMIN'::public.app_role
      and coalesce(auth.role(), '') <> 'service_role'
      and auth.jwt() is not null then
    raise exception 'insufficient_privilege: only admins may change a user role';
  end if;

  new.updated_at := now();
  return new;
end;
$$;

create trigger profiles_before_update
before update on public.profiles
for each row
execute function public.protect_profile_role_and_touch();

-- No INSERT or DELETE policy: rows are created only by handle_new_user()
-- (SECURITY DEFINER) and removed only via the auth.users cascade, so direct
-- client inserts/deletes are always denied by default-deny RLS.

-- Least-privilege table grants. `role`, `id`, `created_at` are intentionally
-- excluded from the UPDATE column grant -- Postgres role `authenticated` is
-- shared by every app role (STUDENT/TEACHER/ADMIN), so column grants cannot
-- distinguish between them and must stay maximally restrictive; only the
-- admin_set_user_role() RPC (running with owner privileges) may write role.
grant select on table public.profiles to authenticated;
grant update (full_name) on table public.profiles to authenticated;

-- ----------------------------------------------------------------------------
-- 6. Admin role management RPC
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
  if public.current_role_from_jwt() is distinct from 'ADMIN'::public.app_role then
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

revoke all on function public.admin_set_user_role(uuid, public.app_role) from public;
grant execute on function public.admin_set_user_role(uuid, public.app_role) to authenticated;
