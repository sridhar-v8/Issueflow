import { createContext } from "react"
import type { Session } from "@supabase/supabase-js"
import type { AccountAccess, AccountProfile } from "@/services/load-account-access"

export type AuthStatus =
  | { status: "loading" }
  | { status: "signed-out" }
  | { status: "error"; message: string }
  | {
      status: "blocked"
      session: Session
      access: Exclude<AccountAccess, { status: "active" }>
    }
  | { status: "active"; session: Session; profile: AccountProfile }

export type AuthContextValue = AuthStatus & {
  signIn: (email: string, password: string) => Promise<{ error: string | null }>
  signOut: () => Promise<void>
}

export const AuthContext = createContext<AuthContextValue | null>(null)
