import { ChatGoogleGenerativeAI } from 'npm:@langchain/google-genai@0.2'

/** Shared Gemini Flash model instance for both patient-chat and scoring calls. */
export function createChatModel(temperature = 0.6): ChatGoogleGenerativeAI {
  const apiKey = Deno.env.get('GOOGLE_API_KEY')
  const model = Deno.env.get('DEFAULT_MODEL') ?? 'gemini-2.5-flash'

  if (!apiKey) {
    throw new Error('Missing required environment variable: GOOGLE_API_KEY')
  }

  return new ChatGoogleGenerativeAI({ apiKey, model, temperature })
}
