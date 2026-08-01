import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { env } from '../config/env'

/**
 * Client scoped to a single request's access token, so every query it
 * makes is evaluated under that user's Row Level Security policies -- RLS
 * stays the source of truth for data access, this is not a substitute for it.
 */
export function createRequestClient(accessToken: string): SupabaseClient {
  return createClient(env.SUPABASE_URL, env.SUPABASE_PUBLISHABLE_KEY, {
    accessToken: async () => accessToken,
    auth: { persistSession: false, autoRefreshToken: false },
  })
}

/**
 * Service-role client that bypasses RLS entirely. Never expose the secret
 * key to a browser or any other public client -- server-only.
 */
export function createServiceClient(): SupabaseClient {
  return createClient(env.SUPABASE_URL, env.SUPABASE_SECRET_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
  })
}

/** Unauthenticated client, used only to verify bearer tokens via getClaims(). */
export function createAnonClient(): SupabaseClient {
  return createClient(env.SUPABASE_URL, env.SUPABASE_PUBLISHABLE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
  })
}
