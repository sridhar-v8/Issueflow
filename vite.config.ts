import path from "node:path"
import tailwindcss from "@tailwindcss/vite"
import react from "@vitejs/plugin-react"
import { defineConfig, type Plugin } from "vite"
import { appConfig, themeCss } from "./src/config/app.ts"

function brandThemePlugin(): Plugin {
  return {
    name: "brand-theme",
    transformIndexHtml() {
      return [
        {
          tag: "title",
          children: appConfig.name,
          injectTo: "head",
        },
        {
          tag: "style",
          attrs: { id: "app-theme" },
          children: themeCss(appConfig.theme),
          injectTo: "head",
        },
      ]
    },
  }
}

export default defineConfig({
  plugins: [react(), tailwindcss(), brandThemePlugin()],
  resolve: {
    alias: {
      "@": path.resolve(import.meta.dirname, "./src"),
    },
  },
})
