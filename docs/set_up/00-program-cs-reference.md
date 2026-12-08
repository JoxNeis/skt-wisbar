# 00 · Program.cs Reference

This is the finished `Program.cs` you build up over guides 01–11. Each extension method lives in its own file and is explained in the guide noted beside it. Use it as a map. Build it one piece at a time, not by pasting it all on day one.

## Final `Program.cs`

```csharp
// MyApp.Api/Program.cs
using MyApp.Api.Extensions;
using MyApp.Api.Features.Auth;
using MyApp.Api.Features.Orders;
using MyApp.Application;
using Microsoft.EntityFrameworkCore;
using MyApp.Infrastructure;
using MyApp.Infrastructure.Persistence;
using Scalar.AspNetCore;
using Serilog;

// Bootstrap logger: captures errors that happen before the host is built (07)
Log.Logger = new LoggerConfiguration()
    .WriteTo.Console()
    .CreateBootstrapLogger();

try
{
    var builder = WebApplication.CreateBuilder(args);

    // Fail at startup on DI lifetime mistakes (01)
    builder.Host.UseDefaultServiceProvider(o =>
    {
        o.ValidateScopes = true;
        o.ValidateOnBuild = true;
    });

    builder.AddAppObservability();                       // 07: Serilog + OpenTelemetry

    builder.Services
        .AddAppOptions()                                 // 02: validated settings
        .AddApplication()                                // 01: use cases, validators
        .AddInfrastructure(builder.Configuration)        // 04, 06: EF Core, interceptors, HTTP clients
        .AddAppSecurity(builder.Configuration)           // 03: Identity, cookies, policies, CORS, rate limits
        .AddAppApi()                                     // 05: ProblemDetails, OpenAPI, JSON
        .AddAppHealthChecks()                            // 07: /health/live, /health/ready
        .AddAppPerformance();                            // 08: compression, caching

    var app = builder.Build();

    // One-off seeding run: `dotnet MyApp.Api.dll --seed` (04)
    if (args.Contains("--seed"))
    {
        await using var scope = app.Services.CreateAsyncScope();
        await scope.ServiceProvider.GetRequiredService<DataSeeder>().SeedAsync();
        return;
    }

    // Development only: apply migrations automatically (04)
    if (app.Environment.IsDevelopment())
    {
        await using var scope = app.Services.CreateAsyncScope();
        await scope.ServiceProvider.GetRequiredService<AppDbContext>().Database.MigrateAsync();
    }

    // ---- Middleware pipeline (order matters, see table below) ----
    app.UseForwardedHeaders();                           // 10
    app.UseExceptionHandler();                           // 05
    app.UseStatusCodePages();                            // 05
    if (!app.Environment.IsDevelopment())
        app.UseHsts();                                   // 03
    app.UseHttpsRedirection();                           // 03
    app.UseSecurityHeaders();                            // 03 (custom)
    app.UseResponseCompression();                        // 08
    app.UseAppRequestLogging();                          // 07 (Serilog request logging, configured)
    app.UseCors(CorsPolicies.Frontend);                  // 03
    app.UseAuthentication();                             // 03
    app.UseAuthorization();                              // 03
    app.UseRateLimiter();                                // 03
    app.UseAntiforgeryValidation();                      // 03 (custom: all unsafe methods)
    app.UseAntiforgery();                                // 03 (built-in: required by form/file binding)
    app.UseOutputCache();                                // 08

    // ---- Endpoints ----
    if (!app.Environment.IsProduction())
    {
        app.MapOpenApi().AllowAnonymous();               // 05
        app.MapScalarApiReference().AllowAnonymous();    // 05
    }

    app.MapAppHealthChecks();                            // 07

    var api = app.MapGroup("/api");
    api.MapAuthEndpoints();                              // 03
    api.MapOrderEndpoints();                             // 05 (example feature)

    app.Run();
}
catch (Exception ex) when (ex is not HostAbortedException)
{
    // HostAbortedException is thrown on purpose by `dotnet ef` tooling; don't log it as a crash
    Log.Fatal(ex, "Application terminated unexpectedly");
}
finally
{
    Log.CloseAndFlush();
}
```

> **Controllers instead of minimal APIs?** Replace `AddAppApi()`'s endpoint setup with `builder.Services.AddControllers()` and the `api.Map...Endpoints()` calls with `app.MapControllers()`. Everything else stays the same.

## Middleware order and why

| # | Middleware | Why it sits here |
|---|---|---|
| 1 | `UseForwardedHeaders` | Must run first so every later step sees the real client IP and `https` scheme behind a reverse proxy |
| 2 | `UseExceptionHandler` | Wraps everything after it, so any exception becomes a ProblemDetails response |
| 3 | `UseStatusCodePages` | Turns empty `404`/`405` responses into ProblemDetails bodies |
| 4 | `UseHsts` / `UseHttpsRedirection` | Transport security before any content is produced |
| 5 | `UseSecurityHeaders` | Adds headers to every response, including errors |
| 6 | `UseResponseCompression` | Must wrap the components that write response bodies |
| 7 | `UseAppRequestLogging` | Logs one line per request, including the ones rejected by CORS/auth/rate limits below |
| 8 | `UseCors` | Must answer preflight `OPTIONS` requests before authentication rejects them |
| 9 | `UseAuthentication` → `UseAuthorization` | Identify the user, then check policies |
| 10 | `UseRateLimiter` | After authentication, so limits can be partitioned per user |
| 11 | `UseAntiforgeryValidation` + `UseAntiforgery` | After authentication, because antiforgery tokens are bound to the signed-in user. The built-in one is also required by minimal API endpoints that bind forms or files |
| 12 | `UseOutputCache` | Last before endpoints, so it caches only responses that passed every check |

## Where each extension method lives

| Method | File | Guide |
|---|---|---|
| `AddApplication()` | `MyApp.Application/DependencyInjection.cs` | [01](01-architecture.md) |
| `AddInfrastructure()` | `MyApp.Infrastructure/DependencyInjection.cs` | [01](01-architecture.md), [04](04-data-persistence.md) |
| `AddAppOptions()` | `MyApp.Api/Extensions/OptionsExtensions.cs` | [02](02-configuration-secrets.md) |
| `AddAppSecurity()`, `UseSecurityHeaders()`, `UseAntiforgeryValidation()` | `MyApp.Api/Extensions/SecurityExtensions.cs` | [03](03-security.md) |
| `AddAppApi()` | `MyApp.Api/Extensions/ApiExtensions.cs` | [05](05-api-design.md) |
| `AddAppObservability()`, `UseAppRequestLogging()`, `AddAppHealthChecks()`, `MapAppHealthChecks()` | `MyApp.Api/Extensions/ObservabilityExtensions.cs` | [07](07-observability.md) |
| `AddAppPerformance()` | `MyApp.Api/Extensions/PerformanceExtensions.cs` | [08](08-performance.md) |
| `MapAuthEndpoints()` | `MyApp.Api/Features/Auth/AuthEndpoints.cs` | [03](03-security.md) |
| `MapOrderEndpoints()` | `MyApp.Api/Features/Orders/OrderEndpoints.cs` | [05](05-api-design.md) |
