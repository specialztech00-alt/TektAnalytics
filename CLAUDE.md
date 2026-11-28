# TektAnalytics — rules for every session

## Project goal
TektAnalytics helps contractors and clients manage construction cost escalation in
Nigeria: sourced Lagos material prices, a BOQ re-evaluator, exposure and recoverable
vs absorbed splits under the contract terms, QS-signed evidence reports, and an
evidence ledger. Every number must trace back to a real, checked source.
Requirements: `docs/PRD.md`. Plan and decisions: `docs/RESCOPE_PLAN.md`.

## Non-negotiable rules
1. **NEVER invent data.** Prices come only from real sources the owner (Peculiar) or
   staff have checked and recorded in the app. An assistant never adds price
   observations, published prices or `data/prices.csv` rows. Seed only the material
   catalogue, and only after the owner confirms it.
2. **Test data is marked TEST** and lives only in test files or `seed/test/`. It never
   runs against the production Supabase project and never names real companies.
3. **Money:** Postgres `numeric(18,2)` (rates/percentages `numeric(18,6)`); in
   TypeScript use `decimal.js`. Never use floating-point arithmetic for naira values.
4. **Tests first for money maths.** `src/core/calc/` is pure (no UI or Supabase
   imports) and every PRD §7.5 fixture has a test before any screen uses it.
5. **Security:** RLS is enabled in the same migration that creates a table. The
   browser uses only the anon key; the service-role key never reaches the browser or
   any `VITE_` variable. Signed reports, observations and ledger documents stay
   append-only, enforced in the database, not only the UI.
6. **Wording:** never call an output "certified", "guaranteed" or a "forecast".
   Unsigned outputs carry **"Draft: for review by a registered QS"**. Contract outputs
   carry "Based on the contract terms provided by the client."
7. **Unverified facts stay out of the product** (decision D1) until the owner has
   checked the original source.
8. **Do not delete or overwrite any file the owner did not ask you to touch.** Ask first.
9. **Never read, create or edit `.env` files or secrets.** Name the variables; the
   owner pastes values themselves.
10. **One milestone per branch** (`m1-foundation`, ...). Stop at the end of each
    milestone, list the files changed and how to check them, and wait for approval.

## Stack
Vite + React + TypeScript; Supabase (Postgres, Auth, Storage, Edge Functions);
`decimal.js`; Vitest; ESLint. No other runtime libraries without the owner's OK.
The old static site in `site/` and the Python scripts stay live until M2 replaces them.

## Working habits
- After every milestone, append a dated, plain-language entry to `docs/BUILD_LOG.md`
  (the owner is learning and journals from it).
- Before committing: `npm run lint`, `npm run typecheck`, `npm test`, `npm run build`.
- Database changes are new numbered files in `supabase/migrations/`; never edit a
  migration that has already been applied to the dev or prod project.
- Don't build anything listed in PRD §11 (out of scope).
