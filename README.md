# DaymarkMonorepo

A minimal full-stack sample monorepo with a .NET 10 backend API, a React + Vite frontend, PostgreSQL, and integration tests.

## Project structure

- `src/Web.Api/` - ASP.NET Core minimal API project using .NET 10, Entity Framework Core, PostgreSQL, Swagger, and CORS.
- `src/Web.App/` - React + TypeScript frontend built with Vite and served with Nginx in Docker.
- `tests/Web.Api.IntegrationTests/` - xUnit integration tests for the API using `Microsoft.AspNetCore.Mvc.Testing`, `Testcontainers.PostgreSql`, and `FluentAssertions`.
- `docker-compose.yml` - Local development compose file for `web-ui`, `web-api`, and `postgres`.
- `VerticalSlice.slnx` - solution file containing the API and integration test projects.

## Requirements

- .NET 10 SDK
- Node.js (recommended Node 20+)
- npm
- Docker and Docker Compose

## Local development using Docker Compose

From the repository root:

```bash
docker compose up --build
```

This will start:

- Frontend: `http://localhost:4173`
- API: `http://localhost:5000`
- PostgreSQL database inside Docker

The API container uses the `ConnectionStrings__Database` environment variable from `docker-compose.yml`:

```text
Host=postgres;Port=5432;Database=daymark;Username=postgres;Password=localdevpassword
```

The React app is configured to call the API at `http://web-api:8080` from inside Docker.

## Running the backend directly

```bash
cd src/Web.Api
dotnet restore
dotnet run
```

The API exposes Swagger when running in `Development` mode at:

- `http://localhost:5000/swagger`

### Backend endpoints

- `GET /health` - basic health check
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

- The backend automatically applies EF Core migrations on startup via `dbContext.Database.Migrate()`.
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
