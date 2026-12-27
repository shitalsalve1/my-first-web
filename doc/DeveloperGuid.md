# Developer Guide

This document shows the initial setup commands for the Daymark monorepo, including the backend, frontend, and integration test projects.

## 1. Create the .NET solution and backend API project

```bash
# Create the blank .NET solution
dotnet new sln -n VerticalSlice

# Create the ASP.NET Core Web API project inside src
dotnet new webapi -n Web.Api -o src/Web.Api

# Add the Web API project to the solution
dotnet sln add src/Web.Api/Web.Api.csproj
```

## 2. Create the React frontend project

```bash
# Navigate to the src directory
cd src

# Scaffold a new React + TypeScript app using Vite
npm create vite@latest Web.App -- --template react-ts

# Enter the frontend folder and install dependencies
cd Web.App
npm install
```

## 3. Initialize git and commit the initial skeleton

```bash
# Initialize a new Git repository
git init

# Stage files
git add .

# Create the initial commit
git commit -m "chore: initial monorepo setup with docker and gitignore"

# Rename the default branch to main if needed
git branch -M main
```

## 4. Add backend dependencies

```bash
cd src/Web.Api

dotnet add package Npgsql.EntityFrameworkCore.PostgreSQL
dotnet add package Microsoft.EntityFrameworkCore.Design
dotnet add package Microsoft.EntityFrameworkCore.Tools
dotnet add package Swashbuckle.AspNetCore
dotnet add package Microsoft.AspNetCore.OpenApi
```


## 5. Run the API and inspect Swagger

Start the backend and open Swagger at:

```bash
cd src/Web.Api
dotnet run
```

Then open:

```text
http://localhost:5000/swagger
```

The Swagger UI exposes the available endpoints, including `/api/auth/register`, `/api/auth/login`, and `/api/dashboard`.

## 6. Add integration tests

```bash
# Create the xUnit test project
dotnet new xunit -n Web.Api.IntegrationTests -o tests/Web.Api.IntegrationTests

# Add the test project to the solution
dotnet sln add tests/Web.Api.IntegrationTests/Web.Api.IntegrationTests.csproj

# Add a project reference to the API project
dotnet add tests/Web.Api.IntegrationTests/Web.Api.IntegrationTests.csproj reference src/Web.Api/Web.Api.csproj

# Change into the test project directory
cd tests/Web.Api.IntegrationTests

# Add testing packages
dotnet add package Microsoft.AspNetCore.Mvc.Testing
dotnet add package Testcontainers.PostgreSql
dotnet add package FluentAssertions
```

## 7. Notes

- The API uses Entity Framework Core with PostgreSQL.
- The frontend is built with Vite and React.
- Integration tests can run the API in-memory and use Docker for PostgreSQL via Testcontainers. The test factory applies migrations itself, because the API no longer migrates on startup.
- Deployment, migrations, health checks and rollback are described in `doc/Deployment.md`.
