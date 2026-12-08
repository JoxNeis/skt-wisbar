# 11 · Operations

The system must survive the loss of a server, a bad deploy and a deleted table, and you must be able to show who did what.

## Checklist

- [ ] **Must**: Automated daily database backups, kept off the database server
- [ ] **Must**: A restore tested at least once before go-live, and the time it took written down
- [ ] **Must**: Audit log of security events: logins, failed logins, role changes, permission denials
- [ ] **Must**: Admin-only endpoints separated and protected by their own policy
- [ ] **Should**: Runbook: deploy, roll back, restore, rotate a secret, who to call
- [ ] **Should**: Data retention rules for logs and personal data
- [ ] **Should**: Defined recovery targets (RPO and RTO)
- [ ] **Later**: Disaster-recovery drill once a year; second site for critical systems

---

## 1. Automated backups, stored off the server (Must)

**Why:** Disks fail, someone runs `DELETE` without `WHERE`, ransomware encrypts the server. A backup on the same server dies with it.

**Steps**

1. Pick a schedule that matches your recovery point objective (§7):

   | Backup | SQL Server | PostgreSQL | Typical frequency |
   |---|---|---|---|
   | Full | `BACKUP DATABASE` | `pg_basebackup` / pgBackRest full | Daily (or weekly + differentials) |
   | Differential/incremental | `BACKUP DATABASE ... WITH DIFFERENTIAL` | pgBackRest incremental | Daily |
   | Transaction log / WAL | `BACKUP LOG` (database in FULL recovery model) | WAL archiving | Every 15 minutes |

2. **SQL Server:** use SQL Agent jobs. The free Ola Hallengren Maintenance Solution is a widely used standard for backup, integrity check and index jobs. The core commands:

   ```sql
   BACKUP DATABASE [MyApp]
     TO DISK = N'\\backup01\sql\MyApp\MyApp_FULL_20261208.bak'
     WITH COMPRESSION, CHECKSUM, INIT;

   BACKUP LOG [MyApp]
     TO DISK = N'\\backup01\sql\MyApp\MyApp_LOG_20261208_1015.trn'
     WITH COMPRESSION, CHECKSUM;
   ```

   **PostgreSQL:** for small databases, a nightly `pg_dump -Fc myapp > myapp_20261208.dump` works; for point-in-time recovery, use pgBackRest or Barman with WAL archiving.

   **Managed databases** (Azure SQL, RDS, Cloud SQL): automatic backups are on by default. Check the retention period and whether copies are geo-redundant.

3. Follow the **3-2-1 rule**: 3 copies, on 2 different kinds of storage, 1 off-site (another building, another region, or cloud storage). Keep at least one copy that ransomware on your network can't reach: immutable cloud storage or an offline copy.

4. Encrypt backups (SQL Server `WITH ENCRYPTION`, or encrypted storage). A stolen backup is a data breach.

5. Back up everything the system needs, not just the main database:
   - Uploaded files (blob storage or file share)
   - Hangfire/outbox data (if in a separate database)
   - Configuration and secrets (in the vault, which has its own backup/soft-delete)
   - Data Protection keys (in the database here, [02](02-configuration-secrets.md) §5, so covered)

6. Alert when a backup job fails or when the newest backup is older than expected ([07](07-observability.md) §8).

**Verify:** List the backup location: today's full backup and log backups from the last 15 minutes exist, on a different machine from the database server.

---

## 2. Test a restore (Must)

**Why:** An untested backup is a hope, not a backup. Common surprises: backups were silently failing for months, the file is corrupt, nobody knows the restore steps, or a restore takes 9 hours when the business can tolerate 2.

**Steps**

1. Restore to a **separate** server, never over production:

   ```sql
   RESTORE DATABASE [MyApp_RestoreTest]
     FROM DISK = N'\\backup01\sql\MyApp\MyApp_FULL_20261208.bak'
     WITH MOVE 'MyApp' TO 'D:\Data\MyApp_RestoreTest.mdf',
          MOVE 'MyApp_log' TO 'L:\Log\MyApp_RestoreTest.ldf',
          NORECOVERY, STATS = 10;

   RESTORE LOG [MyApp_RestoreTest]
     FROM DISK = N'\\backup01\sql\MyApp\MyApp_LOG_20261208_1015.trn'
     WITH RECOVERY;   -- add STOPAT = '2026-12-08T10:12:00' for point-in-time recovery

   DBCC CHECKDB ([MyApp_RestoreTest]) WITH NO_INFOMSGS;
   ```

2. Check the data makes sense: row counts of key tables against production, the newest order timestamp close to the backup time.

3. Start a staging instance of the API against the restored database and log in. A database that restores but doesn't work with the app isn't a usable backup.

4. **Write down** how long each step took. Total time ≈ your real recovery time; compare it with the RTO (§7).

5. Repeat at least quarterly, and after any change to the backup setup. Rotate who does it, so more than one person knows how.

**Verify:** The runbook (§5) contains the date of the last successful restore test and its duration.

---

## 3. Security audit log (Must)

**Why:** After an incident ("who approved this?", "was this account used from outside?") and in audits, you need a reliable record of security-relevant events. Normal application logs are rotated after weeks and are too noisy for this.

**Steps**

1. Create a dedicated table:

   ```csharp
   public enum SecurityEventType
   {
       LoginSucceeded, LoginFailed, LockedOut, Logout,
       PasswordChanged, PasswordReset, TwoFactorEnabled, TwoFactorDisabled,
       UserCreated, UserDisabled, RolesChanged, PermissionDenied
   }

   public sealed class SecurityEvent
   {
       public long Id { get; set; }
       public SecurityEventType Type { get; set; }
       public string? UserId { get; set; }          // who it happened to
       public string? ActorId { get; set; }         // who did it (an admin, or the same user)
       public string? IpAddress { get; set; }
       public string? UserAgent { get; set; }
       public string? Details { get; set; }         // e.g. "roles: Staff -> Staff, Manager"
       public DateTimeOffset OccurredAt { get; set; }
   }
   ```

2. Write a service that records events in their **own** scope, so an audit write never saves unrelated changes from the request (and still saves when the request's own save fails):

   ```csharp
   public interface ISecurityAuditLog
   {
       Task WriteAsync(SecurityEventType type, HttpContext ctx, string? userId = null, string? details = null);
   }

   public sealed class SecurityAuditLog(IServiceScopeFactory scopes, TimeProvider clock) : ISecurityAuditLog
   {
       public async Task WriteAsync(SecurityEventType type, HttpContext ctx, string? userId = null, string? details = null)
       {
           await using var scope = scopes.CreateAsyncScope();
           var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
           var userAgent = ctx.Request.Headers.UserAgent.ToString();

           db.Add(new SecurityEvent
           {
               Type = type,
               UserId = userId ?? ctx.User.FindFirstValue(ClaimTypes.NameIdentifier),
               ActorId = ctx.User.FindFirstValue(ClaimTypes.NameIdentifier),
               IpAddress = ctx.Connection.RemoteIpAddress?.ToString(),
               UserAgent = userAgent.Length > 300 ? userAgent[..300] : userAgent,
               Details = details,
               OccurredAt = clock.GetUtcNow()
           });
           await db.SaveChangesAsync(CancellationToken.None);
       }
   }
   ```

   Register as a singleton: `services.AddSingleton<ISecurityAuditLog, SecurityAuditLog>();` (it creates its own scope, so it's safe as a singleton).

3. Record events where they happen. Login example ([03](03-security.md) §1):

   ```csharp
   var result = await signIn.PasswordSignInAsync(user, req.Password, req.RememberMe, lockoutOnFailure: true);
   var type = result.Succeeded ? SecurityEventType.LoginSucceeded
            : result.IsLockedOut ? SecurityEventType.LockedOut
            : SecurityEventType.LoginFailed;
   await audit.WriteAsync(type, http, user.Id);
   ```

   For unknown emails, record `LoginFailed` with `Details = "unknown email"` (don't store the attempted password, ever).

4. Record every `403` centrally by wrapping the authorization result handler:

   ```csharp
   public sealed class AuditingAuthorizationResultHandler : IAuthorizationMiddlewareResultHandler
   {
       private readonly AuthorizationMiddlewareResultHandler _default = new();

       public async Task HandleAsync(RequestDelegate next, HttpContext ctx,
           AuthorizationPolicy policy, PolicyAuthorizationResult result)
       {
           if (result.Forbidden)
           {
               var audit = ctx.RequestServices.GetRequiredService<ISecurityAuditLog>();
               await audit.WriteAsync(SecurityEventType.PermissionDenied, ctx,
                   details: $"{ctx.Request.Method} {ctx.Request.Path}");
           }
           await _default.HandleAsync(next, ctx, policy, result);
       }
   }

   services.AddSingleton<IAuthorizationMiddlewareResultHandler, AuditingAuthorizationResultHandler>();
   ```

5. Make the table **append-only** for the app: grant its database login `INSERT` and `SELECT` on `SecurityEvents`, but not `UPDATE` or `DELETE`:

   ```sql
   DENY UPDATE, DELETE ON dbo.SecurityEvents TO [myapp_app];
   ```

6. Give admins a read-only screen (`GET /api/admin/security-events?userId=...&type=...`, paged), and alert on spikes of `LockedOut` or `PermissionDenied` ([07](07-observability.md) §8).

**Verify:** Fail a login, succeed a login, then call an admin endpoint as a Staff user. Three rows appear in `SecurityEvents` with the right types and your IP.

---

## 4. Admin endpoints separated (Must)

**Why:** User management, role changes and system settings are the highest-value targets. Mixing them into feature groups makes it easy to forget a check; one group with one strong policy makes the boundary obvious.

**Steps**

1. Put all admin endpoints under one group, protected once at the group level:

   ```csharp
   // MyApp.Api/Features/Admin/AdminEndpoints.cs
   public static IEndpointRouteBuilder MapAdminEndpoints(this IEndpointRouteBuilder app)
   {
       var admin = app.MapGroup("/admin")
           .WithTags("Admin")
           .RequireAuthorization(Policies.Admin);       // Admin role + 2FA (03 §5)

       admin.MapGet("/users", ListUsers);
       admin.MapPost("/users", CreateUser);
       admin.MapPut("/users/{id}/roles", SetRoles);
       admin.MapPost("/users/{id}/disable", DisableUser);
       admin.MapPost("/users/{id}/unlock", UnlockUser);
       admin.MapGet("/security-events", ListSecurityEvents);
       return app;
   }
   ```

   Add `api.MapAdminEndpoints();` in `Program.cs` next to the other feature groups.

2. Record every admin action in the security audit log (§3) with the admin as `ActorId`.

3. Optionally restrict admin paths to the company network at the reverse proxy:

   ```nginx
   location /api/admin/ {
       allow 10.0.0.0/8;
       deny  all;
       proxy_pass http://127.0.0.1:5000;
       # same proxy_set_header lines as in 10 §7
   }
   ```

4. Keep the number of admins small, review the list quarterly, and remove the Admin role from people who change jobs.

5. Cover the group in authorization tests: every `/api/admin/*` route returns `403` for Manager, Staff and Viewer ([09](09-testing.md) §4).

**Verify:** `grep -rn "Policies.Admin" src/MyApp.Api` shows the policy applied at the group level, and the authorization tests cover every admin route.

---

## 5. Runbook (Should)

**Why:** At 2 a.m., or when the one person who built the system is on leave, others need written steps, not memory.

**Steps**

1. Create `docs/RUNBOOK.md` in the repository (or the team wiki) using this template:

   ```markdown
   # MyApp API: Runbook

   ## Contacts
   | Role | Name | Phone/Chat | Hours |
   |---|---|---|---|
   | Primary on-call | ... | ... | Mon–Fri 08–17 |
   | Backup | ... | ... | |
   | DBA | ... | ... | |
   | Infrastructure/network | ... | ... | |
   | Business owner | ... | ... | |

   ## System overview
   - URLs: prod https://api.myapp.example, staging https://staging-api.myapp.example
   - Servers / cluster, database server, reverse proxy, log store, dashboards (links)
   - Last restore test: 2026-11-30, took 47 min

   ## Deploy
   1. Merge to main → pipeline deploys to staging automatically
   2. Check staging, then approve "production" in the pipeline
   3. Watch error rate and latency dashboard for 15 min

   ## Roll back
   1. Run the "rollback" workflow with the previous version number
   2. Confirm /health/ready and the version endpoint

   ## Restore the database
   (exact commands from section 2, with server names)

   ## Rotate a secret
   (steps from 02 §4, per secret: DB password, SMTP password, API keys)

   ## Alerts: what to do
   ### API down
   1. Check /health/ready on each instance; check the database server
   2. Check the last deployment time; roll back if it was recent
   ### High error rate
   1. Search logs for level=Error in the last 15 min; group by exception type
   2. ...
   ### Outbox stuck / failed jobs
   1. Open /jobs dashboard; read the last error
   2. ...

   ## Common tasks
   - Unlock a user, disable a leaver, reset 2FA, re-run a failed report
   ```

2. Link each alert ([07](07-observability.md) §8) to its section in the runbook.

3. Update the runbook in the same pull request as any change to deployment, configuration or infrastructure.

4. Test it: have someone who didn't write it follow the rollback and restore sections on staging.

**Verify:** A team member who hasn't worked on the system completes a staging rollback using only the runbook.

---

## 6. Data retention and personal data (Should)

**Why:** Keeping everything forever grows storage and risk: every old log line with personal data is something that can leak. Indonesia's Personal Data Protection Law (UU No. 27 Tahun 2022) requires, among other things, keeping personal data only as long as its purpose needs, honouring data-subject requests, and notifying affected people of a breach within 3 × 24 hours. Your company or parent group may have stricter policies.

> This section is engineering guidance, not legal advice. Confirm retention periods with your legal, compliance and finance teams.

**Steps**

1. Agree on a retention table with the business, legal and finance:

   | Data | Example retention | Reason |
   |---|---|---|
   | Application logs (Information) | 30 days | Troubleshooting |
   | Application logs (Warning/Error) | 90 days | Trend analysis |
   | Security audit log | 1–2 years | Investigations, audits |
   | Business transactions (orders, invoices) | 10 years | Indonesian tax bookkeeping rules; confirm with finance |
   | Personal data of inactive customers/users | Per policy, then anonymize | PDP Law purpose limitation |
   | Database backups | 30–90 days | Recovery; old backups also contain personal data |

2. Enforce it automatically:
   - Log store: set retention policies per level ([07](07-observability.md) §6).
   - Database: a scheduled job ([06](06-reliability.md) §6) deletes or anonymizes expired data.

   ```csharp
   public sealed class RetentionJob(AppDbContext db, TimeProvider clock)
   {
       public async Task RunAsync(CancellationToken ct)
       {
           var now = clock.GetUtcNow();

           await db.Set<IdempotencyRecord>()
               .Where(r => r.CreatedAt < now.AddDays(-1))
               .ExecuteDeleteAsync(ct);

           await db.Set<SecurityEvent>()
               .Where(e => e.OccurredAt < now.AddYears(-2))
               .ExecuteDeleteAsync(ct);     // needs a separate login with DELETE rights (see §3)

           // Anonymize customers inactive for longer than the agreed period
           await db.Customers
               .Where(c => c.LastActivityAt < now.AddYears(-5) && !c.IsAnonymized)
               .ExecuteUpdateAsync(s => s
                   .SetProperty(c => c.Name, "Anonymized")
                   .SetProperty(c => c.Phone, (string?)null)
                   .SetProperty(c => c.Email, (string?)null)
                   .SetProperty(c => c.IsAnonymized, true), ct);
       }
   }
   ```

3. Support data-subject requests: an admin function to export a person's data and to anonymize it on request (transactions stay, the link to the person goes).

4. Never copy raw production data to staging, laptops or test environments. Anonymize first:

   ```sql
   UPDATE Customers SET
     Name  = CONCAT('Customer ', Id),
     Phone = NULL,
     Email = CONCAT('customer', Id, '@example.invalid');
   UPDATE AspNetUsers SET
     Email = CONCAT('user', Id, '@example.invalid'),
     NormalizedEmail = UPPER(CONCAT('user', Id, '@example.invalid')),
     PhoneNumber = NULL;
   ```

5. Write a short breach procedure in the runbook: who decides it's a breach, who notifies whom, and within what time.

**Verify:** The retention job runs daily (visible in the jobs dashboard) and the oldest application log entry in the log store is no older than the agreed period.

---

## 7. Recovery targets: RPO and RTO (Should)

**Why:** "As fast as possible, no data loss" isn't a target you can design for. Two numbers make the trade-off explicit and decide your backup and infrastructure setup:

- **RPO (Recovery Point Objective):** how much data, measured in time, the business can afford to lose. RPO 15 minutes = after a disaster, at most the last 15 minutes of entries are gone.
- **RTO (Recovery Time Objective):** how long the system may be down. RTO 4 hours = back in service within 4 hours.

**Steps**

1. Agree on them with the business owner, per system. Ask about cost, not wishes: "If the system is down for one shift, what happens? Can entries from the last hour be re-typed from paper?"

2. Translate them into technical requirements:

   | Target | Requires |
   |---|---|
   | RPO 24 h | Daily full backup |
   | RPO 15 min | Log/WAL backups every 15 min, copied off-site promptly |
   | RPO ≈ 0 | Synchronous replication to a second server (Always On AG, PostgreSQL synchronous replica) |
   | RTO 1 day | Documented restore onto new hardware |
   | RTO 4 h | Tested restore under 2 h, spare server or VM template ready |
   | RTO < 30 min | Standby database + second app instance at another site, tested failover |

3. Check that the restore test (§2) actually meets the RTO. If restoring takes 6 hours and the RTO is 4, either change the setup or renegotiate the target.

4. Record the agreed targets in the runbook (§5).

**Verify:** The runbook states RPO and RTO, signed off by the business owner, and the last restore test's duration is within the RTO.

---

## 8. Disaster-recovery drill and second site (Later)

**Why:** Real disasters (fire, flood, a long power or network outage, ransomware) hit several systems at once, and nobody has practised the steps. A drill finds the gaps while there's time to fix them.

**Steps**

1. Once a year, on a planned date, simulate losing the primary site:
   - Restore the database from **off-site** backups only (§1) onto a server in the secondary location
   - Deploy the app there with the normal pipeline (§2 of [10](10-cicd-deployment.md)), pointing to the restored database
   - Switch DNS or the load balancer for a test group of users
   - Use only the runbook; note every step that was missing or wrong

2. Measure the achieved RPO (newest restored data vs. the simulated disaster time) and RTO (start to working system) against the targets (§7).

3. Write a short report: what worked, what failed, actions with owners and dates. Update the runbook.

4. For systems where the RTO is short (e.g. production lines stop without it), keep a warm standby at a second site:
   - **SQL Server:** Always On availability groups or log shipping to the second site
   - **PostgreSQL:** streaming replication to a standby, with a tested promotion procedure
   - The app deployed (but idle or serving reads) at the second site, ready for a DNS/load-balancer switch

**Verify:** The drill report exists, achieved RPO/RTO are within targets (or there's a dated plan to close the gap), and the runbook was updated afterwards.
