/**
 * Mirrors the public.app_role enum in supabase/migrations/20260731061432_auth_rbac_profiles.sql.
 * Keep these three values in sync with the database enum.
 */
export const APP_ROLES = ['ADMIN', 'TEACHER', 'STUDENT'] as const

export type AppRole = (typeof APP_ROLES)[number]

export function isAppRole(value: unknown): value is AppRole {
  return typeof value === 'string' && (APP_ROLES as readonly string[]).includes(value)
}
