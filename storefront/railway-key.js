// Prints the marketplace's publishable API key, the one the backend's demo seed creates
// (the same query `bun create mercur-app` uses to fill the storefront's .env). Waits up to
// KEY_WAIT_SECONDS for the backend to migrate and seed a fresh database.
const { Client } = require("/pg/node_modules/pg")

const ssl = process.env.DATABASE_SSL === "true" ? { rejectUnauthorized: false } : false
const deadline = Date.now() + Number(process.env.KEY_WAIT_SECONDS || 600) * 1000

async function once() {
  const c = new Client({ connectionString: process.env.DATABASE_URL, ssl, connectionTimeoutMillis: 5000 })
  try {
    await c.connect()
    const r = await c.query(
      `SELECT token FROM api_key WHERE type = 'publishable' AND revoked_at IS NULL AND deleted_at IS NULL ORDER BY created_at ASC LIMIT 1`
    )
    return r.rows[0]?.token || null
  } catch (e) {
    return null
  } finally {
    await c.end().catch(() => {})
  }
}

;(async () => {
  let said = false
  while (Date.now() < deadline) {
    const token = await once()
    if (token) {
      process.stdout.write(token)
      process.exit(0)
    }
    if (!said) {
      console.error("== waiting for the backend to create the publishable API key (first boot migrates and seeds)...")
      said = true
    }
    await new Promise((r) => setTimeout(r, 5000))
  }
  console.error("no publishable API key in the database: create one in the admin panel (Settings > Publishable API Keys) and set NEXT_PUBLIC_MEDUSA_PUBLISHABLE_KEY")
  process.exit(1)
})()
