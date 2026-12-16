import { useState, type FormEvent } from "react"
import { AppLogo } from "@/components/common/app-logo"
import { appConfig } from "@/config/app"
import { useAuth } from "@/app/use-auth"

export function LoginPage() {
  const { signIn } = useAuth()
  const [email, setEmail] = useState("")
  const [password, setPassword] = useState("")
  const [showPassword, setShowPassword] = useState(false)
  const [submitting, setSubmitting] = useState(false)
  const [error, setError] = useState<string | null>(null)

  async function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (submitting) return

    const trimmedEmail = email.trim()
    if (!trimmedEmail || !password) {
      setError("Enter your email and password.")
      return
    }

    setSubmitting(true)
    setError(null)
    const result = await signIn(trimmedEmail, password)
    if (result.error) {
      setError(result.error)
      setSubmitting(false)
    }
  }

  return (
    <main className="flex min-h-svh items-center justify-center bg-background p-6">
      <form
        onSubmit={handleSubmit}
        className="w-full max-w-sm space-y-6 rounded-xl border border-border bg-card p-8 text-card-foreground shadow-sm"
        noValidate
      >
        <div className="space-y-3 text-center">
          <AppLogo className="mx-auto size-12" />
          <div className="space-y-1">
            <h1 className="text-2xl font-semibold tracking-tight">{appConfig.name}</h1>
            <p className="text-sm text-muted-foreground">Sign in with your work account.</p>
          </div>
        </div>

        <div className="space-y-4">
          <label className="block space-y-2 text-sm font-medium">
            <span>Email</span>
            <input
              type="email"
              name="email"
              autoComplete="username"
              value={email}
              onChange={(event) => setEmail(event.target.value)}
              className="w-full rounded-md border border-input bg-background px-3 py-2 text-sm text-foreground outline-none ring-ring focus-visible:ring-2"
              required
            />
          </label>

          <label className="block space-y-2 text-sm font-medium">
            <span>Password</span>
            <span className="flex gap-2">
              <input
                type={showPassword ? "text" : "password"}
                name="password"
                autoComplete="current-password"
                value={password}
                onChange={(event) => setPassword(event.target.value)}
                className="w-full rounded-md border border-input bg-background px-3 py-2 text-sm text-foreground outline-none ring-ring focus-visible:ring-2"
                required
              />
              <button
                type="button"
                onClick={() => setShowPassword((current) => !current)}
                className="rounded-md border border-border px-3 text-sm text-muted-foreground hover:bg-accent hover:text-accent-foreground"
              >
                {showPassword ? "Hide" : "Show"}
              </button>
            </span>
          </label>
        </div>

        {error ? (
          <p className="text-sm text-destructive" role="alert">
            {error}
          </p>
        ) : null}

        <button
          type="submit"
          disabled={submitting}
          className="w-full rounded-md bg-primary px-3 py-2 text-sm font-medium text-primary-foreground disabled:opacity-60"
        >
          {submitting ? "Signing in…" : "Sign in"}
        </button>
      </form>
    </main>
  )
}
