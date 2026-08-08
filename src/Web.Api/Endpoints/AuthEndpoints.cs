using Daymark.Api.Data;
using Daymark.Api.Models;
using Microsoft.EntityFrameworkCore;

namespace Daymark.Api.Endpoints;

public static class AuthEndpoints
{
    public static void MapAuthEndpoints(this IEndpointRouteBuilder app)
    {
        var group = app.MapGroup("/api/auth");

        // 1. Registration Endpoint
        group.MapPost("/register", async (RegisterRequest request, AppDbContext db) =>
        {
            // Check if user already exists
            if (await db.Users.AnyAsync(u => u.Email == request.Email))
            {
                return Results.BadRequest(new { message = "Email is already in use." });
            }

            // Create the User (Note: In production, hash this password using BCrypt or ASP.NET Identity!)
            var user = new User
            {
                Id = Guid.NewGuid(),
                Email = request.Email,
                FullName = request.FullName,
                PasswordHash = request.Password // TODO: Hash password
            };

            // Create their initial Workspace
            var workspace = new Workspace
            {
                Id = Guid.NewGuid(),
                Name = request.WorkspaceName,
                OwnerId = user.Id
            };

            db.Users.Add(user);
            db.Workspaces.Add(workspace);
            await db.SaveChangesAsync();

            // Return a mock token for now (You will plug in real JWT generation here later)
            return Results.Ok(new
            {
                Token = "mock-jwt-token-replace-me",
                WorkspaceId = workspace.Id,
                Message = "Registration successful."
            });
        });

        // 2. Login Endpoint
        group.MapPost("/login", async (LoginRequest request, AppDbContext db) =>
        {
            var user = await db.Users
                .Include(u => u.Workspaces)
                .FirstOrDefaultAsync(u => u.Email == request.Email && u.PasswordHash == request.Password);

            if (user == null)
            {
                return Results.Unauthorized();
            }

            return Results.Ok(new
            {
                Token = "mock-jwt-token-replace-me",
                WorkspaceId = user.Workspaces.FirstOrDefault()?.Id,
                Message = "Login successful."
            });
        });
    }
}

// DTOs for the incoming JSON requests
public record RegisterRequest(string Email, string Password, string FullName, string WorkspaceName);
public record LoginRequest(string Email, string Password);
