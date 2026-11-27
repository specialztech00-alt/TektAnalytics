# TektAnalytics: Product Requirements for the Rebuild

**Owner:** Peculiar Akintoye, Tektavon Technologies Limited (Lagos)
**Audience:** Claude Code, working in the existing TektAnalytics repository
**Status:** Final scope for MVP build, 27 November 2026
**Stack:** React + TypeScript (web), Supabase (Postgres, Auth, Storage, Edge Functions), static hosting

---

## 0. Instructions for Claude Code (read first)

1. **Do not change code until Milestone M0 is approved.** Start by auditing the repo and writing `docs/RESCOPE_PLAN.md` (see M0). Wait for the owner's approval before deleting, moving or rewriting files.
2. **Never invent price data.** Seed only the material catalogue. Test fixtures must be clearly marked `TEST` and live only in test files or a `seed/test/` folder that never runs against production.
3. **Write tests before screens for all money maths** (section 7). The calculation module is the product's core; it must be correct and reproducible.
4. **Money and rates:** store as Postgres `numeric(18,2)`; compute with a decimal library in TypeScript (for example `decimal.js`). Never use floating-point arithmetic for naira values.
5. **Security:** the Supabase service-role key must never reach the browser. Every table that holds customer data has row-level security (RLS) enabled from the first migration.
6. **Small, reviewable steps:** one milestone per branch, with a short summary of what changed and how it was tested.
7. **Ask the owner** when a requirement here is ambiguous or conflicts with the existing code. Don't guess on contract logic.
8. **Wording rule (legal):** outputs are never called "certified" or "guaranteed". Unsigned outputs carry the label **"Draft: for review by a registered QS"**.

---

## 1. What we are building and why

### 1.1 The product in one sentence

TektAnalytics keeps a construction budget true after approval. It re-prices a project's BOQ against sourced, dated Lagos material prices, splits the price movement into what the contract lets the contractor **recover** and what they **absorb**, and turns that into a QS co-signed evidence report.

**Pitch line:** "Your budget is right on the day it's approved. TektAnalytics keeps it right until the last bag of cement is bought."

### 1.2 The problem

- Nigerian projects are budgeted months before materials are bought, and prices move sharply in between. Cement went from about ₦2,600 a bag in 2020 to about ₦14,000 in November 2026 (HDAN). Rebar roughly quadrupled from 2023 to 2025, then fell about 17% in 2026. Prices move in **both directions**.
- Since 16 May 2026, federal fluctuation claims need a BPP Certificate of No Objection, must strictly follow the contract, and must include invoices and delivery notes.
- Free price lists exist. **Sourced, project-level evidence tied to the contract does not.** That gap is the product.

### 1.3 First users

| Persona | Role in app | MVP? |
| --- | --- | --- |
| Owner / admin (Peculiar) | Runs projects for paying clients, manages prices | Yes |
| Price collector | Enters and checks price observations | Yes |
| Reviewing QS | Registered QS who reviews and co-signs reports | Yes |
| QS firm / mid-size contractor (client) | Receives reports; logs in from v1.1 | Data model yes, login v1.1 |
| Public visitor | Reads the Lagos price page and methodology | Yes (existing pages, rewired) |

In the MVP, the owner operates the app **on behalf of** clients (a concierge model). The data model and RLS must still be multi-organisation from day one so client logins can be switched on in v1.1 without a migration rewrite.

---

## 2. Rescope: keep, rework, cut

The existing repo is believed to contain a **static prototype**: a price dashboard, a basket pricer and a methodology page, with very little real price data. Confirm this in M0.

| Existing item | Decision | Notes |
| --- | --- | --- |
| Price dashboard page | **Keep and rewire** | Becomes the public Lagos price page, reading from `price_published` (section 5). Show date, source count and confidence for every price. |
| Basket pricer | **Rework** | Its logic becomes part of the BOQ re-evaluator (F3). Reuse UI components where sensible. |
| Methodology page | **Keep and extend** | Must document the method version used by the calculation module (section 7) and the confidence rules. |
| Any hard-coded or sample prices | **Remove from production paths** | Move to clearly marked test fixtures or delete, after owner approval. |
| Planned "Plan / Track / Control / Report" platform, value engineering, AI forecasting, nationwide map, self-builder BOQ templates | **Out of scope** | See section 11. Don't build. |
| Planned Python pipeline | **Defer** | MVP price aggregation runs as SQL functions in Postgres (simpler for a solo builder). Python is reserved for later import scripts and forecasting. |

---

## 3. MVP scope (this build)

| ID | Feature | MVP scope |
| --- | --- | --- |
| F1 | Price engine | Admin entry, review queue, outlier flags, publish medians with confidence, full history |
| F2 | Project setup and contract basis | Capture contract terms once per project |
| F3 | BOQ import and re-evaluator | Excel import, line-to-material mapping, re-pricing |
| F4 | Exposure, recoverable split, scenarios | Calculation module + report content |
| F5 | QS review and co-sign | Review, approve or return, lock signed versions |
| F6 | Evidence ledger (upload only) | Upload quotes, invoices, delivery notes with hash and consent |
| F11 | Live project cost dashboard (MVP level) | Estimate vs budget, exposure split, top 5 risks, auto-refresh on price updates |
| F10 | Accounts and roles | Staff roles; org model ready for clients |

**v1.1, not now:** customer logins and self-service, fluctuation claim pack (F7), deadline alerts by email and WhatsApp (F8), quote comparison (F9), delivery reconciliation, online payments, dashboard what-if tools and projections to completion.

**v2, not now:** white-label reports, formula-method claims, more cities, firm benchmark, exchange-rate and inflation driver analysis.

---

## 4. Functional requirements

Priority labels: all items below are MVP unless marked otherwise.

### F1. Price engine

**User story:** As an admin or collector, I record prices with their sources so every rate in a report can be traced.

- **F1.1** Record a `price_observation` with: material, spec, unit, quantity basis, location (state, city, market or supplier area), delivery basis (`ex_yard` or `delivered`), VAT treatment (`incl`, `excl`, `unknown`), source type (`market_check`, `supplier_list`, `manufacturer`, `client_document`, `public_index`), source name, observed date, price, optional evidence file, notes.
- **F1.2** Normalise each observation to the material's standard unit via a conversion factor stored on the material/spec (for example per 50 kg bag, per tonne, per trip of a stated tonnage). Store both the raw and normalised values.
- **F1.3** New observations enter status `pending`. A reviewer (admin) sets `accepted` or `rejected`. Observations are **append-only**: edits create a new row that `supersedes` the old one.
- **F1.4** Outlier check: when an observation is accepted, run the IQR rule (section 7.1) on the current window. Outliers are set to `flagged` and need an explicit admin decision.
- **F1.5** Publishing: `recompute_published_prices()` builds `price_published` rows per material + spec + city + delivery basis (section 7.1). It runs on accept and on a daily schedule (Supabase `pg_cron`).
- **F1.6** A published price with fewer than 3 distinct sources in the last 14 days is `stale`. Stale prices can't be used in a report unless an admin overrides, with a written reason that is logged.
- **F1.7** Public price page shows only published, non-stale prices, each with its date range, source count and confidence label. Never show a single number without that context.

**Acceptance criteria**
- A cement price backed by 2 sources shows as stale on the public page and is blocked from a report without a logged override.
- An observation 3× the window median is flagged, not published.
- Editing an accepted observation creates a new row; the old row is still queryable.

### F2. Project setup and contract basis

**User story:** As the admin, I record the contract terms once so every calculation reflects what can be recovered.

- **F2.1** Project fields: organisation (client), name, location (state, city), client name, contractor name, contract sum, base date (tender or budget date), status.
- **F2.2** Contract basis fields:
  - `contract_form`: `bpp_standard`, `fidic`, `jct_style`, `bespoke`, `informal`
  - `contract_type`: `lump_sum_fixed`, `lump_sum_fluctuating`, `remeasurement`, `cost_plus`
  - `fluctuation_provision`: `none`, `full`, `listed_items`, `threshold`, `formula`
  - `threshold_pct` (when `threshold`), `threshold_mode`: `excess_only` or `full_if_exceeded`
  - `two_way`: boolean, default true (price falls reduce the contract sum)
  - `listed_material_ids` (when `listed_items`)
  - `base_price_list_file` (optional upload) and base rates per material, if a list exists
  - `fx_clause`: boolean; `notice_period_days`; `payment_terms_text`
- **F2.3** If `fluctuation_provision = formula`, show: "Formula adjustment is not supported in this version; the report will show exposure only." Do not compute a recoverable split.
- **F2.4** Every output that uses these fields prints: "Based on the contract terms provided by the client."

**Acceptance criteria**
- A project can't generate a report until `contract_type` and `fluctuation_provision` are set.
- Changing the contract basis after a report is signed doesn't alter that signed report; it affects only new versions.

### F3. BOQ import and re-evaluator

**User story:** As the admin, I upload a client's BOQ and see it re-priced to today in minutes.

- **F3.1** Import `.xlsx` and `.csv`. Detect columns for item ref, description, unit, quantity, rate, amount; allow manual column mapping when detection fails. Keep the original file in Storage.
- **F3.2** Map lines to materials: suggest matches by keyword and unit; allow manual override; allow "not a material" (labour, preliminaries, provisional sums).
- **F3.3** Flag "key lines" (target 15–20 material lines). For each key line, set `planned_purchase_date` and optional `qty_bought_to_date`.
- **F3.4** Re-price key lines using the current published median for the project's city: show budget rate, current rate, % change and naira change per line and in total.
- **F3.5** Lines not mapped stay at their budget rate and are visibly marked "not re-priced".
- **F3.6** If the project city has no published price for a material, fall back to Lagos with a visible "regional fallback" label. (MVP coverage is Lagos only.)

**Acceptance criteria**
- A 300-line BOQ imports, its top 20 lines can be mapped, and a re-priced total appears in under 15 minutes of user time.
- Totals shown match a hand calculation of the same fixture to the kobo.

### F4. Exposure, recoverable split and scenarios

Implemented as a pure TypeScript module `src/core/calc/` used by the dashboard and the report generator. Full definitions in section 7.

- **F4.1** Per key line: exposure on remaining quantity, realised variance on quantity already bought (when ledger data exists), recoverable vs absorbed amounts under the contract basis.
- **F4.2** Low, base and high scenarios to each planned purchase date, when there is enough price history.
- **F4.3** Recommended contingency range from absorbed exposure.
- **F4.4** Every result object carries `method_version` (start at `"1.0.0"`).

### F5. Evidence report, QS review and co-sign

**User story:** As the reviewing QS, I check a report and sign it off; once signed, it never changes.

- **F5.1** Report content:
  1. Cover: project, client, report ID, version, date, status label
  2. Contract basis summary (with the F2.4 sentence)
  3. Summary: budget total of key lines, current total, exposure, recoverable, absorbed, contingency range
  4. Line table: budget rate, current rate, source count, confidence, % and naira change, recoverable, absorbed
  5. Scenarios (or "insufficient price history" per line)
  6. Method note (method version, rules from section 7, limits)
  7. Evidence appendix: for each rate, the price observations used (date, source type, source name, location, delivery basis) and any ledger documents; plus the NBS CPI and CBN exchange rate at base date and report date, **entered manually by the admin with their source**
- **F5.2** Outputs: PDF and Excel. Generate the PDF server-side (Edge Function, for example with `pdf-lib`) or from a print-styled HTML route, as long as the final file is stored in Storage with its SHA-256 hash.
- **F5.3** Statuses: `draft` → `in_review` → `signed` or `returned`. Returned goes back to `draft` with comments.
- **F5.4** On sign: stamp reviewer name, QSRBN registration number, date; store the final PDF + hash; lock the version. Edits create version N+1.
- **F5.5** The report stores the exact IDs of the `price_published` rows and observations it used, so it can be reproduced.

**Acceptance criteria**
- Every rate in the PDF has a matching appendix entry.
- PDF and Excel totals match to the naira.
- A signed report can't be edited through the UI or the API (enforced by RLS or triggers, not only the UI).

### F6. Evidence ledger (upload only in MVP)

- **F6.1** Upload a photo or PDF of a quote, invoice or delivery note; tag project, document type, supplier, material, quantity, amount, document date.
- **F6.2** Compress images to under 1 MB on upload. Compute and store a SHA-256 hash and the upload time.
- **F6.3** Files can't be replaced or deleted by normal users; a correction is a new document that `supersedes` the old one, with a note.
- **F6.4** Consent flag `share_anonymised_price`, default **false**. Only consented documents may create price observations, and they enter as `client_document` source type with supplier and personal names removed.
- **F6.5** Ledger quantities and amounts feed `qty_bought_to_date` and realised variance for key lines, where mapped.

**Acceptance criteria**
- An uploaded invoice shows its upload time and hash and appears in the report appendix when used.
- A non-consented document never creates a price observation.

### F11. Live project cost dashboard (MVP level)

**User story:** As the admin (later the client QS), I see where a project's budget stands today without re-reading the contract.

- **F11.1** Cards: key-line budget total; current estimate; exposure still ahead; recoverable; absorbed; contingency range.
- **F11.2** Top 5 risk lines ranked by absolute absorbed exposure (Pareto view).
- **F11.3** Line table with filters (material, confidence, stale).
- **F11.4** The project basket's change since the base date vs the Lagos basket index (section 7.4).
- **F11.5** Recomputes automatically when `price_published` changes for any mapped material (use a recompute on read, or Supabase Realtime plus a recompute).
- **F11.6** Banner listing stale prices and regional fallbacks affecting this project.
- **F11.7** Button: "Create evidence report from current figures" (starts F5 draft).

**Acceptance criteria**
- Accepting a new cement observation that changes the published median updates the dashboard figures without manual re-entry.
- Dashboard and report produce identical numbers for the same inputs and method version.

### F10. Accounts and roles

- **F10.1** Roles: `admin`, `collector`, `reviewer`, `client_admin`, `client_user`.
- **F10.2** MVP: only staff roles log in. Client roles exist in the schema and RLS but are not exposed in the UI until v1.1.
- **F10.3** A user can only read projects belonging to their organisation; staff see all.
- **F10.4** Reviewer accounts store a QSRBN registration number (required before signing).

**Acceptance criteria**
- A `client_user` from organisation A gets no rows when querying organisation B's projects through the API, even with a guessed ID.

---

## 5. Data model

Postgres via Supabase migrations. All tables have `id uuid primary key default gen_random_uuid()`, `created_at timestamptz default now()`, and `created_by uuid references auth.users` where relevant.

| Table | Key columns | Rules |
| --- | --- | --- |
| `organisation` | name, type (`qs_firm`, `contractor`, `owner`, `internal`), plan | RLS boundary |
| `profile` | user_id (auth), org_id, full_name, phone, role, qsrbn_number | One per user |
| `material` | name, category, standard_unit, active | Seeded catalogue |
| `material_spec` | material_id, spec_label, unit, conversion_to_standard | e.g. Y12 rebar per tonne |
| `price_observation` | material_spec_id, raw_price, raw_unit, normalised_price, state, city, area, delivery_basis, vat, source_type, source_name, observed_on, evidence_path, status, supersedes_id, notes | Append-only; status `pending`/`accepted`/`rejected`/`flagged` |
| `price_published` | material_spec_id, city, delivery_basis, window_start, window_end, median, p25, p75, source_count, newest_observed_on, confidence, is_stale, method_version | Rebuilt by function; never edited by hand |
| `price_override` | price_published_id, project_id, reason, approved_by | Logged override of stale prices |
| `project` | org_id, name, state, city, client_name, contractor_name, contract_sum, base_date, status | |
| `contract_basis` | project_id (unique), fields from F2.2 | Required before reports |
| `base_rate` | project_id, material_spec_id, base_rate, source (`base_price_list`, `boq`) | From base price list if present |
| `boq_file` | project_id, storage_path, original_name | |
| `boq_line` | project_id, boq_file_id, item_ref, description, unit, qty, budget_rate, amount, material_spec_id (nullable), is_key_line, planned_purchase_date, qty_bought_to_date, line_kind (`material`, `labour`, `prelim`, `provisional`, `other`) | |
| `ledger_document` | project_id, doc_type, supplier_name, material_spec_id, qty, amount, doc_date, storage_path, sha256, uploaded_at, share_anonymised_price, supersedes_id | Append-only |
| `macro_reference` | kind (`cpi`, `fx_ngn_usd`), value, as_of_date, source_name, source_url | Entered by admin |
| `report` | project_id, version, status, method_version, totals jsonb, inputs jsonb (IDs used), pdf_path, pdf_sha256, xlsx_path | Signed rows locked by trigger |
| `report_review` | report_id, reviewer_id, decision, comments, signed_at | |
| `audit_log` | actor, action, table_name, row_id, before jsonb, after jsonb, at | Written by triggers on key tables |

**RLS summary**
- Staff (`admin`, `collector`, `reviewer`): read all; write per role (collectors can insert observations but not accept them; only admins accept; only reviewers sign).
- Client roles: read only rows whose `org_id` matches theirs (through `project`).
- `price_published` and `material*`: readable by anonymous users (public price page); writable only by the publish function.
- Storage buckets `evidence`, `boq`, `reports`: private; access via short-lived signed URLs.

**Seed: starter material catalogue (confirm with owner before seeding)**
Cement (50 kg bag); reinforcement bars (Y8, Y10, Y12, Y16, Y20, Y25, per tonne); binding wire; sharp sand (per trip, stated tonnage); granite 3/4" (per trip or tonne); laterite/filling sand; sandcrete blocks 9" and 6"; timber (2×3, 2×4, 2×6); plywood; roofing sheets (aluminium long-span, stated gauge); nails; PVC pipes; electrical cable (1.5 mm², 2.5 mm²); floor tiles (per m²); emulsion paint (20 L); POP cement; flush doors; aluminium casement windows (per m²); PVC ceiling (per m²); diesel (per litre).

---

## 6. Screens and routes

| Route | Who | Purpose |
| --- | --- | --- |
| `/` and `/prices` | Public | Lagos price page (rewired existing dashboard) |
| `/methodology` | Public | Method, confidence rules, method version |
| `/login` | Staff | Supabase Auth (email + password or magic link) |
| `/admin/prices` | Admin, collector | Enter observations; list with filters |
| `/admin/prices/review` | Admin | Pending and flagged queue; accept, reject, publish |
| `/admin/materials` | Admin | Catalogue and specs |
| `/admin/macro` | Admin | CPI and exchange-rate references |
| `/projects` | Staff | Project list |
| `/projects/:id/setup` | Admin | Project and contract basis (F2) |
| `/projects/:id/boq` | Admin | Import, column mapping, line mapping, key lines (F3) |
| `/projects/:id` | Staff | Live dashboard (F11) |
| `/projects/:id/ledger` | Staff | Evidence uploads (F6) |
| `/projects/:id/reports` | Staff | Versions, generate draft, send for review (F5) |
| `/review` | Reviewer | Review queue; approve, return, sign |

Layout is mobile-first and must work in Chrome on a mid-range Android phone.

---

## 7. Calculation specification (method version 1.0.0)

All functions are pure, deterministic and unit-tested. Inputs and outputs are plain objects; money uses decimals.

### 7.1 Publishing prices

For each `(material_spec, city, delivery_basis)`:

1. Window = accepted observations with `observed_on` in the last **14 days**.
2. Outliers: compute Q1, Q3, IQR = Q3 − Q1. Observations outside [Q1 − 1.5·IQR, Q3 + 1.5·IQR] are set to `flagged` (only when the window has at least 4 observations).
3. `source_count` = number of **distinct `source_name`** values in the window after outlier removal.
4. `median`, `p25`, `p75` of normalised prices.
5. `is_stale` = `source_count < 3`.
6. Confidence:
   - **high**: source_count ≥ 5, newest observation ≤ 7 days old, and (p75 − p25) / median ≤ 0.10
   - **medium**: source_count ≥ 3, newest ≤ 14 days old, and spread ≤ 0.25
   - **low**: anything else that is not stale
7. Keep a monthly snapshot (`window_end` = last day of each month) for history and scenarios.

### 7.2 Line figures

For each key line with a mapped material:

- `base_rate` = project `base_rate` for that material if a base price list exists, else the line's `budget_rate`
- `current_rate` = published median for the project city (or Lagos fallback)
- `remaining_qty` = max(0, qty − qty_bought_to_date)
- `delta` = current_rate − base_rate
- `delta_pct` = delta / base_rate
- `exposure` = delta × remaining_qty (may be negative)
- `realised_variance` = Σ over ledger invoices for that line of (paid unit rate − base_rate) × invoiced qty (0 when no ledger data)

### 7.3 Recoverable vs absorbed

Apply in this order:

1. `contract_type = cost_plus` → recoverable = exposure (client carries price risk).
2. `fluctuation_provision = none` → recoverable = 0.
3. `fluctuation_provision = formula` → split not computed; report shows exposure only (F2.3).
4. `fluctuation_provision = full` → recoverable = exposure.
5. `fluctuation_provision = listed_items` → recoverable = exposure if the material is listed, else 0.
6. `fluctuation_provision = threshold` with threshold t:
   - if |delta_pct| ≤ t → recoverable = 0
   - `excess_only`: recoverable = (current_rate − base_rate × (1 + sign(delta) × t)) × remaining_qty
   - `full_if_exceeded`: recoverable = exposure
7. If `two_way = false` and exposure < 0 → recoverable = 0 for that line (falls are not deducted).

Then `absorbed = exposure − recoverable`.

Show the rule applied for each line in the report (for example "Threshold 10%, excess only").

### 7.4 Scenarios and contingency

- History: monthly snapshots of the published median for the material spec and city over the last 12 months.
- If fewer than 6 monthly points exist → scenarios = "insufficient price history"; contingency uses current exposure only.
- Monthly changes r_i = (m_i / m_{i−1}) − 1. Take the 25th, 50th and 75th percentiles: r_low, r_base, r_high.
- Months to purchase m = max(0, whole months from today to `planned_purchase_date`).
- Scenario rate = current_rate × (1 + r)^m for each of low, base, high; then recompute exposure, recoverable and absorbed per scenario using 7.2 and 7.3.
- **Contingency range** = [max(0, Σ base-case absorbed), max(0, Σ high-case absorbed)] across key lines.
- Basket index (F11.4): for the project's key lines, Σ(current_rate × qty) / Σ(base_rate × qty) − 1; the Lagos basket index uses equal weights over the 20 core materials.
- Always present scenarios as ranges with the method stated. Never label them forecasts.

### 7.5 Required test fixtures (all marked TEST)

At minimum:
- Fixed-price project: all exposure absorbed.
- Full fluctuation, two-way: a price fall gives negative recoverable.
- Threshold 10%, excess only: a 25% rise recovers 15% of base × qty; a 7% rise recovers 0.
- Listed items: unlisted material fully absorbed.
- Cost-plus: all recoverable.
- Formula: split not computed.
- Partial purchase: qty 1,000, bought 400 → exposure on 600.
- Fewer than 6 months history → "insufficient price history".
- Publishing: 2 sources → stale; an outlier at 3× median → flagged; confidence boundaries at exactly 0.10 and 0.25 spread.

---

## 8. Non-functional requirements

| Area | Requirement |
| --- | --- |
| Performance | Pages load in under 3 s on a 3G-speed connection; a 20-line report generates in under 30 s |
| Mobile | Mobile-first; usable on a mid-range Android phone in Chrome |
| Integrity | Observations, ledger documents and signed reports are append-only; key tables write to `audit_log` via triggers |
| Reproducibility | Each report stores method version and the exact input row IDs |
| Security | RLS on every customer table; private storage; no service-role key in the client; input validation on all forms |
| Data protection (Nigeria Data Protection Act 2023) | Privacy notice page; consent before pooling prices; strip supplier and personal names before pooling; support data export and deletion requests by admin; plan NDPC registration past 200 data subjects |
| Availability | 99% monthly is acceptable; daily database backups (Supabase plan feature or scheduled export) |
| Cost | Stay within free or low-cost tiers until revenue covers upgrades |
| Accessibility | Readable contrast and text sizes; keyboard-usable on desktop |

---

## 9. Compliance and professional guardrails

- Only a registered QS signs reports (Quantity Surveyors (Registration, etc.) Act). The app enforces a QSRBN number on reviewer profiles before signing.
- The app records contract terms provided by the client; it doesn't interpret contracts or state legal entitlement. Keep the F2.4 sentence on every output.
- Public indexes may be cited as sources; their datasets must not be copied or scraped into the product.
- No output uses the words "certified", "guaranteed" or "forecast".

---

## 10. Milestones and build order

Each milestone ends with a short summary and passing tests. Don't start the next one until the owner approves.

| # | Milestone | Definition of done |
| --- | --- | --- |
| **M0** | Audit and rescope plan | `docs/RESCOPE_PLAN.md` lists every existing file/module with keep, rework or remove, the proposed folder structure and migration order. **No code changes.** |
| **M1** | Foundation | Supabase migrations for section 5 tables, RLS policies, roles, auth, audit triggers, material catalogue seed (after owner confirms the list); RLS tests for cross-organisation access |
| **M2** | Price engine (F1) | Observation entry, review queue, outlier flags, `recompute_published_prices()`, daily schedule, stale and confidence logic; public price page and methodology page rewired |
| **M3** | Calculation core (F4) | `src/core/calc/` implementing section 7 with all section 7.5 tests passing |
| **M4** | Projects, contract basis, BOQ (F2, F3) | Setup screens; Excel/CSV import with column mapping; line mapping; key lines; re-pricing view |
| **M5** | Live dashboard (F11) | Cards, top 5 risks, line table, basket comparison, stale banner, auto-refresh on price change |
| **M6** | Evidence ledger (F6) | Uploads with compression, SHA-256 hash, consent flag, supersede flow; feeds qty bought and realised variance |
| **M7** | Reports, review, sign (F5) | Report generation (PDF + Excel), review queue, sign and lock, versioning, appendix completeness check |
| **M8** | Hardening | Performance and mobile checks, privacy notice page, backup procedure documented, end-to-end test of one TEST project from setup to signed report |

---

## 11. Out of scope (do not build)

- Nationwide price map (Lagos only; other cities appear only as "not yet covered")
- Self-builder BOQ templates and consumer features
- AI or machine-learning price forecasting; anything labelled a forecast
- Value engineering, cash-flow curves, scheduling, accounting
- Full contract management (correspondence, e-signatures, variations workflow)
- Interim valuations and variation register (re-assess after customer interviews)
- WhatsApp integration, online payments, client self-service logins (v1.1)
- Native mobile apps
- Scraping or copying other price indexes

---

## 12. Open questions for the owner

1. Confirm the 20-material starter catalogue and the specs and units for each.
2. Which Lagos markets and suppliers will be the first price sources?
3. Name and QSRBN number of the first reviewing QS (needed for M7 testing with a real reviewer account).
4. Preferred report branding (logo, colours) and whether reports carry Tektavon branding, the QS firm's, or both.
5. Hosting target for the web app (for example Netlify, Vercel or Cloudflare Pages).
