# 05 · API Design

Every response has a predictable shape, including errors. The frontend team should be able to guess how a new endpoint behaves before reading its docs.

## Checklist

- [ ] **Must**: Errors as RFC 9457 ProblemDetails; never leak stack traces in production
- [ ] **Must**: Validation errors return `400` with per-field messages
- [ ] **Must**: Correct status codes: `201` + `Location`, `204`, `404`, `409`, `422`
- [ ] **Must**: Pagination on every list endpoint; never return unbounded lists
- [ ] **Must**: DTOs for input and output; entities never serialized directly
- [ ] **Must**: OpenAPI document with Scalar or Swagger UI in dev and staging
- [ ] **Should**: Consistent naming for routes, query parameters and JSON
- [ ] **Should**: Filtering and sorting through query parameters with an allowlist of fields
- [ ] **Later**: API versioning once clients you don't deploy yourself depend on the API

---

## `AddAppApi()` at a glance

```csharp
// MyApp.Api/Extensions/ApiExtensions.cs
public static class ApiExtensions
{
    public static IServiceCollection AddAppApi(this IServiceCollection services)
    {
        services.AddProblemDetails(o => o.CustomizeProblemDetails = ctx =>
        {
            ctx.ProblemDetails.Instance = $"{ctx.HttpContext.Request.Method} {ctx.HttpContext.Request.Path}";
            ctx.ProblemDetails.Extensions["traceId"] = Activity.Current?.Id ?? ctx.HttpContext.TraceIdentifier;
        });                                                          // §1
        services.AddExceptionHandler<GlobalExceptionHandler>();      // §1

        services.ConfigureHttpJsonOptions(o =>
            o.SerializerOptions.Converters.Add(new JsonStringEnumConverter()));   // §7

        services.AddOpenApi();                                       // §6
        return services;
    }
}
```

---

## 1. ProblemDetails for every error (Must)

**Why:** If one endpoint returns `{ "error": "..." }`, another plain text, and a crash returns an HTML stack trace, the frontend needs special handling everywhere. A stack trace also tells attackers your library versions, file paths and SQL.

**Steps**

1. Define the exceptions that carry an HTTP meaning, in Application:

   ```csharp
   // MyApp.Application/Common/Exceptions.cs
   public sealed class NotFoundException(string entity, object key)
       : Exception($"{entity} '{key}' was not found.");

   public sealed class ConflictException(string message) : Exception(message);
   ```

   `DomainRuleException` lives in Domain ([01](01-architecture.md) §1).

2. Write one handler that maps exceptions to status codes:

   ```csharp
   // MyApp.Api/Errors/GlobalExceptionHandler.cs
   public sealed class GlobalExceptionHandler(
       IProblemDetailsService problemDetails, ILogger<GlobalExceptionHandler> log) : IExceptionHandler
   {
       public async ValueTask<bool> TryHandleAsync(HttpContext ctx, Exception ex, CancellationToken ct)
       {
           if (ex is OperationCanceledException && ctx.RequestAborted.IsCancellationRequested)
           {
               // The client went away; nothing to answer, nothing to alert on.
               log.LogInformation("Request cancelled by client");
               return true;
           }

           var (status, title) = ex switch
           {
               NotFoundException            => (StatusCodes.Status404NotFound, "Not found"),
               ConflictException            => (StatusCodes.Status409Conflict, "Conflict"),
               DbUpdateConcurrencyException => (StatusCodes.Status409Conflict, "The record was changed by someone else. Reload and try again."),
               DomainRuleException          => (StatusCodes.Status422UnprocessableEntity, "Business rule violated"),
               _                            => (StatusCodes.Status500InternalServerError, "An unexpected error occurred")
           };

           if (status >= 500) log.LogError(ex, "Unhandled exception");
           else log.LogWarning("Handled {ExceptionType}: {Message}", ex.GetType().Name, ex.Message);

           ctx.Response.StatusCode = status;
           return await problemDetails.TryWriteAsync(new ProblemDetailsContext
           {
               HttpContext = ctx,
               Exception = ex,
               ProblemDetails = new ProblemDetails
               {
                   Status = status,
                   Title = title,
                   Detail = status < 500 ? ex.Message : null   // never expose internals on 500
               }
           });
       }
   }
   ```

3. Register (see `AddAppApi()` above) and add the middleware first in the pipeline:

   ```csharp
   app.UseExceptionHandler();
   app.UseStatusCodePages();   // empty 404/405 responses also get a ProblemDetails body
   ```

4. Error responses now look like this:

   ```json
   {
     "type": "https://tools.ietf.org/html/rfc9110#section-15.5.21",
     "title": "Business rule violated",
     "status": 422,
     "detail": "Orders above 50,000,000 IDR need a manager.",
     "instance": "POST /api/orders/0193.../approve",
     "traceId": "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01"
   }
   ```

   Users can quote the `traceId` to support, and you find the exact log lines with it ([07](07-observability.md) §2).

**Verify:** Add a test endpoint that throws `new Exception("secret details")`. In Production mode the response is a `500` ProblemDetails **without** "secret details"; the log contains the full stack trace.

---

## 2. Validation errors: 400 with per-field messages (Must)

**Why:** "Bad request" alone doesn't tell the user which field to fix. Per-field errors let the frontend highlight the exact input.

**Steps**

1. Install FluentValidation and register validators (done in `AddApplication()`, [01](01-architecture.md) §2):

   ```bash
   dotnet add src/MyApp.Application package FluentValidation.DependencyInjectionExtensions
   ```

2. Write a validator next to its request ([03](03-security.md) §15 lists the security rules):

   ```csharp
   public sealed record CreateOrderRequest(string CustomerCode, string? Notes, List<CreateOrderLine> Lines);
   public sealed record CreateOrderLine(Guid ItemId, int Quantity, decimal UnitPrice);

   public sealed class CreateOrderValidator : AbstractValidator<CreateOrderRequest>
   {
       public CreateOrderValidator()
       {
           RuleFor(x => x.CustomerCode).NotEmpty().MaximumLength(20);
           RuleFor(x => x.Notes).MaximumLength(1000);
           RuleFor(x => x.Lines).NotEmpty().Must(l => l.Count <= 200).WithMessage("At most 200 lines.");
       }
   }
   ```

3. Add a reusable endpoint filter that runs the validator before the handler:

   ```csharp
   // MyApp.Api/Validation/ValidationFilter.cs
   public sealed class ValidationFilter<T> : IEndpointFilter where T : class
   {
       public async ValueTask<object?> InvokeAsync(EndpointFilterInvocationContext ctx, EndpointFilterDelegate next)
       {
           var validator = ctx.HttpContext.RequestServices.GetService<IValidator<T>>();
           var argument = ctx.Arguments.OfType<T>().FirstOrDefault();

           if (validator is not null && argument is not null)
           {
               var result = await validator.ValidateAsync(argument, ctx.HttpContext.RequestAborted);
               if (!result.IsValid)
                   return TypedResults.ValidationProblem(result.ToDictionary());
           }

           return await next(ctx);
       }
   }

   public static class ValidationExtensions
   {
       public static RouteHandlerBuilder WithValidation<T>(this RouteHandlerBuilder builder) where T : class =>
           builder.AddEndpointFilter<ValidationFilter<T>>().ProducesValidationProblem();
   }
   ```

4. Attach it to each endpoint that takes a body:

   ```csharp
   orders.MapPost("/", CreateOrder).WithValidation<CreateOrderRequest>();
   ```

   Controllers: use the same validators and call them in an action filter, or validate in the handler.

5. The response:

   ```json
   {
     "title": "One or more validation errors occurred.",
     "status": 400,
     "errors": {
       "CustomerCode": ["'Customer Code' must not be empty."],
       "Lines": ["At most 200 lines."]
     }
   }
   ```

> **Simple DataAnnotations alternative:** .NET 10 can validate minimal API parameters with `[Required]`, `[MaxLength]` etc. after `builder.Services.AddValidation();`. FluentValidation is still the better fit for rules that depend on several fields.

**Verify:** `POST /api/orders` with `{}` returns `400` with an `errors` object listing each invalid field.

---

## 3. Correct status codes (Must)

**Why:** Status codes drive client behaviour: retry on `503`, re-login on `401`, show field errors on `400`, reload on `409`. Returning `200` with `{ "success": false }` breaks all of that.

**Reference**

| Situation | Code | Minimal API result |
|---|---|---|
| Read OK | `200` | `TypedResults.Ok(dto)` |
| Created | `201` + `Location` header | `TypedResults.Created($"/api/orders/{id}", dto)` |
| Updated/deleted/action done, nothing to return | `204` | `TypedResults.NoContent()` |
| Malformed input / validation failed | `400` | `TypedResults.ValidationProblem(...)` |
| Not logged in | `401` | (auth middleware) |
| Logged in but not allowed | `403` | (auth middleware) / `TypedResults.Forbid()` |
| Not found | `404` | `TypedResults.NotFound()` / `NotFoundException` |
| Version conflict / duplicate | `409` | `ConflictException` / `DbUpdateConcurrencyException` |
| Valid input, but a business rule says no | `422` | `DomainRuleException` |
| Too many requests | `429` | (rate limiter) |
| Bug | `500` | (exception handler) |
| Dependency down | `503` | health checks / resilience |

**Steps: a complete feature file**

```csharp
// MyApp.Api/Features/Orders/OrderEndpoints.cs
public static class OrderEndpoints
{
    public static IEndpointRouteBuilder MapOrderEndpoints(this IEndpointRouteBuilder app)
    {
        var orders = app.MapGroup("/orders")
            .WithTags("Orders")
            .RequireAuthorization(Policies.CanViewOrders);

        orders.MapGet("/", GetOrders).WithName("GetOrders");
        orders.MapGet("/{id:guid}", GetOrder).WithName("GetOrder");
        orders.MapPost("/", CreateOrder)
            .WithValidation<CreateOrderRequest>()
            .RequireAuthorization(Policies.CanEditOrders);
        orders.MapPost("/{id:guid}/approve", ApproveOrder)
            .RequireAuthorization(Policies.CanApproveOrders);
        orders.MapDelete("/{id:guid}", DeleteOrder)
            .RequireAuthorization(Policies.CanEditOrders);

        return app;
    }

    private static async Task<Ok<PagedResult<OrderListItemDto>>> GetOrders(
        [AsParameters] OrderQuery query, GetOrdersHandler handler, CancellationToken ct) =>
        TypedResults.Ok(await handler.HandleAsync(query, ct));

    private static async Task<Results<Ok<OrderDto>, NotFound>> GetOrder(
        Guid id, GetOrderHandler handler, CancellationToken ct) =>
        await handler.HandleAsync(id, ct) is { } dto ? TypedResults.Ok(dto) : TypedResults.NotFound();

    private static async Task<Created<OrderDto>> CreateOrder(
        CreateOrderRequest req, CreateOrderHandler handler, CancellationToken ct)
    {
        var dto = await handler.HandleAsync(req, ct);
        return TypedResults.Created($"/api/orders/{dto.Id}", dto);
    }

    private static async Task<NoContent> ApproveOrder(Guid id, ApproveOrderHandler handler, CancellationToken ct)
    {
        await handler.HandleAsync(id, ct);   // throws NotFound/DomainRule exceptions → 404/422
        return TypedResults.NoContent();
    }

    private static async Task<NoContent> DeleteOrder(Guid id, DeleteOrderHandler handler, CancellationToken ct)
    {
        await handler.HandleAsync(id, ct);
        return TypedResults.NoContent();
    }
}
```

Typed results (`Results<Ok<OrderDto>, NotFound>`) also tell OpenAPI exactly which responses each endpoint can return.

**Verify:** In the OpenAPI UI, every endpoint lists its real response codes, and none returns `200` for a failure.

---

## 4. Pagination on every list endpoint (Must)

**Why:** `GET /orders` returning all rows works with 100 test rows. With 500,000 production rows it times out, uses gigabytes of memory, and freezes the browser.

**Steps**

1. Shared request and response types:

   ```csharp
   // MyApp.Application/Common/Paging.cs
   public record PageRequest(int Page = 1, int PageSize = 20)
   {
       public const int MaxPageSize = 100;
       public int SafePage => Math.Max(1, Page);
       public int SafePageSize => Math.Clamp(PageSize, 1, MaxPageSize);
   }

   public sealed record PagedResult<T>(IReadOnlyList<T> Items, int Page, int PageSize, int TotalCount)
   {
       public int TotalPages => (int)Math.Ceiling(TotalCount / (double)PageSize);
   }

   public static class PagingExtensions
   {
       public static async Task<PagedResult<T>> ToPagedAsync<T>(
           this IQueryable<T> query, PageRequest p, CancellationToken ct)
       {
           var total = await query.CountAsync(ct);
           var items = await query.Skip((p.SafePage - 1) * p.SafePageSize).Take(p.SafePageSize).ToListAsync(ct);
           return new PagedResult<T>(items, p.SafePage, p.SafePageSize, total);
       }
   }
   ```

2. Use it in handlers. Always sort before paging, or pages overlap randomly:

   ```csharp
   return await db.Orders
       .OrderByDescending(o => o.CreatedAt).ThenBy(o => o.Id)   // stable order
       .Select(o => new OrderListItemDto(o.Id, o.Number, o.Total, o.Status.ToString(), o.CreatedAt))
       .ToPagedAsync(query, ct);
   ```

3. Bind from the query string with `[AsParameters]` (see §3): `GET /api/orders?page=2&pageSize=50`.

4. For very large tables or infinite scroll, use **keyset (cursor) pagination**. It stays fast on page 10,000 because it doesn't skip rows:

   ```csharp
   // GET /api/orders?after=2026-12-01T08:00:00Z&afterId=...&pageSize=50
   var items = await db.Orders
       .Where(o => o.CreatedAt < after || (o.CreatedAt == after && o.Id.CompareTo(afterId) < 0))
       .OrderByDescending(o => o.CreatedAt).ThenByDescending(o => o.Id)
       .Take(pageSize)
       .ToListAsync(ct);
   ```

**Verify:** `GET /api/orders?pageSize=100000` returns at most 100 items.

---

## 5. DTOs for input and output (Must)

**Why:** Serializing entities directly leaks internal fields (password hashes on users, cost prices), creates circular-reference errors, and couples your database schema to your public contract. Binding input to entities allows mass assignment ([03](03-security.md) §15).

**Steps**

1. Use `record` types per use case. Input records contain only what the client may set; output records only what it may see:

   ```csharp
   public sealed record OrderListItemDto(Guid Id, string Number, decimal Total, string Status, DateTimeOffset CreatedAt);

   public sealed record OrderDto(
       Guid Id, string Number, decimal Total, string Status,
       string CreatedBy, DateTimeOffset CreatedAt, string RowVersion,
       IReadOnlyList<OrderLineDto> Lines);
   ```

2. Map by hand in LINQ projections (fast, translated to SQL, compile-time checked):

   ```csharp
   public sealed class GetOrderHandler(IAppDbContext db)
   {
       public Task<OrderDto?> HandleAsync(Guid id, CancellationToken ct) =>
           db.Orders.Where(o => o.Id == id)
               .Select(o => new OrderDto(
                   o.Id, o.Number, o.Total, o.Status.ToString(),
                   o.CreatedBy, o.CreatedAt, Convert.ToBase64String(o.RowVersion),
                   o.Lines.Select(l => new OrderLineDto(l.ItemId, l.Quantity, l.UnitPrice)).ToList()))
               .FirstOrDefaultAsync(ct);
   }
   ```

   If `Convert.ToBase64String` can't be translated by your provider, select `o.RowVersion` and convert after the query.

3. For many large mappings, a source-generated mapper such as **Mapperly** is fine. Avoid reflection-based mappers that hide errors until runtime. (AutoMapper also became commercially licensed in 2025.)

**Verify:** Search the endpoint files: no method returns a type from `MyApp.Domain`.

---

## 6. OpenAPI document + UI (Must)

**Why:** The frontend team needs an accurate, always-current contract. Generated docs can't drift from the code the way a wiki page does.

**Steps**

1. Install the packages:

   ```bash
   dotnet add src/MyApp.Api package Microsoft.AspNetCore.OpenApi
   dotnet add src/MyApp.Api package Scalar.AspNetCore
   ```

2. Register (`services.AddOpenApi()` in `AddAppApi()`) and map only outside production:

   ```csharp
   if (!app.Environment.IsProduction())
   {
       app.MapOpenApi().AllowAnonymous();                 // /openapi/v1.json
       app.MapScalarApiReference().AllowAnonymous();      // /scalar
   }
   ```

3. Describe endpoints with metadata:

   ```csharp
   orders.MapPost("/{id:guid}/approve", ApproveOrder)
       .WithName("ApproveOrder")
       .WithSummary("Approve a submitted order")
       .WithDescription("Orders above 50,000,000 IDR require the Manager role.")
       .ProducesProblem(StatusCodes.Status422UnprocessableEntity);
   ```

4. Generate the frontend's API client from the document instead of writing fetch calls by hand, e.g. `npx openapi-typescript https://localhost:5001/openapi/v1.json -o src/api/schema.d.ts`.

5. Optional: generate the document at build time so pull requests show contract changes as a diff:

   ```bash
   dotnet add src/MyApp.Api package Microsoft.Extensions.ApiDescription.Server
   ```

   The build writes `MyApp.Api.json` to the project's output folder. Commit a copy and compare it in CI to catch accidental breaking changes.

6. Trying cookie-protected endpoints in Scalar: log in through `POST /api/auth/login` in the same browser first. For `POST`/`PUT`/`DELETE`, add the `X-XSRF-TOKEN` header from `GET /api/auth/antiforgery`.

**Verify:** `/scalar` loads on staging and returns `404` on production.

---

## 7. Consistent naming (Should)

**Why:** When every endpoint follows the same pattern, clients and new team members can predict routes without asking.

**Conventions**

| Element | Convention | Example |
|---|---|---|
| Base path | `/api` | `/api/orders` |
| Collections | Plural nouns | `/api/orders`, `/api/stock-items` |
| Multi-word paths | kebab-case | `/api/purchase-orders` |
| One item | `/{id}` | `/api/orders/0193b1c2-...` |
| Child collections | Nested, one level deep | `/api/orders/{id}/lines` |
| Actions that aren't CRUD | `POST` to a verb sub-resource | `POST /api/orders/{id}/approve` |
| Query parameters | camelCase, same names everywhere | `page`, `pageSize`, `sort`, `q`, `status` |
| JSON properties | camelCase (ASP.NET Core default) | `createdAt`, `rowVersion` |
| Enums in JSON | Strings | `"status": "Submitted"` |
| Dates | ISO 8601 with offset | `"2026-12-08T06:00:00+00:00"` |
| IDs | GUIDs (v7 sorts by creation time) | `Guid.CreateVersion7()` |

**Steps**

1. Enable string enums (in `AddAppApi()`):

   ```csharp
   services.ConfigureHttpJsonOptions(o =>
       o.SerializerOptions.Converters.Add(new JsonStringEnumConverter()));
   ```

2. Write these conventions in the repository's `CONTRIBUTING.md` and check them in code review.

**Verify:** All paths in the OpenAPI document follow the table.

---

## 8. Filtering and sorting with an allowlist (Should)

**Why:** Users need "submitted orders from customer X, highest total first". Passing the sort column straight into a query invites injection and lets clients sort by unindexed columns that time out.

**Steps**

1. Define the query parameters:

   ```csharp
   public sealed record OrderQuery(
       int Page = 1, int PageSize = 20,
       string? Status = null,          // exact filter
       string? Q = null,               // free-text search on number/customer
       DateOnly? From = null, DateOnly? To = null,
       string? Sort = "-createdAt")    // "-" prefix = descending
       : PageRequest(Page, PageSize);
   ```

2. Map allowed sort keys to expressions:

   ```csharp
   private static readonly Dictionary<string, Expression<Func<Order, object>>> SortColumns =
       new(StringComparer.OrdinalIgnoreCase)
       {
           ["createdAt"] = o => o.CreatedAt,
           ["number"]    = o => o.Number,
           ["total"]     = o => o.Total,
       };
   ```

3. Apply filters and sorting in the handler:

   ```csharp
   public async Task<PagedResult<OrderListItemDto>> HandleAsync(OrderQuery q, CancellationToken ct)
   {
       var query = db.Orders.AsNoTracking();

       if (Enum.TryParse<OrderStatus>(q.Status, true, out var status))
           query = query.Where(o => o.Status == status);
       if (!string.IsNullOrWhiteSpace(q.Q))
           query = query.Where(o => o.Number.StartsWith(q.Q));        // parameterized; StartsWith can use an index
       if (q.From is { } from)
           query = query.Where(o => o.CreatedAt >= from.ToDateTime(TimeOnly.MinValue).ToUniversalTime());

       var desc = q.Sort?.StartsWith('-') == true;
       var key = q.Sort?.TrimStart('-') ?? "createdAt";
       if (!SortColumns.TryGetValue(key, out var sortExpr))
           throw new DomainRuleException($"Cannot sort by '{key}'. Allowed: {string.Join(", ", SortColumns.Keys)}.");

       query = desc ? query.OrderByDescending(sortExpr) : query.OrderBy(sortExpr);

       return await query
           .Select(o => new OrderListItemDto(o.Id, o.Number, o.Total, o.Status.ToString(), o.CreatedAt))
           .ToPagedAsync(q, ct);
   }
   ```

   Convert the `From`/`To` dates from the user's time zone to UTC if your users aren't in UTC ([04](04-data-persistence.md) §6).

4. Make sure every allowed sort/filter column has an index ([04](04-data-persistence.md) §9).

**Verify:** `GET /api/orders?sort=passwordHash` returns `422` with the list of allowed fields.

---

## 9. API versioning (Later)

**Why:** When only your own SPA calls the API, you deploy both together and don't need versions. Once mobile apps, other departments or partners depend on it, a breaking change needs a new version while the old one keeps working.

**What counts as breaking:** removing or renaming a field or endpoint, changing a field's type, adding a required input field, changing status codes. Adding optional fields or new endpoints is **not** breaking.

**Steps**

1. Install:

   ```bash
   dotnet add src/MyApp.Api package Asp.Versioning.Http
   dotnet add src/MyApp.Api package Asp.Versioning.Mvc.ApiExplorer
   ```

2. Configure URL-segment versioning:

   ```csharp
   services.AddApiVersioning(o =>
       {
           o.DefaultApiVersion = new ApiVersion(1);
           o.ReportApiVersions = true;                        // adds api-supported-versions header
           o.ApiVersionReader = new UrlSegmentApiVersionReader();
       })
       .AddApiExplorer(o =>
       {
           o.GroupNameFormat = "'v'V";
           o.SubstituteApiVersionInUrl = true;
       });
   ```

3. Map versioned groups:

   ```csharp
   var versions = app.NewApiVersionSet()
       .HasApiVersion(new ApiVersion(1))
       .HasApiVersion(new ApiVersion(2))
       .ReportApiVersions()
       .Build();

   var api = app.MapGroup("/api/v{version:apiVersion}").WithApiVersionSet(versions);

   api.MapGet("/orders", GetOrdersV1).MapToApiVersion(1);
   api.MapGet("/orders", GetOrdersV2).MapToApiVersion(2);
   ```

4. Deprecation policy: announce, mark the version deprecated (`.HasDeprecatedApiVersion(new ApiVersion(1))`), give clients a fixed period (e.g. 6 months), then remove it.

**Verify:** `GET /api/v1/orders` and `/api/v2/orders` both work, and responses carry an `api-supported-versions: 1, 2` header.
