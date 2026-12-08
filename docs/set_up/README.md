# ASP.NET Core Production-Readiness Guide

A checklist plus step-by-step tutorials for taking an ASP.NET Core API from "it runs on my machine" to production in an industrial or company setting.

An API is production-ready when it is **secure by default**, **observable**, **recoverable from failure**, and **deployable without manual steps**.

## Assumptions

| Topic | Choice used in the examples |
|---|---|
| Runtime | .NET 10 (LTS) |
| API style | Minimal APIs with endpoint groups (controller equivalents noted where they differ) |
| Data | EF Core with SQL Server (PostgreSQL notes where it differs) |
| Client | One web frontend (SPA) on the same site as the API |
| Auth | ASP.NET Core Identity with **cookie** authentication, roles and policies |
| Solution name | `MyApp` with projects `MyApp.Api`, `MyApp.Application`, `MyApp.Domain`, `MyApp.Infrastructure` |

Package versions in the examples are illustrative. Check nuget.org for the current release before you install anything.

## Priority tags

| Tag | Meaning |
|---|---|
| **Must** | Do it before the first production release |
| **Should** | Do it within the first months of running in production |
| **Later** | Do it when scale, team size or compliance demands it |

## Contents

| # | File | What it covers |
|---|---|---|
| 00 | [Program.cs reference](00-program-cs-reference.md) | The assembled `Program.cs` and the middleware order |
| 01 | [Architecture & project structure](01-architecture.md) | Layers, DI, build settings, architecture tests |
| 02 | [Configuration & secrets](02-configuration-secrets.md) | Options pattern, secrets, Data Protection, feature flags |
| 03 | [Security](03-security.md) | Identity, cookies, roles, policies, CSRF, CORS, headers, rate limiting, validation |
| 04 | [Data & persistence](04-data-persistence.md) | Migrations, concurrency, transactions, auditing, soft delete, indexes |
| 05 | [API design](05-api-design.md) | ProblemDetails, status codes, pagination, DTOs, OpenAPI, versioning |
| 06 | [Reliability & resilience](06-reliability.md) | Cancellation, HTTP resilience, DB retries, idempotency, jobs, outbox |
| 07 | [Observability](07-observability.md) | Structured logging, trace IDs, health checks, OpenTelemetry, alerts |
| 08 | [Performance](08-performance.md) | Async, query shaping, compression, caching, load testing |
| 09 | [Testing](09-testing.md) | Unit, integration, Testcontainers, authorization tests, migration tests |
| 10 | [CI/CD & deployment](10-cicd-deployment.md) | Pipeline, artifacts, migrations in CD, containers, reverse proxy |
| 11 | [Operations](11-operations.md) | Backups, restore tests, security audit log, runbook, retention, DR |
| — | [CHECKLIST.md](CHECKLIST.md) | All items on one page, to tick off |

## Suggested build order

Build the foundation before features, so every feature inherits security, logging and error handling for free.

1. Solution structure, DI extension methods, Options pattern with startup validation → [01](01-architecture.md), [02](02-configuration-secrets.md)
2. DbContext, first migration, audit-column interceptor, UTC convention → [04](04-data-persistence.md)
3. ProblemDetails + global exception handler, structured logging with trace IDs → [05](05-api-design.md), [07](07-observability.md)
4. Identity with cookie auth, roles, policies, fallback policy, antiforgery, CORS → [03](03-security.md)
5. Health checks, rate limiting, security headers → [03](03-security.md), [07](07-observability.md)
6. Integration test setup (`WebApplicationFactory` + Testcontainers) → [09](09-testing.md)
7. CI pipeline with build, test and migration bundle → [10](10-cicd-deployment.md)
8. Business features, each with validation, pagination and authorization tests → [05](05-api-design.md), [09](09-testing.md)
9. Staging deployment, backups, restore test, runbook → [10](10-cicd-deployment.md), [11](11-operations.md)
10. Production go-live once every **Must** item in [CHECKLIST.md](CHECKLIST.md) is ticked

## How each guide is laid out

Every file starts with its checklist. Each checklist item then has its own section with:

- **Why**: what goes wrong without it
- **Steps**: numbered, with the commands and code to add
- **Verify**: how to confirm it works
