import { supabase } from "@/lib/supabase/client"
import { isRoleCode, type RoleCode } from "@/lib/roles"

export type AccountProfile = {
  id: string
  email: string
  fullName: string
  accountStatus: string
  roleCode: RoleCode
  roleName: string
}

export type AccountAccess =
  | { status: "active"; profile: AccountProfile }
  | { status: "inactive"; profile: AccountProfile }
  | { status: "missing" }
  | { status: "invalid-role" }
  | { status: "not-active" }

type LoadAccountAccessResult =
  | { ok: true; access: AccountAccess }
  | { ok: false; message: string }

type RoleEmbed = {
  code: string
  display_name: string
}

type ProfileRow = {
  id: string
  email: string
  full_name: string
  account_status: string
  roles: RoleEmbed | RoleEmbed[] | null
}

function roleFromEmbed(roles: ProfileRow["roles"]) {
  if (!roles) return null
  return Array.isArray(roles) ? (roles[0] ?? null) : roles
}

function readActiveProfile(data: unknown) {
  const row = Array.isArray(data) ? data[0] : data
  if (!row || typeof row !== "object") return null

  const record = row as { id?: unknown; account_status?: unknown }
  if (typeof record.id !== "string") return null

  return {
    id: record.id,
    accountStatus: typeof record.account_status === "string" ? record.account_status : "",
  }
}

export async function loadAccountAccess(userId: string): Promise<LoadAccountAccessResult> {
  const [profileResult, activeResult] = await Promise.all([
    supabase
      .from("profiles")
      .select("id, email, full_name, account_status, roles(code, display_name)")
      .eq("id", userId)
      .maybeSingle(),
    supabase.rpc("current_profile"),
  ])

  if (profileResult.error) {
    return { ok: false, message: profileResult.error.message }
  }
  if (activeResult.error) {
    return { ok: false, message: activeResult.error.message }
  }

  const row = profileResult.data as ProfileRow | null
  if (!row) {
    return { ok: true, access: { status: "missing" } }
  }

  const role = roleFromEmbed(row.roles)
  if (!role || !isRoleCode(role.code)) {
    return { ok: true, access: { status: "invalid-role" } }
  }

  const profile: AccountProfile = {
    id: row.id,
    email: row.email,
    fullName: row.full_name,
    accountStatus: row.account_status,
    roleCode: role.code,
    roleName: role.display_name,
  }

  if (profile.accountStatus !== "active") {
    return { ok: true, access: { status: "inactive", profile } }
  }

  const activeProfile = readActiveProfile(activeResult.data)
  if (!activeProfile || activeProfile.id !== userId || activeProfile.accountStatus !== "active") {
    return { ok: true, access: { status: "not-active" } }
  }

  return { ok: true, access: { status: "active", profile } }
}

export function blockedAccessMessage(access: Exclude<AccountAccess, { status: "active" }>) {
  if (access.status === "inactive") {
    return "This account is inactive. An administrator must restore access before you can continue."
  }
  if (access.status === "missing") {
    return "This sign-in has no IssueFlow profile. An administrator must grant access before you can continue."
  }
  if (access.status === "invalid-role") {
    return "This account does not have a valid Admin, CS, QA, or Developer role."
  }
  return "This account is not active."
}
