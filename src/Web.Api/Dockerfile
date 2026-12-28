# syntax=docker/dockerfile:1
# Build context: repository root. Targets:
#   final    -> API image       (default)
#   migrator -> EF Core migration bundle; runs once, before the API starts

# ---------- Build ----------
FROM mcr.microsoft.com/dotnet/sdk:11.0 AS build
WORKDIR /src

# Restore first so the layer is cached until project files change
COPY dotnet-tools.json ./
COPY src/Web.Api/Web.Api.csproj src/Web.Api/
RUN dotnet restore src/Web.Api/Web.Api.csproj && dotnet tool restore

COPY src/Web.Api/ src/Web.Api/
RUN dotnet publish src/Web.Api/Web.Api.csproj -c Release -o /app/publish --no-restore /p:UseAppHost=false

# ---------- Migration bundle ----------
FROM build AS migrator-build
RUN dotnet ef migrations bundle \
      --project src/Web.Api/Web.Api.csproj \
      --configuration Release \
      --output /app/efbundle \
      --force

# ---------- Shared runtime base ----------
FROM mcr.microsoft.com/dotnet/aspnet:10.0 AS runtime-base
ARG APP_VERSION=dev
ARG GIT_COMMIT=unknown
LABEL org.opencontainers.image.source="https://github.com/shitalsalve1/my-first-web" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.revision="${GIT_COMMIT}"
ENV App__Version=${APP_VERSION} \
    App__Commit=${GIT_COMMIT}
WORKDIR /app

# ---------- Migrator ----------
# Reads ConnectionStrings__Database from the environment, applies pending
# migrations and exits 0 on success (non-zero on failure).
FROM runtime-base AS migrator
COPY --from=migrator-build /app/efbundle ./efbundle
COPY --from=build /app/publish/appsettings.json ./
USER $APP_UID
ENTRYPOINT ["./efbundle"]

# ---------- API ----------
FROM runtime-base AS final
# curl is used only by the container healthcheck
RUN apt-get update \
 && apt-get install -y --no-install-recommends curl \
 && rm -rf /var/lib/apt/lists/*
COPY --from=build /app/publish .
ENV ASPNETCORE_HTTP_PORTS=8080
EXPOSE 8080
USER $APP_UID
HEALTHCHECK --interval=10s --timeout=5s --start-period=15s --retries=6 \
  CMD curl --fail --silent http://localhost:8080/api/health/live || exit 1
ENTRYPOINT ["dotnet", "Web.Api.dll"]
