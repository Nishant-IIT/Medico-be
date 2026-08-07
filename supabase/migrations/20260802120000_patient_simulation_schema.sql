-- ============================================================================
-- Patient simulation module: scenarios, attempts, messages, reports
-- ============================================================================
-- Phase 1 (core student loop only -- no teacher/admin authoring UI yet, so
-- scenarios are seeded directly via supabase/seed_scenarios.sql). The
-- status/created_by/approved_by columns on scenarios already exist so a
-- future teacher-authoring + admin-approval UI needs no schema change,
-- just new RPCs and frontend screens.
--
-- Key security decision: public.scenarios holds the "answer key" for each
-- case (correct_diagnosis, rubric, persona_system_prompt). It gets NO RLS
-- select policy and NO grant to authenticated/anon -- the same
-- protect-via-absent-grant technique already used for profiles.role. All
-- access goes through SECURITY DEFINER RPCs below that check attempt
-- ownership first. Non-sensitive fields needed for display (body_part,
-- persona_name, presenting_complaint) are copied onto the attempts row at
-- creation time so the frontend never needs to touch scenarios directly.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Enums
-- ----------------------------------------------------------------------------
create type public.scenario_status as enum ('draft', 'pending_approval', 'approved', 'rejected');
create type public.attempt_status as enum ('in_progress', 'submitted');
create type public.message_role as enum ('student', 'patient');

-- ----------------------------------------------------------------------------
-- 2. scenarios (the "answer key" -- see security note above)
-- ----------------------------------------------------------------------------
create table public.scenarios (
  id                    uuid primary key default gen_random_uuid(),
  body_part             text not null,
  problem_code          text not null,
  persona_name          text not null,
  persona_system_prompt text not null,
  presenting_complaint  text not null,
  correct_diagnosis     text not null,
  rubric                jsonb not null default '{}'::jsonb, -- { key_questions: string[], red_flags: string[], differentials: string[] }
  status                public.scenario_status not null default 'draft',
  created_by            uuid references public.profiles (id),
  approved_by           uuid references public.profiles (id),
  approved_at           timestamptz,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now()
);

comment on table public.scenarios is 'Patient-simulation case definitions, including the answer key (correct_diagnosis/rubric/persona_system_prompt). Never granted to authenticated/anon -- read only via SECURITY DEFINER RPCs.';

create index scenarios_body_part_status_idx on public.scenarios (body_part, status);

alter table public.scenarios enable row level security;
-- No select/insert/update/delete policy and no grant to authenticated/anon:
-- default-deny RLS plus the absent grant means the Data API can never
-- return a row from this table to a student, even indirectly.
grant select, insert, update, delete on table public.scenarios to service_role;

-- ----------------------------------------------------------------------------
-- 3. attempts (one row per student "playthrough" of a scenario)
-- ----------------------------------------------------------------------------
create table public.attempts (
  id                    uuid primary key default gen_random_uuid(),
  student_id            uuid not null references public.profiles (id) on delete cascade,
  scenario_id           uuid not null references public.scenarios (id),
  body_part             text not null,
  persona_name          text not null,
  presenting_complaint  text not null,
  status                public.attempt_status not null default 'in_progress',
  diagnosis_text        text,
  reasoning_text        text,
  started_at            timestamptz not null default now(),
  submitted_at          timestamptz
);

comment on table public.attempts is 'One row per student attempt at a scenario. body_part/persona_name/presenting_complaint are denormalized copies of the scenario, safe to expose directly to the owning student.';

create index attempts_student_id_idx on public.attempts (student_id);
create index attempts_scenario_id_idx on public.attempts (scenario_id);

alter table public.attempts enable row level security;

create policy "attempts_select_own"
on public.attempts
for select
to authenticated
using (student_id = (select auth.uid()) and public.current_user_is_active());

-- No insert/update/delete policy: every write goes through start_attempt()
-- / submit_attempt_score() below, which enforce ownership and valid state
-- transitions in one place.
grant select on table public.attempts to authenticated;
grant select, insert, update, delete on table public.attempts to service_role;

-- ----------------------------------------------------------------------------
-- 4. messages (the chat transcript)
-- ----------------------------------------------------------------------------
create table public.messages (
  id          uuid primary key default gen_random_uuid(),
  attempt_id  uuid not null references public.attempts (id) on delete cascade,
  role        public.message_role not null,
  content     text not null,
  created_at  timestamptz not null default now()
);

create index messages_attempt_id_created_at_idx on public.messages (attempt_id, created_at);

alter table public.messages enable row level security;

create policy "messages_select_own"
on public.messages
for select
to authenticated
using (
  public.current_user_is_active()
  and exists (
    select 1 from public.attempts a
    where a.id = messages.attempt_id and a.student_id = (select auth.uid())
  )
);

-- Students may insert only their own turn (role='student'), and only into
-- an in-progress attempt they own. role='patient' is deliberately excluded
-- from this policy -- the AI's reply can only be written via
-- append_patient_message() below, so a client can never insert a fake
-- "patient" message and feed itself the answer.
create policy "messages_insert_own_student_turn"
on public.messages
for insert
to authenticated
with check (
  role = 'student'
  and public.current_user_is_active()
  and exists (
    select 1 from public.attempts a
    where a.id = messages.attempt_id
      and a.student_id = (select auth.uid())
      and a.status = 'in_progress'
  )
);

grant select, insert on table public.messages to authenticated;
grant select, insert, update, delete on table public.messages to service_role;

-- ----------------------------------------------------------------------------
-- 5. reports (the scored result of a submitted attempt)
-- ----------------------------------------------------------------------------
create table public.reports (
  id                    uuid primary key default gen_random_uuid(),
  attempt_id            uuid not null unique references public.attempts (id) on delete cascade,
  overall_score         numeric(5, 2) not null,
  score_breakdown       jsonb not null, -- { diagnosticAccuracy, historyTakingScore, redFlagScore, differentialReasoning, communicationScore }
  summary_text          text not null,
  missed_key_questions  text[] not null default '{}',
  missed_red_flags      text[] not null default '{}',
  feedback_text         text not null,
  created_at            timestamptz not null default now()
);

alter table public.reports enable row level security;

create policy "reports_select_own"
on public.reports
for select
to authenticated
using (
  public.current_user_is_active()
  and exists (
    select 1 from public.attempts a
    where a.id = reports.attempt_id and a.student_id = (select auth.uid())
  )
);

-- No insert/update/delete policy: reports are only ever created by
-- submit_attempt_score() below.
grant select on table public.reports to authenticated;
grant select, insert, update, delete on table public.reports to service_role;

-- ----------------------------------------------------------------------------
-- 6. RPCs -- the only way scenario content or attempt writes reach a client
-- ----------------------------------------------------------------------------

-- Lets the body-part picker list only the body parts that currently have an
-- approved case, without exposing any other scenario column.
create or replace function public.list_scenario_body_parts()
returns setof text
language sql
stable
security definer
set search_path = ''
as $$
  select distinct body_part
  from public.scenarios
  where status = 'approved'::public.scenario_status
  order by body_part;
$$;

revoke all on function public.list_scenario_body_parts() from public;
grant execute on function public.list_scenario_body_parts() to authenticated;

-- Picks a random approved scenario for the requested body part, creates the
-- attempt row, and returns everything the edge function needs to generate
-- the AI patient's opening message (including persona_system_prompt, which
-- is returned here rather than ever stored on a client-readable column).
create or replace function public.start_attempt(p_body_part text)
returns table (
  attempt_id             uuid,
  body_part              text,
  persona_name           text,
  presenting_complaint   text,
  persona_system_prompt  text
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  picked public.scenarios%rowtype;
  new_attempt_id uuid;
begin
  if public.current_role_from_jwt() is distinct from 'STUDENT'::public.app_role
      or not public.current_user_is_active() then
    raise exception 'insufficient_privilege: only active students may start an attempt'
      using errcode = '42501';
  end if;

  select * into picked
  from public.scenarios
  where status = 'approved'::public.scenario_status
    and scenarios.body_part = p_body_part
  order by random()
  limit 1;

  if not found then
    raise exception 'not_found: no approved scenario for body part %', p_body_part
      using errcode = 'P0002';
  end if;

  insert into public.attempts (student_id, scenario_id, body_part, persona_name, presenting_complaint)
  values ((select auth.uid()), picked.id, picked.body_part, picked.persona_name, picked.presenting_complaint)
  returning id into new_attempt_id;

  return query
  select new_attempt_id, picked.body_part, picked.persona_name, picked.presenting_complaint, picked.persona_system_prompt;
end;
$$;

revoke all on function public.start_attempt(text) from public;
grant execute on function public.start_attempt(text) to authenticated;

-- Returns the persona prompt for an in-progress attempt the caller owns.
-- Called on every chat turn so persona_system_prompt never has to be cached
-- anywhere a client can read it directly.
create or replace function public.get_attempt_persona_prompt(p_attempt_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  prompt text;
begin
  if not public.current_user_is_active() then
    raise exception 'insufficient_privilege: inactive user'
      using errcode = '42501';
  end if;

  select s.persona_system_prompt into prompt
  from public.attempts a
  join public.scenarios s on s.id = a.scenario_id
  where a.id = p_attempt_id
    and a.student_id = (select auth.uid())
    and a.status = 'in_progress'::public.attempt_status;

  if not found then
    raise exception 'not_found: no in-progress attempt % owned by caller', p_attempt_id
      using errcode = 'P0002';
  end if;

  return prompt;
end;
$$;

revoke all on function public.get_attempt_persona_prompt(uuid) from public;
grant execute on function public.get_attempt_persona_prompt(uuid) to authenticated;

-- Inserts the AI's turn. Kept separate from the messages_insert_own_student_turn
-- RLS policy (which only allows role='student') so a client can never insert
-- a fake patient reply for itself.
create or replace function public.append_patient_message(p_attempt_id uuid, p_content text)
returns public.messages
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_message public.messages;
begin
  if not public.current_user_is_active() then
    raise exception 'insufficient_privilege: inactive user'
      using errcode = '42501';
  end if;

  if not exists (
    select 1 from public.attempts a
    where a.id = p_attempt_id
      and a.student_id = (select auth.uid())
      and a.status = 'in_progress'::public.attempt_status
  ) then
    raise exception 'not_found: no in-progress attempt % owned by caller', p_attempt_id
      using errcode = 'P0002';
  end if;

  insert into public.messages (attempt_id, role, content)
  values (p_attempt_id, 'patient'::public.message_role, p_content)
  returning * into new_message;

  return new_message;
end;
$$;

revoke all on function public.append_patient_message(uuid, text) from public;
grant execute on function public.append_patient_message(uuid, text) to authenticated;

-- Returns the correct diagnosis + rubric for a caller-owned in-progress
-- attempt, so the submit-attempt edge function can score it. Failing on an
-- already-submitted attempt doubles as the double-submission guard.
create or replace function public.get_scoring_context(p_attempt_id uuid)
returns table (correct_diagnosis text, rubric jsonb)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.current_user_is_active() then
    raise exception 'insufficient_privilege: inactive user'
      using errcode = '42501';
  end if;

  if not exists (
    select 1 from public.attempts a
    where a.id = p_attempt_id
      and a.student_id = (select auth.uid())
      and a.status = 'in_progress'::public.attempt_status
  ) then
    raise exception 'invalid_operation: attempt % is not an in-progress attempt owned by caller', p_attempt_id
      using errcode = '23514';
  end if;

  return query
  select s.correct_diagnosis, s.rubric
  from public.attempts a
  join public.scenarios s on s.id = a.scenario_id
  where a.id = p_attempt_id;
end;
$$;

revoke all on function public.get_scoring_context(uuid) from public;
grant execute on function public.get_scoring_context(uuid) to authenticated;

-- Finalizes an attempt: records the student's diagnosis/reasoning, flips the
-- attempt to submitted, and inserts the report -- all in one transaction so
-- an attempt can never end up submitted without a report or vice versa.
create or replace function public.submit_attempt_score(
  p_attempt_id           uuid,
  p_diagnosis_text       text,
  p_reasoning_text       text,
  p_overall_score        numeric,
  p_score_breakdown      jsonb,
  p_summary_text         text,
  p_missed_key_questions text[],
  p_missed_red_flags     text[],
  p_feedback_text        text
)
returns public.reports
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_report public.reports;
begin
  if not public.current_user_is_active() then
    raise exception 'insufficient_privilege: inactive user'
      using errcode = '42501';
  end if;

  if not exists (
    select 1 from public.attempts a
    where a.id = p_attempt_id
      and a.student_id = (select auth.uid())
      and a.status = 'in_progress'::public.attempt_status
  ) then
    raise exception 'invalid_operation: attempt % is not an in-progress attempt owned by caller', p_attempt_id
      using errcode = '23514';
  end if;

  update public.attempts
  set status = 'submitted'::public.attempt_status,
      submitted_at = now(),
      diagnosis_text = p_diagnosis_text,
      reasoning_text = p_reasoning_text
  where id = p_attempt_id;

  insert into public.reports (
    attempt_id, overall_score, score_breakdown, summary_text,
    missed_key_questions, missed_red_flags, feedback_text
  )
  values (
    p_attempt_id, p_overall_score, p_score_breakdown, p_summary_text,
    p_missed_key_questions, p_missed_red_flags, p_feedback_text
  )
  returning * into new_report;

  return new_report;
end;
$$;

revoke all on function public.submit_attempt_score(uuid, text, text, numeric, jsonb, text, text[], text[], text) from public;
grant execute on function public.submit_attempt_score(uuid, text, text, numeric, jsonb, text, text[], text[], text) to authenticated;
