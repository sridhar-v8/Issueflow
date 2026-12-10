function requiredValue(name: string, value: unknown) {
  if (typeof value !== "string" || value.trim() === "") {
    throw new Error(`Missing environment variable ${name}`)
  }

  return value
}

function requiredUrl(name: string, value: unknown) {
  const urlValue = requiredValue(name, value)

  try {
    const url = new URL(urlValue)
    if (url.protocol !== "https:" && url.protocol !== "http:") {
      throw new Error("unsupported protocol")
    }
  } catch {
    throw new Error(`Invalid environment variable ${name}`)
  }

  return urlValue
}

export const env = {
  supabaseUrl: requiredUrl("VITE_SUPABASE_URL", import.meta.env.VITE_SUPABASE_URL),
  supabaseAnonKey: requiredValue(
    "VITE_SUPABASE_ANON_KEY",
    import.meta.env.VITE_SUPABASE_ANON_KEY,
  ),
}
