import { supabase } from "@/lib/supabase/client"

const reachableWithoutTables = new Set(["42P01", "PGRST205"])

export type SupabaseConnectionResult =
  | { ok: true }
  | { ok: false; message: string }

export async function checkSupabaseConnection(): Promise<SupabaseConnectionResult> {
  try {
    const { error } = await supabase.from("connection_probe").select("*").limit(0)

    if (!error || (error.code !== undefined && reachableWithoutTables.has(error.code))) {
      return { ok: true }
    }

    return { ok: false, message: error.message }
  } catch (error) {
    const message =
      error instanceof Error ? error.message : "Unable to reach the project"
    return { ok: false, message }
  }
}
