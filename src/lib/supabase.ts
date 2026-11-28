// Browser Supabase client. Uses ONLY the public anon key: every access rule is
// enforced by row-level security in the database. The service-role key must
// never be placed in a VITE_ variable or anywhere in this app.
import { createClient, type SupabaseClient } from "@supabase/supabase-js";

const url = import.meta.env.VITE_SUPABASE_URL;
const anonKey = import.meta.env.VITE_SUPABASE_ANON_KEY;

export const supabase: SupabaseClient | null =
  url && anonKey ? createClient(url, anonKey) : null;
