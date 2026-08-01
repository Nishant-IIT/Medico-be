import { createRequestClient } from './client'
import type { AppRole } from './roles'
import type { AuthContext } from './session'
import { assertRole } from './session'

export interface Profile {
  id: string
  email: string | null
  full_name: string | null
  role: AppRole
  created_at: string
  updated_at: string
}

/**
 * Promotes or demotes a user's role. Authorization is enforced twice: here
 * (fail fast, clear error) and again inside admin_set_user_role() itself,
 * which is the actual security boundary since it re-checks the caller's
 * JWT role server-side regardless of what this function does.
 */
export async function setUserRole(
  caller: AuthContext,
  targetUserId: string,
  newRole: AppRole
): Promise<Profile> {
  assertRole(caller, ['ADMIN'])

  const supabase = createRequestClient(caller.accessToken)
  const { data, error } = await supabase
    .rpc('admin_set_user_role', { target_user_id: targetUserId, new_role: newRole })
    .single()

  if (error) throw error
  return data as Profile
}
