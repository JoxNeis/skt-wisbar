# 06 · Reliability & Resilience

A failing dependency should slow one feature down, not take the whole API with it. Work that must happen should still happen after a crash or restart.

## Checklist

- [ ] **Must**: `CancellationToken` passed through every async call down to EF Core and `HttpClient`
- [ ] **Must**: Outgoing HTTP through `AddHttpClient()` + `AddStandardResilienceHandler()`
- [ ] **Must**: Database command timeout and connection retry configured
- [ ] **Must**: Graceful shutdown: background work stops on the host's cancellation token
- [ ] **Should**: Idempotency keys on create/payment-like POST endpoints
- [ ] **Should**: Background jobs in a real scheduler instead of fire-and-forget `Task.Run`
- [ ] **Should**: Outbox pattern when a DB write must also send a message or email reliably
- [ ] **Later**: Message broker for work that crosses services

---

## 1. Pass `CancellationToken` everywhere (Must)

**Why:** When a user closes the tab or a proxy times out, the server keeps running the expensive query for nobody. Under load, abandoned requests pile up and starve real ones.

**Steps**

1. Accept a `CancellationToken` in every endpoint. ASP.NET Core binds it to `HttpContext.RequestAborted` automatically:

   ```csharp
   orders.MapGet("/", async ([AsParameters] OrderQuery q, GetOrdersHandler h, CancellationToken ct) =>
       TypedResults.Ok(await h.HandleAsync(q, ct)));
   ```

2. Pass it down through every layer, to every async call that accepts one:

   ```csharp
   var items = await query.ToListAsync(ct);
   var response = await http.GetAsync(url, ct);
   await db.SaveChangesAsync(ct);
   ```

3. Make the compiler enforce it. In `.editorconfig`:

   ```ini
   # CA2016: Forward the CancellationToken parameter to methods that take one
   dotnet_diagnostic.CA2016.severity = error
   ```

4. Exception: a write that must finish once started (e.g. recording a payment that the bank already accepted) should use `CancellationToken.None`, so a disconnecting client can't leave it half-done.

5. Cancellations are not errors. The global exception handler ([05](05-api-design.md) §1) logs them at Information level and doesn't alert.

**Verify:** Call a slow endpoint with `curl --max-time 1`. The log shows the request was cancelled and the SQL query stopped, instead of running to completion.

---

## 2. Resilient outgoing HTTP (Must)

**Why:** `new HttpClient()` per call exhausts sockets under load. A single shared instance ignores DNS changes. And without timeouts and retries, one slow external service (an exchange-rate API, an SAP gateway, an email provider) holds your threads hostage.

**Steps**

1. Install the resilience package:

   ```bash
   dotnet add src/MyApp.Infrastructure package Microsoft.Extensions.Http.Resilience
   ```

2. Write a typed client that takes `HttpClient` in its constructor:

   ```csharp
   // MyApp.Infrastructure/ExchangeRates/ExchangeRateClient.cs
   public sealed class ExchangeRateClient(HttpClient http) : IExchangeRateClient
   {
       public async Task<decimal> GetRateAsync(string from, string to, CancellationToken ct)
       {
           var dto = await http.GetFromJsonAsync<RateDto>($"rates?from={from}&to={to}", ct)
               ?? throw new InvalidOperationException("Empty response from exchange-rate service.");
           return dto.Rate;
       }

       private sealed record RateDto(decimal Rate);
   }
   ```

3. Register it with the standard resilience pipeline:

   ```csharp
   services.AddHttpClient<IExchangeRateClient, ExchangeRateClient>(c =>
           c.BaseAddress = new Uri(config["ExchangeRates:BaseUrl"]!))
       .AddStandardResilienceHandler(o =>
       {
           o.AttemptTimeout.Timeout = TimeSpan.FromSeconds(5);        // per try
           o.TotalRequestTimeout.Timeout = TimeSpan.FromSeconds(20);  // all tries together
           o.Retry.MaxRetryAttempts = 3;                              // exponential backoff + jitter
           o.Retry.DisableForUnsafeHttpMethods();                     // don't retry POST/PUT/DELETE
       });
   ```

   The standard handler stacks: rate limiter → total timeout → retry → circuit breaker → per-attempt timeout. The circuit breaker stops calling a service that keeps failing, and gives it time to recover.

4. Only retry `POST` if the remote API supports idempotency keys (§5). Otherwise a retry can create the same record twice.

5. Decide what happens when the circuit is open: return cached data, a default, or a clear `503`. Don't let the exception surface as a `500`.

**Verify:** Point `ExchangeRates:BaseUrl` at a URL that hangs (e.g. a blackhole IP). The call fails after about 20 seconds total, the log shows 3 retries, and after repeated failures later calls fail immediately (circuit open).

---

## 3. Database timeouts and connection retry (Must)

**Why:** Databases have short blips: failovers, network hiccups, a deadlock victim. Without retries, each blip becomes a burst of `500`s. Without a command timeout, a runaway query holds a connection forever.

**Steps**

1. Configure both on the provider (SQL Server shown; Npgsql has the same methods):

   ```csharp
   services.AddDbContext<AppDbContext>((sp, o) => o
       .UseSqlServer(cs, sql => sql
           .CommandTimeout(30)                                        // seconds
           .EnableRetryOnFailure(
               maxRetryCount: 5,
               maxRetryDelay: TimeSpan.FromSeconds(10),
               errorNumbersToAdd: null))
       .AddInterceptors(sp.GetRequiredService<AuditInterceptor>()));
   ```

2. Tune the connection string:

   ```
   Server=db01;Database=MyApp;...;Connect Timeout=15;Max Pool Size=200;Application Name=MyApp.Api
   ```

   `Application Name` makes your app's sessions easy to find in the DBA's monitoring.

3. Explicit transactions must run inside the execution strategy, or EF throws ([04](04-data-persistence.md) §4):

   ```csharp
   await db.Database.CreateExecutionStrategy().ExecuteAsync(async () =>
   {
       await using var tx = await db.Database.BeginTransactionAsync(ct);
       // ...
       await tx.CommitAsync(ct);
   });
   ```

4. For long reports that legitimately take longer, raise the timeout for that query only:

   ```csharp
   db.Database.SetCommandTimeout(TimeSpan.FromMinutes(2));
   ```

**Verify:** Restart the database service while sending requests. Most requests succeed after a short delay instead of failing; logs show retry warnings.

---

## 4. Graceful shutdown (Must)

**Why:** Every deployment stops the old instance. If it's killed mid-request or mid-job, users get errors and jobs are left half-done.

**Steps**

1. Give the host time to finish in-flight work:

   ```csharp
   builder.Services.Configure<HostOptions>(o => o.ShutdownTimeout = TimeSpan.FromSeconds(30));
   ```

   The process manager must wait at least that long before killing the app: Kubernetes `terminationGracePeriodSeconds: 45`, `docker stop -t 45`, or the IIS application pool shutdown time limit.

2. Write background services to stop when the host's token is cancelled:

   ```csharp
   public sealed class StockSyncService(IServiceScopeFactory scopes, ILogger<StockSyncService> log) : BackgroundService
   {
       protected override async Task ExecuteAsync(CancellationToken stoppingToken)
       {
           using var timer = new PeriodicTimer(TimeSpan.FromMinutes(5));
           while (await timer.WaitForNextTickAsync(stoppingToken))
           {
               try
               {
                   await using var scope = scopes.CreateAsyncScope();
                   var sync = scope.ServiceProvider.GetRequiredService<StockSyncHandler>();
                   await sync.RunAsync(stoppingToken);
               }
               catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
               {
                   break;                                   // shutting down: stop quietly
               }
               catch (Exception ex)
               {
                   log.LogError(ex, "Stock sync failed");   // keep the loop alive for the next tick
               }
           }
       }
   }
   ```

   Without the inner `try/catch`, one exception stops the service for good. By default (.NET 6+) an unhandled exception in a `BackgroundService` also stops the whole host.

3. Stop receiving new traffic before stopping: make the readiness check fail once shutdown begins ([07](07-observability.md) §5), so the load balancer stops routing to this instance.

**Verify:** Start a long request, then stop the app (`Ctrl+C`). The request completes; the log shows "Application is shutting down" and then a clean exit.

---

## 5. Idempotency keys (Should)

**Why:** A user double-clicks "Submit", or the network drops after the server saved but before the response arrived, and the client retries. Without protection, you get two identical orders or two payments.

**How it works:** The client generates a unique key (a UUID) per logical action and sends it as an `Idempotency-Key` header. The server stores the key with the response. A repeat with the same key gets the stored response instead of running again.

**Steps**

1. Create the storage table:

   ```csharp
   public sealed class IdempotencyRecord
   {
       public string Key { get; set; } = default!;
       public string UserId { get; set; } = default!;
       public string RequestHash { get; set; } = default!;
       public int? StatusCode { get; set; }          // null = still processing
       public string? ResponseBody { get; set; }
       public DateTimeOffset CreatedAt { get; set; }
   }

   // configuration
   b.HasKey(r => new { r.UserId, r.Key });
   b.Property(r => r.Key).HasMaxLength(100);
   ```

2. Write an endpoint filter:

   ```csharp
   // TRequest = the endpoint's body type; only the body is hashed, not injected services
   public sealed class IdempotencyFilter<TRequest>(
       AppDbContext db, TimeProvider clock, IOptions<JsonOptions> json) : IEndpointFilter where TRequest : class
   {
       private JsonSerializerOptions JsonOpts => json.Value.SerializerOptions;   // same casing/enums as the API

       public async ValueTask<object?> InvokeAsync(EndpointFilterInvocationContext ctx, EndpointFilterDelegate next)
       {
           var http = ctx.HttpContext;
           var key = http.Request.Headers["Idempotency-Key"].ToString();
           if (string.IsNullOrWhiteSpace(key) || key.Length > 100)
               return TypedResults.Problem(statusCode: 400, title: "Idempotency-Key header is required.");

           var userId = http.User.FindFirstValue(ClaimTypes.NameIdentifier)!;
           var body = ctx.Arguments.OfType<TRequest>().FirstOrDefault();
           var hash = Convert.ToHexString(SHA256.HashData(JsonSerializer.SerializeToUtf8Bytes(body, JsonOpts)));

           var existing = await db.Set<IdempotencyRecord>().FindAsync([userId, key], http.RequestAborted);
           if (existing is not null)
           {
               if (existing.RequestHash != hash)
                   return TypedResults.Problem(statusCode: 422, title: "Idempotency-Key was reused with a different request.");
               if (existing.StatusCode is null)
                   return TypedResults.Problem(statusCode: 409, title: "The original request is still being processed.");
               return Results.Text(existing.ResponseBody ?? "", "application/json", statusCode: existing.StatusCode);
           }

           // Claim the key first; the primary key makes a concurrent duplicate fail here.
           var record = new IdempotencyRecord { Key = key, UserId = userId, RequestHash = hash, CreatedAt = clock.GetUtcNow() };
           db.Add(record);
           try { await db.SaveChangesAsync(http.RequestAborted); }
           catch (DbUpdateException)
           {
               return TypedResults.Problem(statusCode: 409, title: "The original request is still being processed.");
           }

           var result = await next(ctx);

           record.StatusCode = (result as IStatusCodeHttpResult)?.StatusCode ?? 200;
           record.ResponseBody = result is IValueHttpResult { Value: { } value } ? JsonSerializer.Serialize(value, JsonOpts) : null;
           await db.SaveChangesAsync(CancellationToken.None);
           return result;
       }
   }
   ```

   `JsonOptions` here is `Microsoft.AspNetCore.Http.Json.JsonOptions`, the options configured by `ConfigureHttpJsonOptions` ([05](05-api-design.md) §7).

   If the endpoint throws, the record stays with `StatusCode = null`. Delete it in a `catch` if you want the client to be able to retry with the same key immediately. A replayed response returns the stored status and body; add headers such as `Location` to the record too if clients rely on them.

3. Apply it to the endpoints that create things:

   ```csharp
   orders.MapPost("/", CreateOrder)
       .WithValidation<CreateOrderRequest>()
       .AddEndpointFilter<IdempotencyFilter<CreateOrderRequest>>();
   ```

4. Frontend: create the key when the form opens, reuse it for retries of the same submission, and create a new one after success.

   ```ts
   const idempotencyKey = crypto.randomUUID();
   ```

5. Delete records older than 24 hours with a daily job (§6).

**Verify:** Send the same `POST /api/orders` twice with the same `Idempotency-Key`. Both responses are identical, and only one order exists.

---

## 6. Background jobs in a real scheduler (Should)

**Why:** `_ = Task.Run(() => SendEmailAsync())` is lost when the app restarts, has no retry, no record of failure, and can't use the request's scoped `DbContext` safely after the response is sent.

**Choose a tool**

| Need | Tool |
|---|---|
| A simple loop ("every 5 minutes, sync stock") | `BackgroundService` + `PeriodicTimer` (§4 example) |
| Persistent jobs with retries, a dashboard, cron schedules | **Hangfire** (stores jobs in SQL Server or PostgreSQL) |
| Complex schedules, clustering, calendars | **Quartz.NET** |

**Steps (Hangfire)**

1. Install:

   ```bash
   dotnet add src/MyApp.Api package Hangfire.AspNetCore
   dotnet add src/MyApp.Api package Hangfire.SqlServer      # or Hangfire.PostgreSql
   ```

2. Register storage and a server:

   ```csharp
   services.AddHangfire(c => c
       .SetDataCompatibilityLevel(CompatibilityLevel.Version_180)
       .UseSimpleAssemblyNameTypeSerializer()
       .UseRecommendedSerializerSettings()
       .UseSqlServerStorage(config.GetConnectionString("Default")));

   services.AddHangfireServer(o => o.WorkerCount = 5);
   ```

3. Write jobs as normal classes with DI. Hangfire creates a scope per job:

   ```csharp
   public sealed class DailyReportJob(AppDbContext db, IEmailSender email, ILogger<DailyReportJob> log)
   {
       [AutomaticRetry(Attempts = 3)]
       public async Task RunAsync(CancellationToken ct)
       {
           // build and send report
       }
   }
   ```

4. Schedule and enqueue:

   ```csharp
   // after app.Build()
   var jobs = app.Services.GetRequiredService<IRecurringJobManager>();
   jobs.AddOrUpdate<DailyReportJob>("daily-report", j => j.RunAsync(CancellationToken.None),
       "0 7 * * *", new RecurringJobOptions { TimeZone = TimeZoneInfo.FindSystemTimeZoneById("Asia/Jakarta") });
   jobs.AddOrUpdate<IdempotencyCleanupJob>("idempotency-cleanup", j => j.RunAsync(CancellationToken.None), Cron.Daily());

   // inside a handler: run once, soon, outside the request
   backgroundJobs.Enqueue<ExportJob>(j => j.RunAsync(exportId, CancellationToken.None));
   ```

   Hangfire replaces `CancellationToken.None` with a token that fires on shutdown.

5. Protect the dashboard with your admin policy:

   ```csharp
   app.MapHangfireDashboard("/jobs", new DashboardOptions { Authorization = [] })
      .RequireAuthorization(Policies.Admin);
   ```

   The dashboard's buttons (retry, delete) post without your `X-XSRF-TOKEN` header. If they fail with `400`, skip `/jobs` in the custom antiforgery middleware ([03](03-security.md) §13); the dashboard handles its own antiforgery token.

6. Pass IDs to jobs, not whole objects. The job reloads current data when it runs.

**Verify:** Enqueue a job that throws. The dashboard shows it retried 3 times and then moved to Failed, with the exception. Restart the app mid-job: the job resumes after startup.

---

## 7. Outbox pattern (Should)

**Why:** "Save the order, then send the approval email" has two failure modes. The email fails after the order was saved: the customer is never told. Or the email is sent and then the save fails: the customer is told about an order that doesn't exist. The outbox makes both steps atomic: the message is saved in the **same transaction** as the data, and sent afterwards by a background worker that retries until it succeeds.

**Steps**

1. Create the outbox entity and table:

   ```csharp
   public sealed class OutboxMessage
   {
       public Guid Id { get; set; } = Guid.CreateVersion7();
       public string Type { get; set; } = default!;           // e.g. "OrderApproved"
       public string Payload { get; set; } = default!;        // JSON
       public DateTimeOffset OccurredAt { get; set; }
       public DateTimeOffset? ProcessedAt { get; set; }
       public int Attempts { get; set; }
       public string? LastError { get; set; }
   }

   // configuration
   b.HasIndex(m => m.ProcessedAt).HasFilter("[ProcessedAt] IS NULL");
   ```

2. Add the message in the same unit of work as the change:

   ```csharp
   order.Approve(approverIsManager);
   db.OutboxMessages.Add(new OutboxMessage
   {
       Type = "OrderApproved",
       Payload = JsonSerializer.Serialize(new OrderApprovedMessage(order.Id, order.Number)),
       OccurredAt = clock.GetUtcNow()
   });
   await db.SaveChangesAsync(ct);   // both rows commit together, or neither
   ```

3. Process the outbox in a background service:

   ```csharp
   public sealed class OutboxProcessor(IServiceScopeFactory scopes, ILogger<OutboxProcessor> log) : BackgroundService
   {
       private const int MaxAttempts = 10;

       protected override async Task ExecuteAsync(CancellationToken stoppingToken)
       {
           using var timer = new PeriodicTimer(TimeSpan.FromSeconds(5));
           while (await timer.WaitForNextTickAsync(stoppingToken))
           {
               await using var scope = scopes.CreateAsyncScope();
               var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
               var dispatcher = scope.ServiceProvider.GetRequiredService<OutboxDispatcher>();

               var batch = await db.OutboxMessages
                   .Where(m => m.ProcessedAt == null && m.Attempts < MaxAttempts)
                   .OrderBy(m => m.OccurredAt)
                   .Take(20)
                   .ToListAsync(stoppingToken);

               foreach (var msg in batch)
               {
                   try
                   {
                       await dispatcher.DispatchAsync(msg.Type, msg.Payload, stoppingToken);
                       msg.ProcessedAt = DateTimeOffset.UtcNow;
                   }
                   catch (Exception ex) when (ex is not OperationCanceledException)
                   {
                       msg.Attempts++;
                       msg.LastError = ex.Message;
                       log.LogWarning(ex, "Outbox message {Id} ({Type}) failed, attempt {Attempt}", msg.Id, msg.Type, msg.Attempts);
                   }
               }

               await db.SaveChangesAsync(stoppingToken);
           }
       }
   }
   ```

   Register with `services.AddHostedService<OutboxProcessor>();`.

4. `OutboxDispatcher` maps `Type` to a handler (send email, call an external API, publish to a broker).

5. Delivery is **at least once**: after a crash between sending and saving `ProcessedAt`, a message can be sent twice. Make the receiving side tolerate duplicates (e.g. the email service ignores a repeated message ID).

6. With several API instances, two processors can pick the same message. Either run the processor on one instance only (a config switch), or claim rows with a locking query (`WITH (UPDLOCK, READPAST)` on SQL Server, `FOR UPDATE SKIP LOCKED` on PostgreSQL).

7. Alert when messages reach `MaxAttempts` ([07](07-observability.md) §8).

**Verify:** Stop the SMTP server, approve an order: the API returns `204` and the outbox row records failed attempts. Start SMTP again: the email arrives within seconds and the row gets `ProcessedAt`.

---

## 8. Message broker (Later)

**Why:** When several services need to react to the same event (an approved order updates stock, accounting and the warehouse system), direct HTTP calls between them become a fragile web. A broker decouples them: the publisher doesn't know or wait for the consumers.

**When you're there**

1. Pick a broker your company can operate: **RabbitMQ** (self-hosted), **Azure Service Bus** or **Amazon SQS/SNS** (managed).
2. Keep the outbox (§7): the dispatcher publishes to the broker instead of calling services directly. This keeps "save + publish" atomic.
3. Use a library for retries, dead-letter queues and serialization: MassTransit, Wolverine or NServiceBus. Check each one's current licence terms; some moved to commercial licences for newer major versions.
4. Design messages as facts in the past tense (`OrderApproved`), with an ID, a timestamp and only the data consumers need.
5. Every consumer must be idempotent: store processed message IDs and skip repeats.
6. Monitor queue length and the dead-letter queue; alert when either grows.

**Verify:** Stop one consumer service, publish events, restart it. It processes the backlog with no lost or duplicated effects.
