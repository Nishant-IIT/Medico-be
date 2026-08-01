// Single source of truth for environment configuration. Every other module
// reads from `env` here instead of touching `process.env` directly, so
// there's exactly one place that knows what variables exist and validates
// them.

try {
  // Loads .env into process.env if present. In production the platform
  // (Docker, hosting provider, CI) injects real env vars directly and no
  // .env file exists -- that's expected, not an error.
  process.loadEnvFile()
} catch {
  // no .env file found -- fine, fall through to whatever's already in process.env
}

function required(name: string): string {
  const value = process.env[name]
  if (!value) throw new Error(`Missing required environment variable: ${name}`)
  return value
}

export const env = {
  SUPABASE_URL: required('SUPABASE_URL'),
  SUPABASE_PUBLISHABLE_KEY: required('SUPABASE_PUBLISHABLE_KEY'),
  SUPABASE_SECRET_KEY: required('SUPABASE_SECRET_KEY'),
} as const
