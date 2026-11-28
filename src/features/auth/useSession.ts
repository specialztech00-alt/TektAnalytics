import { useEffect, useState } from "react";
import type { Session } from "@supabase/supabase-js";
import { supabase } from "../../lib/supabase";

export type AppRole = "admin" | "collector" | "reviewer" | "client_admin" | "client_user";
export type Profile = { full_name: string; role: AppRole; org_id: string };

/** Current session and profile. `loading` is true until both are known. */
export function useSession() {
  const [session, setSession] = useState<Session | null>(null);
  const [profile, setProfile] = useState<Profile | null>(null);
  const [loading, setLoading] = useState(supabase !== null);

  useEffect(() => {
    if (!supabase) return;
    const client = supabase;
    const load = async (s: Session | null) => {
      setSession(s);
      if (s) {
        const { data } = await client
          .from("profile")
          .select("full_name, role, org_id")
          .eq("user_id", s.user.id)
          .maybeSingle();
        setProfile((data as Profile | null) ?? null);
      } else {
        setProfile(null);
      }
      setLoading(false);
    };
    client.auth.getSession().then(({ data }) => load(data.session));
    const { data: sub } = client.auth.onAuthStateChange((_event, s) => {
      void load(s);
    });
    return () => sub.subscription.unsubscribe();
  }, []);

  return { session, profile, loading };
}
