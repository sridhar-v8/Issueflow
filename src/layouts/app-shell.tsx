import { Outlet } from "react-router-dom"
import { AppLogo } from "@/components/common/app-logo"
import { useAuth } from "@/app/use-auth"
import { appConfig } from "@/config/app"

export function AppShell() {
  const auth = useAuth()
  const profile = auth.status === "active" ? auth.profile : null

  return (
    <div className="min-h-svh bg-background text-foreground">
      <header className="border-b border-border">
        <div className="mx-auto flex max-w-5xl items-center justify-between gap-4 px-6 py-4">
          <div className="flex items-center gap-3">
            <AppLogo className="size-8" />
            <div>
              <p className="text-sm font-semibold">{appConfig.name}</p>
              {profile ? (
                <p className="text-xs text-muted-foreground">{profile.roleName}</p>
              ) : null}
            </div>
          </div>
          <div className="flex items-center gap-3">
            {profile ? (
              <p className="hidden text-sm text-muted-foreground sm:block">{profile.fullName}</p>
            ) : null}
            <button
              type="button"
              onClick={() => void auth.signOut()}
              className="rounded-md border border-border px-3 py-2 text-sm hover:bg-accent hover:text-accent-foreground"
            >
              Sign out
            </button>
          </div>
        </div>
      </header>
      <main className="mx-auto max-w-5xl px-6 py-8">
        <Outlet />
      </main>
    </div>
  )
}
