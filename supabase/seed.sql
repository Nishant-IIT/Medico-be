-- ============================================================================
-- Local-only dummy data for manual testing.
-- ============================================================================
-- Runs automatically on `supabase db reset --local` / `supabase start`
-- (see [db.seed] in config.toml). NOT applied by `supabase db push` or any
-- remote/linked operation, so this never touches a hosted project.
--
-- All accounts share the password: password123
-- ============================================================================

-- Inserting directly into auth.users mirrors what Supabase Auth's signup
-- endpoint does. This fires on_auth_user_created, so every row below gets a
-- matching public.profiles row (as STUDENT) automatically; roles are then
-- corrected below via a direct UPDATE, which is allowed here because a
-- seed script has no PostgREST/JWT request context (see the bootstrap
-- bypass in protect_profile_role_and_touch()).
insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, confirmation_token, recovery_token,
  email_change_token_new, email_change,
  raw_app_meta_data, raw_user_meta_data,
  created_at, updated_at
)
values
  ('00000000-0000-0000-0000-000000000000', '11111111-1111-1111-1111-111111111111', 'authenticated', 'authenticated',
   'admin@medico.test', crypt('password123', gen_salt('bf')), now(), '', '', '', '',
   '{"provider":"email","providers":["email"]}', '{"full_name":"Ada Admin"}', now(), now()),

  ('00000000-0000-0000-0000-000000000000', '22222222-2222-2222-2222-222222222222', 'authenticated', 'authenticated',
   'teacher1@medico.test', crypt('password123', gen_salt('bf')), now(), '', '', '', '',
   '{"provider":"email","providers":["email"]}', '{"full_name":"Tara Teacher"}', now(), now()),

  ('00000000-0000-0000-0000-000000000000', '33333333-3333-3333-3333-333333333333', 'authenticated', 'authenticated',
   'teacher2@medico.test', crypt('password123', gen_salt('bf')), now(), '', '', '', '',
   '{"provider":"email","providers":["email"]}', '{"full_name":"Tom Teacher"}', now(), now()),

  ('00000000-0000-0000-0000-000000000000', '44444444-4444-4444-4444-444444444444', 'authenticated', 'authenticated',
   'student1@medico.test', crypt('password123', gen_salt('bf')), now(), '', '', '', '',
   '{"provider":"email","providers":["email"]}', '{"full_name":"Sam Student"}', now(), now()),

  ('00000000-0000-0000-0000-000000000000', '55555555-5555-5555-5555-555555555555', 'authenticated', 'authenticated',
   'student2@medico.test', crypt('password123', gen_salt('bf')), now(), '', '', '', '',
   '{"provider":"email","providers":["email"]}', '{"full_name":"Sia Student"}', now(), now()),

  ('00000000-0000-0000-0000-000000000000', '66666666-6666-6666-6666-666666666666', 'authenticated', 'authenticated',
   'student3@medico.test', crypt('password123', gen_salt('bf')), now(), '', '', '', '',
   '{"provider":"email","providers":["email"]}', '{"full_name":"Sunny Student"}', now(), now())
on conflict (id) do nothing;

insert into auth.identities (
  id, provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at
)
select
  gen_random_uuid(), u.id::text, u.id,
  jsonb_build_object('sub', u.id::text, 'email', u.email),
  'email', now(), now(), now()
from auth.users u
where u.email in (
  'admin@medico.test', 'teacher1@medico.test', 'teacher2@medico.test',
  'student1@medico.test', 'student2@medico.test', 'student3@medico.test'
)
on conflict do nothing;

update public.profiles set role = 'ADMIN'
where email = 'admin@medico.test';

update public.profiles set role = 'TEACHER'
where email in ('teacher1@medico.test', 'teacher2@medico.test');

-- student1/2/3 keep the STUDENT default assigned by handle_new_user().
