import { BrowserRouter, Link, Route, Routes } from "react-router-dom";
import { supabase } from "./lib/supabase";
import { LoginPage } from "./features/auth/LoginPage";
import { RequireStaff } from "./features/auth/RequireStaff";
import { useSession } from "./features/auth/useSession";

function Home() {
  return (
    <main className="narrow">
      <h1>TektAnalytics</h1>
      <p>App foundation (milestone M1). The public Lagos price page arrives in M2.</p>
      <p><Link to="/login">Staff sign-in</Link></p>
    </main>
  );
}

function Projects() {
  const { profile } = useSession();
  return (
    <main className="narrow">
      <h1>Projects</h1>
      <p>Signed in as {profile?.full_name} ({profile?.role}). Project screens arrive in M4.</p>
      <button type="button" onClick={() => supabase?.auth.signOut()}>Sign out</button>
    </main>
  );
}

function NotConfigured() {
  return (
    <main className="narrow">
      <h1>TektAnalytics</h1>
      <p className="error">
        Supabase is not configured. Create <code>.env.local</code> with <code>VITE_SUPABASE_URL</code> and{" "}
        <code>VITE_SUPABASE_ANON_KEY</code> (see README), then restart.
      </p>
    </main>
  );
}

export function App() {
  if (!supabase) return <NotConfigured />;
  return (
    <BrowserRouter>
      <Routes>
        <Route path="/" element={<Home />} />
        <Route path="/login" element={<LoginPage />} />
        <Route path="/projects" element={<RequireStaff><Projects /></RequireStaff>} />
        <Route path="*" element={<main className="narrow"><h1>Not found</h1><Link to="/">Home</Link></main>} />
      </Routes>
    </BrowserRouter>
  );
}
