# 02 · Configuration & Secrets

No secret ever lives in source control or in `appsettings.json`. Every setting is typed and validated at startup.

## Checklist

- [ ] **Must**: Settings bound with the Options pattern + `ValidateDataAnnotations()` + `ValidateOnStart()`
- [ ] **Must**: Per-environment files; environment set by `ASPNETCORE_ENVIRONMENT`
- [ ] **Must**: Local secrets in User Secrets; production secrets in environment variables or a vault
- [ ] **Must**: Connection strings, cookie keys and API keys can be rotated without a code change
- [ ] **Should**: Data Protection keys persisted to shared storage
- [ ] **Later**: Feature flags (`Microsoft.FeatureManagement`)

---

## How configuration is layered

ASP.NET Core reads these sources in order. **Later sources override earlier ones.**

| Order | Source | Use it for |
|---|---|---|
| 1 | `appsettings.json` | Defaults that are safe to commit (log levels, page sizes) |
| 2 | `appsettings.{Environment}.json` | Non-secret per-environment values (staging URLs) |
| 3 | User Secrets (Development only) | Your local passwords and keys |
| 4 | Environment variables | Production secrets, container settings |
| 5 | Command-line arguments | One-off overrides |
| (+) | Azure Key Vault / other vault, if added | Production secrets with rotation and audit |

Nested keys use `:` in JSON paths and `__` (double underscore) in environment variables: `ConnectionStrings:Default` ⇔ `ConnectionStrings__Default`.

---

## 1. Options pattern with startup validation (Must)

**Why:** `config["Smtp:Port"]` returns a string or `null`. A typo in a key name shows up only when the first email fails, maybe days after deployment. Typed, validated options fail at boot instead.

**Steps**

1. Create a class per settings section, with validation attributes:

   ```csharp
   // MyApp.Api/Options/FrontendOptions.cs
   using System.ComponentModel.DataAnnotations;

   public sealed class FrontendOptions
   {
       public const string Section = "Frontend";

       [Required, MinLength(1)]
       public string[] AllowedOrigins { get; init; } = [];
   }
   ```

   ```csharp
   // MyApp.Infrastructure/Email/SmtpOptions.cs
   using System.ComponentModel.DataAnnotations;

   public sealed class SmtpOptions
   {
       public const string Section = "Smtp";

       [Required] public string Host { get; init; } = default!;
       [Range(1, 65535)] public int Port { get; init; } = 587;
       [Required, EmailAddress] public string From { get; init; } = default!;
       public string? Username { get; init; }
       public string? Password { get; init; }   // secret: never in appsettings.json
   }
   ```

2. Register and validate them in one place:

   ```csharp
   // MyApp.Api/Extensions/OptionsExtensions.cs
   public static class OptionsExtensions
   {
       public static IServiceCollection AddAppOptions(this IServiceCollection services)
       {
           services.AddOptions<FrontendOptions>()
               .BindConfiguration(FrontendOptions.Section)
               .ValidateDataAnnotations()
               .ValidateOnStart();

           services.AddOptions<SmtpOptions>()
               .BindConfiguration(SmtpOptions.Section)
               .ValidateDataAnnotations()
               .Validate(o => o.Username is null || o.Password is not null,
                         "Smtp:Password is required when Smtp:Username is set.")
               .ValidateOnStart();

           return services;
       }
   }
   ```

3. Inject `IOptions<T>` (read once) or `IOptionsMonitor<T>` (sees reloads):

   ```csharp
   public sealed class SmtpEmailSender(IOptions<SmtpOptions> options) : IEmailSender
   {
       private readonly SmtpOptions _smtp = options.Value;
       // ...
   }
   ```

**Verify:** Delete `Smtp:Host` from your settings and run the app. It must stop at startup with an `OptionsValidationException` naming `Host`.

---

## 2. Per-environment files (Must)

**Why:** Dev, staging and production need different URLs, log levels and features. Copying the whole file per environment leads to drift.

**Steps**

1. Keep shared defaults in `appsettings.json`:

   ```json
   {
     "Serilog": { "MinimumLevel": { "Default": "Information" } },
     "Frontend": { "AllowedOrigins": [] },
     "Smtp": { "Port": 587, "From": "noreply@myapp.example" },
     "AllowedHosts": "*"
   }
   ```

2. Override only what differs:

   ```json
   // appsettings.Development.json
   {
     "Serilog": { "MinimumLevel": { "Default": "Debug" } },
     "Frontend": { "AllowedOrigins": [ "http://localhost:5173" ] },
     "Smtp": { "Host": "localhost", "Port": 1025 }
   }
   ```

   ```json
   // appsettings.Production.json
   {
     "Frontend": { "AllowedOrigins": [ "https://app.myapp.example" ] },
     "AllowedHosts": "api.myapp.example"
   }
   ```

3. Set the environment on each server or container:

   ```bash
   ASPNETCORE_ENVIRONMENT=Production   # also: Staging, Development
   ```

   If the variable is missing, ASP.NET Core assumes **Production**, which is the safe default.

4. Branch on environment only for infrastructure concerns (OpenAPI UI, HSTS, detailed errors), never for business rules.

**Verify:** Add `app.Logger.LogInformation("Environment: {Env}", app.Environment.EnvironmentName);` after `Build()` and check it on each server.

---

## 3. Secrets: User Secrets locally, environment variables or vault in production (Must)

**Why:** Anything committed to Git stays in its history forever, even after you delete it. A leaked production connection string is a data breach.

**Steps: local development**

1. Initialise User Secrets for the API project:

   ```bash
   cd src/MyApp.Api
   dotnet user-secrets init
   dotnet user-secrets set "ConnectionStrings:Default" "Server=localhost;Database=MyApp;User Id=sa;Password=Local_Dev_123;TrustServerCertificate=True"
   dotnet user-secrets set "Smtp:Password" "dev-only-password"
   dotnet user-secrets list
   ```

   Secrets are stored in your user profile, outside the repository. They load only when the environment is `Development`.

2. Add a `.gitignore` guard anyway: `appsettings.*.local.json`, `*.pfx`, `.env`.

**Steps: production (choose one)**

- **Environment variables** (simplest; fine for one server or containers):

  ```bash
  ConnectionStrings__Default="Server=db01;Database=MyApp;User Id=myapp_app;Password=..."
  Smtp__Password="..."
  ```

  Set them in the service definition (systemd unit, IIS application pool, Docker/Kubernetes secret), never in a script committed to Git.

- **A vault** (recommended once there are several apps or a security team): Azure Key Vault example.

  ```bash
  dotnet add src/MyApp.Api package Azure.Extensions.AspNetCore.Configuration.Secrets
  dotnet add src/MyApp.Api package Azure.Identity
  ```

  ```csharp
  if (builder.Environment.IsProduction())
  {
      var vaultUri = new Uri(builder.Configuration["KeyVault:Uri"]!);
      builder.Configuration.AddAzureKeyVault(vaultUri, new DefaultAzureCredential());
  }
  ```

  In the vault, name secrets with `--` for nesting: `ConnectionStrings--Default`. HashiCorp Vault and AWS Secrets Manager have equivalent configuration providers.

3. Give the app's database login **only** the rights it needs: `SELECT/INSERT/UPDATE/DELETE` on its own schema. Use a separate, more powerful login for migrations ([10](10-cicd-deployment.md)).

**Verify:** Run `git log -p | grep -i "password"` on the repository. It must return nothing real. For an automated check, add a secret scanner (GitHub secret scanning or `gitleaks`) to CI.

---

## 4. Rotate secrets without a code change (Must)

**Why:** Secrets leak through laptops, chat messages and people leaving. Rotation must be a routine config change and a restart, not a release.

**Steps**

1. Read every secret from configuration (steps above). Never hard-code one, even as a "fallback".

2. Prefer credentials that don't need rotating at all:
   - SQL Server on Windows/AD: Integrated Security with a service account
   - Cloud: managed identity (`Authentication=Active Directory Default` in the SQL connection string, `DefaultAzureCredential` for other services)

3. For password-based secrets, rotate with two valid values:
   1. Create the new password/key alongside the old one (e.g. a second DB login or a second API key).
   2. Update the secret in the vault or environment variable.
   3. Restart or redeploy the app (or let the vault provider reload).
   4. Confirm logs show successful connections.
   5. Disable the old password/key.

4. Write the procedure in the runbook ([11](11-operations.md)) with the owner and rotation interval (e.g. every 90 days).

**Verify:** Rotate the database password on staging, following the runbook, without touching the code.

---

## 5. Persist Data Protection keys (Should)

**Why:** ASP.NET Core encrypts auth cookies and antiforgery tokens with Data Protection keys. By default the keys live in the local profile or in memory (inside containers). After a restart or on a second instance, every user is logged out and gets antiforgery errors.

**Steps**

1. Add the EF Core key store package to Infrastructure:

   ```bash
   dotnet add src/MyApp.Infrastructure package Microsoft.AspNetCore.DataProtection.EntityFrameworkCore
   ```

2. Let the DbContext store keys:

   ```csharp
   public sealed class AppDbContext(DbContextOptions<AppDbContext> options)
       : IdentityDbContext<AppUser, IdentityRole, string>(options), IAppDbContext, IDataProtectionKeyContext
   {
       public DbSet<DataProtectionKey> DataProtectionKeys => Set<DataProtectionKey>();
       // ...
   }
   ```

3. Configure Data Protection:

   ```csharp
   services.AddDataProtection()
       .SetApplicationName("MyApp")                 // same name on every instance
       .PersistKeysToDbContext<AppDbContext>();
   ```

4. Add a migration (`dotnet ef migrations add DataProtectionKeys`) and apply it.

5. Optional, for stricter setups: encrypt keys at rest with `.ProtectKeysWithCertificate(cert)`. Keys rotate automatically every 90 days by default.

**Verify:** Log in, restart the API, refresh the frontend. You must still be logged in.

---

## 6. Feature flags (Later)

**Why:** You can merge and deploy unfinished work switched off, enable it for staging first, and turn it off in production without a rollback.

**Steps**

1. Install the package:

   ```bash
   dotnet add src/MyApp.Api package Microsoft.FeatureManagement.AspNetCore
   ```

2. Register it and define flags in configuration:

   ```csharp
   builder.Services.AddFeatureManagement();
   ```

   ```json
   // appsettings.json
   { "FeatureManagement": { "NewApprovalFlow": false } }
   ```

   ```json
   // appsettings.Staging.json
   { "FeatureManagement": { "NewApprovalFlow": true } }
   ```

3. Check the flag where behaviour branches:

   ```csharp
   group.MapPost("/{id:guid}/approve-v2", async (
       Guid id, IFeatureManager features, ApproveOrderV2Handler handler, CancellationToken ct) =>
   {
       if (!await features.IsEnabledAsync("NewApprovalFlow"))
           return Results.NotFound();

       await handler.HandleAsync(id, ct);
       return Results.NoContent();
   });
   ```

4. Delete the flag and the old code path once the feature is fully rolled out. Old flags become technical debt.

**Verify:** The endpoint returns `404` in Production and works in Staging, with the same build.
