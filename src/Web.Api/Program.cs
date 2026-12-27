using Daymark.Api.Data;
using Daymark.Api.Endpoints;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);
// Add Swagger generation services
builder.Services.AddEndpointsApiExplorer();
// Add Swagger generation services
builder.Services.AddSwaggerGen();

// 1. Configure PostgreSQL Entity Framework Core
// This reads "ConnectionStrings:Database" from appsettings.json OR Environment Variables
var connectionString = builder.Configuration.GetConnectionString("Database");
builder.Services.AddDbContext<AppDbContext>(options =>
    options.UseNpgsql(connectionString));

// 2. Configure CORS (Allow React Frontend to communicate)
builder.Services.AddCors(options =>
{
    options.AddPolicy("AllowFrontend", policy =>
    {
        policy.WithOrigins("http://localhost:4173") // Local Vite port
              .AllowAnyMethod()
              .AllowAnyHeader()
              .AllowCredentials();
    });
});

// Add Authorization/Authentication services here later
builder.Services.AddAuthorization();

// Health checks: readiness verifies the database connection
builder.Services.AddHealthChecks()
    .AddDbContextCheck<AppDbContext>(tags: [HealthEndpoints.ReadyTag]);

var app = builder.Build();
// Enable Swagger UI in development
if (app.Environment.IsDevelopment())
{
    app.UseSwagger();
    app.UseSwaggerUI();
}
// 3. Use CORS
app.UseCors("AllowFrontend");

// 4. Use Authentication and Authorization Middleware (for future JWT implementation)
// Authentication will be configured when JWT is implemented.
// Do not enable authentication middleware yet.

// 5. Health and version endpoints for Docker healthchecks and deployment verification
app.MapHealthEndpoints();

// 6. Map the Dashboard endpoints we created earlier
DashboardEndpoints.MapDashboardEndpoints(app);
AuthEndpoints.MapAuthEndpoints(app);

// 7. Database migrations are NOT applied here. They run in the separate
// "migrator" container (EF Core migration bundle) before the API starts.
// See doc/Deployment.md. For `dotnet run`, apply them with: dotnet ef database update

app.Run();

// Add this so the Integration Test project can access the WebApplication
public partial class Program { }