namespace Daymark.Api.Models;

public class TaskItem
{
    public Guid Id { get; set; }
    public string Title { get; set; } = string.Empty;
    public bool IsCompleted { get; set; }
    public PriorityLevel Priority { get; set; } = PriorityLevel.None;
    public DateTime? DueDate { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;

    // MVP Tag Implementation: Maps natively to PostgreSQL text[]
    public string[] Tags { get; set; } = Array.Empty<string>();

    // Foreign Key to Workspace
    public Guid WorkspaceId { get; set; }
    public Workspace Workspace { get; set; } = null!;

    // Optional: If tasks can be assigned to someone specific
    public Guid? AssigneeId { get; set; }
    public User? Assignee { get; set; }
}
