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

// 5. A simple health check endpoint for Docker/Dokploy
app.MapGet("/health", () => Results.Ok("healthy"));

// 6. Map the Dashboard endpoints we created earlier
DashboardEndpoints.MapDashboardEndpoints(app);
AuthEndpoints.MapAuthEndpoints(app);

// 7. Apply Database Migrations Automatically on Startup (Great for Dokploy deployments)
using (var scope = app.Services.CreateScope())
{
    var dbContext = scope.ServiceProvider.GetRequiredService<AppDbContext>();
    // This ensures the database is created and up to date when the container starts
    dbContext.Database.Migrate();
}

app.Run();

// Add this so the Integration Test project can access the WebApplication
public partial class Program { }