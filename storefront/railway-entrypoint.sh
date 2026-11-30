#!/bin/sh
# Boots Mercur's storefront on Railway. Next.js bakes NEXT_PUBLIC_* values in at build time,
# so the image was built with placeholders; this writes the deploy's values into a fresh
# copy of the build on every boot, then starts the standalone server.
set -e

die() { echo "$*" >&2; exit 1; }

BACKEND_URL="${MEDUSA_BACKEND_URL%/}"
[ -n "$BACKEND_URL" ] || die "MEDUSA_BACKEND_URL must be the backend's public address (the template sets it)."
STORE_URL="${NEXT_PUBLIC_BASE_URL:-https://${RAILWAY_PUBLIC_DOMAIN:-localhost:$PORT}}"
STORE_URL="${STORE_URL%/}"
VENDOR_URL="${NEXT_PUBLIC_VENDOR_URL:-$BACKEND_URL/seller}"

KEY="$NEXT_PUBLIC_MEDUSA_PUBLISHABLE_KEY"
if [ -z "$KEY" ]; then
  [ -n "$DATABASE_URL" ] || die "Set NEXT_PUBLIC_MEDUSA_PUBLISHABLE_KEY, or DATABASE_URL so it can be read from the marketplace's database."
  KEY="$(node /railway-key.js)" || exit 1
fi

# Escape a value for the replacement side of sed s### .
esc() { printf '%s' "$1" | sed -e 's/[\\#&]/\\&/g'; }

rm -rf /app && cp -r /app.dist /app
cd /app
set -- \
  "https://mercur-backend-url.invalid" "$BACKEND_URL" \
  "pk_mercur_publishable_key_placeholder" "$KEY" \
  "https://mercur-storefront-url.invalid" "$STORE_URL" \
  "https://mercur-vendor-url.invalid" "$VENDOR_URL" \
  "pk_mercur_stripe_key_placeholder" "${NEXT_PUBLIC_STRIPE_KEY:-}" \
  "mercur_talkjs_placeholder" "${NEXT_PUBLIC_TALKJS_APP_ID:-}" \
  "MercurSiteNamePlaceholder" "${NEXT_PUBLIC_SITE_NAME:-Mercur Marketplace}" \
  "MercurSiteDescriptionPlaceholder" "${NEXT_PUBLIC_SITE_DESCRIPTION:-A multi-vendor marketplace}"
script=""
while [ $# -gt 0 ]; do
  script="${script}s#$1#$(esc "$2")#g;"
  shift 2
done
grep -rlE "mercur-[a-z]+-url\.invalid|pk_mercur_|mercur_talkjs_placeholder|MercurSite[A-Za-z]+Placeholder" . \
  | while read -r f; do sed -i "$script" "$f"; done

echo "== storefront: $STORE_URL   backend: $BACKEND_URL"
exec node server.js
