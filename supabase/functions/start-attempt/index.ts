import { SystemMessage, HumanMessage } from 'npm:@langchain/core@0.3/messages'
import { handleCorsPreflight, jsonResponse } from '../_shared/cors.ts'
import { createRequestClient } from '../_shared/supabase-client.ts'
import { AuthenticationError, AuthorizationError, assertRole, extractBearerToken, verifyAccessToken } from '../_shared/auth.ts'
import { createChatModel } from '../_shared/gemini.ts'
import { buildPersonaSystemPrompt } from '../_shared/persona-prompt.ts'

Deno.serve(async (req) => {
  const preflight = handleCorsPreflight(req)
  if (preflight) return preflight

  try {
    const accessToken = extractBearerToken(req)
    const ctx = await verifyAccessToken(accessToken)
    assertRole(ctx, ['STUDENT'])

    const { bodyPart } = await req.json()
    if (typeof bodyPart !== 'string' || !bodyPart.trim()) {
      return jsonResponse({ error: 'bodyPart is required' }, 400)
    }

    const supabase = createRequestClient(accessToken)

    const { data: started, error: startError } = await supabase
      .rpc('start_attempt', { p_body_part: bodyPart })
      .single()

    if (startError) {
      const status = startError.message.startsWith('not_found') ? 404 : 500
      return jsonResponse({ error: startError.message }, status)
    }

    const model = createChatModel()
    const systemPrompt = buildPersonaSystemPrompt(started.persona_system_prompt)
    const opening = await model.invoke([
      new SystemMessage(systemPrompt),
      new HumanMessage(
        'A doctor has just walked in to see you. Greet them briefly and describe, in your own words, why you came in today.'
      ),
    ])

    const { data: patientMessage, error: appendError } = await supabase.rpc('append_patient_message', {
      p_attempt_id: started.attempt_id,
      p_content: String(opening.content),
    })

    if (appendError) {
      return jsonResponse({ error: appendError.message }, 500)
    }

    return jsonResponse({
      attemptId: started.attempt_id,
      bodyPart: started.body_part,
      personaName: started.persona_name,
      message: patientMessage,
    })
  } catch (error) {
    if (error instanceof AuthenticationError) return jsonResponse({ error: error.message }, 401)
    if (error instanceof AuthorizationError) return jsonResponse({ error: error.message }, 403)
    console.error('start-attempt error', error)
    return jsonResponse({ error: 'Internal error' }, 500)
  }
})
