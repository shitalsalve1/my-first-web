using Microsoft.AspNetCore.Diagnostics.HealthChecks;
using Microsoft.Extensions.Diagnostics.HealthChecks;

namespace Daymark.Api.Endpoints;

public static class HealthEndpoints
{
    public const string ReadyTag = "ready";

    public static void MapHealthEndpoints(this IEndpointRouteBuilder app)
    {
        // Liveness: the process is up and serving HTTP. Runs no dependency checks,
        // so a database outage does not cause the container to be restarted.
        var live = new HealthCheckOptions { Predicate = _ => false };
        app.MapHealthChecks("/api/health/live", live);
        app.MapHealthChecks("/health", live); // kept for existing callers

        // Readiness: the API can serve traffic (database reachable).
        // Used by deployment verification.
        app.MapHealthChecks("/api/health/ready", new HealthCheckOptions
        {
            Predicate = check => check.Tags.Contains(ReadyTag)
        });

        // Build identity, so a deployment can confirm the exact image that is running.
        // App__Version and App__Commit are baked into the image at build time.
        app.MapGet("/api/version", (IConfiguration config) => Results.Ok(new
        {
            Version = config["App:Version"] ?? "dev",
            Commit = config["App:Commit"] ?? "unknown"
        }));
    }
}
