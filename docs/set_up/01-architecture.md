# 01 · Architecture & Project Structure

Split the solution by responsibility so business rules never depend on the web framework or the database.

## Checklist

- [ ] **Must**: Separate projects: `Api`, `Application`, `Domain`, `Infrastructure`
- [ ] **Must**: One DI extension method per layer (`AddApplication()`, `AddInfrastructure(config)`)
- [ ] **Must**: DI scope validation on at startup (`ValidateScopes`, `ValidateOnBuild`)
- [ ] **Must**: Thin endpoints; logic lives in application handlers, not in endpoints or controllers
- [ ] **Should**: Organize by feature (`Features/Orders/...`) once the codebase passes ~20 endpoints
- [ ] **Should**: `Directory.Build.props` with nullable on, warnings as errors, analyzers on
- [ ] **Should**: Central package versions (`Directory.Packages.props`)
- [ ] **Later**: Architecture tests that fail the build when a layer references the wrong one

---

## 1. Separate projects (Must)

**Why:** When controllers, SQL and business rules share one project, every change touches everything. A rule like "an order over 50 million IDR needs manager approval" ends up copied into three endpoints and drifts apart.

**The four layers**

| Project | Contains | May reference |
|---|---|---|
| `MyApp.Domain` | Entities, value objects, enums, domain rules and exceptions | Nothing |
| `MyApp.Application` | Use-case handlers, DTOs, validators, interfaces (`IAppDbContext`, `ICurrentUser`, `IEmailSender`) | Domain |
| `MyApp.Infrastructure` | EF Core `DbContext`, migrations, interceptors, email/file/HTTP clients | Application, Domain |
| `MyApp.Api` | `Program.cs`, endpoints, middleware, auth setup | Application, Infrastructure |

```
Api ──► Application ──► Domain
 │            ▲
 └──► Infrastructure
```

**Steps**

1. Create the solution and projects:

   ```bash
   mkdir MyApp && cd MyApp
   dotnet new sln -n MyApp
   dotnet new webapi    -n MyApp.Api            -o src/MyApp.Api
   dotnet new classlib  -n MyApp.Application    -o src/MyApp.Application
   dotnet new classlib  -n MyApp.Domain         -o src/MyApp.Domain
   dotnet new classlib  -n MyApp.Infrastructure -o src/MyApp.Infrastructure
   dotnet new xunit     -n MyApp.UnitTests          -o tests/MyApp.UnitTests
   dotnet new xunit     -n MyApp.IntegrationTests   -o tests/MyApp.IntegrationTests
   dotnet sln add src/*/*.csproj tests/*/*.csproj
   ```

2. Add the project references, following the table above:

   ```bash
   dotnet add src/MyApp.Application    reference src/MyApp.Domain
   dotnet add src/MyApp.Infrastructure reference src/MyApp.Application src/MyApp.Domain
   dotnet add src/MyApp.Api            reference src/MyApp.Application src/MyApp.Infrastructure
   dotnet add tests/MyApp.UnitTests        reference src/MyApp.Application src/MyApp.Domain
   dotnet add tests/MyApp.IntegrationTests reference src/MyApp.Api
   ```

3. Put a business rule in the Domain, where it can be tested without a database:

   ```csharp
   // MyApp.Domain/Orders/Order.cs
   namespace MyApp.Domain.Orders;

   public sealed class Order : AuditableEntity
   {
       public Guid Id { get; private set; } = Guid.CreateVersion7();
       public string Number { get; private set; } = default!;
       public decimal Total { get; private set; }
       public OrderStatus Status { get; private set; } = OrderStatus.Draft;
       public byte[] RowVersion { get; private set; } = default!;   // concurrency token, see 04

       private Order() { }                                            // for EF Core

       public static Order Create(string number, decimal total)
       {
           if (total <= 0) throw new DomainRuleException("Order total must be positive.");
           return new Order { Number = number, Total = total };
       }

       public void Submit()
       {
           if (Status != OrderStatus.Draft)
               throw new DomainRuleException("Only draft orders can be submitted.");
           Status = OrderStatus.Submitted;
       }

       public void Approve(bool approverIsManager)
       {
           if (Status != OrderStatus.Submitted)
               throw new DomainRuleException("Only submitted orders can be approved.");
           if (Total > 50_000_000m && !approverIsManager)
               throw new DomainRuleException("Orders above 50,000,000 IDR need a manager.");
           Status = OrderStatus.Approved;
       }
   }
   ```

   ```csharp
   // MyApp.Domain/Common/DomainRuleException.cs
   namespace MyApp.Domain.Common;
   public sealed class DomainRuleException(string message) : Exception(message);
   ```

4. Define in Application the interfaces that Infrastructure implements:

   ```csharp
   // MyApp.Application/Common/IAppDbContext.cs
   using Microsoft.EntityFrameworkCore;
   using MyApp.Domain.Orders;

   namespace MyApp.Application.Common;

   public interface IAppDbContext
   {
       DbSet<Order> Orders { get; }
       Task<int> SaveChangesAsync(CancellationToken ct = default);
   }
   ```

   ```csharp
   // MyApp.Application/Common/ICurrentUser.cs
   namespace MyApp.Application.Common;

   public interface ICurrentUser
   {
       string? UserId { get; }
       bool IsInRole(string role);
   }
   ```

   > `IAppDbContext` exposes `DbSet<T>`, so Application references `Microsoft.EntityFrameworkCore`. That is a deliberate trade-off: you get LINQ queries in handlers without writing a repository per entity. If you want Application free of EF Core, use repository interfaces instead.

**Verify:** `dotnet build` succeeds, and `MyApp.Domain.csproj` contains no `<PackageReference>` and no `<ProjectReference>`.

---

## 2. One DI extension method per layer (Must)

**Why:** Fifty `builder.Services.Add...` lines in `Program.cs` become unreadable, and nobody knows which layer owns which registration.

**Steps**

1. Application layer:

   ```csharp
   // MyApp.Application/DependencyInjection.cs
   using FluentValidation;
   using Microsoft.Extensions.DependencyInjection;
   using MyApp.Application.Orders;

   namespace MyApp.Application;

   public static class DependencyInjection
   {
       public static IServiceCollection AddApplication(this IServiceCollection services)
       {
           services.AddValidatorsFromAssembly(typeof(DependencyInjection).Assembly);

           services.AddScoped<CreateOrderHandler>();
           services.AddScoped<ApproveOrderHandler>();
           services.AddScoped<GetOrdersHandler>();

           services.AddSingleton(TimeProvider.System);   // inject time, so tests can fake it
           return services;
       }
   }
   ```

2. Infrastructure layer (the DbContext details are in [04](04-data-persistence.md)):

   ```csharp
   // MyApp.Infrastructure/DependencyInjection.cs
   using Microsoft.EntityFrameworkCore;
   using Microsoft.Extensions.Configuration;
   using Microsoft.Extensions.DependencyInjection;
   using MyApp.Application.Common;
   using MyApp.Infrastructure.Persistence;

   namespace MyApp.Infrastructure;

   public static class DependencyInjection
   {
       public static IServiceCollection AddInfrastructure(
           this IServiceCollection services, IConfiguration config)
       {
           var cs = config.GetConnectionString("Default")
               ?? throw new InvalidOperationException("Connection string 'Default' is missing.");

           services.AddScoped<AuditInterceptor>();
           services.AddDbContext<AppDbContext>((sp, o) => o
               .UseSqlServer(cs, sql => sql.EnableRetryOnFailure().CommandTimeout(30))
               .AddInterceptors(sp.GetRequiredService<AuditInterceptor>()));

           services.AddScoped<IAppDbContext>(sp => sp.GetRequiredService<AppDbContext>());
           return services;
       }
   }
   ```

3. Call them from `Program.cs`:

   ```csharp
   builder.Services
       .AddApplication()
       .AddInfrastructure(builder.Configuration);
   ```

**Lifetimes cheat sheet**

| Lifetime | Use for | Example |
|---|---|---|
| `Singleton` | Stateless, thread-safe, expensive to create | `TimeProvider`, caches, `IHttpClientFactory` |
| `Scoped` | One instance per HTTP request | `DbContext`, handlers, `ICurrentUser` |
| `Transient` | Lightweight, stateless, new each time | Small mappers or formatters |

**Verify:** `Program.cs` contains no `AddScoped`/`AddSingleton` calls for business services.

---

## 3. DI scope validation at startup (Must)

**Why:** A Scoped `DbContext` injected into a Singleton gets captured forever. It is shared across requests and threads, which causes random "a second operation was started on this context" errors under load. These bugs only appear in production.

**Steps**

1. Turn validation on for every environment, not just Development:

   ```csharp
   builder.Host.UseDefaultServiceProvider(o =>
   {
       o.ValidateScopes = true;   // throws when a scoped service is resolved from the root
       o.ValidateOnBuild = true;  // checks every registration can be built at startup
   });
   ```

2. When a Singleton really does need scoped services (e.g. a background service), create a scope explicitly:

   ```csharp
   public sealed class NightlyCleanup(IServiceScopeFactory scopes) : BackgroundService
   {
       protected override async Task ExecuteAsync(CancellationToken ct)
       {
           await using var scope = scopes.CreateAsyncScope();
           var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
           // ...
       }
   }
   ```

**Verify:** Temporarily register a singleton that takes `AppDbContext` in its constructor. The app must refuse to start, with an error naming both services. Remove it again.

---

## 4. Thin endpoints (Must)

**Why:** Logic inside endpoints can't be reused (from a background job or a second endpoint) and is hard to unit test.

**Rule of thumb:** an endpoint does only four things: bind the input, call one handler, map the result to HTTP, return.

**Steps**

1. Write the use case as a handler in Application:

   ```csharp
   // MyApp.Application/Orders/ApproveOrderHandler.cs
   using Microsoft.EntityFrameworkCore;
   using MyApp.Application.Common;
   using MyApp.Domain.Common;

   namespace MyApp.Application.Orders;

   public sealed class ApproveOrderHandler(IAppDbContext db, ICurrentUser user)
   {
       public async Task HandleAsync(Guid orderId, CancellationToken ct)
       {
           var order = await db.Orders.FirstOrDefaultAsync(o => o.Id == orderId, ct)
               ?? throw new NotFoundException("Order", orderId);

           order.Approve(approverIsManager: user.IsInRole(Roles.Manager));
           await db.SaveChangesAsync(ct);
       }
   }
   ```

2. Keep the endpoint to a few lines:

   ```csharp
   // MyApp.Api/Features/Orders/OrderEndpoints.cs (excerpt)
   group.MapPost("/{id:guid}/approve", async (Guid id, ApproveOrderHandler handler, CancellationToken ct) =>
   {
       await handler.HandleAsync(id, ct);
       return TypedResults.NoContent();
   })
   .RequireAuthorization(Policies.CanApproveOrders);
   ```

3. Let the global exception handler ([05](05-api-design.md)) turn `NotFoundException` → `404`, `DomainRuleException` → `422`, `DbUpdateConcurrencyException` → `409`. Endpoints then contain no `try/catch`.

> **MediatR?** Optional. Plain handler classes, as above, are enough for most APIs and add no dependency. MediatR also requires a commercial licence for some uses since 2025, so check before adopting it.

**Verify:** No endpoint file contains `DbContext`, `SaveChangesAsync`, or `if` statements about business rules.

---

## 5. Organize by feature (Should)

**Why:** With folders like `Controllers/`, `Services/` and `Dtos/`, one feature is spread across five folders. Grouping by feature keeps everything you change together in one place.

**Steps**

1. Use this structure in Api and Application:

   ```
   MyApp.Api/
     Features/
       Orders/
         OrderEndpoints.cs
       Auth/
         AuthEndpoints.cs
     Extensions/
     Program.cs

   MyApp.Application/
     Orders/
       CreateOrderHandler.cs
       CreateOrderRequest.cs
       CreateOrderValidator.cs
       ApproveOrderHandler.cs
       GetOrdersHandler.cs
       OrderDto.cs
     Common/
   ```

2. Give each feature one `Map...Endpoints` extension method:

   ```csharp
   public static class OrderEndpoints
   {
       public static IEndpointRouteBuilder MapOrderEndpoints(this IEndpointRouteBuilder app)
       {
           var group = app.MapGroup("/orders").WithTags("Orders");
           group.MapGet("/", GetOrders);
           group.MapPost("/", CreateOrder);
           // ...
           return app;
       }
   }
   ```

**Verify:** Deleting a feature means deleting two folders and one `Map...` line.

---

## 6. `Directory.Build.props` (Should)

**Why:** It applies the same compiler rules to every project. Nullable warnings catch most `NullReferenceException`s at compile time, but only if warnings can't be ignored.

**Steps**

1. Create `Directory.Build.props` in the solution root (next to the solution file):

   ```xml
   <Project>
     <PropertyGroup>
       <TargetFramework>net10.0</TargetFramework>
       <Nullable>enable</Nullable>
       <ImplicitUsings>enable</ImplicitUsings>
       <TreatWarningsAsErrors>true</TreatWarningsAsErrors>
       <AnalysisLevel>latest-recommended</AnalysisLevel>
       <EnforceCodeStyleInBuild>true</EnforceCodeStyleInBuild>
       <GenerateDocumentationFile>true</GenerateDocumentationFile>
       <NoWarn>$(NoWarn);CS1591</NoWarn> <!-- don't require XML docs on every member -->
     </PropertyGroup>
   </Project>
   ```

2. Remove the now-duplicated `TargetFramework`, `Nullable` and `ImplicitUsings` lines from each `.csproj`.

3. Add an `.editorconfig` for code style (`dotnet new editorconfig`) and tune severities there.

**Verify:** Write `string s = null;` in any project. The build must fail.

---

## 7. Central package versions (Should)

**Why:** Without it, `Api` ends up on EF Core 10.0.1 and `Infrastructure` on 10.0.0, which causes runtime `MissingMethodException`s.

**Steps**

1. Create `Directory.Packages.props` in the solution root:

   ```xml
   <Project>
     <PropertyGroup>
       <ManagePackageVersionsCentrally>true</ManagePackageVersionsCentrally>
     </PropertyGroup>
     <ItemGroup>
       <!-- Versions are examples; use the latest from nuget.org -->
       <PackageVersion Include="Microsoft.EntityFrameworkCore.SqlServer" Version="10.0.0" />
       <PackageVersion Include="Microsoft.EntityFrameworkCore.Design" Version="10.0.0" />
       <PackageVersion Include="Microsoft.AspNetCore.Identity.EntityFrameworkCore" Version="10.0.0" />
       <PackageVersion Include="Microsoft.AspNetCore.OpenApi" Version="10.0.0" />
       <PackageVersion Include="FluentValidation.DependencyInjectionExtensions" Version="12.0.0" />
       <PackageVersion Include="Serilog.AspNetCore" Version="9.0.0" />
     </ItemGroup>
   </Project>
   ```

2. In each `.csproj`, remove the `Version` attribute:

   ```xml
   <PackageReference Include="Microsoft.EntityFrameworkCore.SqlServer" />
   ```

3. Upgrade a package once, for the whole solution, by editing the one line in `Directory.Packages.props`.

**Verify:** `dotnet restore` succeeds, and searching all `.csproj` files for `Version=` returns no `PackageReference` lines.

---

## 8. Architecture tests (Later)

**Why:** Layer rules decay quietly. Someone adds `using Microsoft.EntityFrameworkCore` to the Domain "just once." A test catches it on the pull request.

**Steps**

1. Add the package to the unit test project:

   ```bash
   dotnet add tests/MyApp.UnitTests package NetArchTest.Rules
   ```

2. Write the rules:

   ```csharp
   using NetArchTest.Rules;

   public class ArchitectureTests
   {
       private static readonly System.Reflection.Assembly Domain = typeof(MyApp.Domain.Orders.Order).Assembly;
       private static readonly System.Reflection.Assembly Application = typeof(MyApp.Application.DependencyInjection).Assembly;

       [Fact]
       public void Domain_has_no_framework_dependencies()
       {
           var result = Types.InAssembly(Domain).ShouldNot()
               .HaveDependencyOnAny("Microsoft.EntityFrameworkCore", "Microsoft.AspNetCore", "MyApp.Application", "MyApp.Infrastructure")
               .GetResult();

           Assert.True(result.IsSuccessful, string.Join(", ", result.FailingTypeNames ?? []));
       }

       [Fact]
       public void Application_does_not_depend_on_Infrastructure_or_Web()
       {
           var result = Types.InAssembly(Application).ShouldNot()
               .HaveDependencyOnAny("MyApp.Infrastructure", "MyApp.Api", "Microsoft.AspNetCore")
               .GetResult();

           Assert.True(result.IsSuccessful, string.Join(", ", result.FailingTypeNames ?? []));
       }
   }
   ```

**Verify:** Add `using Microsoft.AspNetCore.Http;` plus a usage to a Domain class. The test must fail.
