# Mercur: the multi-vendor marketplace on Medusa. One image runs both the server (API, admin
# panel at /dashboard, vendor panel at /seller) and the worker (MEDUSA_WORKER_MODE=worker).
# It is Mercur's own starter (templates/basic, what `bun create mercur-app` downloads) at a
# pinned release, built once here so Railway pulls a finished image instead of building it.
FROM node:22-bookworm-slim AS build
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl \
 && rm -rf /var/lib/apt/lists/* \
 && npm install -g bun@1.3.11
WORKDIR /src
# upgrade: github mercurjs/mercur
ARG MERCUR_VERSION=2.5.0
RUN curl -fsSL --retry 20 --retry-delay 15 --retry-all-errors \
      "https://codeload.github.com/mercurjs/mercur/tar.gz/refs/tags/v${MERCUR_VERSION}" \
    | tar xz --strip-components=3 "mercur-${MERCUR_VERSION}/templates/basic" \
 && grep -q "\"@mercurjs/core\": \"${MERCUR_VERSION}\"" packages/api/package.json

# The demo seed signs every seller in with the password "supersecret". On a public deploy
# that would be a known login, so the seed reads it from MERCUR_SEED_SELLER_PASSWORD
# (generated per deploy by the template). Fail the build if upstream changes the line.
RUN sed -i 's/const SELLER_PASSWORD = "supersecret";/const SELLER_PASSWORD = process.env.MERCUR_SEED_SELLER_PASSWORD || "supersecret";/' \
      packages/api/src/scripts/seed.ts \
 && grep -q 'process.env.MERCUR_SEED_SELLER_PASSWORD' packages/api/src/scripts/seed.ts

# Our medusa-config.ts adds Redis, worker mode and plain-TCP Postgres to the starter's. If
# upstream changed its config, stop here so the upgrade merges the change in.
COPY upstream/medusa-config.ts /tmp/upstream-medusa-config.ts
RUN cmp packages/api/medusa-config.ts /tmp/upstream-medusa-config.ts \
 || { echo "upstream medusa-config.ts changed: merge it into ours and update upstream/"; exit 1; }
COPY medusa-config.ts packages/api/medusa-config.ts

# Mercur 2.5.0 (mercurjs/mercur#1879): Medusa 2.23's bundled draft-order admin widgets read
# __AUTH_TYPE__ and __JWT_TOKEN_STORAGE_KEY__, which Mercur's dashboard plugin never defines,
# so the admin panel renders blank. Define them as Medusa's own bundler does when unset (session
# auth, default key). The build step below fails if the bundle still references them.
RUN sed -i "s|^  return {$|  return {\n    define: { __AUTH_TYPE__: 'undefined', __JWT_TOKEN_STORAGE_KEY__: 'undefined' },|" \
      apps/admin/vite.config.ts \
 && grep -q "__AUTH_TYPE__: 'undefined'" apps/admin/vite.config.ts

# Hoisted, like npm: the panels import peers (i18next) that bun's isolated layout hides.
# Hoisting puts eslint's ajv 6 on top, where Medusa's migrator (via ajv-draft-04) needs ajv 8,
# so pin ajv 8 at the root; bun nests ajv 6 under the packages that want it.
RUN node -e 'const fs=require("fs");const p=require("./package.json");p.devDependencies.ajv="^8.17.1";fs.writeFileSync("package.json",JSON.stringify(p,null,2))' \
 && bun install --linker hoisted \
 && node -e 'const v=require("ajv/package.json").version;if(!v.startsWith("8."))throw new Error("hoisted ajv is "+v)'
# The panels bake their backend origin in at build time. Build them against a placeholder and
# swap in the deploy's own domain at boot (railway-entrypoint.sh), so one image serves every deploy.
ENV NODE_ENV=production MERCUR_BACKEND_URL=https://mercur-backend-url.invalid
RUN cd packages/api && bunx mercurjs codegen && cd /src && bun run build \
 && grep -rq "mercur-backend-url.invalid" packages/api/.medusa/server/dashboards/admin/dist \
 && grep -rq "mercur-backend-url.invalid" packages/api/.medusa/server/dashboards/vendor/dist \
 && ! grep -rqE "__AUTH_TYPE__|__JWT_TOKEN_STORAGE_KEY__" packages/api/.medusa/server/dashboards/admin/dist

# Install the build artifact's runtime dependencies with the starter's own version pins
# (its root package.json overrides keep every @medusajs package on one version). Dev
# dependencies go: two are the local panel workspaces, which npm would look up on the registry.
RUN cd packages/api/.medusa/server \
 && node -e 'const fs=require("fs");const root=require("/src/package.json");const p=require("./package.json");p.overrides=root.overrides;delete p.devDependencies;fs.writeFileSync("package.json",JSON.stringify(p,null,2))' \
 && npm install --omit=dev --no-audit --no-fund \
 && mv dashboards dashboards.dist

# Mercur 2.5.0 (mercurjs/mercur#1875): the repoint-inventory-item-sellers data script, which
# Medusa runs on boot, writes to "inventory_item_seller", the link's query alias. The table
# Medusa creates for that link is inventory_inventory_item_seller_seller, so the script fails
# and the server never starts. Point it at the real table; fail if the alias survives.
RUN f=packages/api/.medusa/server/node_modules/@mercurjs/core/.medusa/server/src/migration-scripts/repoint-inventory-item-sellers.js \
 && sed -i 's/"inventory_item_seller"/"inventory_inventory_item_seller_seller"/g' "$f" \
 && ! grep -q '"inventory_item_seller"' "$f"

FROM node:22-bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends tini ca-certificates \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /app
ENV NODE_ENV=production PORT=9000
COPY --from=build /src/packages/api/.medusa/server ./
COPY railway-entrypoint.sh railway-db.js /app/
RUN chmod +x /app/railway-entrypoint.sh && mkdir -p /app/static /app/dashboards
EXPOSE 9000
ENTRYPOINT ["tini", "--", "/app/railway-entrypoint.sh"]
