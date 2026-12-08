# 07 · Observability

When something breaks at 2 a.m., the logs and traces must say what, where and for whom, without redeploying to add a `Console.WriteLine`.

## Checklist

- [ ] **Must**: Structured logging; message templates, not string interpolation
- [ ] **Must**: Correlation/trace ID on every log line and in error responses
- [ ] **Must**: Request logging (method, path, status, duration) without bodies or secrets
- [ ] **Must**: No passwords, tokens, cookies or personal data in logs
- [ ] **Must**: Health checks: `/health/live` and `/health/ready`
- [ ] **Should**: Central log store
- [ ] **Should**: OpenTelemetry tracing and metrics
- [ ] **Should**: Alerts on error rate, latency and failed health checks
- [ ] **Later**: Business metrics on a dashboard

---

## 1. Structured logging with Serilog (Must)

**Why:** A text line like `Order 123 approved by budi` can only be searched with text matching. A structured event stores `OrderId = 123` and `UserId = "budi"` as fields, so you can query "all failures for order 123" or "everything user budi did between 10:00 and 10:05".

**Steps**

1. Install:

   ```bash
   dotnet add src/MyApp.Api package Serilog.AspNetCore
   ```

2. Register Serilog in `AddAppObservability()`:

   ```csharp
   // MyApp.Api/Extensions/ObservabilityExtensions.cs
   public static WebApplicationBuilder AddAppObservability(this WebApplicationBuilder builder)
   {
       builder.Services.AddSerilog((services, lc) => lc
           .ReadFrom.Configuration(builder.Configuration)
           .ReadFrom.Services(services)
           .Enrich.FromLogContext()
           .Enrich.WithProperty("Application", "MyApp.Api")
           .Enrich.WithProperty("Environment", builder.Environment.EnvironmentName));

       builder.AddAppTelemetry();   // §7
       return builder;
   }
   ```

3. Configure levels and JSON output in `appsettings.json`:

   ```json
   "Serilog": {
     "MinimumLevel": {
       "Default": "Information",
       "Override": {
         "Microsoft.AspNetCore": "Warning",
         "Microsoft.EntityFrameworkCore.Database.Command": "Warning",
         "System.Net.Http.HttpClient": "Warning"
       }
     },
     "WriteTo": [
       {
         "Name": "Console",
         "Args": { "formatter": "Serilog.Formatting.Compact.RenderedCompactJsonFormatter, Serilog.Formatting.Compact" }
       }
     ]
   }
   ```

   In `appsettings.Development.json`, use plain console text instead of JSON so it's readable while coding.

4. Keep the bootstrap logger in `Program.cs` ([00](00-program-cs-reference.md)) so startup crashes are logged too.

5. Write logs with **message templates**. The placeholders become fields:

   ```csharp
   // GOOD: OrderId and UserId are searchable fields
   log.LogInformation("Order {OrderId} approved by {UserId}", order.Id, userId);

   // BAD: one opaque string, and the string is built even when the level is disabled
   log.LogInformation($"Order {order.Id} approved by {userId}");
   ```

   Make the analyzer enforce it in `.editorconfig`: `dotnet_diagnostic.CA2254.severity = error`.

6. Use levels consistently:

   | Level | Use for |
   |---|---|
   | `Error` | Something failed and needs a human (unhandled exception, job gave up) |
   | `Warning` | Something unusual that recovered (retry succeeded, validation of a suspicious request) |
   | `Information` | Business events (order approved, user locked out) and one line per request |
   | `Debug` | Detail for developers; off in production |

**Verify:** Production console output is one JSON object per line, with `OrderId` as its own property.

---

## 2. Trace ID on every log line and every error (Must)

**Why:** One request can write 20 log lines across middleware, handlers and EF Core. Without a shared ID, you can't tell which lines belong together when 50 requests run at once. And users need something to quote to support.

**Steps**

1. ASP.NET Core starts an `Activity` (W3C trace context) for each request. Serilog 3.1+ copies its `TraceId` and `SpanId` onto every log event automatically. In compact JSON they appear as `@tr` and `@sp`.

2. Return the same ID in every error response. This is already done in `AddProblemDetails` ([05](05-api-design.md)):

   ```csharp
   ctx.ProblemDetails.Extensions["traceId"] = Activity.Current?.Id ?? ctx.HttpContext.TraceIdentifier;
   ```

3. Optionally, return it on **every** response, so the frontend can show it in an error dialog or attach it to bug reports:

   ```csharp
   app.Use(async (ctx, next) =>
   {
       ctx.Response.OnStarting(() =>
       {
           ctx.Response.Headers["X-Trace-Id"] = Activity.Current?.TraceId.ToString();
           return Task.CompletedTask;
       });
       await next();
   });
   ```

   For the frontend to read this header cross-origin, add `.WithExposedHeaders("X-Trace-Id")` to the CORS policy ([03](03-security.md) §12).

4. Calls to other services through `HttpClient` forward the `traceparent` header automatically, so traces continue across services.

**Verify:** Trigger a `500`. Copy `traceId` from the response, search for it in the logs, and find all lines from that request, including the exception.

---

## 3. Request logging without bodies or secrets (Must)

**Why:** One summary line per request (method, path, status, duration, user) answers most incident questions: "which endpoint got slow at 10:15?", "who got 403s?". Logging bodies leaks passwords and personal data.

**Steps**

1. Add a configured request logger to `ObservabilityExtensions`:

   ```csharp
   public static IApplicationBuilder UseAppRequestLogging(this IApplicationBuilder app) =>
       app.UseSerilogRequestLogging(o =>
       {
           o.MessageTemplate = "HTTP {RequestMethod} {RequestPath} responded {StatusCode} in {Elapsed:0.0} ms";

           o.GetLevel = (http, elapsedMs, ex) =>
               ex is not null || http.Response.StatusCode >= 500 ? LogEventLevel.Error
               : http.Request.Path.StartsWithSegments("/health") ? LogEventLevel.Verbose   // hide probe noise
               : elapsedMs > 2000 ? LogEventLevel.Warning                                   // slow request
               : LogEventLevel.Information;

           o.EnrichDiagnosticContext = (diag, http) =>
           {
               diag.Set("UserId", http.User.FindFirstValue(ClaimTypes.NameIdentifier) ?? "anonymous");
               diag.Set("ClientIp", http.Connection.RemoteIpAddress?.ToString());
               diag.Set("UserAgent", http.Request.Headers.UserAgent.ToString());
           };
       });
   ```

2. In `Program.cs`, use `app.UseAppRequestLogging();` in place of the plain `UseSerilogRequestLogging()`, at the position shown in [00](00-program-cs-reference.md).

3. `RequestPath` excludes the query string by default. Keep it that way: query strings can contain search terms with personal data.

4. Don't enable `app.UseHttpLogging()` with request or response bodies in production.

**Verify:** One request produces exactly one `HTTP ... responded ...` line with `UserId`, `StatusCode` and `Elapsed` fields, and no body content.

---

## 4. No secrets or personal data in logs (Must)

**Why:** Logs are copied to many places (log servers, support tickets, chat) and kept for months. A password or ID-card number in a log is a data leak. Indonesia's PDP Law (UU 27/2022) and similar laws treat it as one.

**Steps**

1. Never log these: passwords, tokens, cookies, `Authorization` headers, antiforgery tokens, full request/response bodies, ID-card (NIK) numbers, bank details, full addresses.

2. Log IDs, not people: `UserId` (an internal ID) instead of name + email + phone.

3. Never log whole objects that may contain sensitive fields. If you must, mask them with attributes:

   ```bash
   dotnet add src/MyApp.Api package Destructurama.Attributed
   ```

   ```csharp
   // in AddSerilog(...)
   lc.Destructure.UsingAttributes();

   public sealed record CustomerDto(
       Guid Id,
       string Name,
       [property: LogMasked(ShowFirst = 2)] string Phone,
       [property: NotLogged] string? TaxNumber);
   ```

4. EF Core: `EnableSensitiveDataLogging()` writes parameter values (including passwords being saved) into logs. Allow it only in Development:

   ```csharp
   if (env.IsDevelopment()) o.EnableSensitiveDataLogging();
   ```

5. Add a review-checklist line: "Does any new log statement include personal data?"

**Verify:** Search one day of staging logs for `password`, `Bearer`, `Cookie`, `@` (emails) and NIK-like 16-digit numbers. Nothing should appear except field names.

---

## 5. Health checks: live and ready (Must)

**Why:** Load balancers, Docker, Kubernetes and uptime monitors need to know whether to send traffic to an instance or restart it. "Live" and "ready" answer different questions:

| Endpoint | Question | Fails when | Consequence |
|---|---|---|---|
| `/health/live` | Is the process alive? | Process hung or dead | Orchestrator **restarts** it |
| `/health/ready` | Can it serve requests now? | DB unreachable, shutting down | Load balancer **stops routing** to it |

**Steps**

1. Install the EF Core check:

   ```bash
   dotnet add src/MyApp.Api package Microsoft.Extensions.Diagnostics.HealthChecks.EntityFrameworkCore
   ```

2. Register the checks:

   ```csharp
   public static IServiceCollection AddAppHealthChecks(this IServiceCollection services)
   {
       services.AddHealthChecks()
           .AddCheck<ShutdownHealthCheck>("shutdown", tags: ["ready"])
           .AddDbContextCheck<AppDbContext>("database", tags: ["ready"]);
       return services;
   }

   // Readiness fails as soon as shutdown begins, so traffic drains away (06 §4)
   public sealed class ShutdownHealthCheck(IHostApplicationLifetime lifetime) : IHealthCheck
   {
       public Task<HealthCheckResult> CheckHealthAsync(HealthCheckContext context, CancellationToken ct) =>
           Task.FromResult(lifetime.ApplicationStopping.IsCancellationRequested
               ? HealthCheckResult.Unhealthy("Shutting down")
               : HealthCheckResult.Healthy());
   }
   ```

3. Map the endpoints. They must be anonymous (fallback policy, [03](03-security.md) §7) and exempt from rate limiting:

   ```csharp
   public static IEndpointRouteBuilder MapAppHealthChecks(this IEndpointRouteBuilder app)
   {
       app.MapHealthChecks("/health/live", new HealthCheckOptions { Predicate = _ => false })  // no checks: alive = responds
          .AllowAnonymous().DisableRateLimiting();

       app.MapHealthChecks("/health/ready", new HealthCheckOptions { Predicate = c => c.Tags.Contains("ready") })
          .AllowAnonymous().DisableRateLimiting();

       return app;
   }
   ```

4. Put only **critical** dependencies in readiness. If a non-critical partner API is down, all instances would go "not ready" at once and the whole API would go offline. Monitor such dependencies separately instead.

5. The default response body is just `Healthy`/`Unhealthy`. Don't expose detailed check output (server names, error messages) on a public endpoint.

6. Wire them up:
   - **Docker:** `HEALTHCHECK CMD curl -f http://localhost:8080/health/live || exit 1` (or the orchestrator's own probe)
   - **Kubernetes:** `livenessProbe` → `/health/live`, `readinessProbe` → `/health/ready`
   - **Uptime monitor** (Uptime Kuma, a cloud monitor): `/health/ready` every minute, alerting after 2 failures

**Verify:** Stop the database: `/health/ready` returns `503 Unhealthy`, `/health/live` still returns `200 Healthy`.

---

## 6. Central log store (Should)

**Why:** With logs only in each server's console or files, an incident means SSH-ing into several machines and grepping. A central store gives one search box across all instances, with retention and access control.

**Options**

| Tool | Notes |
|---|---|
| **Seq** | Easiest for .NET and Serilog; single container; free for small use (check current licence terms) |
| **Grafana Loki** + Grafana | Open source; pairs with Prometheus/Tempo for metrics and traces |
| **Elasticsearch/OpenSearch** + Kibana | Powerful, heavier to operate |
| **Azure Application Insights** | Managed; good if you're on Azure |

**Steps (Seq example)**

1. Run Seq (for production, use a persistent volume and set an admin password):

   ```bash
   docker run -d --name seq -e ACCEPT_EULA=Y -p 5341:80 -v seq-data:/data datalust/seq
   ```

2. Add the sink:

   ```bash
   dotnet add src/MyApp.Api package Serilog.Sinks.Seq
   ```

   ```json
   "WriteTo": [
     { "Name": "Console", "Args": { "formatter": "Serilog.Formatting.Compact.RenderedCompactJsonFormatter, Serilog.Formatting.Compact" } },
     { "Name": "Seq", "Args": { "serverUrl": "http://seq:5341", "apiKey": "" } }
   ]
   ```

   Put the API key in a secret ([02](02-configuration-secrets.md)): `Serilog__WriteTo__1__Args__apiKey`.

3. Alternatively, ship logs with OpenTelemetry (§7) to whichever backend your company already runs, via `Serilog.Sinks.OpenTelemetry`.

4. Set retention (e.g. 30 days for Information, 90 for Warning+) and restrict who can read logs ([11](11-operations.md) §6).

**Verify:** Search `TraceId = '...'` in the central store and see lines from all instances.

---

## 7. OpenTelemetry tracing and metrics (Should)

**Why:** Logs tell you what happened. **Traces** show where the time went inside one request (e.g. 1,800 ms of a 2,000 ms request spent in one SQL query). **Metrics** show trends across all requests (p95 latency rising since yesterday's deployment).

**Steps**

1. Install:

   ```bash
   dotnet add src/MyApp.Api package OpenTelemetry.Extensions.Hosting
   dotnet add src/MyApp.Api package OpenTelemetry.Instrumentation.AspNetCore
   dotnet add src/MyApp.Api package OpenTelemetry.Instrumentation.Http
   dotnet add src/MyApp.Api package OpenTelemetry.Instrumentation.Runtime
   dotnet add src/MyApp.Api package OpenTelemetry.Instrumentation.SqlClient   # may be prerelease; check nuget.org
   dotnet add src/MyApp.Api package OpenTelemetry.Exporter.OpenTelemetryProtocol
   ```

2. Configure tracing and metrics:

   ```csharp
   public static WebApplicationBuilder AddAppTelemetry(this WebApplicationBuilder builder)
   {
       builder.Services.AddOpenTelemetry()
           .ConfigureResource(r => r.AddService(
               serviceName: "MyApp.Api",
               serviceVersion: typeof(Program).Assembly.GetName().Version?.ToString()))
           .WithTracing(t => t
               .AddAspNetCoreInstrumentation(o =>
                   o.Filter = ctx => !ctx.Request.Path.StartsWithSegments("/health"))
               .AddHttpClientInstrumentation()
               .AddSqlClientInstrumentation()
               .AddOtlpExporter())
           .WithMetrics(m => m
               .AddAspNetCoreInstrumentation()
               .AddHttpClientInstrumentation()
               .AddRuntimeInstrumentation()
               .AddMeter(OrderMetrics.MeterName)        // §9
               .AddOtlpExporter());

       return builder;
   }
   ```

3. Point the exporter at a collector or backend with environment variables, not code:

   ```bash
   OTEL_EXPORTER_OTLP_ENDPOINT=http://otel-collector:4317
   ```

4. For local development, the standalone .NET Aspire dashboard shows traces, metrics and logs with no setup:

   ```bash
   docker run --rm -d -p 18888:18888 -p 4317:18889 --name aspire-dashboard mcr.microsoft.com/dotnet/aspire-dashboard:latest
   ```

   Open `http://localhost:18888` (the login token is printed in the container log).

5. In production, send OTLP to an OpenTelemetry Collector, which forwards to your backend (Grafana Tempo + Prometheus, Jaeger, Application Insights, or others).

**Key metrics to watch** (exported automatically by ASP.NET Core): `http.server.request.duration` (latency histogram, also used to count requests and errors by status code) and `http.server.active_requests`, plus runtime metrics for GC, thread pool and memory.

**Verify:** Call a slow endpoint and open its trace. The waterfall shows the HTTP request span with the SQL query spans inside it, and their durations.

---

## 8. Alerts (Should)

**Why:** A dashboard nobody looks at doesn't prevent incidents. Alerts make the system tell **you** before users call.

**Steps**

1. Start with a few alerts that always mean action is needed:

   | Alert | Condition (example) | Severity |
   |---|---|---|
   | API down | `/health/ready` fails 2 checks in a row | Critical |
   | Error rate | > 2% of requests return `5xx` over 5 minutes | Critical |
   | Latency | p95 > 1 s over 10 minutes | Warning |
   | Failed jobs | Any Hangfire job in Failed state | Warning |
   | Outbox stuck | Messages reached max attempts, or oldest unprocessed > 10 minutes ([06](06-reliability.md) §7) | Warning |
   | Lockout spike | > 20 lockouts in 10 minutes (possible attack) | Warning |
   | Certificate | TLS certificate expires in < 14 days | Warning |
   | Disk / DB size | > 80% full | Warning |

2. Example Prometheus rule (if metrics go to Prometheus via the collector):

   ```yaml
   groups:
     - name: myapp-api
       rules:
         - alert: HighErrorRate
           expr: |
             sum(rate(http_server_request_duration_seconds_count{job="myapp-api", http_response_status_code=~"5.."}[5m]))
               / sum(rate(http_server_request_duration_seconds_count{job="myapp-api"}[5m])) > 0.02
           for: 5m
           labels: { severity: critical }
           annotations:
             summary: "MyApp API error rate above 2%"
             runbook: "https://wiki.myapp.example/runbooks/api#high-error-rate"
   ```

3. Send alerts where someone actually looks (Teams, Slack, Telegram, email to an on-call address), and say who responds during and outside work hours.

4. Every alert links to a runbook section ([11](11-operations.md) §5) that says what to check first.

5. Review alerts monthly. Delete or tune any alert that fired without needing action. Noisy alerts get ignored, and then real ones are missed.

**Verify:** On staging, stop the database. The "API down" alert arrives in the team channel within 2–3 minutes.

---

## 9. Business metrics (Later)

**Why:** Technical metrics say the API is up. Business metrics say it's **working**: "orders created per hour dropped to zero after the 14:00 deployment" catches bugs that return `200`.

**Steps**

1. Define a meter in Application (it uses only the .NET base library):

   ```csharp
   // MyApp.Application/Orders/OrderMetrics.cs
   using System.Diagnostics.Metrics;

   public sealed class OrderMetrics
   {
       public const string MeterName = "MyApp.Orders";

       private readonly Counter<long> _created;
       private readonly Counter<long> _approved;
       private readonly Histogram<double> _orderValue;

       public OrderMetrics(IMeterFactory meterFactory)
       {
           var meter = meterFactory.Create(MeterName);
           _created = meter.CreateCounter<long>("myapp.orders.created", description: "Orders created");
           _approved = meter.CreateCounter<long>("myapp.orders.approved", description: "Orders approved");
           _orderValue = meter.CreateHistogram<double>("myapp.orders.value", unit: "IDR", description: "Order total");
       }

       public void Created(decimal total)
       {
           _created.Add(1);
           _orderValue.Record((double)total);
       }

       public void Approved() => _approved.Add(1);
   }
   ```

2. Register it as a singleton (`services.AddSingleton<OrderMetrics>();` in `AddApplication()`) and call it from handlers after a successful save.

3. Export it: `.AddMeter(OrderMetrics.MeterName)` (already in §7).

4. Build a dashboard (Grafana or similar) with orders per hour, approvals per hour, and average order value, next to the request rate and error rate.

5. Add an alert for "no orders created in the last 2 hours during work hours" if that is abnormal for your business.

**Verify:** Create 5 orders on staging. The `myapp.orders.created` counter rises by 5 on the dashboard.
