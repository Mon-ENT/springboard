# +========================+
# |   BUILD STAGE (PNPM)   |
# +========================+
FROM ghcr.io/pnpm/pnpm:11.7.0 AS assets-builder
WORKDIR /app

RUN apt-get update && apt-get install -y --no-install-recommends git \
    && rm -rf /var/lib/apt/lists/*

COPY assets/js/package*.json assets/js/
COPY assets/themes/package*.json assets/themes/
COPY nginx/scripts/clean_assets.sh /usr/local/bin/unpack_assets.sh

RUN chmod +x /usr/local/bin/clean_assets.sh && \
    cd /app/assets/js && pnpm install --prod --frozen-lockfile && \
    cd /app/assets/themes && pnpm install --prod --frozen-lockfile && \
    /usr/local/bin/unpack_assets.sh && \
    cd /app/assets/js && rm -rf node_modules && rm -f package*.json pnpm-lock.yaml && \
    cd /app/assets/themes && rm -rf node_modules && rm -f package*.json pnpm-lock.yaml

# +========================+
# |  BUILD STAGE (STATIC)  |
# +========================+
FROM alpine:3.24.1 AS static-builder
WORKDIR /app

COPY conf/modules.yml .
COPY nginx/scripts/pull_module_assets.sh /usr/local/bin/pull_module_assets.sh

RUN apk add --no-cache crane curl yq && \
    chmod +x /usr/local/bin/pull_module_assets.sh && \
    /usr/local/bin/pull_module_assets.sh

# +========================+
# |      LAUNCH STAGE      |
# +========================+
FROM nginx:1.30.0-alpine

LABEL org.opencontainers.image.source=https://github.com/Mon-ENT/springboard
LABEL org.opencontainers.image.licenses=GPL-3.0-or-later
LABEL maintainer="Micorksen <hello@micorksen.eu>"

LABEL traefik.enable=true
LABEL traefik.http.routers.entcore-nginx.rule="PathPrefix(`/assets/`) || PathPrefix(`/public/`) || PathPrefix(`/.+/public/`)"
LABEL traefik.http.services.entcore-nginx.loadbalancer.server.port=80

COPY --from=assets-builder /app/assets /usr/share/nginx/html/assets
COPY --from=static-builder /app/static /usr/share/nginx/html/static
COPY nginx/errors /usr/share/nginx/html/errors
COPY nginx/default.conf /etc/nginx/conf.d/default.conf