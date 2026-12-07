using TodoList.Data;

var builder = WebApplication.CreateBuilder(args);
builder.AddServiceDefaults(); // telemetry, health checks, service discovery, resilience
builder.AddOsfx();            // auth, validation, errors, CORS, rate limits, OpenAPI
builder.AddAppDb();
builder.AddOsfxIdentity<AppUser, AppDb>(identity => identity.PasswordReset = false); // no mail yet: osfx add mail, then remove this option

var app = builder.Build();
app.MapDefaultEndpoints();    // /health and /alive (Development)
app.UseOsfx();
app.MapOsfxIdentity<AppUser>(); // /auth/register, login, logout, me, change and reset password
app.MapFeatures();            // generated from every [Endpoint] class
app.EnsureLocalDatabase();    // SQLite only; under Aspire, the AppHost applies EF migrations

app.Run();

public partial class Program;
