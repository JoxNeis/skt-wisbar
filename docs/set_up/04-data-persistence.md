# 04 · Data & Persistence

The database is the hardest part to fix later, so its rules are set on day one. Examples use SQL Server; PostgreSQL differences are noted.

## Checklist

- [ ] **Must**: Schema changes only through EF Core migrations, reviewed in pull requests like code
- [ ] **Must**: Production migrations applied by CI/CD, never `Database.Migrate()` at startup
- [ ] **Must**: Optimistic concurrency on records several users edit; `409 Conflict` on clashes
- [ ] **Must**: Transactions around multi-step writes
- [ ] **Must**: Audit columns filled by a `SaveChanges` interceptor
- [ ] **Must**: UTC everywhere in storage
- [ ] **Must**: `AsNoTracking()` for read-only queries; no lazy loading
- [ ] **Should**: Soft delete for business records that must stay traceable
- [ ] **Should**: Indexes on columns used in filters and sorting
- [ ] **Should**: Seed data separate from migrations
- [ ] **Later**: Full change history (temporal tables or an audit-log table)
- [ ] **Later**: Read replicas or CQRS read models for heavy reporting

---

## Setup used in this guide

```bash
dotnet add src/MyApp.Infrastructure package Microsoft.EntityFrameworkCore.SqlServer
#   PostgreSQL instead: Npgsql.EntityFrameworkCore.PostgreSQL
dotnet add src/MyApp.Api package Microsoft.EntityFrameworkCore.Design
dotnet tool install --global dotnet-ef
```

The `dotnet ef` commands build the API's service provider at design time. Locally they use your User Secrets connection string. In CI, set a placeholder `ConnectionStrings__Default` environment variable ([10](10-cicd-deployment.md) §1), because `AddInfrastructure()` refuses to start without one. Commands like `migrations add`, `script` and `bundle` don't connect to it.

Entity configuration lives in one class per entity:

```csharp
// MyApp.Infrastructure/Persistence/Configurations/OrderConfiguration.cs
public sealed class OrderConfiguration : IEntityTypeConfiguration<Order>
{
    public void Configure(EntityTypeBuilder<Order> b)
    {
        b.ToTable("Orders");
        b.HasKey(o => o.Id);
        b.Property(o => o.Number).HasMaxLength(20).IsRequired();
        b.Property(o => o.Total).HasPrecision(18, 2);
        b.Property(o => o.Status).HasConversion<string>().HasMaxLength(20);
        b.Property(o => o.RowVersion).IsRowVersion();            // §3
        b.HasIndex(o => o.Number).IsUnique();                    // §9
        b.HasQueryFilter(o => !o.IsDeleted);                     // §8
    }
}
```

`AppDbContext.OnModelCreating` picks these up with `ApplyConfigurationsFromAssembly` ([03](03-security.md) §1).

---

## 1. Schema changes only through migrations (Must)

**Why:** A column added by hand on the production server doesn't exist in staging, in the tests or on a colleague's laptop. Migrations make the schema versioned, repeatable and reviewable.

**Steps**

1. Change the entity or its configuration, then create a migration with a descriptive name:

   ```bash
   dotnet ef migrations add AddOrderApprovalDate \
     -p src/MyApp.Infrastructure -s src/MyApp.Api -o Persistence/Migrations
   ```

2. **Read the generated file** before committing. Check for:
   - `DropColumn` / `DropTable` you didn't intend (EF sometimes drops and re-creates when you rename)
   - Renames: replace drop+add with `migrationBuilder.RenameColumn(...)` to keep data
   - New `NOT NULL` columns on tables with data: they need a `defaultValue` or a backfill step

3. Review the SQL it will run:

   ```bash
   dotnet ef migrations script <PreviousMigration> AddOrderApprovalDate \
     -p src/MyApp.Infrastructure -s src/MyApp.Api
   ```

4. Rules for the team:
   - Never edit a migration that has been applied anywhere shared. Add a new one instead.
   - `dotnet ef migrations remove` only for a migration that no one else has applied yet.
   - Merge conflicts in `AppDbContextModelSnapshot.cs`: take main's version, remove your migration, and re-add it.

5. Make CI fail when someone changed the model but forgot the migration:

   ```bash
   dotnet ef migrations has-pending-model-changes -p src/MyApp.Infrastructure -s src/MyApp.Api
   ```

**Verify:** A pull request that changes an entity without a migration fails CI.

---

## 2. Production migrations applied by CI/CD (Must)

**Why:** `Database.Migrate()` at startup sounds convenient, but with two instances both try to migrate at once. A failed migration also crashes the app at boot. And it forces the app's database login to have rights to drop tables.

**Steps**

1. Allow automatic migration **only** in Development:

   ```csharp
   if (app.Environment.IsDevelopment())
   {
       await using var scope = app.Services.CreateAsyncScope();
       await scope.ServiceProvider.GetRequiredService<AppDbContext>().Database.MigrateAsync();
   }
   ```

2. For staging and production, choose one artifact and build it in CI:

   | Option | Command | When to choose |
   |---|---|---|
   | **Migration bundle** (an executable) | `dotnet ef migrations bundle --self-contained -r linux-x64 -o efbundle -p src/MyApp.Infrastructure -s src/MyApp.Api` | The pipeline can run a program against the DB |
   | **Idempotent SQL script** | `dotnet ef migrations script --idempotent -o migrate.sql -p src/MyApp.Infrastructure -s src/MyApp.Api` | A DBA must review and run the SQL |

3. Run it in the pipeline **before** deploying the new app version, with a separate login that has DDL rights:

   ```bash
   ./efbundle --connection "$MIGRATION_CONNECTION_STRING"
   ```

4. Write migrations so the **previous** app version still works on the new schema (needed for rollback and zero-downtime deploys). The pattern is "expand, then contract":
   - Release 1: add the new column as nullable; app writes both old and new
   - Release 2: backfill, switch reads to the new column
   - Release 3: drop the old column

   The pipeline itself is in [10](10-cicd-deployment.md) §4.

**Verify:** `grep -rn "Migrate()" src/` finds only the Development-guarded call.

---

## 3. Optimistic concurrency (Must)

**Why:** Two clerks open the same order. Clerk A changes the quantity and saves. Clerk B, still looking at the old data, changes the price and saves, silently overwriting A's change ("last write wins"). A version column detects this.

**Steps**

1. Add a version column to entities that several users edit:

   ```csharp
   public byte[] RowVersion { get; private set; } = default!;
   ```

   ```csharp
   b.Property(o => o.RowVersion).IsRowVersion();   // SQL Server rowversion, changed on every update
   ```

   PostgreSQL: use the system column `xmin` instead: `public uint Version { get; private set; }` with `b.Property(o => o.Version).IsRowVersion();` (Npgsql maps it to `xmin`).

2. Send the version to the client in the DTO (as base64) and require it back on update:

   ```csharp
   public sealed record OrderDto(Guid Id, string Number, decimal Total, string Status,
                                 string CreatedBy, string RowVersion);

   public sealed record UpdateOrderRequest(decimal Total, string? Notes, string RowVersion);
   ```

3. In the update handler, tell EF which version the client saw. This is the step people forget; without it, EF only compares against the version loaded a few milliseconds earlier in the same request:

   ```csharp
   var order = await db.Orders.FirstOrDefaultAsync(o => o.Id == id, ct)
       ?? throw new NotFoundException("Order", id);

   db.Entry(order).Property(o => o.RowVersion).OriginalValue = Convert.FromBase64String(req.RowVersion);

   order.Update(req.Total, req.Notes);
   await db.SaveChangesAsync(ct);   // throws DbUpdateConcurrencyException if someone saved in between
   ```

   (`IAppDbContext` needs `EntityEntry<T> Entry<T>(T entity) where T : class;` for this.)

4. The global exception handler maps `DbUpdateConcurrencyException` to `409 Conflict` ([05](05-api-design.md) §1). The frontend shows "This order was changed by someone else. Reload and try again."

**Verify:** Load an order in two browser tabs. Save in tab 1, then save in tab 2. Tab 2 gets `409`.

---

## 4. Transactions around multi-step writes (Must)

**Why:** If step 2 of 3 fails, you're left with half an order: lines written, stock not reserved.

**Steps**

1. Prefer **one `SaveChangesAsync()` per use case**. EF Core wraps a single `SaveChanges` in a transaction automatically, so everything tracked is saved together or not at all:

   ```csharp
   var order = Order.Create(number, total);
   db.Orders.Add(order);
   stockItem.Reserve(quantity);        // tracked entity, modified
   await db.SaveChangesAsync(ct);      // one transaction for both
   ```

2. When you truly need several `SaveChanges` (e.g. you need a generated ID midway) or raw SQL in the same unit, use an explicit transaction **inside an execution strategy**. `EnableRetryOnFailure` ([06](06-reliability.md) §3) refuses user-started transactions otherwise:

   ```csharp
   var strategy = db.Database.CreateExecutionStrategy();

   await strategy.ExecuteAsync(async () =>
   {
       await using var tx = await db.Database.BeginTransactionAsync(ct);

       db.Orders.Add(order);
       await db.SaveChangesAsync(ct);

       await db.Database.ExecuteSqlAsync($"UPDATE Stock SET Reserved = Reserved + {qty} WHERE ItemId = {itemId}", ct);

       await tx.CommitAsync(ct);
   });
   ```

   (`IAppDbContext` needs `DatabaseFacade Database { get; }` for this.)

3. Never call external services (email, HTTP) inside a transaction. If the email fails, should the order roll back? Use the outbox pattern instead ([06](06-reliability.md) §7).

**Verify:** Throw an exception between the two steps in a test. Neither change appears in the database.

---

## 5. Audit columns via interceptor (Must)

**Why:** "Who changed this and when?" is the first question in every incident and audit. Setting these fields by hand in each handler means some get forgotten.

**Steps**

1. Create a base class in Domain:

   ```csharp
   // MyApp.Domain/Common/AuditableEntity.cs
   public abstract class AuditableEntity
   {
       public DateTimeOffset CreatedAt { get; private set; }
       public string CreatedBy { get; private set; } = default!;
       public DateTimeOffset? UpdatedAt { get; private set; }
       public string? UpdatedBy { get; private set; }

       public bool IsDeleted { get; private set; }            // §8
       public DateTimeOffset? DeletedAt { get; private set; }
       public string? DeletedBy { get; private set; }
   }
   ```

2. Write the interceptor in Infrastructure:

   ```csharp
   // MyApp.Infrastructure/Persistence/AuditInterceptor.cs
   public sealed class AuditInterceptor(ICurrentUser currentUser, TimeProvider clock) : SaveChangesInterceptor
   {
       public override InterceptionResult<int> SavingChanges(DbContextEventData e, InterceptionResult<int> result)
       {
           Apply(e.Context);
           return base.SavingChanges(e, result);
       }

       public override ValueTask<InterceptionResult<int>> SavingChangesAsync(
           DbContextEventData e, InterceptionResult<int> result, CancellationToken ct = default)
       {
           Apply(e.Context);
           return base.SavingChangesAsync(e, result, ct);
       }

       private void Apply(DbContext? ctx)
       {
           if (ctx is null) return;
           var now = clock.GetUtcNow();
           var user = currentUser.UserId ?? "system";

           foreach (var entry in ctx.ChangeTracker.Entries<AuditableEntity>())
           {
               switch (entry.State)
               {
                   case EntityState.Added:
                       entry.Property(nameof(AuditableEntity.CreatedAt)).CurrentValue = now;
                       entry.Property(nameof(AuditableEntity.CreatedBy)).CurrentValue = user;
                       break;

                   case EntityState.Modified:
                       entry.Property(nameof(AuditableEntity.UpdatedAt)).CurrentValue = now;
                       entry.Property(nameof(AuditableEntity.UpdatedBy)).CurrentValue = user;
                       break;

                   case EntityState.Deleted:                       // soft delete, §8
                       entry.State = EntityState.Modified;
                       entry.Property(nameof(AuditableEntity.IsDeleted)).CurrentValue = true;
                       entry.Property(nameof(AuditableEntity.DeletedAt)).CurrentValue = now;
                       entry.Property(nameof(AuditableEntity.DeletedBy)).CurrentValue = user;
                       break;
               }
           }
       }
   }
   ```

3. Register it (already shown in [01](01-architecture.md) §2):

   ```csharp
   services.AddScoped<AuditInterceptor>();
   services.AddDbContext<AppDbContext>((sp, o) => o
       .UseSqlServer(cs)
       .AddInterceptors(sp.GetRequiredService<AuditInterceptor>()));
   ```

4. Caveat: `ExecuteUpdateAsync` / `ExecuteDeleteAsync` go straight to SQL and skip interceptors. Set audit columns yourself in those calls, or don't use them on audited tables.

**Verify:** Create an order through the API. `CreatedBy` holds your user ID and `CreatedAt` is the current UTC time.

---

## 6. UTC everywhere in storage (Must)

**Why:** Servers, containers and users can be in different time zones (WIB, WITA, WIT, or UTC in the cloud). Mixing local times makes reports off by hours and breaks daylight-saving countries.

**Steps**

1. Use `DateTimeOffset` for points in time, and `DateOnly` for calendar dates (delivery date, birth date).
2. Get the time from `TimeProvider` (registered in [01](01-architecture.md) §2), never `DateTime.Now`:

   ```csharp
   public sealed class CreateOrderHandler(IAppDbContext db, TimeProvider clock)
   {
       // clock.GetUtcNow()
   }
   ```

3. PostgreSQL: Npgsql maps `DateTimeOffset` to `timestamptz` and accepts only offset `+00:00`. Always pass UTC values.
4. If legacy tables use `DateTime`, force UTC on read:

   ```csharp
   protected override void ConfigureConventions(ModelConfigurationBuilder b)
   {
       b.Properties<DateTime>().HaveConversion<UtcDateTimeConverter>();
   }

   public sealed class UtcDateTimeConverter() : ValueConverter<DateTime, DateTime>(
       v => v.ToUniversalTime(),
       v => DateTime.SpecifyKind(v, DateTimeKind.Utc));
   ```

5. Return ISO-8601 with offset from the API (`2026-12-08T06:00:00+00:00`, the default for `DateTimeOffset`). The frontend converts to the user's zone (`Intl.DateTimeFormat` with `timeZone: "Asia/Jakarta"`).
6. For "today's orders" reports, convert the local day's boundaries to UTC before querying.

**Verify:** `grep -rn "DateTime.Now" src/` returns nothing.

---

## 7. `AsNoTracking()` for reads; no lazy loading (Must)

**Why:** Tracking costs memory and CPU for entities you'll never save. Lazy loading silently fires one query per row (N+1) the moment you touch a navigation property.

**Steps**

1. For read endpoints, project straight to DTOs. Projections aren't tracked and fetch only the needed columns:

   ```csharp
   var items = await db.Orders
       .Where(o => o.Status == OrderStatus.Submitted)
       .OrderByDescending(o => o.CreatedAt)
       .Select(o => new OrderListItemDto(o.Id, o.Number, o.Total, o.Status.ToString(), o.CreatedAt))
       .ToListAsync(ct);
   ```

2. When you need whole entities only to read, add `AsNoTracking()`:

   ```csharp
   var order = await db.Orders.AsNoTracking().Include(o => o.Lines).FirstOrDefaultAsync(o => o.Id == id, ct);
   ```

3. Don't install `Microsoft.EntityFrameworkCore.Proxies`, and don't call `UseLazyLoadingProxies()`. Load related data explicitly with `Include` or projections.

4. Development aid: log a warning for possible N+1 patterns and slow queries ([08](08-performance.md) §5).

**Verify:** With EF SQL logging on in Development (`"Microsoft.EntityFrameworkCore.Database.Command": "Information"`), loading a list of 50 orders produces one SQL query, not 51.

---

## 8. Soft delete (Should)

**Why:** In business systems, "deleted" orders, customers or items often must stay for audit, reporting and foreign keys. Hard deletes lose history and fail on referenced rows.

**Steps**

1. The `IsDeleted`, `DeletedAt`, `DeletedBy` fields and the interceptor logic are already in §5. Handlers just call `db.Orders.Remove(order)`, and the interceptor turns that into an update.

2. Hide deleted rows by default with a global query filter (in each configuration):

   ```csharp
   b.HasQueryFilter(o => !o.IsDeleted);
   ```

3. Let unique indexes ignore deleted rows, so a deleted order number can be reused if your rules allow it:

   ```csharp
   b.HasIndex(o => o.Number).IsUnique().HasFilter("[IsDeleted] = 0");   // PostgreSQL: "\"IsDeleted\" = false"
   ```

4. Admin screens that need deleted rows use `IgnoreQueryFilters()`:

   ```csharp
   var all = await db.Orders.IgnoreQueryFilters().Where(o => o.IsDeleted).ToListAsync(ct);
   ```

5. Personal data with a legal deletion requirement must be truly deleted or anonymised. Soft delete alone is not enough ([11](11-operations.md) §6).

**Verify:** `DELETE /api/orders/{id}` returns `204`. `GET` on it then returns `404`, but the row is still in the table with `IsDeleted = 1`.

---

## 9. Indexes (Should)

**Why:** A query that takes 5 ms on 1,000 test rows can take 5 seconds on 2 million production rows without the right index.

**Steps**

1. EF Core creates an index on every foreign key by convention. Check that each one exists in the generated migration.
2. Add indexes for the columns you filter and sort on most:

   ```csharp
   b.HasIndex(o => o.Number).IsUnique();
   b.HasIndex(o => new { o.Status, o.CreatedAt });         // "submitted orders, newest first"
   b.HasIndex(o => o.CustomerId).IncludeProperties(o => new { o.Total, o.Status });   // SQL Server covering index
   ```

   Column order in a composite index matters: put equality filters (`Status = ...`) before range/sort columns (`CreatedAt`).

3. Find the missing ones with real data:
   - **SQL Server**: Query Store (top resource-consuming queries) and the execution plan's "missing index" hints
   - **PostgreSQL**: the `pg_stat_statements` extension and `EXPLAIN (ANALYZE, BUFFERS)`

4. Don't index everything: each index slows down writes. Review indexes that are never used.

**Verify:** On staging with a realistic data volume, run the main list queries' execution plans. They should show index seeks, not full table scans.

---

## 10. Seed data separate from migrations (Should)

**Why:** Roles, permissions and the first admin account differ per environment, and passwords must not be in migrations. Test data must never reach production.

**Two kinds of seed data**

| Kind | Example | Where |
|---|---|---|
| Fixed reference data, same everywhere | Order statuses, units of measure | `HasData()` in the entity configuration (goes into migrations) |
| Environment-specific or secret | Roles, permissions, first admin, demo data | A seeder class run on demand |

**Steps**

1. Write an idempotent seeder (safe to run many times):

   ```csharp
   // MyApp.Infrastructure/Persistence/DataSeeder.cs
   public sealed class DataSeeder(
       RoleManager<IdentityRole> roles, UserManager<AppUser> users,
       IConfiguration config, ILogger<DataSeeder> log)
   {
       public async Task SeedAsync()
       {
           foreach (var role in Roles.All)
               if (!await roles.RoleExistsAsync(role))
                   await roles.CreateAsync(new IdentityRole(role));

           var email = config["Seed:AdminEmail"];
           var password = config["Seed:AdminPassword"];   // from env var / vault, only for the first run
           if (email is null || password is null) return;

           if (await users.FindByEmailAsync(email) is null)
           {
               var admin = new AppUser { UserName = email, Email = email, FullName = "Administrator", EmailConfirmed = true };
               var result = await users.CreateAsync(admin, password);
               if (!result.Succeeded)
                   throw new InvalidOperationException(string.Join("; ", result.Errors.Select(e => e.Description)));
               await users.AddToRoleAsync(admin, Roles.Admin);
               log.LogInformation("Seeded admin user {Email}", email);
           }
       }
   }
   ```

2. Register it (`services.AddScoped<DataSeeder>();`) and add a `--seed` switch to `Program.cs`, right after `builder.Build()`:

   ```csharp
   if (args.Contains("--seed"))
   {
       await using var scope = app.Services.CreateAsyncScope();
       await scope.ServiceProvider.GetRequiredService<DataSeeder>().SeedAsync();
       return;
   }
   ```

3. Run it from the pipeline after migrations, or by hand on first deployment:

   ```bash
   Seed__AdminEmail=admin@myapp.example Seed__AdminPassword='...' dotnet MyApp.Api.dll --seed
   ```

   Then remove the password variable and have the admin change the password at first login.

4. Keep demo/test data in a separate `DemoDataSeeder` that refuses to run when `IsProduction()`.

**Verify:** Running `--seed` twice creates no duplicates and no errors.

---

## 11. Full change history (Later)

**Why:** Audit columns tell you who changed a row last. Regulated data (finance, quality records) often must show **every** previous value.

**Option A: SQL Server temporal tables** (no code in the app)

1. Mark the table as temporal:

   ```csharp
   b.ToTable("Orders", t => t.IsTemporal());
   ```

2. Add a migration. SQL Server now keeps every old version in `OrdersHistory` automatically.
3. Query history:

   ```csharp
   var asOfLastMonth = await db.Orders.TemporalAsOf(lastMonthUtc).FirstOrDefaultAsync(o => o.Id == id, ct);
   var allVersions = await db.Orders.TemporalAll().Where(o => o.Id == id)
       .OrderBy(o => EF.Property<DateTime>(o, "PeriodStart")).ToListAsync(ct);
   ```

**Option B: an audit-log table** (any database, including PostgreSQL)

1. Create an `AuditLog` entity: `Id, EntityName, EntityId, Action, ChangesJson, UserId, Timestamp`.
2. In the interceptor from §5, for each modified entry, collect changed properties:

   ```csharp
   var changes = entry.Properties
       .Where(p => p.IsModified && !Equals(p.OriginalValue, p.CurrentValue))
       .ToDictionary(p => p.Metadata.Name, p => new { old = p.OriginalValue, @new = p.CurrentValue });
   ```

3. Add an `AuditLog` row with `JsonSerializer.Serialize(changes)` in the same `SaveChanges`, so it commits atomically with the change.
4. Exclude sensitive fields (password hashes, tokens) from the log.

**Verify:** Change an order's total twice. History shows all three values with who and when.

---

## 12. Read replicas or CQRS read models (Later)

**Why:** Big reports (monthly production, stock valuation) can lock tables and slow down the clerks entering orders.

**Steps (when you get there)**

1. Measure first: confirm with Query Store / `pg_stat_statements` that reporting queries are what slows down writes.
2. Cheapest fix: run reports with `READ COMMITTED SNAPSHOT` enabled (SQL Server) so readers don't block writers. PostgreSQL behaves this way already.
3. Next step: a read replica plus a second, read-only context:

   ```csharp
   public sealed class ReportingDbContext(DbContextOptions<ReportingDbContext> o) : DbContext(o) { /* DbSets or keyless views */ }

   services.AddDbContext<ReportingDbContext>(o => o
       .UseSqlServer(config.GetConnectionString("ReadReplica"))
       .UseQueryTrackingBehavior(QueryTrackingBehavior.NoTracking));
   ```

   Replicas lag behind by seconds. Never read from them right after a write in the same flow.

4. Beyond that: precomputed read models (summary tables updated by background jobs or events), or a separate reporting database/warehouse.

**Verify:** The reporting endpoints' queries appear on the replica's monitoring, not the primary's.
