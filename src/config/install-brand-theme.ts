import { appConfig, themeCss } from "@/config/app"

const themeStyleId = "app-theme"

export function installBrandTheme() {
  const existing = document.getElementById(themeStyleId)
  const style =
    existing instanceof HTMLStyleElement
      ? existing
      : document.createElement("style")

  style.id = themeStyleId
  style.textContent = themeCss(appConfig.theme)

  if (!existing) {
    document.head.appendChild(style)
  }
}
