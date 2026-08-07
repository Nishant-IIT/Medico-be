import { HumanMessage } from 'npm:@langchain/core@0.3/messages'
import { handleCorsPreflight, jsonResponse } from '../_shared/cors.ts'
import { createRequestClient } from '../_shared/supabase-client.ts'
import { AuthenticationError, AuthorizationError, assertRole, extractBearerToken, verifyAccessToken } from '../_shared/auth.ts'
import { createChatModel } from '../_shared/gemini.ts'
import { ScoreBreakdownSchema, computeOverallScore } from '../_shared/scoring-schema.ts'

type MessageRow = { role: 'student' | 'patient'; content: string }
type Rubric = { key_questions?: string[]; red_flags?: string[]; differentials?: string[] }

Deno.serve(async (req) => {
  const preflight = handleCorsPreflight(req)
  if (preflight) return preflight

  try {
    const accessToken = extractBearerToken(req)
    const ctx = await verifyAccessToken(accessToken)
    assertRole(ctx, ['STUDENT'])

    const { attemptId, diagnosisText, reasoningText } = await req.json()
    if (typeof attemptId !== 'string' || typeof diagnosisText !== 'string' || !diagnosisText.trim()) {
      return jsonResponse({ error: 'attemptId and diagnosisText are required' }, 400)
    }

    const supabase = createRequestClient(accessToken)

    // Also doubles as the double-submission guard: fails if the attempt is
    // not an owned, in-progress attempt (e.g. already submitted).
    const { data: scoringContext, error: contextError } = await supabase
      .rpc('get_scoring_context', { p_attempt_id: attemptId })
      .single()

    if (contextError) {
      const status = contextError.message.startsWith('invalid_operation') ? 409 : 500
      return jsonResponse({ error: contextError.message }, status)
    }

    const { data: history, error: historyError } = await supabase
      .from('messages')
      .select('role, content')
      .eq('attempt_id', attemptId)
      .order('created_at', { ascending: true })

    if (historyError) return jsonResponse({ error: historyError.message }, 500)

    const transcript = (history as MessageRow[])
      .map((m) => `${m.role === 'student' ? 'Student' : 'Patient'}: ${m.content}`)
      .join('\n')

    const rubric = (scoringContext.rubric ?? {}) as Rubric

    const scoringPrompt = `You are grading a first-year medical student's history-taking and diagnostic reasoning in a simulated patient encounter.

CONVERSATION TRANSCRIPT:
${transcript}

CORRECT DIAGNOSIS: ${scoringContext.correct_diagnosis}

RUBRIC:
- Key questions the student should have asked: ${JSON.stringify(rubric.key_questions ?? [])}
- Red flags the student should have identified: ${JSON.stringify(rubric.red_flags ?? [])}
- Differentials the student should have considered: ${JSON.stringify(rubric.differentials ?? [])}

STUDENT'S SUBMITTED DIAGNOSIS: ${diagnosisText}
STUDENT'S REASONING: ${reasoningText ?? '(none provided)'}

Grade each rubric component from 0-100 based on the transcript and the student's final diagnosis/reasoning. List which key_questions and red_flags from the rubric the student never asked about. Be fair but rigorous -- this is a training exercise and the feedback should help the student improve.`

    const model = createChatModel(0.2).withStructuredOutput(ScoreBreakdownSchema)
    const breakdown = await model.invoke([new HumanMessage(scoringPrompt)])
    const overallScore = computeOverallScore(breakdown)

    const { data: report, error: submitError } = await supabase
      .rpc('submit_attempt_score', {
        p_attempt_id: attemptId,
        p_diagnosis_text: diagnosisText,
        p_reasoning_text: reasoningText ?? null,
        p_overall_score: overallScore,
        p_score_breakdown: {
          diagnosticAccuracy: breakdown.diagnosticAccuracy,
          historyTakingScore: breakdown.historyTakingScore,
          redFlagScore: breakdown.redFlagScore,
          differentialReasoning: breakdown.differentialReasoning,
          communicationScore: breakdown.communicationScore,
        },
        p_summary_text: breakdown.summaryText,
        p_missed_key_questions: breakdown.missedKeyQuestions,
        p_missed_red_flags: breakdown.missedRedFlags,
        p_feedback_text: breakdown.feedbackText,
      })
      .single()

    if (submitError) {
      return jsonResponse({ error: submitError.message }, 500)
    }

    return jsonResponse({ report })
  } catch (error) {
    if (error instanceof AuthenticationError) return jsonResponse({ error: error.message }, 401)
    if (error instanceof AuthorizationError) return jsonResponse({ error: error.message }, 403)
    console.error('submit-attempt error', error)
    return jsonResponse({ error: 'Internal error' }, 500)
  }
})
