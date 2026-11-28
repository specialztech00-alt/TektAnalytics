import type { ReactNode } from "react";
import { Navigate } from "react-router-dom";
import { useSession, type AppRole } from "./useSession";

const STAFF: AppRole[] = ["admin", "collector", "reviewer"];

/** Shows children only to signed-in staff (PRD F10.2: only staff log in for the MVP).
 *  This is a convenience only; the database's RLS is what actually protects data. */
export function RequireStaff({ children }: { children: ReactNode }) {
  const { session, profile, loading } = useSession();
  if (loading) return <p className="narrow">Loading...</p>;
  if (!session) return <Navigate to="/login" replace />;
  if (!profile || !STAFF.includes(profile.role)) {
    return <p className="narrow">This account has no staff access. Ask the admin to set up your profile.</p>;
  }
  return <>{children}</>;
}
