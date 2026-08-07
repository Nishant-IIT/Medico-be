-- ============================================================================
-- Scenario authoring (Phase 2): teacher create/read/update, admin
-- create/read/update/delete + approve/reject.
-- ============================================================================
-- public.scenarios still has no RLS policy and no grant to
-- authenticated/anon (see 20260802120000_patient_simulation_schema.sql) --
-- every RPC below is SECURITY DEFINER and does its own role + ownership
-- check in the function body, matching that migration's protect-via-RPC
-- design rather than opening the table up with policies.
--
-- Status lifecycle: draft --submit--> pending_approval --approve--> approved
--                                        pending_approval --reject--> rejected --edit--> draft
-- Admins may also approve straight from draft (skip the submit step for
-- their own content) and may edit/delete a scenario in any status.
-- ============================================================================

alter table public.scenarios add column rejection_reason text;

comment on column public.scenarios.rejection_reason is 'Admin-provided reason the last time this scenario was rejected. Cleared on approval.';

-- ----------------------------------------------------------------------------
-- Read: teachers see their own scenarios (any status), admins see all.
-- Returns the full row (including persona_system_prompt/correct_diagnosis/
-- rubric) -- safe here because only the creator or an admin can call this,
-- unlike the student-facing RPCs in the previous migration.
-- ----------------------------------------------------------------------------
create or replace function public.list_scenarios()
returns setof public.scenarios
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.current_user_is_active() then
    raise exception 'insufficient_privilege: inactive user' using errcode = '42501';
  end if;

  if public.current_role_from_jwt() = 'ADMIN'::public.app_role then
    return query select * from public.scenarios order by created_at desc;
  elsif public.current_role_from_jwt() = 'TEACHER'::public.app_role then
    return query
      select * from public.scenarios
      where created_by = (select auth.uid())
      order by created_at desc;
  else
    raise exception 'insufficient_privilege: only teachers and admins may list scenarios'
      using errcode = '42501';
  end if;
end;
$$;

revoke all on function public.list_scenarios() from public;
grant execute on function public.list_scenarios() to authenticated;

-- Distinct body parts across every scenario (any status), so authoring
-- forms can suggest existing names instead of teachers inventing new
-- spellings for the same body part.
create or replace function public.list_known_body_parts()
returns setof text
language plpgsql
security definer
set search_path = ''
as $$
begin
  if public.current_role_from_jwt() not in ('TEACHER'::public.app_role, 'ADMIN'::public.app_role)
      or not public.current_user_is_active() then
    raise exception 'insufficient_privilege: only teachers and admins may list body parts'
      using errcode = '42501';
  end if;

  return query select distinct body_part from public.scenarios order by body_part;
end;
$$;

revoke all on function public.list_known_body_parts() from public;
grant execute on function public.list_known_body_parts() to authenticated;

-- ----------------------------------------------------------------------------
-- Create: any active teacher or admin. Always starts as 'draft'.
-- ----------------------------------------------------------------------------
create or replace function public.create_scenario(
  p_body_part text,
  p_problem_code text,
  p_persona_name text,
  p_persona_system_prompt text,
  p_presenting_complaint text,
  p_correct_diagnosis text,
  p_rubric jsonb
)
returns public.scenarios
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_scenario public.scenarios;
begin
  if public.current_role_from_jwt() not in ('TEACHER'::public.app_role, 'ADMIN'::public.app_role)
      or not public.current_user_is_active() then
    raise exception 'insufficient_privilege: only active teachers/admins may create scenarios'
      using errcode = '42501';
  end if;

  insert into public.scenarios (
    body_part, problem_code, persona_name, persona_system_prompt,
    presenting_complaint, correct_diagnosis, rubric, status, created_by
  )
  values (
    p_body_part, p_problem_code, p_persona_name, p_persona_system_prompt,
    p_presenting_complaint, p_correct_diagnosis, p_rubric,
    'draft'::public.scenario_status, (select auth.uid())
  )
  returning * into new_scenario;

  return new_scenario;
end;
$$;

revoke all on function public.create_scenario(text, text, text, text, text, text, jsonb) from public;
grant execute on function public.create_scenario(text, text, text, text, text, text, jsonb) to authenticated;

-- ----------------------------------------------------------------------------
-- Update: the owning teacher (only while draft/rejected) or any admin
-- (any status). Editing a rejected scenario moves it back to draft so it
-- doesn't silently stay marked "rejected" while the teacher reworks it.
-- ----------------------------------------------------------------------------
create or replace function public.update_scenario(
  p_scenario_id uuid,
  p_body_part text,
  p_problem_code text,
  p_persona_name text,
  p_persona_system_prompt text,
  p_presenting_complaint text,
  p_correct_diagnosis text,
  p_rubric jsonb
)
returns public.scenarios
language plpgsql
security definer
set search_path = ''
as $$
declare
  target public.scenarios;
  updated public.scenarios;
  is_admin boolean;
begin
  if not public.current_user_is_active() then
    raise exception 'insufficient_privilege: inactive user' using errcode = '42501';
  end if;

  select * into target from public.scenarios where id = p_scenario_id;
  if not found then
    raise exception 'not_found: scenario % does not exist', p_scenario_id using errcode = 'P0002';
  end if;

  is_admin := public.current_role_from_jwt() = 'ADMIN'::public.app_role;

  if not (
    is_admin
    or (
      public.current_role_from_jwt() = 'TEACHER'::public.app_role
      and target.created_by = (select auth.uid())
      and target.status in ('draft'::public.scenario_status, 'rejected'::public.scenario_status)
    )
  ) then
    raise exception 'insufficient_privilege: not permitted to edit this scenario'
      using errcode = '42501';
  end if;

  update public.scenarios
  set body_part = p_body_part,
      problem_code = p_problem_code,
      persona_name = p_persona_name,
      persona_system_prompt = p_persona_system_prompt,
      presenting_complaint = p_presenting_complaint,
      correct_diagnosis = p_correct_diagnosis,
      rubric = p_rubric,
      status = case
        when target.status = 'rejected'::public.scenario_status and not is_admin
          then 'draft'::public.scenario_status
        else target.status
      end,
      updated_at = now()
  where id = p_scenario_id
  returning * into updated;

  return updated;
end;
$$;

revoke all on function public.update_scenario(uuid, text, text, text, text, text, text, jsonb) from public;
grant execute on function public.update_scenario(uuid, text, text, text, text, text, text, jsonb) to authenticated;

-- ----------------------------------------------------------------------------
-- Submit for approval: owning teacher only, draft/rejected -> pending_approval.
-- ----------------------------------------------------------------------------
create or replace function public.submit_scenario_for_approval(p_scenario_id uuid)
returns public.scenarios
language plpgsql
security definer
set search_path = ''
as $$
declare
  updated public.scenarios;
begin
  if public.current_role_from_jwt() is distinct from 'TEACHER'::public.app_role
      or not public.current_user_is_active() then
    raise exception 'insufficient_privilege: only the owning teacher may submit for approval'
      using errcode = '42501';
  end if;

  update public.scenarios
  set status = 'pending_approval'::public.scenario_status,
      updated_at = now()
  where id = p_scenario_id
    and created_by = (select auth.uid())
    and status in ('draft'::public.scenario_status, 'rejected'::public.scenario_status)
  returning * into updated;

  if not found then
    raise exception 'invalid_operation: scenario % is not an editable scenario owned by caller', p_scenario_id
      using errcode = '23514';
  end if;

  return updated;
end;
$$;

revoke all on function public.submit_scenario_for_approval(uuid) from public;
grant execute on function public.submit_scenario_for_approval(uuid) to authenticated;

-- ----------------------------------------------------------------------------
-- Approve: admin only. Allowed from draft (admin approving their own
-- content directly) or pending_approval (reviewing a teacher's submission).
-- ----------------------------------------------------------------------------
create or replace function public.approve_scenario(p_scenario_id uuid)
returns public.scenarios
language plpgsql
security definer
set search_path = ''
as $$
declare
  updated public.scenarios;
begin
  if public.current_role_from_jwt() is distinct from 'ADMIN'::public.app_role
      or not public.current_user_is_active() then
    raise exception 'insufficient_privilege: only admins may approve scenarios'
      using errcode = '42501';
  end if;

  update public.scenarios
  set status = 'approved'::public.scenario_status,
      approved_by = (select auth.uid()),
      approved_at = now(),
      rejection_reason = null,
      updated_at = now()
  where id = p_scenario_id
    and status in ('draft'::public.scenario_status, 'pending_approval'::public.scenario_status)
  returning * into updated;

  if not found then
    raise exception 'invalid_operation: scenario % is not awaiting approval', p_scenario_id
      using errcode = '23514';
  end if;

  return updated;
end;
$$;

revoke all on function public.approve_scenario(uuid) from public;
grant execute on function public.approve_scenario(uuid) to authenticated;

-- ----------------------------------------------------------------------------
-- Reject: admin only, pending_approval -> rejected, with a reason the
-- teacher will see on their list.
-- ----------------------------------------------------------------------------
create or replace function public.reject_scenario(p_scenario_id uuid, p_reason text)
returns public.scenarios
language plpgsql
security definer
set search_path = ''
as $$
declare
  updated public.scenarios;
begin
  if public.current_role_from_jwt() is distinct from 'ADMIN'::public.app_role
      or not public.current_user_is_active() then
    raise exception 'insufficient_privilege: only admins may reject scenarios'
      using errcode = '42501';
  end if;

  update public.scenarios
  set status = 'rejected'::public.scenario_status,
      rejection_reason = p_reason,
      approved_by = null,
      approved_at = null,
      updated_at = now()
  where id = p_scenario_id
    and status = 'pending_approval'::public.scenario_status
  returning * into updated;

  if not found then
    raise exception 'invalid_operation: scenario % is not pending approval', p_scenario_id
      using errcode = '23514';
  end if;

  return updated;
end;
$$;

revoke all on function public.reject_scenario(uuid, text) from public;
grant execute on function public.reject_scenario(uuid, text) to authenticated;

-- ----------------------------------------------------------------------------
-- Delete: admin only. Refuses to delete a scenario that already has student
-- attempts (attempts.scenario_id has no ON DELETE action, so this would
-- otherwise fail with an opaque foreign-key error).
-- ----------------------------------------------------------------------------
create or replace function public.delete_scenario(p_scenario_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if public.current_role_from_jwt() is distinct from 'ADMIN'::public.app_role
      or not public.current_user_is_active() then
    raise exception 'insufficient_privilege: only admins may delete scenarios'
      using errcode = '42501';
  end if;

  if exists (select 1 from public.attempts where scenario_id = p_scenario_id) then
    raise exception 'invalid_operation: cannot delete a scenario that already has student attempts'
      using errcode = '23514';
  end if;

  delete from public.scenarios where id = p_scenario_id;

  if not found then
    raise exception 'not_found: scenario % does not exist', p_scenario_id using errcode = 'P0002';
  end if;
end;
$$;

revoke all on function public.delete_scenario(uuid) from public;
grant execute on function public.delete_scenario(uuid) to authenticated;
