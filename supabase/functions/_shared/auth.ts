import { createAnonClient } from './supabase-client.ts'

// Deno port of Medico-be/src/auth/{session.ts,errors.ts,roles.ts}. Kept
// here (not imported from src/) because Supabase's function bundler only
// ships supabase/functions/**.

export const APP_ROLES = ['ADMIN', 'TEACHER', 'STUDENT'] as const
export type AppRole = (typeof APP_ROLES)[number]

export function isAppRole(value: unknown): value is AppRole {
  return typeof value === 'string' && (APP_ROLES as readonly string[]).includes(value)
}

export class AuthenticationError extends Error {
  constructor(message = 'Authentication required') {
    super(message)
    this.name = 'AuthenticationError'
  }
}

export class AuthorizationError extends Error {
  constructor(message = 'Insufficient privileges') {
    super(message)
    this.name = 'AuthorizationError'
  }
}

export interface AuthContext {
  userId: string
  role: AppRole
  accessToken: string
}

/**
 * Verifies a bearer access token and extracts the RBAC claim injected by
 * public.custom_access_token_hook. Never decode a token without
 * verification to make an authorization decision.
 */
export async function verifyAccessToken(accessToken: string): Promise<AuthContext> {
  const supabase = createAnonClient()
  const { data, error } = await supabase.auth.getClaims(accessToken)

  if (error || !data) {
    throw new AuthenticationError('Invalid or expired access token')
  }

  const { claims } = data
  const role = claims['user_role']

  if (!isAppRole(role)) {
    throw new AuthenticationError('Token is missing a valid user_role claim')
  }

  return { userId: claims.sub as string, role, accessToken }
}

/** Throws AuthorizationError unless the context's role is one of `allowed`. */
export function assertRole(ctx: AuthContext, allowed: AppRole[]): void {
  if (!allowed.includes(ctx.role)) {
    throw new AuthorizationError(
      `Role ${ctx.role} is not permitted to perform this action (requires one of: ${allowed.join(', ')})`
    )
  }
}

/** Extracts the bearer token from a request's Authorization header, or throws. */
export function extractBearerToken(req: Request): string {
  const header = req.headers.get('Authorization') ?? ''
  const [scheme, token] = header.split(' ')
  if (scheme !== 'Bearer' || !token) {
    throw new AuthenticationError('Missing bearer token')
  }
  return token
}
