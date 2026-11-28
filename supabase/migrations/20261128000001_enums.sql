-- M1 / migration 1: shared value lists (PRD sections 4 and 5).
-- gen_random_uuid() is built into Postgres 13+, so no extension is needed yet.
-- pg_cron (daily price publishing) is added in M2 with recompute_published_prices().

create type public.app_role as enum ('admin', 'collector', 'reviewer', 'client_admin', 'client_user');
create type public.org_type as enum ('qs_firm', 'contractor', 'owner', 'internal');

-- 'not_stated' added per decision D4, for published figures that don't say.
create type public.delivery_basis as enum ('ex_yard', 'delivered', 'not_stated');
create type public.vat_treatment as enum ('incl', 'excl', 'unknown');
create type public.source_type as enum ('market_check', 'supplier_list', 'manufacturer', 'client_document', 'public_index');
create type public.observation_status as enum ('pending', 'accepted', 'rejected', 'flagged');
create type public.confidence_level as enum ('high', 'medium', 'low');

create type public.project_status as enum ('setup', 'active', 'closed');
create type public.contract_form as enum ('bpp_standard', 'fidic', 'jct_style', 'bespoke', 'informal');
create type public.contract_type as enum ('lump_sum_fixed', 'lump_sum_fluctuating', 'remeasurement', 'cost_plus');
create type public.fluctuation_provision as enum ('none', 'full', 'listed_items', 'threshold', 'formula');
create type public.threshold_mode as enum ('excess_only', 'full_if_exceeded');
create type public.base_rate_source as enum ('base_price_list', 'boq');
create type public.line_kind as enum ('material', 'labour', 'prelim', 'provisional', 'other');

create type public.ledger_doc_type as enum ('quote', 'invoice', 'delivery_note', 'other');
create type public.macro_kind as enum ('cpi', 'fx_ngn_usd');

create type public.report_status as enum ('draft', 'in_review', 'signed', 'returned');
create type public.review_decision as enum ('returned', 'signed');
