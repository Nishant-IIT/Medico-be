export { APP_ROLES, type AppRole, isAppRole } from './roles'
export { AuthenticationError, AuthorizationError } from './errors'
export { createRequestClient, createServiceClient, createAnonClient } from './client'
export { type AuthContext, verifyAccessToken, assertRole } from './session'
export { type Profile, setUserRole } from './admin'

/**
 * Example wiring for any HTTP framework (Express/Fastify/Hono/Next route
 * handler/etc): extract the bearer token, verify it, assert a role, then
 * use a request-scoped client so RLS still governs the actual data access.
 *
 *   const ctx = await verifyAccessToken(bearerToken)
 *   assertRole(ctx, ['TEACHER', 'ADMIN'])
 *   const supabase = createRequestClient(ctx.accessToken)
 *   const { data } = await supabase.from('profiles').select('*')
 */
