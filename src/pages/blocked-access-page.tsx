import { AppLogo } from "@/components/common/app-logo"
import { appConfig } from "@/config/app"
import { useAuth } from "@/app/use-auth"
import { blockedAccessMessage } from "@/services/load-account-access"

export function BlockedAccessPage() {
  const auth = useAuth()

  const message =
    auth.status === "blocked"
      ? blockedAccessMessage(auth.access)
      : "This account cannot access IssueFlow."

  return (
    <main className="flex min-h-svh items-center justify-center bg-background p-6">
      <section className="w-full max-w-md space-y-6 rounded-xl border border-border bg-card p-8 text-center text-card-foreground shadow-sm">
        <AppLogo className="mx-auto size-12" />
        <div className="space-y-2">
          <h1 className="text-2xl font-semibold tracking-tight">{appConfig.name}</h1>
          <p className="text-sm text-muted-foreground" role="alert">
            {message}
          </p>
        </div>
        <button
          type="button"
          onClick={() => void auth.signOut()}
          className="w-full rounded-md border border-border px-3 py-2 text-sm font-medium hover:bg-accent hover:text-accent-foreground"
        >
          Sign out
        </button>
      </section>
    </main>
  )
}
