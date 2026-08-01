-- ============================================================================
-- Enforce profiles.status: reject token issuance for inactive users
-- ============================================================================
-- Until now, status (added in 20260802090000_profiles_extended_fields.sql)
-- was purely informational -- an admin could mark a user "inactive" in the
-- UI and it had no effect. This makes it real: custom_access_token_hook is
-- invoked by Supabase Auth every time a JWT would be issued (password
-- sign-in, OAuth, magic link, AND token refresh), so returning the
-- documented `{"error": {...}}` envelope here blocks sign-in outright and
-- also cuts off an already-signed-in inactive user on their next token
-- refresh (typically within the hour), without needing session-revocation
-- infrastructure.
--
-- Rejection uses the hook's error envelope (http_code + message), not a
-- raised exception -- this is the format internal/hooks/hookserrors in
-- supabase/auth decodes into a client-facing AuthError, so
-- supabase-js's signInWithPassword surfaces error.message directly
-- (medico-fe's AuthProvider.login() already does
-- `if (error) throw new Error(error.message)`, so no frontend change
-- is needed).
-- ============================================================================

create or replace function public.custom_access_token_hook(event jsonb)
returns jsonb
language plpgsql
stable
set search_path = ''
as $$
declare
  claims jsonb;
  user_role public.app_role;
  user_status public.profile_status;
begin
  select role, status into user_role, user_status
  from public.profiles
  where id = (event ->> 'user_id')::uuid;

  -- user_status is null (no profile row yet, e.g. mid-signup) falls through
  -- to the normal path below rather than being treated as blocked.
  if user_status = 'inactive'::public.profile_status then
    return jsonb_build_object(
      'error', jsonb_build_object(
        'http_code', 403,
        'message', 'This account has been deactivated. Contact an administrator.'
      )
    );
  end if;

  claims := event -> 'claims';
  claims := jsonb_set(claims, '{user_role}', to_jsonb(coalesce(user_role, 'STUDENT'::public.app_role)));
  event := jsonb_set(event, '{claims}', claims);

  return event;
end;
$$;
