import { createAnonClient } from './client'
import { AuthenticationError, AuthorizationError } from './errors'
import { type AppRole, isAppRole } from './roles'

export interface AuthContext {
  userId: string
  role: AppRole
  accessToken: string
}

/**
 * Verifies a bearer access token's signature (locally via JWKS for
 * asymmetric signing keys, or against the Auth server otherwise -- see
 * supabase.auth.getClaims()) and extracts the RBAC claim injected by
 * public.custom_access_token_hook. Never decode a token without
 * verification to make an authorization decision: an unverified claim is
 * attacker-controlled.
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
    // Claim missing entirely means the custom access token hook is not
    // enabled for this project -- fail closed rather than guessing.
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
