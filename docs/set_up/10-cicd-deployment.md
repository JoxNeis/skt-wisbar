# 10 · CI/CD & Deployment

A release is a pipeline run, not a person copying files to a server. Examples use GitHub Actions; Azure DevOps and GitLab CI have direct equivalents.

## Checklist

- [ ] **Must**: Pipeline on every push: restore, build, test, publish
- [ ] **Must**: Same build artifact promoted dev → staging → production; only config differs
- [ ] **Must**: Staging environment that mirrors production
- [ ] **Must**: Database migration step in the pipeline before the new app version starts
- [ ] **Must**: Rollback plan: previous artifact redeployable in minutes
- [ ] **Should**: Container image, non-root user, minimal base image
- [ ] **Should**: Reverse proxy in front of Kestrel with forwarded headers configured
- [ ] **Should**: Branch protection: pull request + review + green pipeline before merging
- [ ] **Later**: Zero-downtime deployment and multiple instances behind a load balancer

---

## 1. Pipeline on every push (Must)

**Why:** "It builds on my machine" isn't a release process. A pipeline proves every change builds and passes tests in a clean environment, every time.

**Steps**

1. Pin tools in the repository so CI uses the same versions as developers:

   ```bash
   dotnet new globaljson --sdk-version 10.0.100 --roll-forward latestFeature
   dotnet new tool-manifest
   dotnet tool install dotnet-ef
   ```

   Commit `global.json` and `.config/dotnet-tools.json`.

2. Create `.github/workflows/ci.yml`:

   ```yaml
   name: ci

   on:
     pull_request:
     push:
       branches: [main]

   jobs:
     build:
       runs-on: ubuntu-latest
       steps:
         - uses: actions/checkout@v4          # check for newer major versions
         - uses: actions/setup-dotnet@v4
           with:
             global-json-file: global.json

         - run: dotnet restore
         - run: dotnet build --no-restore -c Release -p:Version=1.0.${{ github.run_number }}
         - run: dotnet test --no-build -c Release --collect:"XPlat Code Coverage"

         - run: dotnet tool restore
         - name: Model and migrations in sync
           run: dotnet ef migrations has-pending-model-changes -p src/MyApp.Infrastructure -s src/MyApp.Api
           env:
             # dotnet-ef builds the app's service provider at design time, and AddInfrastructure()
             # requires a connection string. A placeholder is enough: these steps never connect.
             # (Set it only on these steps, so it can't override the test database in `dotnet test`.)
             ConnectionStrings__Default: "Server=placeholder;Database=placeholder;TrustServerCertificate=True"
         - run: dotnet list package --vulnerable --include-transitive

         - name: Migration bundle
           run: >
             dotnet ef migrations bundle --self-contained -r linux-x64 -o out/efbundle
             -p src/MyApp.Infrastructure -s src/MyApp.Api --configuration Release
           env:
             ConnectionStrings__Default: "Server=placeholder;Database=placeholder;TrustServerCertificate=True"

         - name: Publish API
           run: dotnet publish src/MyApp.Api -c Release -o out/api -p:Version=1.0.${{ github.run_number }}

         - uses: actions/upload-artifact@v4
           if: github.ref == 'refs/heads/main'
           with:
             name: release-1.0.${{ github.run_number }}
             path: out/
             retention-days: 30
   ```

3. Keep it fast (under ~10 minutes). Slow pipelines get bypassed.

4. Servers inside a company network that GitHub's cloud runners can't reach: install a **self-hosted runner** (or an Azure DevOps agent) on a machine inside the network, and run only the deploy jobs there.

**Verify:** Open a pull request with a failing test. The check turns red and shows the failing test name.

---

## 2. Build once, promote the same artifact (Must)

**Why:** Rebuilding for production means production runs code that was never tested; a package restore or compiler change in between can change the output. Promoting one artifact guarantees staging tested exactly what production runs.

**Steps**

1. The `build` job (§1) produces one versioned artifact: `release-1.0.<run>` with the API and the migration bundle.
2. Deploy jobs download that artifact. They never call `dotnet build` or `dotnet publish`:

   ```yaml
     deploy-staging:
       needs: build
       if: github.ref == 'refs/heads/main'
       runs-on: [self-hosted, staging]        # or ubuntu-latest for cloud targets
       environment: staging
       steps:
         - uses: actions/download-artifact@v4
           with: { name: release-1.0.${{ github.run_number }}, path: out }
         - name: Migrate database
           run: chmod +x out/efbundle && out/efbundle --connection "${{ secrets.MIGRATION_CONNECTION_STRING }}"
         - name: Deploy
           run: ./deploy/deploy.sh out/api staging
         - name: Smoke test
           run: curl --fail --retry 10 --retry-delay 3 https://staging-api.myapp.example/health/ready

     deploy-production:
       needs: deploy-staging
       runs-on: [self-hosted, production]
       environment: production                # configure "required reviewers" on this environment
       steps:
         # same steps, production secrets and URL
   ```

3. Everything that differs between environments comes from configuration: `ASPNETCORE_ENVIRONMENT`, environment variables and secrets ([02](02-configuration-secrets.md)). Nothing environment-specific is compiled in.

4. Stamp the version (`-p:Version=...`) and expose it, e.g. in `/auth/me` or a `/version` endpoint, so you always know what's running where.

**Verify:** The version shown by staging and, later, by production for the same release is identical, and production's deploy log shows no build step.

---

## 3. Staging that mirrors production (Must)

**Why:** Bugs hide in differences: "works on staging" means little if staging uses SQLite while production uses SQL Server, or skips HTTPS.

**Steps**

1. Match production on everything that affects behaviour:

   | Aspect | Staging must match production |
   |---|---|
   | Database engine and major version | Yes |
   | OS / container base image | Yes |
   | Reverse proxy and HTTPS | Yes |
   | Authentication setup (cookie settings, SSO provider) | Yes (a separate test tenant/realm is fine) |
   | `ASPNETCORE_ENVIRONMENT` | `Staging` (not `Development`) |
   | Data volume | Similar order of magnitude for performance tests |
   | Secrets | Separate values, same mechanism |

2. Fill it with realistic data: an **anonymized** copy of production (names, phone numbers, emails scrambled; [11](11-operations.md) §6) or generated data at production scale.

3. Create one test account per role, so testers can check permissions.

4. Every production deployment goes through staging first. No exceptions for "small fixes".

**Verify:** List both environments' versions of: DB engine, OS image, proxy, .NET runtime. The lists match.

---

## 4. Migrations in the pipeline (Must)

**Why:** The database must be ready before the new code that depends on it starts. Running migrations from the pipeline (not at app startup) gives one controlled, logged step that stops the release if it fails ([04](04-data-persistence.md) §2).

**Steps**

1. The `build` job creates the migration bundle (§1). It's a single executable containing all migrations.

2. The deploy job runs it **before** deploying the app (§2), with a dedicated login that has schema-change rights:

   ```bash
   out/efbundle --connection "$MIGRATION_CONNECTION_STRING"
   ```

   The app itself keeps its lower-privileged login ([02](02-configuration-secrets.md) §3).

3. If the migration fails, the job stops and the old app version keeps running on the old schema.

4. If a DBA must review SQL first, use the idempotent script instead, attach `migrate.sql` to the release, and have the pipeline wait for approval before running it:

   ```bash
   dotnet ef migrations script --idempotent -o out/migrate.sql -p src/MyApp.Infrastructure -s src/MyApp.Api
   ```

5. Back up the database (or confirm the latest backup is fresh) before migrations that change or drop data.

6. Run the seeder after migrations if roles or permissions changed ([04](04-data-persistence.md) §10).

**Verify:** Break a migration on purpose on staging. The pipeline stops at "Migrate database", and the running app is unaffected.

---

## 5. Rollback plan (Must)

**Why:** Some bugs only show up in production. The question is whether recovering takes 3 minutes or 3 hours.

**Steps**

1. Keep the last several release artifacts (artifact retention ≥ 30 days, or push them to a package/container registry).

2. Make rolling back **the same deployment**, with an older artifact. A manually triggered workflow:

   ```yaml
   name: rollback
   on:
     workflow_dispatch:
       inputs:
         version: { description: "Release to redeploy, e.g. 1.0.142", required: true }
   jobs:
     rollback-production:
       runs-on: [self-hosted, production]
       environment: production
       steps:
         - name: Download previous release
           run: gh run download --name "release-${{ inputs.version }}" --dir out   # needs GH_TOKEN
         - run: ./deploy/deploy.sh out/api production
         - run: curl --fail --retry 10 --retry-delay 3 https://api.myapp.example/health/ready
   ```

   Rollback **skips** the migration step: the old app runs on the new schema.

3. That only works if migrations are backward-compatible for one release (the expand/contract pattern, [04](04-data-persistence.md) §2). Make it a review rule: "Can the previous version run against this schema?"

4. Avoid database "down" migrations in production. If data must be repaired, write a forward fix.

5. For risky features, prefer a feature flag ([02](02-configuration-secrets.md) §6): turning it off is faster than any rollback.

6. Write the procedure in the runbook ([11](11-operations.md) §5) and practice it once on staging.

**Verify:** On staging, deploy release N, then roll back to N-1 with the workflow. Time it; it should take minutes.

---

## 6. Container image (Should)

**Why:** A container packs the app with its exact runtime, so "works on staging" means the same bits run in production. Running as non-root and on a minimal image limits what an attacker can do after a breach.

**Steps**

1. Option A: let the SDK build the image, no Dockerfile needed:

   ```bash
   dotnet publish src/MyApp.Api -c Release /t:PublishContainer \
     -p ContainerRepository=registry.myapp.example/myapp-api \
     -p ContainerImageTag=1.0.142 \
     -p ContainerFamily=noble-chiseled-extra
   ```

2. Option B: a multi-stage Dockerfile, when you need more control:

   ```dockerfile
   # build stage
   FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
   WORKDIR /src
   COPY global.json Directory.Build.props Directory.Packages.props ./
   COPY src/MyApp.Api/MyApp.Api.csproj                       src/MyApp.Api/
   COPY src/MyApp.Application/MyApp.Application.csproj       src/MyApp.Application/
   COPY src/MyApp.Domain/MyApp.Domain.csproj                 src/MyApp.Domain/
   COPY src/MyApp.Infrastructure/MyApp.Infrastructure.csproj src/MyApp.Infrastructure/
   RUN dotnet restore src/MyApp.Api/MyApp.Api.csproj          # cached until a .csproj changes
   COPY src/ src/
   RUN dotnet publish src/MyApp.Api/MyApp.Api.csproj -c Release -o /app --no-restore

   # runtime stage: no shell, no package manager, non-root by default
   FROM mcr.microsoft.com/dotnet/aspnet:10.0-noble-chiseled-extra
   WORKDIR /app
   COPY --from=build /app .
   ENV ASPNETCORE_HTTP_PORTS=8080
   EXPOSE 8080
   ENTRYPOINT ["dotnet", "MyApp.Api.dll"]
   ```

   The `-extra` variant includes ICU and time-zone data, needed for culture-aware formatting, SQL Server client features and `TimeZoneInfo.FindSystemTimeZoneById("Asia/Jakarta")`.

3. Add a `.dockerignore`:

   ```
   **/bin/
   **/obj/
   .git/
   **/appsettings.*.local.json
   **/*.pfx
   .env
   ```

4. Chiseled images have no shell or `curl`, so a Dockerfile `HEALTHCHECK` with curl won't work. Use the orchestrator's HTTP probes on `/health/live` and `/health/ready` ([07](07-observability.md) §5).

5. Tag images with the version (and git SHA), never only `latest`. Scan them in CI:

   ```bash
   trivy image --exit-code 1 --severity HIGH,CRITICAL registry.myapp.example/myapp-api:1.0.142
   ```

**Verify:** `docker run --rm registry.myapp.example/myapp-api:1.0.142 whoami` fails (no shell), and `docker inspect` shows a non-root `User`.

---

## 7. Reverse proxy + forwarded headers (Should)

**Why:** A reverse proxy (Nginx, IIS, a cloud load balancer, YARP) handles TLS certificates, compression, request size limits and routing to several instances. But then every request reaches the app from the proxy's IP over HTTP. Without forwarded headers, the app thinks every user has the proxy's IP (breaking rate limits and audit logs) and that every request is plain HTTP (breaking HTTPS redirects and `Secure` cookies).

**Steps**

1. Trust the proxy's forwarded headers in the app:

   ```csharp
   services.Configure<ForwardedHeadersOptions>(o =>
   {
       o.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;
       o.KnownProxies.Add(IPAddress.Parse("10.0.0.10"));   // your proxy's IP
       // A whole subnet (e.g. a container network): add it to KnownIPNetworks
       // (.NET 10; called KnownNetworks in earlier versions)
   });
   ```

   ```csharp
   app.UseForwardedHeaders();   // first in the pipeline (00)
   ```

   Only list proxies you control. Trusting `X-Forwarded-For` from anyone lets clients fake their IP.

2. **Nginx** in front of a Linux service:

   ```nginx
   server {
       listen 443 ssl;
       http2 on;
       server_name api.myapp.example;

       ssl_certificate     /etc/ssl/myapp/fullchain.pem;
       ssl_certificate_key /etc/ssl/myapp/privkey.pem;

       client_max_body_size 10m;                 # match the app limit (03 §18)

       location / {
           proxy_pass         http://127.0.0.1:5000;
           proxy_http_version 1.1;
           proxy_set_header   Host              $host;
           proxy_set_header   X-Forwarded-For   $proxy_add_x_forwarded_for;
           proxy_set_header   X-Forwarded-Proto $scheme;
           proxy_read_timeout 60s;
       }
   }

   server {                                      # redirect HTTP to HTTPS
       listen 80;
       server_name api.myapp.example;
       return 301 https://$host$request_uri;
   }
   ```

   With the systemd service:

   ```ini
   # /etc/systemd/system/myapp-api.service
   [Unit]
   Description=MyApp API
   After=network.target

   [Service]
   WorkingDirectory=/opt/myapp/current
   ExecStart=/usr/bin/dotnet /opt/myapp/current/MyApp.Api.dll
   Restart=always
   RestartSec=5
   KillSignal=SIGINT
   TimeoutStopSec=45
   User=myapp
   Environment=ASPNETCORE_ENVIRONMENT=Production
   Environment=ASPNETCORE_URLS=http://127.0.0.1:5000
   EnvironmentFile=/etc/myapp/secrets.env

   [Install]
   WantedBy=multi-user.target
   ```

   `secrets.env` is readable only by the `myapp` user (`chmod 600`).

3. **IIS** on Windows Server: install the ASP.NET Core Hosting Bundle for .NET 10, point a site at the published folder, and set environment variables in the site's configuration. IIS integration handles forwarded headers for you.

4. Kestrel listens only on localhost or the internal network, never directly on the internet.

**Verify:** Log a request through the proxy: the request log's `ClientIp` shows the real client IP, and the auth cookie is set with `Secure`.

---

## 8. Branch protection (Should)

**Why:** Without it, one rushed push to `main` deploys untested code. Reviews also spread knowledge, so more than one person understands each part of the system.

**Steps**

1. In GitHub → Settings → Branches (or Rulesets), protect `main`:
   - Require a pull request before merging
   - Require at least 1 approval; dismiss approvals when new commits are pushed
   - Require status checks to pass: the `build` job from §1
   - Require branches to be up to date before merging
   - Block force pushes and deletion

2. Add a `CODEOWNERS` file so sensitive areas always get the right reviewer:

   ```
   # .github/CODEOWNERS
   /src/MyApp.Infrastructure/Persistence/Migrations/   @your-org/db-reviewers
   /src/MyApp.Api/Security/                             @your-org/security-reviewers
   /src/MyApp.Api/Extensions/SecurityExtensions.cs     @your-org/security-reviewers
   /.github/workflows/                                  @your-org/platform
   ```

3. Add a pull request template with the review checklist: tests added, migration backward-compatible, no secrets, no personal data in logs, authorization on new endpoints.

**Verify:** Try `git push origin main` directly. It's rejected.

---

## 9. Zero-downtime deployment (Later)

**Why:** Once the system is used across shifts or 24/7 (factories, warehouses), "deploy at night" stops being an option, and a restart drops users' in-flight work.

**Prerequisites** (all covered earlier):

- At least 2 instances behind a load balancer
- Data Protection keys shared across instances ([02](02-configuration-secrets.md) §5), so cookies work on every instance
- No in-memory state that matters (sessions, caches that must be consistent: [08](08-performance.md) §7)
- Backward-compatible migrations ([04](04-data-persistence.md) §2)
- Readiness checks that fail during shutdown ([07](07-observability.md) §5) and graceful shutdown ([06](06-reliability.md) §4)

**Steps (choose one)**

1. **Rolling update** (Kubernetes, Azure App Service, most cloud platforms): instances are replaced one at a time; each new one must pass readiness before the next old one stops. Kubernetes example:

   ```yaml
   strategy:
     type: RollingUpdate
     rollingUpdate: { maxUnavailable: 0, maxSurge: 1 }
   ```

2. **Blue-green** (works with plain VMs and Nginx): run the new version next to the old on another port, verify it, then switch the proxy:

   ```nginx
   upstream myapp_api {
       server 127.0.0.1:5001;   # green (new)
       # server 127.0.0.1:5000; # blue (old): kept for quick switch-back
   }
   ```

   `nginx -s reload` switches traffic without dropping connections. Switching back is the same edit.

3. After switching, watch error rate and latency for 15 minutes ([07](07-observability.md) §8) before stopping the old version.

**Verify:** Run the k6 script ([08](08-performance.md) §6) at low load during a deployment. It finishes with zero failed requests.
