# syntax=docker/dockerfile:1
#
# Macro's AI editing worker: document body read/write with a revision, comment marks,
# canvas, spreadsheet and AI edits. Upstream's docker/ai-editing-worker.Dockerfile is a
# dev image: it expects the repository mounted at /app and bundles at start. Here the
# worker is bundled at build time and `wrangler dev` serves that bundle.
#
# Contexts: the upstream checkout (default) and this directory (`self`).
FROM oven/bun:1.3.5-slim@sha256:6111acec4c5a703f2069d6e681967c047920ff2883e7e5a5e64f4ac95ddeb27f AS bun

FROM node:22-bookworm-slim@sha256:c88745c2d38bc82ba20d2bdfdb18423b1d2b8968dbcfc6dbae140044ed14b31e AS build
COPY --from=bun /usr/local/bin/bun /usr/local/bin/bun
WORKDIR /app
COPY . .
RUN bun install --frozen-lockfile --filter ai-editing-worker
WORKDIR /app/services/ai_editing_service
RUN bun run prebuild \
    && node /app/node_modules/wrangler/bin/wrangler.js deploy --env local --dry-run --outdir /out/dist \
    && test -f /out/dist/index.js \
    && cp -r migrations /out/migrations

FROM node:22-bookworm-slim@sha256:c88745c2d38bc82ba20d2bdfdb18423b1d2b8968dbcfc6dbae140044ed14b31e
# workerd reads the system CA store for its calls to the model providers.
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates \
    && rm -rf /var/lib/apt/lists/*
ENV NODE_ENV=production \
    SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt \
    WRANGLER_SEND_METRICS=false
WORKDIR /app
# wrangler at the version upstream's bun.lock holds.
COPY --from=self package.json package-lock.json ./
RUN npm ci --omit=dev && npm cache clean --force
COPY --from=self wrangler.toml start.sh ./
COPY --from=build /out/ ./
EXPOSE 8933
CMD ["sh", "/app/start.sh"]
