# syntax=docker/dockerfile:1
#
# The Macro web app as static files, served under /app/ (upstream's vite `base`).
# Built by the `web-build` job with VITE_LOCAL_BACKEND_ORIGIN=same-origin: the
# bundle calls /auth, /dss, /email, ... on the origin it is served from, so one
# image works on any hostname. The reverse proxy in front routes those paths to
# the services.
FROM nginxinc/nginx-unprivileged:1.29-alpine@sha256:0c79d56aee561a1d81c63f00eee5fb5fe29279560cdc55e91425133104c7fbe6

ARG MACRO_VERSION
ARG MACRO_REVISION
LABEL org.opencontainers.image.title="Macro web (unofficial)" \
      org.opencontainers.image.description="Macro web app bundle, built from macro-inc/macro ${MACRO_VERSION}" \
      org.opencontainers.image.source="https://github.com/riventic/macro-images" \
      org.opencontainers.image.url="https://github.com/macro-inc/macro/tree/${MACRO_REVISION}" \
      org.opencontainers.image.version="${MACRO_VERSION}" \
      org.opencontainers.image.revision="${MACRO_REVISION}" \
      org.opencontainers.image.licenses="AGPL-3.0-only"

# The 2026-12 Alpine security fixes and nginx >= 1.31.11, which no base image ships yet
# (Docker Hub has 1.31.7): nginx from nginx.org's signed mainline repo, whose key the base
# image already trusts. Remove once the base image carries both.
USER root
RUN apk upgrade --no-cache && \
    v=$(cut -d. -f1,2 /etc/alpine-release) && \
    apk add --no-cache --upgrade -X "https://nginx.org/packages/mainline/alpine/v$v/main" "nginx>=1.31.11" $(apk info | grep ^nginx-module-) && \
    apk version -t "$(apk list --installed libssl3 | sed -E 's/^libssl3-([^ ]+) .*/\1/')" 3.5.10-r0 | grep -qx '[=>]'
USER 101

COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY dist/ /usr/share/nginx/html/app/

EXPOSE 8080
