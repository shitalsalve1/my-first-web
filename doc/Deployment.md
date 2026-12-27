# Deployment Guide

This guide describes how Daymark is packaged, started, verified and rolled back.
It is updated with each stage of the release pipeline work.

| Stage | Scope | Status |
|---|---|---|
| 1 | Docker images, Compose, migrations, health checks | Implemented |
| 2 | Release workflow: build once, publish to GHCR, promote by digest, verify, roll back | Implemented |
| 3 | GitHub Environments (dev, qa, uat, demo, prod), approvals, secrets | Implemented |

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
postgres (healthy) ──► db-backup (exit 0) ──► migrator (exit 0) ──► web-api (healthy) ──► web-ui
```

`db-backup` exists only in `docker-compose.dokploy.yml`; local development skips it.

- `migrator` has `restart: "no"` and exits when finished.
- `web-api` depends on `migrator` with `condition: service_completed_successfully`.
  If migrations fail, the API and UI are **not started** and `docker compose up`
  exits non-zero, so the deployment fails visibly instead of serving an
  inconsistent schema.
- Running the migrator when the schema is current is a no-op.
- `db-backup` writes a `pg_dump` (custom format) to the `postgres-backups`
  volume before every deployment, including rollbacks, and keeps the newest
  `BACKUP_KEEP` (default 10). Migrations do not run unless the backup succeeds.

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

Every credential is stored as a **GitHub Environment secret**. Each
environment (`dev`, `qa`, `uat`, `demo`, `prod`) has its own values, and a
job only receives them once that environment's approval has been granted.
Dokploy receives the values at deploy time; GitHub remains the source of truth.

| Name | Type (per GitHub Environment) | Used for |
|---|---|---|
| `DOKPLOY_API_KEY` | **secret** | Dokploy API authentication |
| `POSTGRES_PASSWORD` | **secret** | Database password |
| `JWT_SECRET` | **secret** | JWT signing key |
| `DOKPLOY_URL` | variable | Dokploy base URL, e.g. `https://dokploy.example.com` |
| `DOKPLOY_COMPOSE_ID` | variable | Dokploy compose service for this environment |
| `APP_DOMAIN` | variable | Public host name, e.g. `qa.daymark.example` |
| `ASPNETCORE_ENVIRONMENT` | variable | Optional, default `Production` |
| `POSTGRES_DB`, `POSTGRES_USER` | variable | Database name and user |
| `JWT_ISSUER`, `JWT_AUDIENCE`, `JWT_EXPIRATION_MINUTES` | variable | JWT settings |
| `BACKUP_KEEP` | variable | Optional, pre-deploy backups kept (default 10) |
| `VERIFY_TIMEOUT_SECONDS` | variable | Optional, verification timeout (default 600) |

Set by the workflow for each deployment, not configured: `DEPLOY_ENV`,
`RELEASE_VERSION`, `API_IMAGE`, `UI_IMAGE`, `MIGRATOR_IMAGE`.

Secret values may not contain newlines or single quotes.


## 5. Release pipeline

### Workflows

| Workflow | Trigger | Purpose |
|---|---|---|
| `pr-validation.yml` | PR to `develop` or `main` | CI and Docker build checks. No secrets, nothing pushed or deployed. Required check: **PR Validation** |
| `_ci.yml` | Called by the two above/below | Frontend lint/build; backend build, migration check, tests |
| `release.yml` | Push to `main` (merged PR), or manual run on `main` | Build once, scan, sign, publish release, promote dev → prod |
| `_deploy.yml` | Called by `release.yml` and `promote-rollback.yml` | The only code path that deploys (guard, deploy, verify, roll back, record) |
| `promote-rollback.yml` | Manual (`Actions` → *Promote or roll back*) | Deploy an existing release to one environment |

All actions are pinned to full commit SHAs; Dependabot (`.github/dependabot.yml`)
proposes updates as PRs to `develop`.

### Flow

```
merge to main
  └─ release.yml
       CI ─► Version (v<MAJOR.MINOR>.<run>) ─► Build api | migrator | ui (once each)
          ─► push to GHCR ─► Trivy scan (CRITICAL fails) ─► sign provenance
          ─► GitHub Release vX.Y.Z  (release-manifest.json + docker-compose.yml)
          ─► DEV ─► ⏸ QA ─► ⏸ UAT ─► ⏸ DEMO ─► ⏸ PROD        ⏸ = manual approval
```

- **Version:** `MAJOR.MINOR` comes from the `VERSION` file; the patch number is
  the workflow run number (`v1.0.42`). Change `VERSION` in a PR to bump.
- **Build once:** each image is built a single time per release. The release's
  `release-manifest.json` pins all three by digest, and every environment
  deploys exactly those digests together with the release's own
  `docker-compose.yml`. Nothing is rebuilt during promotion or rollback.
- **Supply chain:** images get an SBOM and BuildKit provenance; a Trivy scan
  fails the release on fixable CRITICAL vulnerabilities; images that pass are
  signed with GitHub artifact attestations. A deployment refuses any image
  without a valid attestation from `release.yml` in this repository.

### Each deployment (`_deploy.yml`)

1. **Guard** (no access to secrets). Fails closed unless:
   - the GitHub Environment exists (it is never auto-created unprotected);
   - qa, uat, demo and prod have at least one **required reviewer** and do
     **not** allow administrators to bypass approval;
   - the release was successfully deployed to the previous environment
     (dev → qa → uat → demo → prod); no environment can be skipped;
   - all three image digests have valid provenance.

   It also finds the **last good release** in the target environment.
2. **Approval.** The job uses the GitHub Environment, so qa/uat/demo/prod wait
   for a reviewer in the GitHub UI. Environment secrets are only released to
   the job after approval. **PROD is never deployed automatically.**
3. **Deploy.** Sends the release's compose file and configuration to Dokploy
   (`compose.update`, `sourceType: raw`) and triggers `compose.deploy`.
   Secrets are passed only to this step, never printed, never placed on a
   command line, and Dokploy responses are not logged.
4. **Verify** through the public URL, independently of Dokploy:
   `/api/version` must report the release's commit, `/api/health/ready` must
   pass three times in a row, and the UI must respond.
5. **Automatic rollback** if deploy or verification fails: the last good
   release is redeployed and verified. The job still fails, so the chain stops.
6. **Record.** On success, `promotion-<env>.json` is attached to the release.
   The next environment's guard requires it; rollback uses the newest one.

Only one deployment per environment runs at a time; a running deployment is
never cancelled. A pending approval expires after 30 days; continue with
`promote-rollback.yml`. To stop an unwanted release, **reject** its pending
approval.

### Availability during deployments

Each environment is a single Docker Compose project, so deployments are not
zero-downtime:

- Compose stops `web-api` and `web-ui` before it runs `db-backup` and
  `migrator`, so a normal deployment has a short outage (tens of seconds).
- If a migration fails, the API stays down until the automatic rollback
  completes, which takes up to `VERIFY_TIMEOUT_SECONDS` plus one deployment.
  Lower `VERIFY_TIMEOUT_SECONDS` to shorten this.

## 6. Rollback

### Automatic

Built into every deployment (see above). If there is no earlier release in
that environment (first deployment), there is nothing to roll back to and the
job fails without changes.

### Manual

`Actions` → **Promote or roll back** → *Run workflow* on `main`:

| Input | Value |
|---|---|
| environment | e.g. `prod` |
| version | an earlier release, e.g. `v1.0.41` |
| reason | recorded in the run name |

The same guard, approval, verification and automatic rollback apply. The
version must have been promoted to the previous environment at some point,
which is true for any release that has run in this environment before.

Rollback is safe for the application because migrations are expand/contract
(see section 2): the older API works with the current schema, and the older
migrator finds nothing to apply.

## 7. Database backup and restore

Schema changes are forward-only; never revert a migration on a live database.
If a migration damaged data, restore the backup taken just before that
deployment, then deploy the matching release.

On the server. Dokploy may name the containers and volumes after its own
project name, so look them up first:

```bash
docker ps -a --format '{{.Names}}' | grep -E 'postgres|web-api|web-ui'
docker volume ls | grep postgres-backups

# List backups (newest first)
docker run --rm -v <backups-volume>:/b postgres:17-alpine ls -1t /b

# Stop the app, restore, then redeploy the release that matches the backup
docker stop <web-ui-container> <web-api-container>
docker run --rm -v <backups-volume>:/b --network container:<postgres-container> \
  -e PGPASSWORD postgres:17-alpine \
  pg_restore --clean --if-exists -h localhost -U <user> -d <db> /b/<file>.dump
```

Backups stay on the server's Docker volume. Copy them off the server (for
example a nightly job to object storage) for disaster recovery.

## 8. Dokploy setup (once per environment)

1. Create a **Compose** service of type **Raw** in its own project
   (`daymark-dev`, `daymark-qa`, …). Leave the compose file empty; the
   pipeline supplies it.
2. Copy its compose ID into the GitHub Environment variable `DOKPLOY_COMPOSE_ID`.
3. Create an API key (Settings → Profile → API keys) and store it as the
   environment secret `DOKPLOY_API_KEY`.
4. The server must be able to pull from GHCR: make the `daymark-*` packages
   public (the source repository is public), or configure GHCR credentials
   in Dokploy.

The Dokploy API documentation does not specify response formats or deployment
status values, so the pipeline deliberately judges success only by its own
checks against the public URL.

## 9. GitHub Environments setup

`deploy/setup-environments.sh` configures the five environments. It is
idempotent and needs `gh` logged in as a repository admin.

### Protection rules (`protect`)

| Environment | Manual approval | Admin bypass | Deploys allowed from |
|---|---|---|---|
| `dev` | no (deploys automatically) | — | `main` only |
| `qa` | **required** (reviewers) | **disabled** | `main` only |
| `uat` | **required** | **disabled** | `main` only |
| `demo` | **required** | **disabled** | `main` only |
| `prod` | **required** (optional wait timer) | **disabled** | `main` only |

- Reviewers default to the logged-in user; set `REVIEWERS="alice bob"` to
  use others. Self-review is allowed so a single maintainer can approve;
  enable *Prevent self-review* in the environment settings once a second
  reviewer exists.
- `PROD_WAIT_MINUTES=10` adds a delay between approval and the prod deploy.
- The deploy guard re-checks these rules on every deployment and refuses to
  deploy to qa/uat/demo/prod if approval is not required or can be bypassed.

```bash
deploy/setup-environments.sh protect
```

### Variables (`vars`)

Non-secret values live in a local file per environment that is **never
committed** (`deploy/env/*.vars` is git-ignored):

```bash
cp deploy/env/example.vars deploy/env/qa.vars    # edit the values
deploy/setup-environments.sh vars qa deploy/env/qa.vars
```

The command rejects unknown names, empty or `TODO` values, and secret names.

### Secrets

Secrets are set directly in GitHub and are never written to a file, a
command line or a log:

```bash
# Database password and JWT signing key: random 256-bit values, never displayed.
# Existing secrets are never overwritten.
deploy/setup-environments.sh generate-secrets qa

# Dokploy API key: run in your own terminal; gh prompts without echoing.
gh secret set DOKPLOY_API_KEY --env qa
```

> **Existing databases:** PostgreSQL sets its password only when its data
> volume is first created. If an environment already has a database, set
> `POSTGRES_PASSWORD` to its current password with `gh secret set` instead of
> generating a new one.

### Check

```bash
deploy/setup-environments.sh check        # all environments
deploy/setup-environments.sh check prod
```

Reports allowed branches, reviewers, admin bypass, and the **names** of
missing variables and secrets. Exits non-zero if anything is incomplete.

## 10. First release checklist

1. For each environment: Dokploy Raw compose service (section 8), then
   `vars`, `generate-secrets`, `gh secret set DOKPLOY_API_KEY`, then `check`
   passes.
2. Point each `APP_DOMAIN` at the server (DNS) so Traefik can issue a
   certificate.
3. Open a PR from `develop` to `main` and merge it after PR Validation passes.
   `release.yml` starts automatically.
4. The first build creates the `daymark-api`, `daymark-migrator` and
   `daymark-ui` packages in GHCR as **private**. If the DEV deploy fails to
   pull them, make the packages public (package settings → *Change
   visibility*), or configure GHCR credentials in Dokploy, then
   **Re-run failed jobs** on the release run.
5. Approve QA, UAT, DEMO and PROD in the run's *Review deployments* dialog as
   each environment is verified.

## 11. Local verification

```bash
docker compose up --build --wait
docker compose ps -a          # migrator: Exited (0); others: healthy
curl http://localhost:5000/api/health/ready
curl http://localhost:4173/api/version
```
