# 03 · Security

Every endpoint is denied by default and opened deliberately. The setup here is for a web frontend on the same site as the API (e.g. `app.myapp.example` + `api.myapp.example`), using **cookie** authentication.

## Checklist

**Authentication & sessions**

- [ ] **Must**: Cookie auth via ASP.NET Core Identity; cookie `HttpOnly`, `Secure`, `SameSite=Lax` or `Strict`
- [ ] **Must**: API returns `401`/`403` instead of redirecting to a login page
- [ ] **Must**: Account lockout after repeated failed logins; strong password policy
- [ ] **Must**: Security stamp revalidation (1–5 min), so logout, password change and role change take effect quickly
- [ ] **Should**: Two-factor authentication for admin accounts
- [ ] **Later**: SSO (OpenID Connect with Entra ID or Keycloak) if the company already has an identity provider

**Authorization**

- [ ] **Must**: Fallback policy requiring an authenticated user
- [ ] **Must**: Named policies instead of role strings scattered across endpoints
- [ ] **Must**: Resource-based checks for ownership rules
- [ ] **Should**: Permission claims per role once roles start multiplying

**Transport & browser**

- [ ] **Must**: HTTPS everywhere + HSTS in production
- [ ] **Must**: CORS limited to explicit origins
- [ ] **Must**: Antiforgery (CSRF) protection on state-changing requests
- [ ] **Should**: Security headers

**Input & abuse**

- [ ] **Must**: Validation on every request DTO
- [ ] **Must**: EF Core or parameterized queries only
- [ ] **Must**: Rate limiting, stricter on login and password reset
- [ ] **Must**: Request size limits and file-upload checks
- [ ] **Should**: Dependency vulnerability scan in CI
- [ ] **Later**: Penetration test or OWASP ZAP scan before major releases

---

## The full `AddAppSecurity()` at a glance

Each part is explained in the sections below.

```csharp
// MyApp.Api/Extensions/SecurityExtensions.cs
public static class SecurityExtensions
{
    public static IServiceCollection AddAppSecurity(this IServiceCollection services, IConfiguration config)
    {
        services.AddAppIdentity();          // §1–§4
        services.AddAppAuthorization();     // §7–§10
        services.AddAppCors();              // §12
        services.AddAntiforgery(o => o.HeaderName = "X-XSRF-TOKEN");   // §13
        services.AddAppRateLimiting();      // §17
        services.AddAppRequestLimits();     // §18

        services.AddHttpContextAccessor();
        services.AddScoped<ICurrentUser, HttpCurrentUser>();
        return services;
    }
}
```

```csharp
// MyApp.Api/Security/HttpCurrentUser.cs
public sealed class HttpCurrentUser(IHttpContextAccessor accessor) : ICurrentUser
{
    private ClaimsPrincipal? User => accessor.HttpContext?.User;
    public string? UserId => User?.FindFirstValue(ClaimTypes.NameIdentifier);
    public bool IsInRole(string role) => User?.IsInRole(role) ?? false;
}
```

---

## 1. Cookie authentication with ASP.NET Core Identity (Must)

**Why:** For a browser-only client, an `HttpOnly` cookie can't be read by JavaScript, so an XSS bug can't steal the session. Identity gives you password hashing, lockout, 2FA and security stamps without writing them yourself.

**Steps**

1. Install Identity's EF Core store in Infrastructure:

   ```bash
   dotnet add src/MyApp.Infrastructure package Microsoft.AspNetCore.Identity.EntityFrameworkCore
   ```

2. Create the user class and make the DbContext an Identity context:

   ```csharp
   // MyApp.Infrastructure/Identity/AppUser.cs
   public sealed class AppUser : IdentityUser
   {
       public string FullName { get; set; } = default!;
       public bool IsActive { get; set; } = true;
   }
   ```

   ```csharp
   // MyApp.Infrastructure/Persistence/AppDbContext.cs
   public sealed class AppDbContext(DbContextOptions<AppDbContext> options)
       : IdentityDbContext<AppUser, IdentityRole, string>(options), IAppDbContext
   {
       public DbSet<Order> Orders => Set<Order>();

       protected override void OnModelCreating(ModelBuilder b)
       {
           base.OnModelCreating(b);   // required: creates the Identity tables
           b.ApplyConfigurationsFromAssembly(typeof(AppDbContext).Assembly);
       }
   }
   ```

3. Register Identity and configure the cookie:

   ```csharp
   private static void AddAppIdentity(this IServiceCollection services)
   {
       services.AddIdentity<AppUser, IdentityRole>(o =>
           {
               o.User.RequireUniqueEmail = true;
               // password and lockout rules: §3
           })
           .AddEntityFrameworkStores<AppDbContext>()
           .AddDefaultTokenProviders();

       services.ConfigureApplicationCookie(o =>
       {
           o.Cookie.Name = "__Host-myapp";                 // __Host- prefix: Secure, Path=/, no Domain
           o.Cookie.HttpOnly = true;                       // JavaScript can't read it
           o.Cookie.SecurePolicy = CookieSecurePolicy.Always;
           o.Cookie.SameSite = SameSiteMode.Lax;           // Strict if your login flow allows it
           o.ExpireTimeSpan = TimeSpan.FromHours(8);       // one work shift
           o.SlidingExpiration = true;
           // 401/403 instead of redirects: §2
       });
   }
   ```

4. Add login, logout and "who am I" endpoints:

   ```csharp
   // MyApp.Api/Features/Auth/AuthEndpoints.cs
   public static class AuthEndpoints
   {
       public sealed record LoginRequest(string Email, string Password, bool RememberMe);

       public static IEndpointRouteBuilder MapAuthEndpoints(this IEndpointRouteBuilder app)
       {
           var auth = app.MapGroup("/auth").WithTags("Auth");

           auth.MapPost("/login", Login).AllowAnonymous().RequireRateLimiting(RateLimitPolicies.Auth);
           auth.MapPost("/logout", Logout);
           auth.MapGet("/me", Me);
           auth.MapGet("/antiforgery", GetAntiforgeryToken).AllowAnonymous();   // §13
           return app;
       }

       private static async Task<IResult> Login(
           LoginRequest req, SignInManager<AppUser> signIn, UserManager<AppUser> users)
       {
           var user = await users.FindByEmailAsync(req.Email);
           if (user is null || !user.IsActive)
               return InvalidLogin();

           var result = await signIn.PasswordSignInAsync(user, req.Password, req.RememberMe, lockoutOnFailure: true);

           if (result.Succeeded)          return TypedResults.NoContent();
           if (result.RequiresTwoFactor)  return TypedResults.Ok(new { requiresTwoFactor = true });   // §5
           return InvalidLogin();          // same answer for wrong password and locked out
       }

       private static IResult InvalidLogin() =>
           TypedResults.Problem(statusCode: 401, title: "Invalid email or password.");

       private static async Task<IResult> Logout(SignInManager<AppUser> signIn)
       {
           await signIn.SignOutAsync();
           return TypedResults.NoContent();
       }

       private static IResult Me(ClaimsPrincipal user) => TypedResults.Ok(new
       {
           id = user.FindFirstValue(ClaimTypes.NameIdentifier),
           name = user.Identity!.Name,
           roles = user.FindAll(ClaimTypes.Role).Select(c => c.Value)
       });
   }
   ```

   > Why not `MapIdentityApi()`? It also exposes a public `/register` endpoint. In a company system, admins create accounts. Writing the few endpoints yourself keeps that door closed.

5. Call the API from the frontend with credentials included:

   ```ts
   await fetch("https://api.myapp.example/api/auth/login", {
     method: "POST",
     credentials: "include",
     headers: { "Content-Type": "application/json", "X-XSRF-TOKEN": csrfToken },
     body: JSON.stringify({ email, password, rememberMe: false }),
   });
   ```

6. Add a migration for the Identity tables ([04](04-data-persistence.md)):

   ```bash
   dotnet ef migrations add Identity -p src/MyApp.Infrastructure -s src/MyApp.Api
   ```

**Verify:** In the browser dev tools (Application → Cookies), the `__Host-myapp` cookie shows `HttpOnly ✓`, `Secure ✓`, `SameSite Lax`. `document.cookie` in the console does **not** list it.

---

## 2. Return 401/403, not redirects (Must)

**Why:** Identity's cookie handler assumes a server-rendered site and answers an unauthenticated request with `302 → /Account/Login`. Your SPA then receives HTML for a page that doesn't exist, instead of a status code it can handle.

**Steps**

1. Override the redirect events inside `ConfigureApplicationCookie`:

   ```csharp
   o.Events.OnRedirectToLogin = ctx =>
   {
       ctx.Response.StatusCode = StatusCodes.Status401Unauthorized;
       return Task.CompletedTask;
   };
   o.Events.OnRedirectToAccessDenied = ctx =>
   {
       ctx.Response.StatusCode = StatusCodes.Status403Forbidden;
       return Task.CompletedTask;
   };
   ```

2. In the frontend, treat `401` as "go to the login screen" and `403` as "show a no-access message".

**Verify:** `curl -i https://localhost:5001/api/orders` without a cookie returns `401`, with no `Location` header.

---

## 3. Lockout and password policy (Must)

**Why:** Without lockout, an attacker can try passwords endlessly. Weak passwords are the most common way company systems are breached.

**Steps**

1. Configure both inside `AddIdentity(o => ...)`:

   ```csharp
   o.Password.RequiredLength = 12;
   o.Password.RequireDigit = true;
   o.Password.RequireLowercase = true;
   o.Password.RequireUppercase = true;
   o.Password.RequireNonAlphanumeric = false;   // length matters more than symbols
   o.Password.RequiredUniqueChars = 4;

   o.Lockout.AllowedForNewUsers = true;
   o.Lockout.MaxFailedAccessAttempts = 5;
   o.Lockout.DefaultLockoutTimeSpan = TimeSpan.FromMinutes(15);
   ```

2. Pass `lockoutOnFailure: true` to `PasswordSignInAsync` (already in §1). Without it, failures aren't counted.

3. Return the **same** message for unknown email, wrong password and locked account, so attackers can't find out which emails exist.

4. Let admins unlock users:

   ```csharp
   await users.SetLockoutEndDateAsync(user, null);
   await users.ResetAccessFailedCountAsync(user);
   ```

5. To disable a leaver's account, set `IsActive = false`, lock it out permanently and kill their sessions:

   ```csharp
   user.IsActive = false;
   await users.UpdateAsync(user);
   await users.SetLockoutEndDateAsync(user, DateTimeOffset.MaxValue);
   await users.UpdateSecurityStampAsync(user);   // see §4
   ```

**Verify:** Fail to log in 5 times. The 6th attempt, even with the right password, is rejected. `AspNetUsers.LockoutEnd` is set for that user.

---

## 4. Security stamp revalidation (Must)

**Why:** A cookie stays valid until it expires (8 hours here). If you disable a user or they change their password, their existing sessions would keep working all day.

**How it works:** Every user has a `SecurityStamp`. At each validation interval, Identity compares the stamp inside the cookie with the one in the database. If they differ, the cookie is rejected. When they match, Identity rebuilds the user's claims from the database, so role changes are picked up too.

**Steps**

1. Shorten the interval (the default is 30 minutes):

   ```csharp
   services.Configure<SecurityStampValidatorOptions>(o =>
       o.ValidationInterval = TimeSpan.FromMinutes(1));
   ```

   One minute costs one small DB query per user per minute. Use 5 minutes for very large user counts.

2. Change the stamp whenever sessions must end:

   | Event | Call |
   |---|---|
   | Password changed or reset | Done automatically by `ChangePasswordAsync` / `ResetPasswordAsync` |
   | User disabled | `UpdateSecurityStampAsync(user)` |
   | "Log out of all devices" button | `UpdateSecurityStampAsync(user)` |
   | Role removed and the change must apply immediately | `UpdateSecurityStampAsync(user)` |

3. Example admin endpoint that changes a role:

   ```csharp
   admin.MapPut("/users/{id}/roles", async (string id, [FromBody] string[] roles, UserManager<AppUser> users) =>
   {
       var user = await users.FindByIdAsync(id);
       if (user is null) return Results.NotFound();

       var current = await users.GetRolesAsync(user);
       await users.RemoveFromRolesAsync(user, current.Except(roles));
       await users.AddToRolesAsync(user, roles.Except(current));
       await users.UpdateSecurityStampAsync(user);
       return Results.NoContent();
   }).RequireAuthorization(Policies.Admin);
   ```

**Verify:** Log in as user A in one browser. As admin, disable A. Within one minute, A's next request returns `401`.

---

## 5. Two-factor authentication for admins (Should)

**Why:** An admin password leaked by phishing gives full control. A one-time code from an authenticator app (Google Authenticator, Microsoft Authenticator) stops that.

**Steps**

1. Add the setup endpoints (user must be logged in):

   ```csharp
   public sealed record TwoFactorCode(string Code);

   var twoFa = app.MapGroup("/auth/2fa").WithTags("Auth");

   // Step 1: get a key and an otpauth:// URI that the frontend renders as a QR code
   twoFa.MapPost("/setup", async (ClaimsPrincipal principal, UserManager<AppUser> users) =>
   {
       var user = (await users.GetUserAsync(principal))!;
       await users.ResetAuthenticatorKeyAsync(user);
       var key = (await users.GetAuthenticatorKeyAsync(user))!;
       var uri = $"otpauth://totp/MyApp:{Uri.EscapeDataString(user.Email!)}?secret={key}&issuer=MyApp&digits=6";
       return TypedResults.Ok(new { key, uri });
   });

   // Step 2: user types the 6-digit code to prove the app is set up
   twoFa.MapPost("/enable", async (TwoFactorCode body, ClaimsPrincipal principal, UserManager<AppUser> users) =>
   {
       var user = (await users.GetUserAsync(principal))!;
       var valid = await users.VerifyTwoFactorTokenAsync(
           user, users.Options.Tokens.AuthenticatorTokenProvider, body.Code.Replace(" ", ""));
       if (!valid) return Results.Problem(statusCode: 400, title: "Invalid code.");

       await users.SetTwoFactorEnabledAsync(user, true);
       var recoveryCodes = await users.GenerateNewTwoFactorRecoveryCodesAsync(user, 10);
       return Results.Ok(new { recoveryCodes });   // show once; user must store them
   });
   ```

2. Add the second login step. When `PasswordSignInAsync` returns `RequiresTwoFactor`, Identity has set a temporary cookie; the frontend then asks for the code:

   ```csharp
   public sealed record TwoFactorLogin(string Code, bool RememberMe);

   auth.MapPost("/login/2fa", async (TwoFactorLogin body, SignInManager<AppUser> signIn) =>
   {
       var result = await signIn.TwoFactorAuthenticatorSignInAsync(
           body.Code.Replace(" ", ""), body.RememberMe, rememberClient: false);
       return result.Succeeded ? Results.NoContent() : Results.Problem(statusCode: 401, title: "Invalid code.");
   }).AllowAnonymous().RequireRateLimiting(RateLimitPolicies.Auth);
   ```

3. Require 2FA for admin actions. After a two-factor sign-in, Identity adds the claim `amr = mfa`:

   ```csharp
   .AddPolicy(Policies.Admin, p => p
       .RequireRole(Roles.Admin)
       .RequireClaim("amr", "mfa"))
   ```

**Verify:** An admin who signed in with password only gets `403` on `/api/admin/*`. After signing in with the code, the same call succeeds.

---

## 6. SSO with OpenID Connect (Later)

**Why:** If the company already uses Microsoft Entra ID (Azure AD), Keycloak or Google Workspace, employees use one account, and HR disabling it in one place removes access everywhere.

**Steps (outline)**

1. Register the API as an application in the identity provider. Note the authority URL, client ID and client secret (the secret goes in a vault).
2. Add the handler:

   ```bash
   dotnet add src/MyApp.Api package Microsoft.AspNetCore.Authentication.OpenIdConnect
   ```

   ```csharp
   services.AddAuthentication()
       .AddOpenIdConnect("sso", o =>
       {
           o.Authority = config["Sso:Authority"];
           o.ClientId = config["Sso:ClientId"];
           o.ClientSecret = config["Sso:ClientSecret"];
           o.ResponseType = "code";
           o.UsePkce = true;
           o.SaveTokens = false;
           o.Scope.Add("email");
           o.SignInScheme = IdentityConstants.ExternalScheme;
       });
   ```

3. Add a `/auth/sso/callback` flow using `SignInManager.GetExternalLoginInfoAsync()` and `ExternalLoginSignInAsync()`, linking the external login to an existing `AppUser` by email.
4. Decide where roles live: keep them in your database (simplest), or map the provider's group claims to your roles in `OnTokenValidated`.

**Verify:** A user disabled in the identity provider can no longer sign in.

---

## 7. Fallback policy: authenticated by default (Must)

**Why:** With opt-in `[Authorize]`, one forgotten attribute exposes an endpoint to the internet. A fallback policy flips the default: everything needs login unless you say `AllowAnonymous`.

**Steps**

1. Set it in `AddAppAuthorization()`:

   ```csharp
   private static void AddAppAuthorization(this IServiceCollection services)
   {
       services.AddAuthorizationBuilder()
           .SetFallbackPolicy(new AuthorizationPolicyBuilder()
               .RequireAuthenticatedUser()
               .Build());
       // named policies: §8
   }
   ```

2. Mark the few public endpoints explicitly: login, antiforgery token, health checks, OpenAPI in non-production.

   ```csharp
   auth.MapPost("/login", Login).AllowAnonymous();
   ```

**Verify:** Add a new endpoint with no attributes. Calling it without a cookie returns `401`.

---

## 8. Named policies (Must)

**Why:** `RequireRole("Admin", "Manager")` copied into 30 places means 30 edits when the rule changes, and one missed edit is a security hole.

**Steps**

1. Put role names in Application (handlers use them) and policy names in Api:

   ```csharp
   // MyApp.Application/Common/Roles.cs
   public static class Roles
   {
       public const string Admin = "Admin";
       public const string Manager = "Manager";
       public const string Staff = "Staff";
       public const string Viewer = "Viewer";
       public static readonly string[] All = [Admin, Manager, Staff, Viewer];
   }
   ```

   ```csharp
   // MyApp.Api/Security/Policies.cs
   public static class Policies
   {
       public const string Admin = nameof(Admin);
       public const string CanViewOrders = nameof(CanViewOrders);
       public const string CanEditOrders = nameof(CanEditOrders);
       public const string CanApproveOrders = nameof(CanApproveOrders);
   }
   ```

2. Define each policy once:

   ```csharp
   services.AddAuthorizationBuilder()
       .SetFallbackPolicy(/* §7 */)
       .AddPolicy(Policies.Admin,            p => p.RequireRole(Roles.Admin))
       .AddPolicy(Policies.CanViewOrders,    p => p.RequireRole(Roles.All))
       .AddPolicy(Policies.CanEditOrders,    p => p.RequireRole(Roles.Admin, Roles.Manager, Roles.Staff))
       .AddPolicy(Policies.CanApproveOrders, p => p.RequireRole(Roles.Admin, Roles.Manager));
   ```

3. Apply policies to endpoint groups and endpoints:

   ```csharp
   var orders = app.MapGroup("/orders").RequireAuthorization(Policies.CanViewOrders);
   orders.MapPost("/", CreateOrder).RequireAuthorization(Policies.CanEditOrders);
   orders.MapPost("/{id:guid}/approve", Approve).RequireAuthorization(Policies.CanApproveOrders);
   ```

   Controllers: `[Authorize(Policy = Policies.CanApproveOrders)]`.

4. Seed the roles at startup or in the seeder ([04](04-data-persistence.md) §10).

**Verify:** `grep -rn "RequireRole\|Roles =" src/MyApp.Api/Features` returns nothing. Roles appear only in the policy definitions.

---

## 9. Resource-based checks (Must)

**Why:** Policies answer "can this role edit orders?", not "can this user edit **this** order?". Without a per-record check, any Staff user can edit another branch's order by changing the ID in the URL (an IDOR bug, one of the most common API vulnerabilities).

**Steps**

1. Define the rule as a requirement + handler that receives the record:

   ```csharp
   // MyApp.Api/Security/OrderAuthorizationHandler.cs
   public static class OrderOperations
   {
       public static readonly OperationAuthorizationRequirement Edit = new() { Name = nameof(Edit) };
   }

   public sealed class OrderAuthorizationHandler
       : AuthorizationHandler<OperationAuthorizationRequirement, OrderDto>
   {
       protected override Task HandleRequirementAsync(
           AuthorizationHandlerContext ctx, OperationAuthorizationRequirement req, OrderDto order)
       {
           var userId = ctx.User.FindFirstValue(ClaimTypes.NameIdentifier);

           var allowed = req.Name switch
           {
               nameof(OrderOperations.Edit) =>
                   ctx.User.IsInRole(Roles.Admin) ||
                   ctx.User.IsInRole(Roles.Manager) ||
                   (order.CreatedBy == userId && order.Status == "Draft"),
               _ => false
           };

           if (allowed) ctx.Succeed(req);
           return Task.CompletedTask;
       }
   }
   ```

2. Register it:

   ```csharp
   services.AddSingleton<IAuthorizationHandler, OrderAuthorizationHandler>();
   ```

3. Check it in the endpoint after loading the record:

   ```csharp
   orders.MapPut("/{id:guid}", async (
       Guid id, UpdateOrderRequest body, ClaimsPrincipal user,
       IAuthorizationService authz, GetOrderHandler get, UpdateOrderHandler update, CancellationToken ct) =>
   {
       var order = await get.HandleAsync(id, ct);
       if (order is null) return Results.NotFound();

       var check = await authz.AuthorizeAsync(user, order, OrderOperations.Edit);
       if (!check.Succeeded) return Results.Forbid();

       await update.HandleAsync(id, body, ct);
       return Results.NoContent();
   }).RequireAuthorization(Policies.CanEditOrders);
   ```

4. For list endpoints, filter in the query instead (e.g. `Where(o => o.BranchId == currentUser.BranchId)`), so users never see records they can't open.

**Verify:** Staff user A creates an order. Staff user B calling `PUT /api/orders/{A's id}` gets `403`.

---

## 10. Permission claims per role (Should)

**Why:** Once you have "Staff who can approve but not delete", "Manager without export", and so on, roles multiply. Permissions give fine-grained control without new roles or code changes.

**Steps**

1. Define permissions as constants:

   ```csharp
   public static class Permissions
   {
       public const string ClaimType = "permission";
       public const string OrdersView = "orders.view";
       public const string OrdersEdit = "orders.edit";
       public const string OrdersApprove = "orders.approve";
       public const string UsersManage = "users.manage";
   }
   ```

2. Attach permissions to roles as role claims (in the seeder or an admin screen):

   ```csharp
   var manager = await roles.FindByNameAsync(Roles.Manager);
   await roles.AddClaimAsync(manager!, new Claim(Permissions.ClaimType, Permissions.OrdersApprove));
   ```

   With `AddIdentity<AppUser, IdentityRole>()`, Identity copies a user's role claims into their cookie automatically at sign-in and at every security stamp check.

3. Change the policies to check permissions instead of roles:

   ```csharp
   .AddPolicy(Policies.CanApproveOrders,
       p => p.RequireClaim(Permissions.ClaimType, Permissions.OrdersApprove))
   ```

   Endpoints don't change, because they reference the policy name.

4. Return permissions from `/auth/me` so the frontend can show or hide buttons.

**Verify:** Remove `orders.approve` from the Manager role in the database. Within the stamp interval, managers get `403` on approve with no redeploy.

---

## 11. HTTPS everywhere + HSTS (Must)

**Why:** Over plain HTTP, anyone on the same Wi-Fi or network segment can read and steal session cookies. HSTS tells browsers never to try HTTP again for your domain.

**Steps**

1. Configure HSTS:

   ```csharp
   services.AddHsts(o =>
   {
       o.MaxAge = TimeSpan.FromDays(365);
       o.IncludeSubDomains = true;
   });
   ```

2. Enable it outside Development and redirect HTTP to HTTPS (see [00](00-program-cs-reference.md)):

   ```csharp
   if (!app.Environment.IsDevelopment()) app.UseHsts();
   app.UseHttpsRedirection();
   ```

3. Where TLS lives:
   - **Behind a reverse proxy** (usual): the proxy holds the certificate and forwards to Kestrel over HTTP inside the network. Configure forwarded headers ([10](10-cicd-deployment.md) §7) so the app knows the original request was HTTPS.
   - **Kestrel directly exposed**: configure the certificate in `appsettings.Production.json` under `Kestrel:Endpoints:Https:Certificate`.

4. Hide the server banner:

   ```csharp
   builder.WebHost.ConfigureKestrel(o => o.AddServerHeader = false);
   ```

**Verify:** `curl -I http://api.myapp.example/health/live` returns `307`/`308` to `https://`, and the HTTPS response includes `Strict-Transport-Security: max-age=31536000; includeSubDomains`.

---

## 12. CORS limited to explicit origins (Must)

**Why:** CORS decides which websites' JavaScript may read your API's responses. `AllowAnyOrigin()` with cookies would let any site call your API as the logged-in user. Browsers block that combination, which leads people to "fix" it in unsafe ways.

**Steps**

1. Read the origins from validated options ([02](02-configuration-secrets.md) §1) and build one named policy:

   ```csharp
   public static class CorsPolicies { public const string Frontend = "frontend"; }

   private static void AddAppCors(this IServiceCollection services)
   {
       services.AddCors();
       services.AddOptions<CorsOptions>()
           .Configure<IOptions<FrontendOptions>>((cors, frontend) =>
               cors.AddPolicy(CorsPolicies.Frontend, p => p
                   .WithOrigins(frontend.Value.AllowedOrigins)   // exact origins, no wildcards
                   .AllowCredentials()                           // needed for cookies
                   .WithMethods("GET", "POST", "PUT", "PATCH", "DELETE")
                   .WithHeaders("Content-Type", "X-XSRF-TOKEN", "Idempotency-Key")
                   .SetPreflightMaxAge(TimeSpan.FromMinutes(10))));
   }
   ```

2. Place `app.UseCors(CorsPolicies.Frontend)` **before** authentication ([00](00-program-cs-reference.md)), so preflight `OPTIONS` requests aren't rejected with `401`.

3. Even simpler: serve the SPA and the API from the **same origin** (the reverse proxy routes `/api/*` to the API). Then you need no CORS at all.

**Verify:**

```bash
curl -i -X OPTIONS https://api.myapp.example/api/orders \
  -H "Origin: https://evil.example" -H "Access-Control-Request-Method: POST"
```

The response must **not** contain `Access-Control-Allow-Origin`. Repeat with your real frontend origin: it must.

---

## 13. Antiforgery (CSRF) protection (Must)

**Why:** The browser attaches cookies automatically. A malicious page could submit a form to your API and the request would arrive with the user's session. `SameSite=Lax` blocks most cross-site cases, but not all (e.g. same-site subdomains you don't control, older browsers). An antiforgery token in a custom header closes the gap, because other sites can neither read the token nor set custom headers on cross-site requests without passing CORS.

**Steps**

1. Register antiforgery with a header name (already in `AddAppSecurity()`):

   ```csharp
   services.AddAntiforgery(o => o.HeaderName = "X-XSRF-TOKEN");
   ```

2. Add an endpoint that issues a token. The response body is readable only by your allowed origins, thanks to CORS:

   ```csharp
   private static IResult GetAntiforgeryToken(IAntiforgery antiforgery, HttpContext ctx)
   {
       var tokens = antiforgery.GetAndStoreTokens(ctx);   // also sets the paired cookie
       return TypedResults.Ok(new { token = tokens.RequestToken });
   }
   ```

3. Add middleware that validates every state-changing request:

   ```csharp
   public static IApplicationBuilder UseAntiforgeryValidation(this IApplicationBuilder app) =>
       app.Use(async (ctx, next) =>
       {
           var method = ctx.Request.Method;
           var isSafe = HttpMethods.IsGet(method) || HttpMethods.IsHead(method) ||
                        HttpMethods.IsOptions(method) || HttpMethods.IsTrace(method);

           var optedOut = ctx.GetEndpoint()?.Metadata
               .GetMetadata<IAntiforgeryMetadata>() is { RequiresValidation: false };

           if (!isSafe && !optedOut)
           {
               var antiforgery = ctx.RequestServices.GetRequiredService<IAntiforgery>();
               if (!await antiforgery.IsRequestValidAsync(ctx))
               {
                   ctx.Response.StatusCode = StatusCodes.Status400BadRequest;
                   await ctx.Response.WriteAsJsonAsync(new ProblemDetails
                   {
                       Status = 400,
                       Title = "Missing or invalid antiforgery token."
                   });
                   return;
               }
           }

           await next();
       });
   ```

4. Register it after authentication. Also keep the built-in `app.UseAntiforgery()`: minimal API endpoints that bind forms or `IFormFile` refuse to run without it.

   ```csharp
   app.UseAuthentication();
   app.UseAuthorization();
   app.UseRateLimiter();
   app.UseAntiforgeryValidation();   // all POST/PUT/PATCH/DELETE
   app.UseAntiforgery();             // required by minimal API form/file binding
   ```

5. In the frontend, fetch a token at startup **and again right after login/logout**. Tokens are bound to the signed-in user, so a token from before login stops working after it.

   ```ts
   let csrfToken = "";
   async function refreshCsrf() {
     const r = await fetch(`${API}/api/auth/antiforgery`, { credentials: "include" });
     csrfToken = (await r.json()).token;
   }
   // send header "X-XSRF-TOKEN": csrfToken on every non-GET request
   ```

6. Opt out only for endpoints not called by browsers (e.g. a webhook with its own signature check): `.DisableAntiforgery()`.

**Verify:** A `POST /api/orders` with a valid cookie but no `X-XSRF-TOKEN` header returns `400`. With the header, it succeeds.

---

## 14. Security headers (Should)

**Why:** These headers switch off browser behaviours that attackers exploit: MIME sniffing, clickjacking in iframes, leaking URLs in `Referer`.

**Steps**

1. Add a small middleware:

   ```csharp
   public static IApplicationBuilder UseSecurityHeaders(this IApplicationBuilder app) =>
       app.Use(async (ctx, next) =>
       {
           ctx.Response.OnStarting(() =>
           {
               var h = ctx.Response.Headers;
               h["X-Content-Type-Options"] = "nosniff";
               h["X-Frame-Options"] = "DENY";
               h["Referrer-Policy"] = "no-referrer";
               h["Permissions-Policy"] = "camera=(), microphone=(), geolocation=()";

               // A JSON API serves no HTML, so it can lock everything down.
               // The interactive docs page needs scripts, so skip it there.
               if (!ctx.Request.Path.StartsWithSegments("/scalar"))
                   h["Content-Security-Policy"] = "default-src 'none'; frame-ancestors 'none'";

               return Task.CompletedTask;
           });
           await next();
       });
   ```

2. The **frontend's** host needs its own, more detailed CSP (scripts, styles, `connect-src https://api.myapp.example`). Set that on the web server that serves the SPA.

**Verify:** Scan the API URL with securityheaders.com or `curl -I` and confirm the headers on both `200` and error responses.

---

## 15. Validation on every request DTO (Must)

**Why:** The API must reject bad input itself. Frontend validation is a convenience that attackers simply bypass.

**Steps**

1. Set up FluentValidation with the endpoint filter described in [05](05-api-design.md) §2.
2. Add security-specific rules to every validator:

   ```csharp
   public sealed class CreateOrderValidator : AbstractValidator<CreateOrderRequest>
   {
       public CreateOrderValidator()
       {
           RuleFor(x => x.CustomerCode).NotEmpty().MaximumLength(20).Matches("^[A-Z0-9-]+$");
           RuleFor(x => x.Notes).MaximumLength(1000);             // match the DB column length
           RuleFor(x => x.Lines).NotEmpty().Must(l => l.Count <= 200);
           RuleForEach(x => x.Lines).ChildRules(line =>
           {
               line.RuleFor(l => l.Quantity).InclusiveBetween(1, 100_000);
               line.RuleFor(l => l.UnitPrice).GreaterThanOrEqualTo(0);
           });
       }
   }
   ```

   - Maximum length on **every** string
   - Maximum count on **every** collection
   - Allowlist patterns for codes and identifiers
   - Ranges for numbers

3. Use DTOs with only the fields a client may set ([05](05-api-design.md) §5). Never bind directly to an entity, or a client can send `"status": "Approved"` and approve its own order (mass assignment).

**Verify:** Post a 10,000-character `CustomerCode`. The API returns `400` with a field error, and nothing reaches the database.

---

## 16. Parameterized queries only (Must)

**Why:** SQL built by string concatenation is the classic SQL injection: `'; DROP TABLE Orders; --`.

**Steps**

1. Use LINQ for normal queries. EF Core parameterizes them automatically.

2. For raw SQL, use the **interpolated** APIs, which turn `{value}` into parameters:

   ```csharp
   // SAFE: becomes a SQL parameter
   var orders = await db.Orders
       .FromSql($"SELECT * FROM Orders WHERE CustomerCode = {code}")
       .ToListAsync(ct);

   await db.Database.ExecuteSql($"UPDATE Orders SET IsArchived = 1 WHERE CreatedAt < {cutoff}", ct);
   ```

   ```csharp
   // UNSAFE: never do this
   db.Orders.FromSqlRaw("SELECT * FROM Orders WHERE CustomerCode = '" + code + "'");
   ```

3. For dynamic sort columns, map user input through an allowlist, never paste it into SQL ([05](05-api-design.md) §8).

4. With Dapper, always pass parameters: `conn.QueryAsync<OrderDto>("... WHERE Id = @id", new { id })`.

**Verify:** Search the code: `grep -rn "FromSqlRaw\|ExecuteSqlRaw" src/` should return nothing, or only calls with no string concatenation and a code-review comment.

---

## 17. Rate limiting (Must)

**Why:** It stops password guessing, scraping and a single buggy client flooding the API.

**Steps**

1. Configure a global limit per user/IP plus a strict policy for auth endpoints:

   ```csharp
   public static class RateLimitPolicies { public const string Auth = "auth"; }

   private static void AddAppRateLimiting(this IServiceCollection services)
   {
       services.AddRateLimiter(o =>
       {
           o.RejectionStatusCode = StatusCodes.Status429TooManyRequests;

           // Every request: 300/min per signed-in user, or per IP when anonymous
           o.GlobalLimiter = PartitionedRateLimiter.Create<HttpContext, string>(ctx =>
               RateLimitPartition.GetFixedWindowLimiter(
                   partitionKey: ctx.User.FindFirstValue(ClaimTypes.NameIdentifier)
                                 ?? ctx.Connection.RemoteIpAddress?.ToString()
                                 ?? "unknown",
                   factory: _ => new FixedWindowRateLimiterOptions
                   {
                       PermitLimit = 300,
                       Window = TimeSpan.FromMinutes(1)
                   }));

           // Login, 2FA, password reset: 10 per 5 minutes per IP
           o.AddPolicy(RateLimitPolicies.Auth, ctx =>
               RateLimitPartition.GetFixedWindowLimiter(
                   ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown",
                   _ => new FixedWindowRateLimiterOptions
                   {
                       PermitLimit = 10,
                       Window = TimeSpan.FromMinutes(5)
                   }));

           o.OnRejected = (ctx, _) =>
           {
               if (ctx.Lease.TryGetMetadata(MetadataName.RetryAfter, out var retryAfter))
                   ctx.HttpContext.Response.Headers.RetryAfter = ((int)retryAfter.TotalSeconds).ToString();
               return ValueTask.CompletedTask;
           };
       });
   }
   ```

2. Apply the strict policy: `.RequireRateLimiting(RateLimitPolicies.Auth)` on login, 2FA and password-reset endpoints (already in §1).

3. Two caveats:
   - Behind a proxy, `RemoteIpAddress` is the proxy's IP unless forwarded headers are configured ([10](10-cicd-deployment.md) §7). Otherwise every user shares one partition.
   - Limits are **per instance**. With 3 instances, the effective limit is 3×. For exact global limits, enforce them at the gateway or reverse proxy.

**Verify:** Send 11 login requests within a minute from one IP. The 11th returns `429` with a `Retry-After` header.

---

## 18. Request size limits and file-upload checks (Must)

**Why:** Kestrel accepts request bodies of about 30 MB by default. A few clients sending huge bodies can exhaust memory. Uploaded files can be malware or HTML/scripts disguised as images.

**Steps**

1. Lower the global limits:

   ```csharp
   private static void AddAppRequestLimits(this IServiceCollection services)
   {
       services.Configure<KestrelServerOptions>(o => o.Limits.MaxRequestBodySize = 10 * 1024 * 1024); // 10 MB
       services.Configure<FormOptions>(o => o.MultipartBodyLengthLimit = 10 * 1024 * 1024);
   }
   ```

   Under IIS, also set `maxAllowedContentLength` in `web.config`. On Nginx, set `client_max_body_size 10m;`.

2. Validate every uploaded file: size, extension allowlist, **and** the file's real signature (magic bytes):

   ```csharp
   public static class FileValidator
   {
       private static readonly Dictionary<string, byte[][]> Signatures = new()
       {
           [".pdf"]  = [ "%PDF"u8.ToArray() ],
           [".png"]  = [ [0x89, 0x50, 0x4E, 0x47] ],
           [".jpg"]  = [ [0xFF, 0xD8, 0xFF] ],
           [".xlsx"] = [ [0x50, 0x4B, 0x03, 0x04] ],   // ZIP container
       };

       public static async Task<string?> ValidateAsync(IFormFile file, long maxBytes = 5 * 1024 * 1024)
       {
           if (file.Length == 0 || file.Length > maxBytes) return "File is empty or too large.";

           var ext = Path.GetExtension(file.FileName).ToLowerInvariant();
           if (!Signatures.TryGetValue(ext, out var sigs)) return "File type not allowed.";

           var header = new byte[8];
           await using var s = file.OpenReadStream();
           var read = await s.ReadAsync(header);
           return sigs.Any(sig => read >= sig.Length && header.AsSpan(0, sig.Length).SequenceEqual(sig))
               ? null
               : "File content does not match its extension.";
       }
   }
   ```

3. Store files safely:
   - Generate the stored name yourself (`$"{Guid.NewGuid()}{ext}"`). Never use the client's file name as a path.
   - Store outside the web root, or in blob storage.
   - When serving downloads, send `Content-Disposition: attachment` and the content type you validated.
   - For files from outside the company, scan with antivirus (ClamAV or the platform's scanner) before use.

4. Example endpoint:

   ```csharp
   orders.MapPost("/{id:guid}/attachments", async (Guid id, IFormFile file, IFileStore store, CancellationToken ct) =>
   {
       if (await FileValidator.ValidateAsync(file) is { } error)
           return Results.Problem(statusCode: 400, title: error);

       var key = await store.SaveAsync(file, ct);
       return Results.Created($"/api/orders/{id}/attachments/{key}", new { key });
   }).RequireAuthorization(Policies.CanEditOrders);
   ```

**Verify:** Rename a `.exe` to `.pdf` and upload it: `400`. Send an 11 MB body to any endpoint: `413 Payload Too Large`.

---

## 19. Dependency vulnerability scan in CI (Should)

**Why:** Most real-world breaches use known vulnerabilities in libraries, often months after a fix was published.

**Steps**

1. NuGet Audit runs on every `dotnet restore` (.NET 8+). Make it check transitive packages too, in `Directory.Build.props`:

   ```xml
   <NuGetAudit>true</NuGetAudit>
   <NuGetAuditMode>all</NuGetAuditMode>
   <NuGetAuditLevel>moderate</NuGetAuditLevel>
   ```

   With `TreatWarningsAsErrors` on ([01](01-architecture.md) §6), a vulnerable package now fails the build.

2. Add an explicit report step to CI:

   ```bash
   dotnet list package --vulnerable --include-transitive
   ```

3. Let Dependabot open upgrade pull requests (`.github/dependabot.yml`):

   ```yaml
   version: 2
   updates:
     - package-ecosystem: "nuget"
       directory: "/"
       schedule: { interval: "weekly" }
       open-pull-requests-limit: 5
     - package-ecosystem: "github-actions"
       directory: "/"
       schedule: { interval: "weekly" }
   ```

**Verify:** Temporarily reference an old package version with a known CVE. The CI build fails with an `NU1902`/`NU1903` error.

---

## 20. Penetration test or OWASP ZAP scan (Later)

**Why:** Your own tests check what you thought of. A scanner or tester checks what you didn't.

**Steps**

1. Run an automated OWASP ZAP API scan against **staging** (never production) using your OpenAPI document:

   ```bash
   docker run --rm -v "$(pwd):/zap/wrk" ghcr.io/zaproxy/zaproxy:stable \
     zap-api-scan.py -t https://staging-api.myapp.example/openapi/v1.json -f openapi -r zap-report.html
   ```

2. Add it as a scheduled CI job (e.g. weekly) and review new findings.
3. Before major releases, or yearly for critical systems, have an independent penetration test done. Give testers a staging environment, test accounts for each role, and the OpenAPI document.
4. Track findings like bugs, with severity and a fix date.

**Verify:** The ZAP report shows no High findings; Medium findings each have a ticket.
