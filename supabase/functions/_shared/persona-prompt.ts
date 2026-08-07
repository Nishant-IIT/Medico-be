/**
 * Wraps a scenario's persona_system_prompt with a short universal reminder,
 * so the guardrail holds even for future teacher-authored personas that
 * might forget to restate it themselves.
 */
export function buildPersonaSystemPrompt(personaSystemPrompt: string): string {
  return `${personaSystemPrompt}

REMINDER: You are a simulated patient in a training exercise. Never reveal the diagnosis, never use clinical jargon, and never break character.`
}
