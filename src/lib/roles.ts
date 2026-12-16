export const roleCodes = ["admin", "cs", "qa", "developer"] as const

export type RoleCode = (typeof roleCodes)[number]

export function isRoleCode(value: string): value is RoleCode {
  return (roleCodes as readonly string[]).includes(value)
}

export function roleHomePath(role: RoleCode) {
  if (role === "admin") return "/admin"
  if (role === "cs") return "/cs"
  if (role === "qa") return "/qa"
  return "/developer"
}
