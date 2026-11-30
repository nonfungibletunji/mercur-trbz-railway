// Small database checks for railway-entrypoint.sh. Lives in /app so `pg` (a Medusa
// dependency) resolves.
//   node railway-db.js wait      wait up to 3 min for Postgres; exit 2 at once on a bad
//                                password or a missing database
//   node railway-db.js migrated  exit 0 once the server's migrations have created Mercur's tables
//   node railway-db.js seeded    exit 0 if the store has a region (seeded, or set up by hand)
const { Client } = require("pg")

const mode = process.argv[2]
const ssl = process.env.DATABASE_SSL === "true" ? { rejectUnauthorized: false } : false

async function query(sql) {
  const c = new Client({ connectionString: process.env.DATABASE_URL, ssl, connectionTimeoutMillis: 5000 })
  try {
    await c.connect()
    return (await c.query(sql)).rows
  } finally {
    await c.end().catch(() => {})
  }
}

async function main() {
  if (mode === "wait") {
    const deadline = Date.now() + 180_000
    let last = ""
    while (Date.now() < deadline) {
      try {
        await query("select 1")
        return 0
      } catch (e) {
        last = e instanceof Error ? e.message : String(e)
        if (/password authentication|does not exist|no pg_hba/i.test(last)) {
          console.error(last)
          return 2
        }
        await new Promise((r) => setTimeout(r, 3000))
      }
    }
    console.error(last || "timed out")
    return 1
  }
  if (mode === "migrated") {
    const r = await query("select to_regclass('public.seller') as s, to_regclass('public.api_key') as k")
    return r[0].s && r[0].k ? 0 : 1
  }
  if (mode === "seeded") {
    // Migrations already create a default publishable key, so the marker is a region: the
    // seed creates one, and a store set up by hand has one too.
    const r = await query("select count(*)::int as n from region where deleted_at is null")
    return r[0].n > 0 ? 0 : 1
  }
  console.error("usage: node railway-db.js wait|migrated|seeded")
  return 64
}

main().then(
  (code) => process.exit(code),
  (e) => {
    console.error(e instanceof Error ? e.message : String(e))
    process.exit(1)
  }
)
