namespace Daymark.Api.Models;

public class Workspace
{
    public Guid Id { get; set; }
    public string Name { get; set; } = string.Empty;

    // Foreign Key to User
    public Guid OwnerId { get; set; }
    public User Owner { get; set; } = null!;

    // Navigation Properties
    public ICollection<TaskItem> Tasks { get; set; } = new List<TaskItem>();
}