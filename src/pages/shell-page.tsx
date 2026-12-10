import { AppLogo } from "@/components/common/app-logo"
import { appConfig } from "@/config/app"

export function ShellPage() {
  return (
    <main className="flex min-h-svh flex-col items-center justify-center gap-4 p-6">
      <AppLogo className="size-12" />
      <h1 className="text-3xl font-semibold tracking-tight">{appConfig.name}</h1>
      <p className="max-w-md text-center text-muted-foreground">
        {appConfig.description}
      </p>
    </main>
  )
}
