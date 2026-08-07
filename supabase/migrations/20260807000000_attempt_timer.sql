-- ============================================================================
-- Attempt timer: track when a student actually started interacting with a
-- case (as opposed to when the attempt row was created), and persist the
-- final elapsed time on submission.
--
-- attempts.started_at (existing) is set the moment start_attempt() creates
-- the row -- i.e. while the student is still reading the pre-start intro
-- screen, before they've pressed "Start". That's the wrong anchor for a
-- "how long did this student take" metric, so we add a second, later
-- timestamp that's only set once the student presses Start, plus a
-- duration_seconds column computed server-side at submission time so the
-- recorded time can't be spoofed by the client and survives a page reload /
-- resuming the same in-progress attempt from history without resetting.
-- ============================================================================

alter table public.attempts
  add column timer_started_at timestamptz,
  add column duration_seconds integer;

comment on column public.attempts.timer_started_at is
  'Set once, the first time the student presses "Start" on the pre-start intro screen (via start_attempt_timer()). Distinct from started_at (set at attempt creation). Null until the student actually begins the encounter.';
comment on column public.attempts.duration_seconds is
  'Elapsed seconds between timer_started_at and submitted_at, computed and stored by submit_attempt_score() at submission time. Null if never started or not yet submitted.';

-- Idempotently marks an in-progress attempt as started: sets timer_started_at
-- to now() on first call, and simply returns the existing value on any
-- later call (e.g. the student re-opens the same attempt from history) so
-- resuming never resets the clock. security definer + explicit ownership
-- check, same pattern as the other attempt-mutating RPCs below it.
create or replace function public.start_attempt_timer(p_attempt_id uuid)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  result timestamptz;
begin
  if not public.current_user_is_active() then
    raise exception 'insufficient_privilege: inactive user'
      using errcode = '42501';
  end if;

  update public.attempts
  set timer_started_at = coalesce(timer_started_at, now())
  where id = p_attempt_id
    and student_id = (select auth.uid())
    and status = 'in_progress'::public.attempt_status
  returning timer_started_at into result;

  if not found then
    raise exception 'not_found: no in-progress attempt % owned by caller', p_attempt_id
      using errcode = 'P0002';
  end if;

  return result;
end;
$$;

revoke all on function public.start_attempt_timer(uuid) from public;
grant execute on function public.start_attempt_timer(uuid) to authenticated;

-- Re-create submit_attempt_score() (same signature) to additionally stamp
-- duration_seconds from timer_started_at at submission time. Everything
-- else about this function is unchanged from 20260802120000.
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
      reasoning_text = p_reasoning_text,
      duration_seconds = case
        when timer_started_at is not null then extract(epoch from (now() - timer_started_at))::integer
        else null
      end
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
