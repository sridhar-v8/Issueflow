import { useCallback, useEffect, useMemo, useRef, useState, type ReactNode } from "react"
import type { Session } from "@supabase/supabase-js"
import { AuthContext, type AuthStatus } from "@/app/auth-context"
import { supabase } from "@/lib/supabase/client"
import { loadAccountAccess } from "@/services/load-account-access"

type AuthProviderProps = {
  children: ReactNode
}

const unsetUser = Symbol("unset")

function loginErrorMessage(message: string) {
  const normalized = message.toLowerCase()
  if (normalized.includes("invalid login credentials")) {
    return "Email or password is incorrect."
  }
  if (normalized.includes("email not confirmed")) {
    return "Confirm this email address before signing in."
  }
  return message
}

export function AuthProvider({ children }: AuthProviderProps) {
  const [state, setState] = useState<AuthStatus>({ status: "loading" })
  const requestId = useRef(0)
  const inFlightUserId = useRef<string | null | typeof unsetUser>(unsetUser)

  const syncSession = useCallback((session: Session | null) => {
    const userId = session?.user.id ?? null
    if (inFlightUserId.current === userId) return

    inFlightUserId.current = userId
    const id = ++requestId.current

    if (!session || !userId) {
      setState({ status: "signed-out" })
      return
    }

    setState({ status: "loading" })
    void loadAccountAccess(userId).then((result) => {
      if (requestId.current !== id) return

      if (!result.ok) {
        inFlightUserId.current = unsetUser
        setState({ status: "error", message: result.message })
        return
      }

      if (result.access.status === "active") {
        setState({ status: "active", session, profile: result.access.profile })
        return
      }

      setState({ status: "blocked", session, access: result.access })
    })
  }, [])

  useEffect(() => {
    let cancelled = false

    const {
      data: { subscription },
    } = supabase.auth.onAuthStateChange((_event, session) => {
      if (!cancelled) syncSession(session)
    })

    void supabase.auth.getSession().then(({ data, error }) => {
      if (cancelled) return
      if (error) {
        inFlightUserId.current = unsetUser
        requestId.current += 1
        setState({ status: "error", message: error.message })
        return
      }
      syncSession(data.session)
    })

    return () => {
      cancelled = true
      subscription.unsubscribe()
    }
  }, [syncSession])

  const signIn = useCallback(async (email: string, password: string) => {
    const { error } = await supabase.auth.signInWithPassword({
      email: email.trim(),
      password,
    })
    if (error) return { error: loginErrorMessage(error.message) }
    return { error: null }
  }, [])

  const signOut = useCallback(async () => {
    const { error } = await supabase.auth.signOut()
    if (error) {
      inFlightUserId.current = unsetUser
      requestId.current += 1
      setState({ status: "error", message: error.message })
    }
  }, [])

  const value = useMemo(
    () => ({ ...state, signIn, signOut }),
    [state, signIn, signOut],
  )

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>
}
