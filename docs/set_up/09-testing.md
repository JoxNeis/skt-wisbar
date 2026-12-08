# 09 · Testing

Tests run on every pull request and block the merge when they fail. Spend most effort on business rules and on the HTTP behaviour users depend on (status codes, authorization).

## Checklist

- [ ] **Must**: Unit tests for domain rules and application logic
- [ ] **Must**: Integration tests with `WebApplicationFactory` hitting real endpoints
- [ ] **Must**: Integration tests against a real database in a container (Testcontainers), not the EF in-memory provider
- [ ] **Must**: Authorization tests: `401` anonymous and `403` for the wrong role on each protected endpoint
- [ ] **Should**: Migration test in CI
- [ ] **Should**: Code coverage report focused on business rules
- [ ] **Later**: Contract tests if other teams build clients against the API

---

## Test project setup

```bash
dotnet add tests/MyApp.UnitTests package Shouldly
dotnet add tests/MyApp.UnitTests package Microsoft.Extensions.TimeProvider.Testing
dotnet add tests/MyApp.UnitTests package FluentValidation   # TestHelper is included

dotnet add tests/MyApp.IntegrationTests package Microsoft.AspNetCore.Mvc.Testing
dotnet add tests/MyApp.IntegrationTests package Testcontainers.MsSql      # or Testcontainers.PostgreSql
dotnet add tests/MyApp.IntegrationTests package Respawn
dotnet add tests/MyApp.IntegrationTests package Shouldly
```

Notes:
- Assertion library: **Shouldly** is used here. FluentAssertions version 8+ requires a paid licence for commercial use; version 7 or the community fork AwesomeAssertions are free alternatives.
- Examples use xUnit v2 signatures. With `xunit.v3`, `IAsyncLifetime.InitializeAsync`/`DisposeAsync` return `ValueTask` instead of `Task`.
- Docker must be running on dev machines and CI agents for Testcontainers.

---

## 1. Unit tests for business rules (Must)

**Why:** Business rules are where bugs cost money ("a Staff user approved a 100-million order"). Rules in the Domain ([01](01-architecture.md) §1) can be tested in milliseconds without a database.

**Steps**

1. Test domain behaviour, including the "must fail" cases:

   ```csharp
   public class OrderTests
   {
       [Fact]
       public void Large_order_cannot_be_approved_by_non_manager()
       {
           var order = Order.Create("SO-001", 60_000_000m);
           order.Submit();

           var ex = Should.Throw<DomainRuleException>(() => order.Approve(approverIsManager: false));
           ex.Message.ShouldContain("manager");
       }

       [Fact]
       public void Manager_can_approve_large_order()
       {
           var order = Order.Create("SO-001", 60_000_000m);
           order.Submit();

           order.Approve(approverIsManager: true);

           order.Status.ShouldBe(OrderStatus.Approved);
       }

       [Theory]
       [InlineData(0)]
       [InlineData(-1)]
       public void Total_must_be_positive(decimal total) =>
           Should.Throw<DomainRuleException>(() => Order.Create("SO-001", total));
   }
   ```

2. Test validators with FluentValidation's helper:

   ```csharp
   public class CreateOrderValidatorTests
   {
       private readonly CreateOrderValidator _sut = new();

       [Fact]
       public void Rejects_too_long_customer_code()
       {
           var result = _sut.TestValidate(new CreateOrderRequest(new string('X', 21), null, [new(Guid.NewGuid(), 1, 10)]));
           result.ShouldHaveValidationErrorFor(x => x.CustomerCode);
       }
   }
   ```

3. Control time with `FakeTimeProvider` instead of `DateTime.Now`:

   ```csharp
   var clock = new FakeTimeProvider(new DateTimeOffset(2026, 12, 31, 23, 59, 0, TimeSpan.Zero));
   var handler = new CloseMonthHandler(db, clock);
   clock.Advance(TimeSpan.FromMinutes(2));   // now it's next year
   ```

4. Handlers that are mostly database queries are better covered by integration tests (§2–§3) than by unit tests with mocked `DbSet`s.

**Verify:** `dotnet test tests/MyApp.UnitTests` runs in seconds with no Docker and no network.

---

## 2. Integration tests with `WebApplicationFactory` (Must)

**Why:** Unit tests can't catch a wrong middleware order, a missing DI registration, a route typo, or a JSON casing mismatch. Integration tests run the real app in memory and call it over HTTP.

**Steps**

1. `WebApplicationFactory<Program>` needs to see `Program`. In .NET 10 the generated `Program` class is public. On .NET 9 or earlier, add this to the end of `Program.cs`:

   ```csharp
   public partial class Program { }
   ```

2. Create a test authentication handler. Tests choose the user and roles through headers, without real logins:

   ```csharp
   // tests/MyApp.IntegrationTests/TestAuthHandler.cs
   public sealed class TestAuthHandler(
       IOptionsMonitor<AuthenticationSchemeOptions> options, ILoggerFactory logger, UrlEncoder encoder)
       : AuthenticationHandler<AuthenticationSchemeOptions>(options, logger, encoder)
   {
       public const string Scheme = "Test";
       public const string UserHeader = "X-Test-User";
       public const string RolesHeader = "X-Test-Roles";

       protected override Task<AuthenticateResult> HandleAuthenticateAsync()
       {
           if (!Request.Headers.TryGetValue(UserHeader, out var userId))
               return Task.FromResult(AuthenticateResult.NoResult());          // anonymous

           var claims = new List<Claim> { new(ClaimTypes.NameIdentifier, userId!), new(ClaimTypes.Name, userId!) };
           foreach (var role in Request.Headers[RolesHeader].ToString().Split(',', StringSplitOptions.RemoveEmptyEntries))
               claims.Add(new Claim(ClaimTypes.Role, role));

           var principal = new ClaimsPrincipal(new ClaimsIdentity(claims, Scheme));
           return Task.FromResult(AuthenticateResult.Success(new AuthenticationTicket(principal, Scheme)));
       }
   }
   ```

3. Create the factory (the database part is completed in §3):

   ```csharp
   // tests/MyApp.IntegrationTests/ApiFactory.cs
   public sealed class ApiFactory : WebApplicationFactory<Program>, IAsyncLifetime
   {
       private readonly MsSqlContainer _db = new MsSqlBuilder()
           .WithImage("mcr.microsoft.com/mssql/server:2022-latest")
           .Build();

       public string ConnectionString => _db.GetConnectionString();

       protected override void ConfigureWebHost(IWebHostBuilder builder)
       {
           builder.UseEnvironment("Testing");
           builder.UseSetting("ConnectionStrings:Default", _db.GetConnectionString());
           builder.UseSetting("Frontend:AllowedOrigins:0", "http://localhost");
           builder.UseSetting("Smtp:Host", "localhost");
           builder.UseSetting("Smtp:From", "test@myapp.example");

           builder.ConfigureTestServices(services =>
           {
               services.AddAuthentication()
                   .AddScheme<AuthenticationSchemeOptions, TestAuthHandler>(TestAuthHandler.Scheme, _ => { });
               services.PostConfigure<AuthenticationOptions>(o =>
               {
                   o.DefaultScheme = TestAuthHandler.Scheme;
                   o.DefaultAuthenticateScheme = TestAuthHandler.Scheme;
                   o.DefaultChallengeScheme = TestAuthHandler.Scheme;
                   o.DefaultForbidScheme = TestAuthHandler.Scheme;
               });

               // Replace outside-world dependencies with fakes
               services.RemoveAll<IEmailSender>();
               services.AddSingleton<IEmailSender, FakeEmailSender>();
           });
       }

       public async Task InitializeAsync()
       {
           await _db.StartAsync();
           await using var scope = Services.CreateAsyncScope();
           await scope.ServiceProvider.GetRequiredService<AppDbContext>().Database.MigrateAsync();
           await scope.ServiceProvider.GetRequiredService<DataSeeder>().SeedAsync();
       }

       public new async Task DisposeAsync()
       {
           await _db.DisposeAsync();
           await base.DisposeAsync();
       }
   }
   ```

4. Add client helpers for user selection and the antiforgery header ([03](03-security.md) §13):

   ```csharp
   public static class TestClientExtensions
   {
       public static HttpClient As(this HttpClient client, string userId, params string[] roles)
       {
           client.DefaultRequestHeaders.Remove(TestAuthHandler.UserHeader);
           client.DefaultRequestHeaders.Remove(TestAuthHandler.RolesHeader);
           client.DefaultRequestHeaders.Add(TestAuthHandler.UserHeader, userId);
           client.DefaultRequestHeaders.Add(TestAuthHandler.RolesHeader, string.Join(',', roles));
           return client;
       }

       public static async Task<HttpClient> WithAntiforgeryAsync(this HttpClient client)
       {
           var body = await client.GetFromJsonAsync<JsonElement>("/api/auth/antiforgery");
           client.DefaultRequestHeaders.Remove("X-XSRF-TOKEN");
           client.DefaultRequestHeaders.Add("X-XSRF-TOKEN", body.GetProperty("token").GetString());
           return client;   // the paired cookie is kept by the factory's client
       }
   }
   ```

5. Write tests against HTTP:

   ```csharp
   public class CreateOrderTests(ApiFactory factory) : IClassFixture<ApiFactory>
   {
       [Fact]
       public async Task Staff_can_create_order_and_gets_201_with_location()
       {
           var client = await factory.CreateClient().As("user-1", Roles.Staff).WithAntiforgeryAsync();

           var response = await client.PostAsJsonAsync("/api/orders",
               new CreateOrderRequest("CUST-01", null, [new(Guid.NewGuid(), 2, 1_000m)]));

           response.StatusCode.ShouldBe(HttpStatusCode.Created);
           response.Headers.Location.ShouldNotBeNull();
       }

       [Fact]
       public async Task Invalid_body_returns_400_with_field_errors()
       {
           var client = await factory.CreateClient().As("user-1", Roles.Staff).WithAntiforgeryAsync();

           var response = await client.PostAsJsonAsync("/api/orders", new { customerCode = "", lines = Array.Empty<object>() });

           response.StatusCode.ShouldBe(HttpStatusCode.BadRequest);
           var problem = await response.Content.ReadFromJsonAsync<HttpValidationProblemDetails>();
           problem!.Errors.Keys.ShouldContain("CustomerCode");
       }
   }
   ```

**Verify:** Remove a handler's DI registration. An integration test fails at startup with a message naming it.

---

## 3. A real database with Testcontainers (Must)

**Why:** The EF Core in-memory provider isn't a relational database: no transactions, no constraints, no SQL translation, no `rowversion`. Tests pass on it while the same code fails on SQL Server. Testcontainers runs the real engine in Docker, per test run.

**Steps**

1. The container and migrations are already in the factory (§2). Each test class fixture gets one database; starting it takes a few seconds.

2. Share one container across all test classes with an xUnit collection, so it starts only once:

   ```csharp
   [CollectionDefinition(nameof(ApiCollection))]
   public class ApiCollection : ICollectionFixture<ApiFactory>;

   [Collection(nameof(ApiCollection))]
   public class CreateOrderTests(ApiFactory factory) { /* ... */ }
   ```

3. Reset data between tests with Respawn, so tests don't depend on each other's leftovers:

   ```csharp
   // in ApiFactory
   private Respawner _respawner = default!;

   // at the end of InitializeAsync()
   _respawner = await Respawner.CreateAsync(ConnectionString, new RespawnerOptions
   {
       TablesToIgnore = ["__EFMigrationsHistory", "AspNetRoles", "AspNetRoleClaims"],
       DbAdapter = DbAdapter.SqlServer
   });

   public Task ResetDatabaseAsync() => _respawner.ResetAsync(ConnectionString);
   ```

   ```csharp
   public class ApproveOrderTests(ApiFactory factory) : IAsyncLifetime
   {
       public Task InitializeAsync() => factory.ResetDatabaseAsync();
       public Task DisposeAsync() => Task.CompletedTask;
       // tests...
   }
   ```

4. Test the database behaviours that matter:
   - Concurrency: two updates with the same `RowVersion` → second gets `409` ([04](04-data-persistence.md) §3)
   - Unique constraints: duplicate order number → `409`
   - Soft delete: deleted order returns `404` but the row remains

**Verify:** The concurrency test passes on the container database. (The same test against the in-memory provider would not detect the conflict.)

---

## 4. Authorization tests (Must)

**Why:** Authorization bugs are silent: everything "works", just for the wrong people. A table-driven test makes the access rules explicit and catches regressions when policies change.

**Steps**

1. Anonymous requests to protected endpoints get `401`:

   ```csharp
   [Collection(nameof(ApiCollection))]
   public class AuthorizationTests(ApiFactory factory)
   {
       [Theory]
       [InlineData("GET", "/api/orders")]
       [InlineData("POST", "/api/orders")]
       [InlineData("POST", "/api/orders/00000000-0000-0000-0000-000000000001/approve")]
       [InlineData("GET", "/api/auth/me")]
       public async Task Anonymous_gets_401(string method, string url)
       {
           var response = await factory.CreateClient().SendAsync(new HttpRequestMessage(new HttpMethod(method), url));
           response.StatusCode.ShouldBe(HttpStatusCode.Unauthorized);
       }
   ```

2. Each role gets exactly the access it should:

   ```csharp
       [Theory]
       [InlineData(Roles.Viewer, "POST", "/api/orders")]
       [InlineData(Roles.Staff,  "POST", "/api/orders/00000000-0000-0000-0000-000000000001/approve")]
       [InlineData(Roles.Staff,  "PUT",  "/api/admin/users/x/roles")]
       public async Task Wrong_role_gets_403(string role, string method, string url)
       {
           var client = factory.CreateClient().As("user-1", role);
           var response = await client.SendAsync(new HttpRequestMessage(new HttpMethod(method), url)
           {
               Content = JsonContent.Create(new { })
           });
           response.StatusCode.ShouldBe(HttpStatusCode.Forbidden);
       }
   ```

3. Guard against endpoints that are accidentally public. This test lists every anonymous endpoint and compares it to an approved list:

   ```csharp
       [Fact]
       public void Only_approved_endpoints_allow_anonymous()
       {
           var anonymous = factory.Services.GetRequiredService<EndpointDataSource>().Endpoints
               .OfType<RouteEndpoint>()
               .Where(e => e.Metadata.GetMetadata<IAllowAnonymous>() is not null)
               .Select(e => e.RoutePattern.RawText)
               .Order()
               .ToList();

           anonymous.ShouldBe(new[]
           {
               "/api/auth/antiforgery",
               "/api/auth/login",
               "/api/auth/login/2fa",
               "/health/live",
               "/health/ready",
               "/openapi/{documentName}.json",
               "/scalar/{documentName?}",
           }.Order().ToList());
       }
   }
   ```

   The exact route texts of the OpenAPI and Scalar endpoints depend on package versions. Run the test once, check the list by hand, and paste it in.

4. Resource-based rules ([03](03-security.md) §9): user B editing user A's order gets `403`.

**Verify:** Remove `.RequireAuthorization(Policies.CanApproveOrders)` from the approve endpoint. `Wrong_role_gets_403` fails.

---

## 5. Migration test in CI (Should)

**Why:** A migration that works on an empty dev database can fail on production's existing schema and data (a new `NOT NULL` column, a unique index over duplicate rows).

**Steps**

1. In CI, check the model and migrations agree ([04](04-data-persistence.md) §1):

   ```bash
   dotnet ef migrations has-pending-model-changes -p src/MyApp.Infrastructure -s src/MyApp.Api
   ```

2. Apply all migrations to an empty database (the integration tests already do this).

3. Test the **upgrade path** from the last released version. In a CI job with a database service:

   ```bash
   # schema as it is in production today
   dotnet ef database update "$LAST_RELEASED_MIGRATION" -p src/MyApp.Infrastructure -s src/MyApp.Api --connection "$CI_DB"
   # optional: load a small anonymized data sample here
   # upgrade to the new version
   dotnet ef database update -p src/MyApp.Infrastructure -s src/MyApp.Api --connection "$CI_DB"
   ```

   Keep `LAST_RELEASED_MIGRATION` in a file updated by the release pipeline, or tag releases and read the newest migration from the tagged commit.

4. Check the idempotent script really is idempotent:

   ```bash
   dotnet ef migrations script --idempotent -o migrate.sql -p src/MyApp.Infrastructure -s src/MyApp.Api
   sqlcmd -S localhost -d MyAppCi -i migrate.sql   # run it once...
   sqlcmd -S localhost -d MyAppCi -i migrate.sql   # ...and again; must not fail
   ```

**Verify:** Add a migration with a `NOT NULL` column and no default to a table that has rows in the sample data. The upgrade job fails.

---

## 6. Code coverage focused on business rules (Should)

**Why:** Coverage shows what was never executed by a test. A global percentage target encourages testing trivial code; looking at the Domain and Application coverage tells you whether rules are tested.

**Steps**

1. The xUnit template includes `coverlet.collector`. Collect coverage:

   ```bash
   dotnet test --collect:"XPlat Code Coverage" --results-directory ./TestResults
   ```

2. Turn it into a readable report:

   ```bash
   dotnet tool install --global dotnet-reportgenerator-globaltool
   reportgenerator -reports:"TestResults/**/coverage.cobertura.xml" -targetdir:coverage \
     -reporttypes:"Html;MarkdownSummaryGithub" -assemblyfilters:"+MyApp.Domain;+MyApp.Application"
   ```

3. Publish `coverage/SummaryGithub.md` as a pull-request comment or job summary.

4. Review uncovered **branches** in Domain and Application during code review: an uncovered `if` in an approval rule matters; an uncovered DTO constructor doesn't.

**Verify:** The CI run shows the coverage summary for Domain and Application on every pull request.

---

## 7. Contract tests (Later)

**Why:** When another team's app or a partner depends on your API, a renamed field breaks them, and you'd only find out from their bug report.

**Steps**

1. Snapshot the OpenAPI document and fail when it changes unexpectedly:

   ```bash
   dotnet add tests/MyApp.IntegrationTests package Verify.Xunit
   ```

   ```csharp
   [Collection(nameof(ApiCollection))]
   public class OpenApiContractTests(ApiFactory factory)
   {
       [Fact]
       public async Task OpenApi_document_matches_approved_version()
       {
           var json = await factory.CreateClient().GetStringAsync("/openapi/v1.json");
           await VerifyJson(json);
       }
   }
   ```

   The first run writes `*.verified.json`. Later changes produce a diff that must be approved on purpose and reviewed for breaking changes ([05](05-api-design.md) §9).

2. For several consumer teams, consider consumer-driven contracts with **Pact**: each consumer publishes what it uses, and your CI verifies the API still satisfies every consumer.

**Verify:** Rename a DTO property. The contract test fails and shows the diff.
