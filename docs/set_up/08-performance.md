# 08 · Performance

Measure before optimizing. In business APIs, most slowness comes from database queries, not from C# code.

## Checklist

- [ ] **Must**: Async all the way; no `.Result` or `.Wait()`
- [ ] **Must**: Select only needed columns; avoid N+1 queries
- [ ] **Must**: Response compression for JSON (in the app or at the reverse proxy)
- [ ] **Should**: Caching for read-heavy, rarely changing data (`HybridCache`; output caching for anonymous endpoints)
- [ ] **Should**: Log slow queries and review them weekly
- [ ] **Should**: Load test key endpoints before go-live
- [ ] **Later**: Distributed cache (Redis) once there is more than one API instance

---

## `AddAppPerformance()` at a glance

```csharp
// MyApp.Api/Extensions/PerformanceExtensions.cs
public static class PerformanceExtensions
{
    public static IServiceCollection AddAppPerformance(this IServiceCollection services)
    {
        services.AddResponseCompression(o =>                       // §3
        {
            o.EnableForHttps = true;
            o.Providers.Add<BrotliCompressionProvider>();
            o.Providers.Add<GzipCompressionProvider>();
            o.MimeTypes = ResponseCompressionDefaults.MimeTypes.Concat(["application/problem+json"]);
        });
        services.Configure<BrotliCompressionProviderOptions>(o => o.Level = CompressionLevel.Fastest);
        services.Configure<GzipCompressionProviderOptions>(o => o.Level = CompressionLevel.Fastest);

        services.AddHybridCache(o => o.DefaultEntryOptions = new HybridCacheEntryOptions   // §4
        {
            Expiration = TimeSpan.FromMinutes(10),
            LocalCacheExpiration = TimeSpan.FromMinutes(5)
        });
        services.AddOutputCache();                                 // §4 (anonymous endpoints only)

        return services;
    }
}
```

---

## 1. Async all the way (Must)

**Why:** ASP.NET Core serves many requests with a small pool of threads. `.Result` and `.Wait()` block a thread while waiting for I/O. Under load the pool runs out ("thread pool starvation"): CPU is low, but every request becomes slow or times out.

**Steps**

1. Use `async`/`await` from the endpoint down to the database and HTTP calls. Use the `...Async` EF Core methods: `ToListAsync`, `FirstOrDefaultAsync`, `SaveChangesAsync`, `AnyAsync`, `CountAsync`.

2. Never block on async code:

   ```csharp
   // BAD
   var order = db.Orders.FirstOrDefaultAsync(o => o.Id == id).Result;
   http.GetAsync(url).Wait();

   // GOOD
   var order = await db.Orders.FirstOrDefaultAsync(o => o.Id == id, ct);
   await http.GetAsync(url, ct);
   ```

3. Never use `async void` (except event handlers). Exceptions in it crash the process.

4. `ConfigureAwait(false)` isn't needed in ASP.NET Core application code; there's no synchronization context.

5. CPU-heavy work (generating a large PDF or Excel export) belongs in a background job ([06](06-reliability.md) §6), not in the request.

**Verify:** Search: `grep -rnE "\.Result\b|\.Wait\(\)|GetAwaiter\(\)\.GetResult\(\)" src/` returns nothing. Under load, `dotnet-counters monitor -n MyApp.Api System.Runtime` shows a thread pool queue length near 0.

---

## 2. Select only what you need; avoid N+1 (Must)

**Why:** Loading whole entities with all their columns and children, then mapping to a 5-field DTO, moves 10–100× more data than needed. N+1 (one query for the list, then one query per row) turns 1 query into 501.

**Steps**

1. Project to DTOs in the query. EF generates SQL that selects only those columns ([04](04-data-persistence.md) §7):

   ```csharp
   var list = await db.Orders
       .Where(o => o.Status == OrderStatus.Submitted)
       .Select(o => new OrderListItemDto(o.Id, o.Number, o.Total, o.Status.ToString(), o.CreatedAt))
       .ToListAsync(ct);
   ```

2. Spot N+1: a query inside a loop.

   ```csharp
   // BAD: one query per order
   foreach (var order in orders)
       order.CustomerName = (await db.Customers.FindAsync(order.CustomerId))!.Name;

   // GOOD: one query for all
   var ids = orders.Select(o => o.CustomerId).Distinct().ToList();
   var names = await db.Customers.Where(c => ids.Contains(c.Id))
       .ToDictionaryAsync(c => c.Id, c => c.Name, ct);

   // BETTER: let the projection join
   .Select(o => new OrderListItemDto(o.Id, o.Number, o.Customer.Name, ...))
   ```

3. When you `Include` more than one collection, rows multiply (a "cartesian explosion"). Use split queries:

   ```csharp
   var order = await db.Orders
       .Include(o => o.Lines)
       .Include(o => o.Attachments)
       .AsSplitQuery()
       .FirstOrDefaultAsync(o => o.Id == id, ct);
   ```

4. Make EF Core warn you about that during development:

   ```csharp
   o.ConfigureWarnings(w => w.Throw(RelationalEventId.MultipleCollectionIncludeWarning));
   ```

5. For bulk changes, use set-based updates instead of loading rows (remember they skip interceptors, [04](04-data-persistence.md) §5):

   ```csharp
   await db.Orders.Where(o => o.Status == OrderStatus.Draft && o.CreatedAt < cutoff)
       .ExecuteUpdateAsync(s => s.SetProperty(o => o.Status, OrderStatus.Expired), ct);
   ```

**Verify:** With EF command logging on in Development, each list endpoint produces 1–2 SQL statements regardless of page size.

---

## 3. Response compression (Must)

**Why:** JSON compresses very well (often to 10–20% of its size). That matters for large lists and for users on slow factory or mobile networks.

**Steps**

1. Decide **where** to compress. If a reverse proxy sits in front (Nginx, IIS, a cloud load balancer), let it compress and skip this in the app. That's faster and keeps CPU work off the app:

   ```nginx
   gzip on;
   gzip_types application/json application/problem+json;
   gzip_min_length 1024;
   ```

2. Otherwise, use the app middleware. It's registered in `AddAppPerformance()` above, and placed early in the pipeline ([00](00-program-cs-reference.md)):

   ```csharp
   app.UseResponseCompression();
   ```

   `CompressionLevel.Fastest` gives most of the size reduction for a fraction of the CPU cost.

3. Security note: compressing HTTPS responses that contain both a secret and attacker-controlled input can enable the BREACH attack. JSON APIs rarely mix the two. The antiforgery-token endpoint returns a secret but no user input, so the risk is low. If you prefer to be strict, exclude that endpoint from compression.

**Verify:** `curl -s -H "Accept-Encoding: br" -D - https://localhost:5001/api/orders -o /dev/null` (with a session cookie) shows `Content-Encoding: br`.

---

## 4. Caching (Should)

**Why:** Data like item categories, units of measure, warehouse lists or exchange rates is read on almost every screen but changes rarely. Reading it from memory instead of the database removes most of that load.

**Two tools, two jobs**

| Tool | Caches | Works for logged-in users? |
|---|---|---|
| **`HybridCache`** | Data inside your code (a list, a DTO) | Yes: you control the key |
| **Output caching** | Whole HTTP responses | No, by default: responses to authenticated requests aren't cached |

Since almost every endpoint in this API requires login, `HybridCache` is the main tool. Use output caching only for anonymous endpoints.

**Steps: `HybridCache`**

1. Install:

   ```bash
   dotnet add src/MyApp.Application package Microsoft.Extensions.Caching.Hybrid
   ```

2. Use it in a handler:

   ```csharp
   public sealed class GetCategoriesHandler(IAppDbContext db, HybridCache cache)
   {
       public ValueTask<List<CategoryDto>> HandleAsync(CancellationToken ct) =>
           cache.GetOrCreateAsync(
               "categories:all",
               async token => await db.Categories
                   .OrderBy(c => c.Name)
                   .Select(c => new CategoryDto(c.Id, c.Name))
                   .ToListAsync(token),
               tags: ["categories"],
               cancellationToken: ct);
   }
   ```

   If 100 requests miss the cache at the same moment, `HybridCache` runs the factory once and the others wait for its result (stampede protection).

3. Invalidate when the data changes:

   ```csharp
   public sealed class UpdateCategoryHandler(IAppDbContext db, HybridCache cache)
   {
       public async Task HandleAsync(Guid id, UpdateCategoryRequest req, CancellationToken ct)
       {
           // ... update and SaveChangesAsync
           await cache.RemoveByTagAsync("categories", ct);
       }
   }
   ```

4. Rules:
   - Include everything the result depends on in the key: `$"orders:summary:{branchId}:{date:yyyy-MM-dd}"`.
   - Never cache one user's data under a key another user could hit. Add the user or branch to the key, or don't cache it.
   - Cache DTOs, not tracked EF entities.
   - Pick expirations by how stale the data may be: categories 10 minutes, stock levels maybe not at all.

**Steps: output caching (anonymous endpoints)**

```csharp
app.MapGet("/api/public/units", GetUnits)
   .AllowAnonymous()
   .CacheOutput(p => p.Expire(TimeSpan.FromMinutes(30)).Tag("units"));

// after a change: await outputCacheStore.EvictByTagAsync("units", ct);
```

**Verify:** Call the categories endpoint twice. SQL logging shows a query only for the first call. Update a category: the next call queries again.

---

## 5. Log slow queries (Should)

**Why:** Slow queries appear gradually as tables grow. Catching them in logs lets you add an index before users complain.

**Steps**

1. Add an EF Core command interceptor:

   ```csharp
   // MyApp.Infrastructure/Persistence/SlowQueryInterceptor.cs
   public sealed class SlowQueryInterceptor(ILogger<SlowQueryInterceptor> log) : DbCommandInterceptor
   {
       private static readonly TimeSpan Threshold = TimeSpan.FromMilliseconds(500);

       public override ValueTask<DbDataReader> ReaderExecutedAsync(
           DbCommand command, CommandExecutedEventData e, DbDataReader result, CancellationToken ct = default)
       {
           Check(command, e);
           return base.ReaderExecutedAsync(command, e, result, ct);
       }

       public override ValueTask<int> NonQueryExecutedAsync(
           DbCommand command, CommandExecutedEventData e, int result, CancellationToken ct = default)
       {
           Check(command, e);
           return base.NonQueryExecutedAsync(command, e, result, ct);
       }

       private void Check(DbCommand command, CommandExecutedEventData e)
       {
           if (e.Duration > Threshold)
               log.LogWarning("Slow query ({DurationMs} ms): {CommandText}",
                   (int)e.Duration.TotalMilliseconds, command.CommandText);   // parameter values aren't included
       }
   }
   ```

2. Register it alongside the audit interceptor:

   ```csharp
   services.AddSingleton<SlowQueryInterceptor>();
   services.AddDbContext<AppDbContext>((sp, o) => o
       .UseSqlServer(cs, /* ... */)
       .AddInterceptors(
           sp.GetRequiredService<AuditInterceptor>(),
           sp.GetRequiredService<SlowQueryInterceptor>()));
   ```

3. Use the database's own tools as well, since they see queries from every app and give execution plans:
   - **SQL Server:** enable Query Store; check "Top Resource Consuming Queries" weekly
   - **PostgreSQL:** enable `pg_stat_statements`; set `log_min_duration_statement = 500`

4. Make it a routine: a weekly 15-minute look at the slowest queries, with an index or query fix ticket for anything above the threshold.

**Verify:** Add a `WAITFOR DELAY '00:00:01'` query on Development. A "Slow query" warning appears with the SQL text.

---

## 6. Load test before go-live (Should)

**Why:** You find out how many users the system handles, and where it breaks, before real users do. Typical first findings: a missing index, connection pool exhaustion, thread pool starvation.

**Steps**

1. Pick 3–5 key flows: log in, open the order list, open one order, create an order.
2. Set targets **before** testing, e.g. at 50 concurrent users: p95 < 300 ms for reads, p95 < 800 ms for writes, error rate < 1%.
3. Write a k6 script (install from k6.io):

   ```js
   // load/orders.js
   import http from "k6/http";
   import { check, sleep } from "k6";

   export const options = {
     stages: [
       { duration: "1m", target: 20 },   // ramp up
       { duration: "3m", target: 50 },   // hold
       { duration: "1m", target: 0 },    // ramp down
     ],
     thresholds: {
       http_req_failed: ["rate<0.01"],
       "http_req_duration{name:list}": ["p(95)<300"],
     },
   };

   const BASE = __ENV.BASE_URL;
   let csrf = "";

   function refreshCsrf() {
     csrf = http.get(`${BASE}/api/auth/antiforgery`).json("token");
   }

   export default function () {
     if (__ITER === 0) {                         // each virtual user logs in once; k6 keeps its cookies
       refreshCsrf();
       const res = http.post(`${BASE}/api/auth/login`,
         JSON.stringify({ email: `loadtest${__VU}@myapp.example`, password: __ENV.LOADTEST_PASSWORD, rememberMe: false }),
         { headers: { "Content-Type": "application/json", "X-XSRF-TOKEN": csrf } });
       check(res, { "logged in": (r) => r.status === 204 });
       refreshCsrf();                            // token is bound to the user after login
     }

     const list = http.get(`${BASE}/api/orders?page=1&pageSize=20`, { tags: { name: "list" } });
     check(list, { "list 200": (r) => r.status === 200 });
     sleep(1);
   }
   ```

4. Run it against **staging** with production-like data volume (never production), with test users created for the purpose:

   ```bash
   k6 run -e BASE_URL=https://staging-api.myapp.example -e LOADTEST_PASSWORD=... load/orders.js
   ```

   Raise the auth rate limit for the load-test client's IP on staging, or the login step hits `429` ([03](03-security.md) §17).

5. While it runs, watch the traces ([07](07-observability.md) §7), DB CPU and `dotnet-counters`. Fix the biggest bottleneck, run again, repeat.

6. Keep the script in the repository and re-run it before major releases.

**Verify:** k6 ends with all thresholds green, and the result summary is saved with the release notes.

---

## 7. Distributed cache with Redis (Later)

**Why:** With several API instances, each has its own memory cache. After an update, instance A clears its cache while B and C keep serving stale data. A shared cache also survives restarts.

**Steps**

1. Run Redis (managed, or a container with a password and persistence configured).

2. Install and register it. `HybridCache` automatically uses any registered `IDistributedCache` as its second level:

   ```bash
   dotnet add src/MyApp.Api package Microsoft.Extensions.Caching.StackExchangeRedis
   ```

   ```csharp
   services.AddStackExchangeRedisCache(o =>
   {
       o.Configuration = config.GetConnectionString("Redis");
       o.InstanceName = "myapp:";
   });
   ```

   Code using `HybridCache` doesn't change: reads check local memory, then Redis, then the database.

3. Tag invalidation (`RemoveByTagAsync`) and local-memory copies on other instances: local entries expire after `LocalCacheExpiration` (5 minutes above). Keep that short for data where cross-instance staleness matters.

4. Redis can also hold Data Protection keys ([02](02-configuration-secrets.md) §5) and the output cache (`AddStackExchangeRedisOutputCache`).

5. Treat Redis as optional: if it's down, the app should still work (slower), not fail. Test that.

**Verify:** With two instances behind the load balancer, update a category via instance A. Instance B serves the new value at the latest once its local copy expires (5 minutes here). Restart both instances: the first request after restart is served from Redis, not the database.
