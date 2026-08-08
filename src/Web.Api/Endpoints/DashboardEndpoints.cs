using Microsoft.EntityFrameworkCore;
using Daymark.Api.Data; // Assuming your DbContext is here

namespace Daymark.Api.Endpoints;
public static class DashboardEndpoints
{
    public static void MapDashboardEndpoints(this IEndpointRouteBuilder app)
    {
        var group = app.MapGroup("/api/dashboard").RequireAuthorization();

        // 1. Get Dashboard Metrics (The top cards)
        group.MapGet("/{workspaceId:guid}/metrics", async (Guid workspaceId, AppDbContext db) =>
        {
            var totalTasks = await db.Tasks.CountAsync(t => t.WorkspaceId == workspaceId);
            var completedTasks = await db.Tasks.CountAsync(t => t.WorkspaceId == workspaceId && t.IsCompleted);
            
            // "Still in motion" is just total - completed
            var openTasks = totalTasks - completedTasks;

            return Results.Ok(new 
            {
                TotalTasks = totalTasks,
                OpenTasks = openTasks,
                CompletedTasks = completedTasks
            });
        });

        // 2. Get Tasks with Filters (The main list)
        group.MapGet("/{workspaceId:guid}/tasks", async (
            Guid workspaceId, 
            string? filter, // e.g., "all", "open", "completed"
            AppDbContext db) =>
        {
            var query = db.Tasks.Where(t => t.WorkspaceId == workspaceId).AsQueryable();

            // Apply the filter from the UI toggle (All | Open | Completed)
            if (filter?.ToLower() == "open")
            {
                query = query.Where(t => !t.IsCompleted);
            }
            else if (filter?.ToLower() == "completed")
            {
                query = query.Where(t => t.IsCompleted);
            }

            // Order by Newest first as requested by the UI dropdown
            var tasks = await query
                .OrderByDescending(t => t.CreatedAt)
                .Select(t => new 
                {
                    t.Id,
                    t.Title,
                    t.IsCompleted,
                    t.Priority,
                    t.DueDate,
                    t.Tags // This will naturally serialize to a JSON array for React!
                })
                .ToListAsync();

            return Results.Ok(tasks);
        });
    }
}