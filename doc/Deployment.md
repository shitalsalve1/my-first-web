# Deployment Guide

This guide describes how Daymark is packaged, started, verified and rolled back.
It is updated with each stage of the release pipeline work.

| Stage | Scope | Status |
|---|---|---|
| 1 | Docker images, Compose, migrations, health checks | Implemented |
| 2 | Release workflow: build once, publish to GHCR, promote by digest | Planned |
| 3 | GitHub Environments (dev, qa, uat, demo, prod), approvals, secrets | Planned |

## 1. Images

Three images are built from one commit. A release builds them **once** and every
environment runs the same images, referenced by immutable digest
(`image@sha256:...`), never by a mutable tag such as `latest`.

| Image | Dockerfile / target | Runs as | Purpose |
|---|---|---|---|
| `daymark-api` | `src/Web.Api/Dockerfile`, target `final` | uid 1654 (`app`) | .NET 10 API on port 8080 |
| `daymark-migrator` | `src/Web.Api/Dockerfile`, target `migrator` | uid 1654 (`app`) | EF Core migration bundle; runs once per deployment |
| `daymark-ui` | `src/Web.App/Dockerfile` | uid 101 (`nginx`) | React build served by unprivileged Nginx on port 8080 |

Images contain no environment-specific values or secrets:

- The UI calls the API through the relative path `/api`; Nginx proxies it to
  `API_UPSTREAM`, which is applied at container start.
- The API reads its connection string and JWT settings from environment variables.
- `.dockerignore` files keep `.env` files, `.git`, build output and
  `node_modules` out of every build context.

Build arguments `APP_VERSION` and `GIT_COMMIT` are recorded as OCI labels and
exposed by the API at `/api/version`.

```bash
# Build locally (context: repository root for API and migrator)
docker build -f src/Web.Api/Dockerfile --target final    --build-arg APP_VERSION=1.0.0 --build-arg GIT_COMMIT=$(git rev-parse HEAD) -t daymark-api .
docker build -f src/Web.Api/Dockerfile --target migrator --build-arg APP_VERSION=1.0.0 --build-arg GIT_COMMIT=$(git rev-parse HEAD) -t daymark-migrator .
docker build -f src/Web.App/Dockerfile                   --build-arg APP_VERSION=1.0.0 --build-arg GIT_COMMIT=$(git rev-parse HEAD) -t daymark-ui src/Web.App
```

## 2. Start order and database migrations

The API **does not** apply migrations on startup. Migrations run in a separate
container, and the API only starts after they succeed:

```
postgres (healthy) ──► migrator (exit 0) ──► web-api (healthy) ──► web-ui
```

- `migrator` has `restart: "no"` and exits when finished.
- `web-api` depends on `migrator` with `condition: service_completed_successfully`.
  If migrations fail, the API and UI are **not started** and `docker compose up`
  exits non-zero, so the deployment fails visibly instead of serving an
  inconsistent schema.
- Running the migrator when the schema is current is a no-op.

### Writing migrations (expand/contract)

Application rollback redeploys the previous image while the database stays at
the newer schema, so every migration must remain compatible with the previous
release:

1. **Expand:** add new tables or nullable columns; deploy code that writes both
   old and new shapes.
2. **Contract:** remove old columns or tables only in a later release, once no
   deployed version uses them.

Never rename or drop a column that the currently deployed version still reads.

Add a migration with:

```bash
dotnet tool restore
dotnet ef migrations add <Name> --project src/Web.Api
```

PR validation fails if the model changes without a migration.

## 3. Health checks

| Endpoint | Checks | Used by |
|---|---|---|
| `GET /api/health/live` | Process is serving HTTP (no dependencies) | API container `HEALTHCHECK` |
| `GET /api/health/ready` | Database is reachable | Deployment verification |
| `GET /api/version` | Returns `{ "version", "commit" }` of the running image | Deployment verification |
| `GET /health` (API) | Same as `/api/health/live`; kept for existing callers | — |
| `GET /health` (UI, Nginx) | Nginx is serving | UI container `HEALTHCHECK` |

All `/api/*` endpoints are also reachable through the public domain via Nginx,
for example `https://<APP_DOMAIN>/api/health/ready`.

Liveness has no dependency checks on purpose: a database outage should mark the
API not ready, not restart it in a loop.

## 4. Configuration per environment

`docker-compose.dokploy.yml` is a single template used for every environment;
each environment is its own Dokploy compose project. All values are supplied as
environment variables (see `.env.example`). Required values use `${VAR:?}`, so a
deployment with a missing value fails before any container starts.

| Variable | Kind | Example |
|---|---|---|
| `DEPLOY_ENV` | GitHub Environment variable | `qa` |
| `APP_DOMAIN` | GitHub Environment variable | `qa.daymark.example` |
| `API_IMAGE`, `UI_IMAGE`, `MIGRATOR_IMAGE` | Set per release by the workflow | `ghcr.io/…/daymark-api@sha256:…` |
| `POSTGRES_DB`, `POSTGRES_USER`, `JWT_ISSUER`, `JWT_AUDIENCE`, `JWT_EXPIRATION_MINUTES` | GitHub Environment variables | |
| `POSTGRES_PASSWORD`, `JWT_SECRET` | GitHub Environment **secrets** | |

How the workflow supplies these values is described in stages 2 and 3.

## 5. Rollback

### Application

Redeploy the environment with the **previous release's image digests**
(`API_IMAGE`, `UI_IMAGE`, `MIGRATOR_IMAGE`). The migrator of the older release
finds no pending migrations and exits 0; the expand/contract rule guarantees
the older API works with the current schema. Stage 2 automates this.

Manual procedure on the server, until stage 2 is in place:

```bash
export API_IMAGE=ghcr.io/…/daymark-api@sha256:<previous>
export UI_IMAGE=ghcr.io/…/daymark-ui@sha256:<previous>
export MIGRATOR_IMAGE=ghcr.io/…/daymark-migrator@sha256:<previous>
docker compose -f docker-compose.dokploy.yml up -d --wait
curl -fsS https://<APP_DOMAIN>/api/health/ready
curl -fsS https://<APP_DOMAIN>/api/version   # must show the previous commit
```

### Database

Schema changes are forward-only; do not revert a migration on a live database.
If a migration damaged data, restore the backup taken before the deployment
(automated for PROD in stage 2), then redeploy the matching release.

## 6. Local verification

```bash
docker compose up --build --wait
docker compose ps -a          # migrator: Exited (0); others: healthy
curl http://localhost:5000/api/health/ready
curl http://localhost:4173/api/version
```
