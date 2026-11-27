# TektAnalytics rescope plan (Milestone M0)

Date: 27 November 2026
Input: `PRD.md` ("Product Requirements for the Rebuild", final scope, 27 Nov 2026)
Status: **approved by the owner on 27 Nov 2026** ("accept all" recommendations in
section 5). D8 (licence) had no single recommendation and is still open.

Decisions recorded: D1 unverified figures stay out of the product until sources are
checked · D2 rewrite `CLAUDE.md` at the start of M1 · D3 migrate the 2 cement rows as
`public_index` history outside Lagos · D4 add `not_stated` delivery basis and map old
quote types · D5 host on Cloudflare Pages or Vercel, GitHub Pages until M2 · D6 hosted
dev + prod Supabase projects, no Docker · D7 `MVP_PLAN.md` deleted · D9 ledger + live
dashboard are the MVP's cost tracking · D10 old `phase-pipe` worktree removed.

---

## 1. Audit: what the repo actually contains

The PRD assumes "a static prototype: a price dashboard, a basket pricer and a methodology
page, with very little real price data". **Confirmed**, plus a few more pieces:

| Area | What exists | State |
|---|---|---|
| Public site (`site/`) | Dashboard, basket pricer, methodology, about; vanilla HTML/CSS/JS; Chart.js 4.4.1 from cdnjs | Live on GitHub Pages |
| Price data (`data/`) | `prices.csv` (**2 real rows**: cement, "Abuja, Nasarawa, Niger", Dec 2025 and Feb 2026, from a published article); `prices.sample.csv` (demo rows); `taxonomy.csv` (1 material) | Schema v2 |
| Pipeline (`scripts/`) | `validate.py` (format checks, taxonomy, 20% jump warning), `build_json.py` (CSV → `site/prices.json`, refuses sample data) | Standard-library Python |
| CI / deploy (`.github/`) | `validate.yml` (checks data on every push), `deploy.yml` (validate → build → refuse sample → publish to Pages) | Working |
| Docs | `CLAUDE.md`, `README.md`, `docs/SCOPE.md`, `docs/BUILD_LOG.md`, `LICENSE` (MIT), `docs/MVP_PLAN.md` (uncommitted draft) | |
| Elsewhere | An old git worktree `phase-pipe` (outside the repo folder) still points at the pre-cleanup history | Local only, never pushed |

Tooling on this machine: Node 24.21.0 and npm 11.19.0 are installed. **Docker is not installed**, which matters for local Supabase (see section 6).

## 2. Every file: keep, rework or remove

Nothing below is deleted or moved until the owner approves this plan. Removals happen in
the milestone named, **after** the replacement works, so the live site never breaks.

| File | Decision | When | Notes |
|---|---|---|---|
| `site/index.html`, `site/assets/dashboard.js` | **Rework** → public Lagos price page (`/`, `/prices`) in the new app | M2 | Reads `price_published`; shows date range, source count, confidence; hides stale prices (F1.7). Reuse the honest change labels and the safe-text rendering rules |
| `site/assets/dashboard.css` | **Rework** | M2 | Colour tokens and layout carried into the new app's styles |
| `site/pricer.html`, `site/assets/pricer.js` | **Rework** → logic into the BOQ re-evaluator (F3) and `src/core/calc/`; page removed | M4 | The old escalation method (average of monthly rates, 3+ periods) is **replaced** by PRD §7.4 (percentiles, 6+ monthly points) |
| `site/methodology.html` | **Rework** → `/methodology` | M2 (prices), M3 (calc) | Documents method version 1.0.0, confidence and stale rules, recoverable/absorbed rules |
| `site/about.html` | **Rework** | M2 | New positioning; no unverified market claims (section 5) |
| `site/assets/site.js` | **Rework** | M2 | Feedback-link setting moves into app config |
| `data/prices.csv` | **Migrate, then retire** | M2 | The 2 cement rows become `price_observation` rows (decision D3). File kept read-only as an archive until the owner agrees to remove it |
| `data/taxonomy.csv` | **Replace** | M1 | Superseded by the `material` / `material_spec` seed |
| `data/prices.sample.csv` | **Remove** (after approval) | M2 | Replaced by `TEST` fixtures in `seed/test/` and the test suites (PRD §0.2) |
| `scripts/validate.py`, `scripts/build_json.py` | **Retire** (after approval) | M2 | PRD defers Python: validation moves into Postgres constraints and `recompute_published_prices()`. Kept until the new price page is live |
| `.github/workflows/validate.yml` | **Rework** | M1 | Runs lint, type-check, unit tests and migration checks |
| `.github/workflows/deploy.yml` | **Rework** | M2 | Builds the React app; Pages vs another host is decision D5 |
| `CLAUDE.md` | **Rewrite** | Start of M1 | Current rule 4 ("no frameworks", "standard-library Python") conflicts with the PRD stack. New rules: PRD §0 + never invent data + no forecasts wording |
| `docs/SCOPE.md` | **Replace** with the PRD (as `docs/PRD.md`) | Start of M1 | |
| `docs/MVP_PLAN.md` (uncommitted) | **Delete or archive** | Now | Superseded by the PRD (D7) |
| `docs/BUILD_LOG.md` | **Keep** | Every milestone | New entries per milestone |
| `README.md` | **Rewrite** | M1, then M8 | Setup, env vars (names only), scripts, deploy |
| `LICENSE` (MIT) | **Owner decision** | Before M1 | D8 |
| `.gitignore` | **Extend** | M1 | `node_modules/`, `dist/`, `.env*`, `supabase/.temp/` |

## 3. Proposed structure

```
/                         Vite + React + TypeScript app
  package.json, tsconfig.json, vite.config.ts, index.html
  src/
    core/calc/            pure money maths (PRD §7), decimal.js, no imports from UI or Supabase
      publish.ts          window, IQR outliers, median/p25/p75, stale, confidence
      line.ts             base/current rate, remaining qty, delta, exposure, realised variance
      recoverable.ts      contract rules §7.3 in the stated order
      scenarios.ts        monthly changes, percentiles, scenario rates, contingency, basket index
      types.ts            input/output shapes, METHOD_VERSION = "1.0.0"
      __tests__/          every §7.5 fixture, all marked TEST
    lib/supabase.ts       anon-key client only (service-role key never in the browser)
    features/
      prices/             public page, observation entry, review queue, materials, macro refs
      projects/           list, setup + contract basis, BOQ import/mapping, dashboard
      ledger/             uploads, compression, SHA-256, consent, supersede
      reports/            versions, PDF/Excel, review, sign
      auth/               login, roles, route guards
    routes.tsx
  supabase/
    migrations/           numbered SQL: tables, RLS, triggers, functions, cron
    functions/            Edge Functions (report PDF if done server-side)
    tests/                RLS and SQL-function tests
  seed/
    catalogue.sql         material + spec seed (after owner confirms the list)
    test/                 TEST-only fixtures; never run against production
  docs/                   PRD.md, RESCOPE_PLAN.md, BUILD_LOG.md, METHODOLOGY.md
  .github/workflows/      ci.yml (lint, types, tests), deploy.yml
```

## 4. Migration order (M1 onwards)

1. Extensions (`pgcrypto`, `pg_cron`), enums (roles, statuses, source types, contract fields)
2. `organisation`, `profile` + helper functions `current_org()`, `current_role()`
3. `material`, `material_spec` (+ seed after approval)
4. `price_observation` (append-only: no UPDATE/DELETE except the status change by admins; edits insert a superseding row), `price_published`, `price_override`
5. `project`, `contract_basis`, `base_rate`, `boq_file`, `boq_line`
6. `ledger_document` (append-only), `macro_reference`
7. `report`, `report_review` + trigger that blocks any change to a `signed` report
8. `audit_log` + triggers on observations, published prices, overrides, contract basis, reports, ledger
9. RLS policies for every table (enabled in the same migration that creates the table)
10. Storage buckets `evidence`, `boq`, `reports` (private) + policies
11. `recompute_published_prices()` + `pg_cron` daily job (M2)

Money columns are `numeric(18,2)`; rates and percentages `numeric(18,6)`. Dates for prices are `date`, months are first-of-month dates.

## 5. Conflicts and checks: decisions needed from the owner

| # | Issue | Options / recommendation |
|---|---|---|
| **D1** | **Unverified facts in the PRD.** Cement ₦2,600 (2020) → ₦14,000 (Nov 2026, "HDAN"); rebar ~4× then −17%; BPP Certificate of No Objection rule from 16 May 2026; QSRBN signing requirement. I could not read the research PDF on this machine and haven't checked these against primary sources | **None of these appear in the product or public pages until you've checked the original source.** They can stay in pitch material once verified |
| **D2** | **CLAUDE.md vs PRD.** Rule 4 bans frameworks; the PRD requires React + TypeScript + Supabase | Rewrite `CLAUDE.md` at the start of M1 (recommended) |
| **D3** | **The 2 existing cement rows** are for "Abuja, Nasarawa, Niger", not Lagos; from Dec 2025 and Feb 2026 (stale under the 14-day rule); from one article citing another index. PRD §9: cite public indexes, don't copy their datasets | (a) Migrate as `public_index` observations for history only, outside Lagos (recommended); (b) drop them. Either way the Lagos page starts empty until new observations exist |
| **D4** | **Enum mismatches.** Current data uses `delivery_basis = ex_depot / delivered / not_stated` and `quote_type = market_quote / published_report / supplier_list`; the PRD has `ex_yard / delivered` and five source types, with no "not stated" | Add `not_stated` to delivery basis (honest for published figures) and map `market_quote → market_check`, `published_report → public_index`, `supplier_list → supplier_list` |
| **D5** | **Hosting.** GitHub Pages serves static files only; a React single-page app there needs hash routes or a 404 redirect, but it works with Supabase. Netlify, Vercel and Cloudflare Pages handle routes natively (all have free tiers; check current terms) | Cloudflare Pages or Vercel (recommended); keep GitHub Pages serving the current site until M2 replaces it |
| **D6** | **Local database tooling.** Supabase's local stack needs Docker, which isn't installed | (a) Install Docker Desktop (best for RLS tests); (b) use a free hosted **dev** Supabase project plus a separate **prod** project (no Docker; recommended for this laptop) |
| **D7** | `docs/MVP_PLAN.md` (my earlier draft) is superseded | Delete it (recommended) or keep with a "superseded" note |
| **D8** | **MIT licence on a public repo** lets anyone reuse the code, including competitors | Keep MIT; switch to "All rights reserved"; or make the repo private (Pages then needs a paid plan or another host, which D5 already covers) |
| **D9** | **Scope note.** PRD §11 puts the full Plan/Track/Control platform and value engineering out of scope, but F6 (ledger) + F11 (live dashboard) keep a first form of the cost tracking you asked for | Confirm this is the intended MVP |
| **D10** | **Old `phase-pipe` worktree** still holds the pre-cleanup history (with fabricated rows) on this laptop | Remove it (recommended; local only) |

Also from PRD §12 (needed before the milestone shown): catalogue and units (M1),
first Lagos markets and suppliers (M2), first reviewing QS name and QSRBN number (M7),
report branding (M7), hosting (M2).

## 6. Owner actions before M1

1. Answer D1–D10 (a one-line answer each is enough).
2. Create a Supabase account and **two** projects: `tektanalytics-dev` and `tektanalytics-prod` (region closest to Lagos that's offered). Keep the keys in a password manager; I never read or write `.env` files, so you'll paste the **anon** key and URL into a local `.env.local` yourself (I'll give the exact variable names).
3. Confirm or edit the 20-material starter catalogue in PRD §5.

## 7. Milestone plan (from PRD §10, with this repo's specifics)

| # | Milestone | Notes for this repo |
|---|---|---|
| M1 | Foundation | Vite app scaffold, CI, migrations 1–10, RLS tests (two orgs, guessed-ID test), catalogue seed. Current site stays live |
| M2 | Price engine | Observation entry, review queue, IQR, publish function + cron, stale/confidence; new public price page and methodology replace `site/`; retire the Python pipeline and sample CSV (with approval) |
| M3 | Calculation core | `src/core/calc/` + all §7.5 tests (written first) |
| M4 | Projects, contract basis, BOQ | `.xlsx`/`.csv` import with column mapping; old pricer page removed |
| M5 | Live dashboard | Recompute on read; stale/fallback banner |
| M6 | Evidence ledger | Compression, SHA-256, consent, supersede |
| M7 | Reports, review, sign | PDF + Excel, sign-and-lock trigger, appendix completeness check |
| M8 | Hardening | Mobile/performance checks, privacy notice, backups, end-to-end TEST project |

One branch per milestone (`m1-foundation`, …), merged to `main` after your approval.
