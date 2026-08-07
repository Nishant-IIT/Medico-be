import { createClient, type SupabaseClient } from 'npm:@supabase/supabase-js@2'

// Deno port of Medico-be/src/auth/client.ts. Supabase auto-injects
// SUPABASE_URL and SUPABASE_ANON_KEY into every edge function's environment
// (local and deployed), so no manual secret configuration is needed for
// these two.

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!
const SUPABASE_ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY')!

/**
 * Client scoped to a single request's access token, so every query it makes
 * is evaluated under that user's Row Level Security policies -- RLS stays
 * the source of truth for data access, this is not a substitute for it.
 */
export function createRequestClient(accessToken: string): SupabaseClient {
  return createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
    global: { headers: { Authorization: `Bearer ${accessToken}` } },
    auth: { persistSession: false, autoRefreshToken: false },
  })
}

/** Unauthenticated client, used only to verify bearer tokens via getClaims(). */
export function createAnonClient(): SupabaseClient {
  return createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
  })
}
