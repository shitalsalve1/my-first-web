# syntax=docker/dockerfile:1
# Build context: src/Web.App
# The image holds no environment-specific values: API_UPSTREAM is applied
# at container start, so one image is promoted to every environment.

# ---------- Build React/Vite ----------
FROM node:22-alpine AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci
COPY . .
RUN npm run build

# ---------- Serve with unprivileged Nginx (runs as uid 101, port 8080) ----------
FROM nginxinc/nginx-unprivileged:1.31-alpine AS runtime
ARG APP_VERSION=dev
ARG GIT_COMMIT=unknown
LABEL org.opencontainers.image.source="https://github.com/shitalsalve1/my-first-web" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.revision="${GIT_COMMIT}"
ENV API_UPSTREAM=http://web-api:8080
COPY nginx.conf.template /etc/nginx/templates/default.conf.template
COPY --from=build /app/dist /usr/share/nginx/html
EXPOSE 8080
HEALTHCHECK --interval=15s --timeout=3s --start-period=5s --retries=3 \
  CMD wget -q -O /dev/null http://127.0.0.1:8080/health || exit 1
