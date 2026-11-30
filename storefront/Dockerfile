# Mercur's B2C storefront (apps/storefront at the same release as the backend), the Next.js
# shop that `bun create mercur-app` adds by default. Built once with placeholder values that
# railway-entrypoint.sh replaces with this deploy's at boot.
FROM node:22-bookworm-slim AS build
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl \
 && rm -rf /var/lib/apt/lists/* \
 && npm install -g bun@1.3.11
WORKDIR /src
# upgrade: github mercurjs/mercur
ARG MERCUR_VERSION=2.4.1
RUN curl -fsSL --retry 20 --retry-delay 15 --retry-all-errors \
      "https://codeload.github.com/mercurjs/mercur/tar.gz/refs/tags/v${MERCUR_VERSION}" \
    | tar xz --strip-components=3 "mercur-${MERCUR_VERSION}/apps/storefront" \
 && grep -q "\"@mercurjs/client\": \"${MERCUR_VERSION}\"" package.json
# Upstream installs with bun; npm refuses @medusajs/medusa's optional React 18 peer.
RUN bun install
ENV NODE_ENV=production NEXT_TELEMETRY_DISABLED=1 \
    MEDUSA_BACKEND_URL=https://mercur-backend-url.invalid \
    NEXT_PUBLIC_MEDUSA_PUBLISHABLE_KEY=pk_mercur_publishable_key_placeholder \
    NEXT_PUBLIC_BASE_URL=https://mercur-storefront-url.invalid \
    NEXT_PUBLIC_VENDOR_URL=https://mercur-vendor-url.invalid \
    NEXT_PUBLIC_STRIPE_KEY=pk_mercur_stripe_key_placeholder \
    NEXT_PUBLIC_TALKJS_APP_ID=mercur_talkjs_placeholder \
    NEXT_PUBLIC_SITE_NAME=MercurSiteNamePlaceholder \
    NEXT_PUBLIC_SITE_DESCRIPTION=MercurSiteDescriptionPlaceholder \
    NEXT_PUBLIC_DEFAULT_REGION=de
RUN bun run build \
 && cp -r public .next/standalone/ && cp -r .next/static .next/standalone/.next/ \
 && mkdir /pg && cd /pg && npm init -y >/dev/null && npm install --no-audit --no-fund pg@8

FROM node:22-bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends tini ca-certificates \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /app
ENV NODE_ENV=production NEXT_TELEMETRY_DISABLED=1 PORT=8000 HOSTNAME=::
COPY --from=build /src/.next/standalone /app.dist
COPY --from=build /pg/node_modules /pg/node_modules
COPY railway-entrypoint.sh railway-key.js /
RUN chmod +x /railway-entrypoint.sh
EXPOSE 8000
ENTRYPOINT ["tini", "--", "/railway-entrypoint.sh"]
