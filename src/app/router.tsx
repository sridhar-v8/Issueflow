import { createBrowserRouter } from "react-router-dom"
import { GuestOnly, RequireActive, RequireBlocked } from "@/components/auth/auth-status"
import { AppShell } from "@/layouts/app-shell"
import { BlockedAccessPage } from "@/pages/blocked-access-page"
import { LoginPage } from "@/pages/login-page"
import { RoleHomePage, RoleRedirect } from "@/pages/role-home-page"

export const router = createBrowserRouter([
  {
    element: <GuestOnly />,
    children: [{ path: "/login", element: <LoginPage /> }],
  },
  {
    element: <RequireBlocked />,
    children: [{ path: "/blocked", element: <BlockedAccessPage /> }],
  },
  {
    element: <RequireActive />,
    children: [
      {
        path: "/",
        element: <AppShell />,
        children: [
          { index: true, element: <RoleRedirect /> },
          { path: "admin", element: <RoleHomePage role="admin" /> },
          { path: "cs", element: <RoleHomePage role="cs" /> },
          { path: "qa", element: <RoleHomePage role="qa" /> },
          { path: "developer", element: <RoleHomePage role="developer" /> },
        ],
      },
    ],
  },
])
