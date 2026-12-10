import { createClient } from "@supabase/supabase-js"
import { appConfig } from "@/config/app"
import { env } from "@/config/env"

export const supabase = createClient(env.supabaseUrl, env.supabaseAnonKey, {
  auth: {
    storageKey: `${appConfig.storageNamespace}-auth`,
  },
})
