import { useEffect, useState } from "react"
import { checkSupabaseConnection } from "@/services/check-supabase-connection"

type SupabaseConnectionState = {
  status: "checking" | "connected" | "failed"
  message: string | null
}

export function useSupabaseConnection(): SupabaseConnectionState {
  const [state, setState] = useState<SupabaseConnectionState>({
    status: "checking",
    message: null,
  })

  useEffect(() => {
    let active = true

    checkSupabaseConnection().then((result) => {
      if (!active) {
        return
      }

      setState(
        result.ok
          ? { status: "connected", message: null }
          : { status: "failed", message: result.message },
      )
    })

    return () => {
      active = false
    }
  }, [])

  return state
}
