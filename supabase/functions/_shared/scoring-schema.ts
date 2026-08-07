import { z } from 'npm:zod@3'

export const ScoreBreakdownSchema = z.object({
  diagnosticAccuracy: z
    .number()
    .min(0)
    .max(100)
    .describe('How close the student\'s submitted diagnosis is to the correct diagnosis.'),
  historyTakingScore: z
    .number()
    .min(0)
    .max(100)
    .describe('Coverage of the rubric\'s key_questions -- did the student ask about each?'),
  redFlagScore: z
    .number()
    .min(0)
    .max(100)
    .describe('Did the student identify/ask about the rubric\'s red_flags?'),
  differentialReasoning: z
    .number()
    .min(0)
    .max(100)
    .describe('Did the student\'s questions show consideration of the rubric\'s differentials?'),
  communicationScore: z
    .number()
    .min(0)
    .max(100)
    .describe('Clarity and empathy of the student\'s communication with the patient.'),
  missedKeyQuestions: z.array(z.string()).describe('key_questions from the rubric the student never asked about.'),
  missedRedFlags: z.array(z.string()).describe('red_flags from the rubric the student never asked about.'),
  summaryText: z.string().describe('2-3 sentence summary of the case and how the student handled it.'),
  feedbackText: z.string().describe('Constructive feedback for the student: what they did well and what to improve.'),
})

export type ScoreBreakdown = z.infer<typeof ScoreBreakdownSchema>

// Weighted toward diagnostic accuracy and history-taking, since those are
// the two skills a first-year student most needs to practice; kept as named
// constants (not magic numbers) so the weighting is easy to find and tune.
const WEIGHTS = {
  diagnosticAccuracy: 0.35,
  historyTakingScore: 0.25,
  redFlagScore: 0.2,
  differentialReasoning: 0.1,
  communicationScore: 0.1,
} as const

/**
 * Computed in TypeScript rather than trusted from the LLM's structured
 * output -- models are unreliable at arithmetic even when asked to return
 * it as a field.
 */
export function computeOverallScore(breakdown: ScoreBreakdown): number {
  const overall =
    breakdown.diagnosticAccuracy * WEIGHTS.diagnosticAccuracy +
    breakdown.historyTakingScore * WEIGHTS.historyTakingScore +
    breakdown.redFlagScore * WEIGHTS.redFlagScore +
    breakdown.differentialReasoning * WEIGHTS.differentialReasoning +
    breakdown.communicationScore * WEIGHTS.communicationScore

  return Math.round(overall * 100) / 100
}
