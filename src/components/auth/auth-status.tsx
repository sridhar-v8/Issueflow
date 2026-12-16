import { Navigate, Outlet } from "react-router-dom"
import { useAuth } from "@/app/use-auth"
import { roleHomePath } from "@/lib/roles"

type AuthLoadingProps = {
  label: string
}

export function AuthLoading({ label }: AuthLoadingProps) {
  return (
    <main className="flex min-h-svh items-center justify-center p-6">
      <p className="text-sm text-muted-foreground" role="status">
        {label}
      </p>
    </main>
  )
}

export function AuthError({ message }: { message: string }) {
  const auth = useAuth()

  return (
    <main className="flex min-h-svh items-center justify-center p-6">
      <div className="w-full max-w-md space-y-4 text-center">
        <p className="text-sm text-destructive" role="alert">
          {message}
        </p>
        <button
          type="button"
          onClick={() => void auth.signOut()}
          className="rounded-md border border-border px-3 py-2 text-sm hover:bg-accent hover:text-accent-foreground"
        >
          Sign out
        </button>
      </div>
    </main>
  )
}

export function GuestOnly() {
  const auth = useAuth()

  if (auth.status === "loading") {
    return <AuthLoading label="Checking session…" />
  }
  if (auth.status === "active") {
    return <Navigate to={roleHomePath(auth.profile.roleCode)} replace />
  }
  if (auth.status === "blocked") {
    return <Navigate to="/blocked" replace />
  }
  if (auth.status === "error") {
    return <AuthError message={auth.message} />
  }

  return <Outlet />
}

export function RequireActive() {
  const auth = useAuth()

  if (auth.status === "loading") {
    return <AuthLoading label="Checking session…" />
  }
  if (auth.status === "signed-out") {
    return <Navigate to="/login" replace />
  }
  if (auth.status === "blocked") {
    return <Navigate to="/blocked" replace />
  }
  if (auth.status === "error") {
    return <AuthError message={auth.message} />
  }

  return <Outlet />
}

export function RequireBlocked() {
  const auth = useAuth()

  if (auth.status === "loading") {
    return <AuthLoading label="Checking session…" />
  }
  if (auth.status === "signed-out") {
    return <Navigate to="/login" replace />
  }
  if (auth.status === "active") {
    return <Navigate to={roleHomePath(auth.profile.roleCode)} replace />
  }
  if (auth.status === "error") {
    return <AuthError message={auth.message} />
  }

  return <Outlet />
}
