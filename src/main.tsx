import { StrictMode } from "react"
import { createRoot } from "react-dom/client"
import { App } from "@/app/App"
import { appConfig } from "@/config/app"
import { installBrandTheme } from "@/config/install-brand-theme"
import "./index.css"

installBrandTheme()
document.title = appConfig.name

createRoot(document.getElementById("root")!).render(
  <StrictMode>
    <App />
  </StrictMode>,
)
