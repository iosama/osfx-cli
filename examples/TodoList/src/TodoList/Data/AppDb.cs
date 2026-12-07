using Microsoft.EntityFrameworkCore;
using TodoList.Domain;

namespace TodoList.Data;

/// <summary>Identity's users and roles live next to the app's own tables.</summary>
public sealed class AppDb(DbContextOptions<AppDb> options) : OsfxIdentityDbContext<AppUser>(options)
{
    public DbSet<Todo> Todos => Set<Todo>();

    protected override void ConfigureConventions(ModelConfigurationBuilder builder) => builder.UseUtcDateTimes().UseGuidKeys();

    protected override void OnModelCreating(ModelBuilder model)
    {
        base.OnModelCreating(model);
        model.Entity<Todo>(todo =>
        {
            todo.Property(t => t.Title).HasMaxLength(200);
            todo.HasIndex(t => t.OwnerId);
        });
    }
}

/// <summary>Add your own user fields here. Never return it from an endpoint (OSFX004).</summary>
public sealed class AppUser : OsfxUser;
