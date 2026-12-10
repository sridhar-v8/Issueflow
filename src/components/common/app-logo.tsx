import { appConfig } from "@/config/app"

type AppLogoProps = {
  className?: string
}

export function AppLogo({ className }: AppLogoProps) {
  return (
    <img
      src={appConfig.logo.src}
      alt=""
      className={className}
    />
  )
}
