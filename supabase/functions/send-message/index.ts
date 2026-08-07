import { SystemMessage, HumanMessage, AIMessage } from 'npm:@langchain/core@0.3/messages'
import { handleCorsPreflight, jsonResponse } from '../_shared/cors.ts'
import { createRequestClient } from '../_shared/supabase-client.ts'
import { AuthenticationError, AuthorizationError, assertRole, extractBearerToken, verifyAccessToken } from '../_shared/auth.ts'
import { createChatModel } from '../_shared/gemini.ts'
import { buildPersonaSystemPrompt } from '../_shared/persona-prompt.ts'

type MessageRow = { role: 'student' | 'patient'; content: string }

Deno.serve(async (req) => {
  const preflight = handleCorsPreflight(req)
  if (preflight) return preflight

  try {
    const accessToken = extractBearerToken(req)
    const ctx = await verifyAccessToken(accessToken)
    assertRole(ctx, ['STUDENT'])

    const { attemptId, content } = await req.json()
    if (typeof attemptId !== 'string' || typeof content !== 'string' || !content.trim()) {
      return jsonResponse({ error: 'attemptId and content are required' }, 400)
    }

    const supabase = createRequestClient(accessToken)

    // RLS (messages_insert_own_student_turn) enforces ownership + in-progress
    // status here -- a 403/permission error from this insert is the correct,
    // self-explanatory failure mode for "not your attempt" or "already submitted".
    const { data: studentMessage, error: insertError } = await supabase
      .from('messages')
      .insert({ attempt_id: attemptId, role: 'student', content })
      .select()
      .single()

    if (insertError) {
      return jsonResponse({ error: insertError.message }, 403)
    }

    const [{ data: history, error: historyError }, { data: personaPrompt, error: promptError }] = await Promise.all([
      supabase
        .from('messages')
        .select('role, content')
        .eq('attempt_id', attemptId)
        .order('created_at', { ascending: true }),
      supabase.rpc('get_attempt_persona_prompt', { p_attempt_id: attemptId }),
    ])

    if (historyError) return jsonResponse({ error: historyError.message }, 500)
    if (promptError) return jsonResponse({ error: promptError.message }, 500)

    const langchainHistory = (history as MessageRow[]).map((m) =>
      m.role === 'student' ? new HumanMessage(m.content) : new AIMessage(m.content)
    )

    const model = createChatModel()
    const reply = await model.invoke([new SystemMessage(buildPersonaSystemPrompt(personaPrompt)), ...langchainHistory])

    const { data: patientMessage, error: appendError } = await supabase.rpc('append_patient_message', {
      p_attempt_id: attemptId,
      p_content: String(reply.content),
    })

    if (appendError) {
      return jsonResponse({ error: appendError.message }, 500)
    }

    return jsonResponse({ studentMessage, patientMessage })
  } catch (error) {
    if (error instanceof AuthenticationError) return jsonResponse({ error: error.message }, 401)
    if (error instanceof AuthorizationError) return jsonResponse({ error: error.message }, 403)
    console.error('send-message error', error)
    return jsonResponse({ error: 'Internal error' }, 500)
  }
})
