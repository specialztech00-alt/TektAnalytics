// TEST ONLY. Runs every migration in an in-memory Postgres (PGlite) with a small
// Supabase stand-in, then checks the access rules and append-only guarantees.
// All organisations, users and rows here are TEST fixtures, never real data.
import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { PGlite } from "@electric-sql/pglite";
import { beforeAll, describe, expect, it } from "vitest";

const root = join(import.meta.dirname, "..");
const db = new PGlite();

const ID = {
  orgInternal: "00000000-0000-4000-8000-000000000001",
  orgA: "00000000-0000-4000-8000-00000000000a",
  orgB: "00000000-0000-4000-8000-00000000000b",
  admin: "10000000-0000-4000-8000-000000000001",
  collector: "10000000-0000-4000-8000-000000000002",
  reviewer: "10000000-0000-4000-8000-000000000003",
  clientA: "10000000-0000-4000-8000-00000000000a",
  clientB: "10000000-0000-4000-8000-00000000000b",
  noProfile: "10000000-0000-4000-8000-0000000000ff",
  material: "20000000-0000-4000-8000-000000000001",
  specBag: "21000000-0000-4000-8000-000000000001",
  specTrip: "21000000-0000-4000-8000-000000000002",
  projectA: "30000000-0000-4000-8000-00000000000a",
  projectB: "30000000-0000-4000-8000-00000000000b",
};
const SHA = "a".repeat(64);

type Who = keyof typeof ID | "anon" | "superuser";

// Run SQL as a given user, the way Supabase does: a role plus JWT claims.
async function as<T = Record<string, unknown>>(who: Who, sql: string, params: unknown[] = []) {
  return db.transaction(async (tx) => {
    if (who === "anon") {
      await tx.query("select set_config('request.jwt.claims', '{\"role\":\"anon\"}', true)");
      await tx.exec("set local role anon");
    } else if (who !== "superuser") {
      const claims = JSON.stringify({ sub: ID[who], role: "authenticated" });
      await tx.query("select set_config('request.jwt.claims', $1, true)", [claims]);
      await tx.exec("set local role authenticated");
    }
    return (await tx.query<T>(sql, params)).rows;
  });
}

async function insertObservation(who: Who) {
  const rows = await as<{ id: string; status: string }>(
    who,
    `insert into public.price_observation
       (material_spec_id, raw_price, raw_unit, normalised_price, state, city,
        delivery_basis, source_type, source_name, observed_on, status)
     values ($1, 10500, 'bag', 1, 'Lagos', 'Lagos', 'ex_yard', 'market_check',
             'TEST Supplier', current_date, 'accepted')
     returning id, status`,
    [ID.specBag],
  );
  return rows[0];
}

beforeAll(async () => {
  await db.exec(readFileSync(join(root, "tests", "supabase_shim.sql"), "utf8"));
  const dir = join(root, "migrations");
  for (const file of readdirSync(dir).filter((f) => f.endsWith(".sql")).sort()) {
    await db.exec(readFileSync(join(dir, file), "utf8"));
  }
  // TEST fixtures, inserted as the database owner (bypasses RLS).
  await db.exec(`
    insert into auth.users (id, email) values
      ('${ID.admin}', 'admin@test.invalid'), ('${ID.collector}', 'collector@test.invalid'),
      ('${ID.reviewer}', 'reviewer@test.invalid'), ('${ID.clientA}', 'client-a@test.invalid'),
      ('${ID.clientB}', 'client-b@test.invalid'), ('${ID.noProfile}', 'nobody@test.invalid');
    insert into public.organisation (id, name, type) values
      ('${ID.orgInternal}', 'TEST Internal', 'internal'),
      ('${ID.orgA}', 'TEST Org A', 'contractor'),
      ('${ID.orgB}', 'TEST Org B', 'qs_firm');
    insert into public.profile (user_id, org_id, full_name, role, qsrbn_number) values
      ('${ID.admin}', '${ID.orgInternal}', 'TEST Admin', 'admin', null),
      ('${ID.collector}', '${ID.orgInternal}', 'TEST Collector', 'collector', null),
      ('${ID.reviewer}', '${ID.orgInternal}', 'TEST Reviewer', 'reviewer', null),
      ('${ID.clientA}', '${ID.orgA}', 'TEST Client A', 'client_user', null),
      ('${ID.clientB}', '${ID.orgB}', 'TEST Client B', 'client_user', null);
    insert into public.material (id, name, category, standard_unit) values
      ('${ID.material}', 'TEST Material', 'TEST', 'bag');
    insert into public.material_spec (id, material_id, spec_label, unit, conversion_to_standard) values
      ('${ID.specBag}', '${ID.material}', 'TEST spec', 'bag', 1),
      ('${ID.specTrip}', '${ID.material}', 'TEST trip', 'trip (20 bags)', 20);
    insert into public.project (id, org_id, name, state, city, client_name, base_date) values
      ('${ID.projectA}', '${ID.orgA}', 'TEST Project A', 'Lagos', 'Lagos', 'TEST Client A', '2026-01-01'),
      ('${ID.projectB}', '${ID.orgB}', 'TEST Project B', 'Lagos', 'Lagos', 'TEST Client B', '2026-01-01');
    insert into public.contract_basis (project_id, contract_type, fluctuation_provision) values
      ('${ID.projectB}', 'lump_sum_fixed', 'none');
    insert into public.boq_line (project_id, description) values ('${ID.projectB}', 'TEST line');
    insert into storage.objects (bucket_id, name) values
      ('evidence', '${ID.projectA}/a.jpg'), ('evidence', '${ID.projectB}/b.jpg');
  `);
});

describe("cross-organisation access (F10.3)", () => {
  it("a client user sees only their own organisation's projects", async () => {
    const rows = await as<{ id: string }>("clientA", "select id from public.project");
    expect(rows.map((r) => r.id)).toEqual([ID.projectA]);
  });

  it("a guessed project ID from another organisation returns no rows", async () => {
    expect(await as("clientA", "select * from public.project where id = $1", [ID.projectB])).toEqual([]);
    expect(await as("clientA", "select * from public.contract_basis where project_id = $1", [ID.projectB])).toEqual([]);
    expect(await as("clientA", "select * from public.boq_line where project_id = $1", [ID.projectB])).toEqual([]);
    expect(await as("clientA", "select * from public.organisation where id = $1", [ID.orgB])).toEqual([]);
  });

  it("staff see every organisation's projects", async () => {
    const rows = await as("collector", "select id from public.project");
    expect(rows).toHaveLength(2);
  });

  it("a logged-in user with no profile sees nothing", async () => {
    expect(await as("noProfile", "select * from public.project")).toEqual([]);
    expect(await as("noProfile", "select * from public.price_observation")).toEqual([]);
  });

  it("a client user cannot create a project", async () => {
    await expect(
      as("clientA", `insert into public.project (org_id, name, state, city, client_name, base_date)
                     values ($1, 'TEST x', 'Lagos', 'Lagos', 'x', '2026-01-01')`, [ID.orgA]),
    ).rejects.toThrow(/row-level security/);
  });

  it("files follow project access", async () => {
    const rows = await as<{ name: string }>("clientA", "select name from storage.objects");
    expect(rows.map((r) => r.name)).toEqual([`${ID.projectA}/a.jpg`]);
  });
});

describe("public (anonymous) access", () => {
  it("can read the catalogue", async () => {
    expect(await as("anon", "select id from public.material")).toHaveLength(1);
  });

  it("cannot read observations, projects or profiles", async () => {
    for (const table of ["price_observation", "project", "profile", "audit_log"]) {
      await expect(as("anon", `select * from public.${table}`)).rejects.toThrow(/permission denied/);
    }
  });

  it("sees only non-stale published prices", async () => {
    await as("superuser", `insert into public.price_published
      (material_spec_id, city, delivery_basis, window_start, window_end, median, p25, p75,
       source_count, newest_observed_on, confidence, is_stale, method_version)
      values ($1, 'Lagos', 'ex_yard', '2026-11-01', '2026-11-14', 100, 90, 110, 3, '2026-11-14', 'high', false, '1.0.0'),
             ($1, 'Lagos', 'delivered', '2026-11-01', '2026-11-14', 120, 110, 130, 2, '2026-11-14', 'low', true, '1.0.0')`,
      [ID.specBag]);
    const rows = await as<{ is_stale: boolean }>("anon", "select is_stale from public.price_published");
    expect(rows).toEqual([{ is_stale: false }]);
    expect(await as("admin", "select id from public.price_published")).toHaveLength(2);
  });

  it("no logged-in user can write published prices directly", async () => {
    await expect(
      as("admin", "update public.price_published set median = 1"),
    ).rejects.toThrow(/permission denied/);
  });
});

describe("price observations (F1.3)", () => {
  it("a collector records an observation; it always starts pending", async () => {
    const row = await insertObservation("collector");
    expect(row.status).toBe("pending");
  });

  it("the normalised price is computed by the database from the spec", async () => {
    const rows = await as<{ normalised_price: string }>(
      "collector",
      `insert into public.price_observation
         (material_spec_id, raw_price, raw_unit, normalised_price, state, city,
          delivery_basis, source_type, source_name, observed_on)
       values ($1, 210000, 'trip', 999, 'Lagos', 'Lagos', 'delivered', 'market_check', 'TEST Supplier', current_date)
       returning normalised_price`,
      [ID.specTrip],
    );
    expect(rows[0].normalised_price).toBe("10500.00");
  });

  it("clients cannot record observations", async () => {
    await expect(insertObservation("clientA")).rejects.toThrow(/row-level security/);
  });

  it("a collector cannot accept; an admin can", async () => {
    const { id } = await insertObservation("collector");
    const byCollector = await as("collector",
      "update public.price_observation set status = 'accepted' where id = $1 returning id", [id]);
    expect(byCollector).toEqual([]);
    const byAdmin = await as<{ status: string; reviewed_by: string }>("admin",
      "update public.price_observation set status = 'accepted' where id = $1 returning status, reviewed_by", [id]);
    expect(byAdmin).toEqual([{ status: "accepted", reviewed_by: ID.admin }]);
  });

  it("an accepted observation cannot be edited or deleted, only superseded", async () => {
    const { id } = await insertObservation("collector");
    await as("admin", "update public.price_observation set status = 'accepted' where id = $1", [id]);
    await expect(
      as("admin", "update public.price_observation set raw_price = 1 where id = $1", [id]),
    ).rejects.toThrow(/append-only/);
    await expect(
      as("superuser", "delete from public.price_observation where id = $1", [id]),
    ).rejects.toThrow(/cannot be deleted/);

    const [fix] = await as<{ id: string }>("collector",
      `insert into public.price_observation
         (material_spec_id, raw_price, raw_unit, normalised_price, state, city,
          delivery_basis, source_type, source_name, observed_on, supersedes_id)
       values ($1, 11000, 'bag', 1, 'Lagos', 'Lagos', 'ex_yard', 'market_check', 'TEST Supplier', current_date, $2)
       returning id`, [ID.specBag, id]);
    const old = await as("admin", "select id from public.price_observation where id = $1", [id]);
    expect(old).toHaveLength(1);
    expect(fix.id).not.toBe(id);
  });

  it("an accepted observation cannot go back to pending", async () => {
    const { id } = await insertObservation("collector");
    await as("admin", "update public.price_observation set status = 'accepted' where id = $1", [id]);
    await expect(
      as("admin", "update public.price_observation set status = 'pending' where id = $1", [id]),
    ).rejects.toThrow(/cannot change from accepted to pending/);
  });

  it("future dates are refused", async () => {
    await expect(as("collector", `insert into public.price_observation
         (material_spec_id, raw_price, raw_unit, normalised_price, state, city,
          delivery_basis, source_type, source_name, observed_on)
       values ($1, 1, 'bag', 1, 'Lagos', 'Lagos', 'ex_yard', 'market_check', 'TEST', current_date + 1)`,
      [ID.specBag])).rejects.toThrow(/future/);
  });
});

describe("profiles and roles (F10)", () => {
  it("a user cannot raise their own role", async () => {
    const rows = await as("clientA",
      "update public.profile set role = 'admin' where user_id = $1 returning id", [ID.clientA]);
    expect(rows).toEqual([]);
    const [me] = await as<{ role: string }>("superuser",
      "select role from public.profile where user_id = $1", [ID.clientA]);
    expect(me.role).toBe("client_user");
  });
});

describe("contract basis (F2.2)", () => {
  it("a threshold provision needs a threshold percentage and mode", async () => {
    await expect(as("admin",
      `insert into public.contract_basis (project_id, fluctuation_provision) values ($1, 'threshold')`,
      [ID.projectA])).rejects.toThrow(/check constraint/);
  });
});

describe("evidence ledger (F6)", () => {
  it("consent defaults to false, and documents are append-only", async () => {
    const [doc] = await as<{ id: string; share_anonymised_price: boolean }>("collector",
      `insert into public.ledger_document (project_id, doc_type, amount, storage_path, sha256)
       values ($1, 'invoice', 50000, $2, $3) returning id, share_anonymised_price`,
      [ID.projectA, `${ID.projectA}/inv.pdf`, SHA]);
    expect(doc.share_anonymised_price).toBe(false);
    await expect(as("admin",
      "update public.ledger_document set amount = 1 where id = $1", [doc.id])).rejects.toThrow(/append-only/);
    const consent = await as("admin",
      "update public.ledger_document set share_anonymised_price = true where id = $1 returning id", [doc.id]);
    expect(consent).toHaveLength(1);
  });
});

describe("reports (F5)", () => {
  async function reportInReview(version: number) {
    const [r] = await as<{ id: string }>("admin",
      `insert into public.report (project_id, version, method_version, pdf_path, pdf_sha256)
       values ($1, $2, '1.0.0', 'x.pdf', $3) returning id`, [ID.projectA, version, SHA]);
    await as("admin", "update public.report set status = 'in_review' where id = $1", [r.id]);
    return r.id;
  }

  it("signing needs a QSRBN number on the reviewer's profile", async () => {
    const id = await reportInReview(1);
    await expect(as("reviewer",
      "update public.report set status = 'signed' where id = $1", [id])).rejects.toThrow(/QSRBN/);
  });

  it("only a reviewer signs, and a signed report is locked for everyone", async () => {
    await as("superuser", "update public.profile set qsrbn_number = 'TEST-0001' where user_id = $1", [ID.reviewer]);
    const id = await reportInReview(2);
    await expect(as("admin",
      "update public.report set status = 'signed' where id = $1", [id])).rejects.toThrow(/cannot change/);

    const [signed] = await as<{ signer_qsrbn: string; signed_by: string }>("reviewer",
      "update public.report set status = 'signed' where id = $1 returning signer_qsrbn, signed_by", [id]);
    expect(signed).toEqual({ signer_qsrbn: "TEST-0001", signed_by: ID.reviewer });

    await expect(as("admin",
      "update public.report set totals = '{\"x\":1}' where id = $1", [id])).rejects.toThrow(/signed and locked/);
    await expect(as("superuser",
      "update public.report set totals = '{\"x\":1}' where id = $1", [id])).rejects.toThrow(/signed and locked/);
    await expect(as("superuser",
      "delete from public.report where id = $1", [id])).rejects.toThrow(/cannot be deleted/);
  });

  it("other organisations cannot see the report", async () => {
    expect(await as("clientB", "select id from public.report")).toEqual([]);
    expect((await as("clientA", "select id from public.report")).length).toBeGreaterThan(0);
  });
});

describe("audit log", () => {
  it("records changes, is admin-only, and cannot be edited", async () => {
    const { id } = await insertObservation("collector");
    const rows = await as<{ actor: string; action: string }>("admin",
      "select actor, action from public.audit_log where row_id = $1", [id]);
    expect(rows).toEqual([{ actor: ID.collector, action: "insert" }]);
    expect(await as("collector", "select id from public.audit_log")).toEqual([]);
    await expect(as("superuser", "update public.audit_log set action = 'x'")).rejects.toThrow(/cannot be changed/);
  });
});
