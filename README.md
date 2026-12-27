# DaymarkMonorepo

A minimal full-stack sample monorepo with a .NET 10 backend API, a React + Vite frontend, PostgreSQL, and integration tests.

## Project structure

- `src/Web.Api/` - ASP.NET Core minimal API project using .NET 10, Entity Framework Core, PostgreSQL, Swagger, and CORS.
- `src/Web.App/` - React + TypeScript frontend built with Vite and served with Nginx in Docker.
- `tests/Web.Api.IntegrationTests/` - xUnit integration tests for the API using `Microsoft.AspNetCore.Mvc.Testing`, `Testcontainers.PostgreSql`, and `FluentAssertions`.
- `docker-compose.yml` - Local development compose file for `web-ui`, `web-api`, and `postgres`.
- `docker-compose.dokploy.yml` - Deployment compose template for Dokploy/Hostinger (one project per environment). Runs prebuilt images by digest: Nginx UI, .NET API, migrator and PostgreSQL, behind Traefik.
- `doc/Deployment.md` - Images, start order, migrations, health checks, configuration, release pipeline, approvals and rollback.
- `deploy/setup-environments.sh` - Creates and checks the protected GitHub Environments, their variables and secrets (see `doc/Deployment.md`, section 9).
- `.github/workflows/` - `pr-validation.yml` (PR checks), `release.yml` (build once and promote dev → qa → uat → demo → prod with manual approvals), `promote-rollback.yml` (manual promotion or rollback).
- `VerticalSlice.slnx` - solution file containing the API and integration test projects.

## Deployment architecture

This project includes both a local Docker Compose setup for development and a Dokploy-ready deployment that uses Traefik as the edge router on the VPS.

### Dokploy deployment flow

Traefik runs as the ingress controller on the VPS and routes HTTPS traffic to the dockerized frontend and backend services.

```mermaid
graph LR
    User([🌐 User]) -->|HTTPS daymark.yourdomain.cloud| Traefik
    
    subgraph VPS["Hostinger VPS (Ubuntu 24.04)"]
        Traefik["🔄 Traefik<br/>Edge Router"]
        
        subgraph Docker["Docker Network: daymark"]
            Nginx["📦 Nginx<br/>Static Files + Proxy"]
            React["⚛️ React Build<br/>(.html, .js, .css)"]
            API["🔧 .NET API<br/>Port 8080"]
            DB["🐘 PostgreSQL"]
            
            Nginx --> React
            Nginx -->|/api/*| API
            API --> DB
        end
        
        Traefik -->|Host header| Nginx
    end
```

### Traefik request routing diagram

```mermaid
graph TD
    %% Define Nodes and Groups
    subgraph Internet["Internet / Users"]
        User1["User requesting:<br><b>app1.example.com</b>"]
        User2["User requesting:<br><b>api.domain.net/v1</b>"]
    end

    subgraph VPS_Server["<b>Virtual Private Server (VPS)</b><br>Public IP: 1.2.3.4"]
        
        subgraph Ports_Entry["Public Entry Points"]
            Port80["Port 80 (HTTP)"]
            Port443["Port 443 (HTTPS)"]
        end

        subgraph Traefik_Container["<b>Traefik (Container)</b><br>Cloud-Native Edge Router"]
            EntryPoints[EntryPoints]
            AutoTLS["Automatic Let's Encrypt<br>SSL/TLS Management"]
            Routers["<b>Routers</b><br>Determines rules:<br>Host, Path, etc."]
            Middlewares["<b>Middlewares</b><br>Optional: Auth, Rate Limit,<br>Redirect, etc."]
            Services["<b>Services</b><br>Load Balances to<br>Backend Containers"]
        end

        subgraph Docker_Network["<b>Docker Internal Bridge Network</b><br>(Private Network)"]
            
            subgraph App1_Service["<b>App 1 Stack</b><br>(labels: Host=`app1...`)"]
                App1_Cont1[Container 1]
                App1_Cont2[Container 2]
            end

            subgraph App2_Service["<b>App 2 Stack</b><br>(labels: PathPrefix=`/api/v1`)"]
                App2_Cont1[API Container]
            end
        end
        
        Docker_Socket["/var/run/docker.sock"]:::socket
    end

    %% Define Connections and Flow
    User1 ==>|Requests app1...| Port443
    User2 ==>|Requests api.../v1| Port443
    Port80 -.->|Redirect to 443| Port443
    
    Port443 ==> EntryPoints
    EntryPoints --> Routers
    
    Docker_Socket -.->|Traefik listens for<br>Container Events & Labels| Routers
    
    Routers -->|<b>Matched Rule 1:</b><br>Host app1.example.com| Middlewares
    Routers -->|<b>Matched Rule 2:</b><br>Path /api/v1| Services

    Middlewares -->|Processes| Services
    
    Services ==>|Forward to<br>App 1| App1_Cont1
    Services -.->|Load Balance| App1_Cont2
    Services ==>|Forward to<br>App 2| App2_Cont1

    %% Styling
    classDef socket fill:#f96,stroke:#333,stroke-width:2px,stroke-dasharray:5 5;
    classDef default fill:#f9f9f9,stroke:#333,stroke-width:1px;
    classDef subgraphStyle fill:#e6f3ff,stroke:#0066cc,stroke-width:2px;
    
    class Docker_Socket socket;
    class Internet,VPS_Server,Ports_Entry,Traefik_Container,Docker_Network,App1_Service,App2_Service subgraphStyle;
```

In this deployment:

- Traefik accepts HTTPS requests and manages SSL/TLS using automatic certificates.
- Traefik listens for Docker container labels and routes requests by host and path rules.
- Requests for the frontend are routed to the Nginx container, which serves static React files.
- API requests matching `/api/*` are proxied to the .NET API container.
- The .NET API container connects to PostgreSQL for data persistence.

## Requirements

- .NET 10 SDK
- Node.js 22 LTS
- npm
- Docker and Docker Compose

## Local development using Docker Compose

From the repository root:

```bash
docker compose up --build
```

This will start, in order:

1. PostgreSQL database inside Docker
2. `migrator` - applies EF Core migrations, then exits (`Exited (0)`)
3. API: `http://localhost:5000` - starts only if the migrator succeeded
4. Frontend: `http://localhost:4173`

The API container uses the `ConnectionStrings__Database` environment variable from `docker-compose.yml`:

```text
Host=postgres;Port=5432;Database=daymark;Username=postgres;Password=localdevpassword
```

The React app calls the API through `/api`, which Nginx proxies to `http://web-api:8080` inside Docker.

## Running the backend directly

```bash
dotnet tool restore
dotnet ef database update --project src/Web.Api   # the API does not migrate on startup
cd src/Web.Api
dotnet run
```

The API exposes Swagger when running in `Development` mode at:

- `http://localhost:5000/swagger`

### Backend endpoints

- `GET /api/health/live` - liveness (process is up)
- `GET /api/health/ready` - readiness (database reachable)
- `GET /api/version` - version and commit of the running build
- `GET /health` - same as liveness, kept for existing callers
- `POST /api/auth/register` - register a new user and workspace
- `POST /api/auth/login` - login with email and password
- `GET /api/dashboard/{workspaceId}/metrics` - dashboard metrics endpoint
- `GET /api/dashboard/{workspaceId}/tasks?filter=all|open|completed` - task list endpoint

> Note: authentication is scaffolded in the API, but token generation and full JWT validation are currently placeholder/mock behavior.

## Running the frontend directly

```bash
cd src/Web.App
npm install
npm run dev
```

Then open the app at `http://localhost:4173`.

## Building the frontend

```bash
cd src/Web.App
npm install
npm run build
```

The production build output is written to `src/Web.App/dist`.

## Running tests

From the repository root:

```bash
dotnet test tests/Web.Api.IntegrationTests/Web.Api.IntegrationTests.csproj
```

## Notes

- EF Core migrations are applied by the `migrator` container (an EF Core migration bundle) before the API starts; the API itself does not migrate. See `doc/Deployment.md`.
- All containers run as non-root users; the UI listens on port 8080 inside the container.
- The frontend Docker image uses Nginx and a runtime template (`nginx.conf.template`) to proxy API requests.
- The repository includes a lightweight developer guide in `doc/DeveloperGuid.md`.

## Useful commands

```bash
# Start development environment
docker compose up --build

# Stop and remove containers
docker compose down

# Run API locally
cd src/Web.Api
dotnet run

# Run frontend locally
cd src/Web.App
npm install
npm run dev

# Run tests
dotnet test tests/Web.Api.IntegrationTests/Web.Api.IntegrationTests.csproj
```
