import { Navigate } from "react-router-dom"
import { useAuth } from "@/app/use-auth"
import { roleHomePath, type RoleCode } from "@/lib/roles"

type RoleHomePageProps = {
  role: RoleCode
}

export function RoleHomePage({ role }: RoleHomePageProps) {
  const auth = useAuth()
  if (auth.status !== "active") return null

  if (auth.profile.roleCode !== role) {
    return <Navigate to={roleHomePath(auth.profile.roleCode)} replace />
  }

  const profile = auth.profile

  return (
    <section className="space-y-6">
      <div className="space-y-1">
        <h1 className="text-3xl font-semibold tracking-tight">{profile.roleName}</h1>
        <p className="text-sm text-muted-foreground">Signed in to IssueFlow.</p>
      </div>
      <dl className="grid gap-4 rounded-xl border border-border bg-card p-6 text-card-foreground sm:grid-cols-2">
        <div>
          <dt className="text-xs text-muted-foreground">Name</dt>
          <dd className="text-sm font-medium">{profile.fullName}</dd>
        </div>
        <div>
          <dt className="text-xs text-muted-foreground">Email</dt>
          <dd className="text-sm font-medium">{profile.email}</dd>
        </div>
        <div>
          <dt className="text-xs text-muted-foreground">Role</dt>
          <dd className="text-sm font-medium">{profile.roleName}</dd>
        </div>
        <div>
          <dt className="text-xs text-muted-foreground">Account status</dt>
          <dd className="text-sm font-medium">{profile.accountStatus}</dd>
        </div>
      </dl>
    </section>
  )
}

export function RoleRedirect() {
  const auth = useAuth()
  if (auth.status !== "active") return null
  return <Navigate to={roleHomePath(auth.profile.roleCode)} replace />
}
