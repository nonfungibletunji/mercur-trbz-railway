#!/bin/sh
# Boots Mercur on Railway. The same image runs the server (MEDUSA_WORKER_MODE=server: API,
# admin panel at /dashboard, vendor panel at /seller) and the worker (=worker).
set -e
cd /app

log() { echo "== $*"; }

# The backend's public origin. The template sets it to https://${{RAILWAY_PUBLIC_DOMAIN}};
# change it when you add a custom domain.
BACKEND_URL="${MERCUR_BACKEND_URL:-http://localhost:${PORT:-9000}}"
BACKEND_URL="${BACKEND_URL%/}"
export MERCUR_VENDOR_URL="${MERCUR_VENDOR_URL:-$BACKEND_URL/seller}"
export FILE_BACKEND_URL="${FILE_BACKEND_URL:-$BACKEND_URL/static}"
# The panels are served by the backend itself, so the backend origin is always allowed.
export ADMIN_CORS="${ADMIN_CORS:-$BACKEND_URL}"
export VENDOR_CORS="${VENDOR_CORS:-$BACKEND_URL}"
export AUTH_CORS="${AUTH_CORS:-$BACKEND_URL${STORE_CORS:+,$STORE_CORS}}"
export STORE_CORS="${STORE_CORS:-$BACKEND_URL}"

# The panels were built against a placeholder origin; write this deploy's into a fresh copy
# on every boot, so a changed domain takes effect on the next restart.
rm -rf dashboards && cp -r dashboards.dist dashboards
grep -rlF "https://mercur-backend-url.invalid" dashboards | while read -r f; do
  sed -i "s#https://mercur-backend-url.invalid#$BACKEND_URL#g" "$f"
done

if [ -z "$DATABASE_URL" ] || [ -z "$REDIS_URL" ]; then
  echo "DATABASE_URL and REDIS_URL must be set (the template wires them to its Postgres and Redis)." >&2
  exit 1
fi

set +e
node railway-db.js wait
rc=$?
set -e
if [ "$rc" -ne 0 ]; then
  echo "Postgres is not reachable with DATABASE_URL (see above)." >&2
  exit 1
fi

if [ "${MEDUSA_WORKER_MODE:-shared}" = "worker" ]; then
  # The worker's modules query tables that only exist after the server's migrations.
  until node railway-db.js migrated; do log "waiting for the server to run migrations..."; sleep 5; done
  log "starting the worker"
  exec npx medusa start
fi

log "running migrations"
npx medusa db:migrate

if [ "${MERCUR_SEED_DEMO:-true}" = "true" ] && ! node railway-db.js seeded; then
  if [ -z "$MERCUR_SEED_SELLER_PASSWORD" ]; then
    log "not seeding demo data: MERCUR_SEED_SELLER_PASSWORD is empty"
  else
    log "seeding the demo marketplace (regions, a sales channel, sellers, products)"
    npx medusa exec ./src/scripts/seed.js || log "seeding failed (see above); the marketplace starts empty"
  fi
fi

if [ -n "$MEDUSA_ADMIN_EMAIL" ] && [ -n "$MEDUSA_ADMIN_PASSWORD" ]; then
  # `medusa user` fails when the email already exists, which is fine on later boots.
  npx medusa user -e "$MEDUSA_ADMIN_EMAIL" -p "$MEDUSA_ADMIN_PASSWORD" >/tmp/admin-user.log 2>&1 \
    && log "admin $MEDUSA_ADMIN_EMAIL created" \
    || log "admin $MEDUSA_ADMIN_EMAIL already exists"
fi

log "admin panel: $BACKEND_URL/dashboard   vendor panel: $BACKEND_URL/seller"
exec npx medusa start
