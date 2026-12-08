# Production-Readiness Checklist (one page)

Tick items as you go. Go live when every **Must** is ticked. Each link opens the step-by-step tutorial.

**Must** = before first release · **Should** = first months · **Later** = when scale or compliance demands it

## 01 · Architecture & project structure

- [ ] **Must**: [Separate projects: Api, Application, Domain, Infrastructure](01-architecture.md#1-separate-projects-must)
- [ ] **Must**: [One DI extension method per layer](01-architecture.md#2-one-di-extension-method-per-layer-must)
- [ ] **Must**: [DI scope validation at startup](01-architecture.md#3-di-scope-validation-at-startup-must)
- [ ] **Must**: [Thin endpoints](01-architecture.md#4-thin-endpoints-must)
- [ ] **Should**: [Organize by feature](01-architecture.md#5-organize-by-feature-should)
- [ ] **Should**: [`Directory.Build.props`](01-architecture.md#6-directorybuildprops-should)
- [ ] **Should**: [Central package versions](01-architecture.md#7-central-package-versions-should)
- [ ] **Later**: [Architecture tests](01-architecture.md#8-architecture-tests-later)

## 02 · Configuration & secrets

- [ ] **Must**: [Options pattern with startup validation](02-configuration-secrets.md#1-options-pattern-with-startup-validation-must)
- [ ] **Must**: [Per-environment files](02-configuration-secrets.md#2-per-environment-files-must)
- [ ] **Must**: [Secrets in User Secrets / environment variables / vault](02-configuration-secrets.md#3-secrets-user-secrets-locally-environment-variables-or-vault-in-production-must)
- [ ] **Must**: [Rotate secrets without a code change](02-configuration-secrets.md#4-rotate-secrets-without-a-code-change-must)
- [ ] **Should**: [Persist Data Protection keys](02-configuration-secrets.md#5-persist-data-protection-keys-should)
- [ ] **Later**: [Feature flags](02-configuration-secrets.md#6-feature-flags-later)

## 03 · Security

- [ ] **Must**: [Cookie authentication with Identity](03-security.md#1-cookie-authentication-with-aspnet-core-identity-must)
- [ ] **Must**: [Return 401/403, not redirects](03-security.md#2-return-401403-not-redirects-must)
- [ ] **Must**: [Lockout and password policy](03-security.md#3-lockout-and-password-policy-must)
- [ ] **Must**: [Security stamp revalidation](03-security.md#4-security-stamp-revalidation-must)
- [ ] **Should**: [Two-factor authentication for admins](03-security.md#5-two-factor-authentication-for-admins-should)
- [ ] **Later**: [SSO with OpenID Connect](03-security.md#6-sso-with-openid-connect-later)
- [ ] **Must**: [Fallback policy](03-security.md#7-fallback-policy-authenticated-by-default-must)
- [ ] **Must**: [Named policies](03-security.md#8-named-policies-must)
- [ ] **Must**: [Resource-based checks](03-security.md#9-resource-based-checks-must)
- [ ] **Should**: [Permission claims per role](03-security.md#10-permission-claims-per-role-should)
- [ ] **Must**: [HTTPS + HSTS](03-security.md#11-https-everywhere--hsts-must)
- [ ] **Must**: [CORS limited to explicit origins](03-security.md#12-cors-limited-to-explicit-origins-must)
- [ ] **Must**: [Antiforgery (CSRF) protection](03-security.md#13-antiforgery-csrf-protection-must)
- [ ] **Should**: [Security headers](03-security.md#14-security-headers-should)
- [ ] **Must**: [Validation on every request DTO](03-security.md#15-validation-on-every-request-dto-must)
- [ ] **Must**: [Parameterized queries only](03-security.md#16-parameterized-queries-only-must)
- [ ] **Must**: [Rate limiting](03-security.md#17-rate-limiting-must)
- [ ] **Must**: [Request size limits and file-upload checks](03-security.md#18-request-size-limits-and-file-upload-checks-must)
- [ ] **Should**: [Dependency vulnerability scan in CI](03-security.md#19-dependency-vulnerability-scan-in-ci-should)
- [ ] **Later**: [Penetration test / OWASP ZAP](03-security.md#20-penetration-test-or-owasp-zap-scan-later)

## 04 · Data & persistence

- [ ] **Must**: [Schema changes only through migrations](04-data-persistence.md#1-schema-changes-only-through-migrations-must)
- [ ] **Must**: [Production migrations applied by CI/CD](04-data-persistence.md#2-production-migrations-applied-by-cicd-must)
- [ ] **Must**: [Optimistic concurrency](04-data-persistence.md#3-optimistic-concurrency-must)
- [ ] **Must**: [Transactions around multi-step writes](04-data-persistence.md#4-transactions-around-multi-step-writes-must)
- [ ] **Must**: [Audit columns via interceptor](04-data-persistence.md#5-audit-columns-via-interceptor-must)
- [ ] **Must**: [UTC everywhere in storage](04-data-persistence.md#6-utc-everywhere-in-storage-must)
- [ ] **Must**: [`AsNoTracking()` for reads; no lazy loading](04-data-persistence.md#7-asnotracking-for-reads-no-lazy-loading-must)
- [ ] **Should**: [Soft delete](04-data-persistence.md#8-soft-delete-should)
- [ ] **Should**: [Indexes](04-data-persistence.md#9-indexes-should)
- [ ] **Should**: [Seed data separate from migrations](04-data-persistence.md#10-seed-data-separate-from-migrations-should)
- [ ] **Later**: [Full change history](04-data-persistence.md#11-full-change-history-later)
- [ ] **Later**: [Read replicas or CQRS read models](04-data-persistence.md#12-read-replicas-or-cqrs-read-models-later)

## 05 · API design

- [ ] **Must**: [ProblemDetails for every error](05-api-design.md#1-problemdetails-for-every-error-must)
- [ ] **Must**: [Validation errors: 400 with per-field messages](05-api-design.md#2-validation-errors-400-with-per-field-messages-must)
- [ ] **Must**: [Correct status codes](05-api-design.md#3-correct-status-codes-must)
- [ ] **Must**: [Pagination on every list endpoint](05-api-design.md#4-pagination-on-every-list-endpoint-must)
- [ ] **Must**: [DTOs for input and output](05-api-design.md#5-dtos-for-input-and-output-must)
- [ ] **Must**: [OpenAPI document + UI](05-api-design.md#6-openapi-document--ui-must)
- [ ] **Should**: [Consistent naming](05-api-design.md#7-consistent-naming-should)
- [ ] **Should**: [Filtering and sorting with an allowlist](05-api-design.md#8-filtering-and-sorting-with-an-allowlist-should)
- [ ] **Later**: [API versioning](05-api-design.md#9-api-versioning-later)

## 06 · Reliability & resilience

- [ ] **Must**: [Pass `CancellationToken` everywhere](06-reliability.md#1-pass-cancellationtoken-everywhere-must)
- [ ] **Must**: [Resilient outgoing HTTP](06-reliability.md#2-resilient-outgoing-http-must)
- [ ] **Must**: [Database timeouts and connection retry](06-reliability.md#3-database-timeouts-and-connection-retry-must)
- [ ] **Must**: [Graceful shutdown](06-reliability.md#4-graceful-shutdown-must)
- [ ] **Should**: [Idempotency keys](06-reliability.md#5-idempotency-keys-should)
- [ ] **Should**: [Background jobs in a real scheduler](06-reliability.md#6-background-jobs-in-a-real-scheduler-should)
- [ ] **Should**: [Outbox pattern](06-reliability.md#7-outbox-pattern-should)
- [ ] **Later**: [Message broker](06-reliability.md#8-message-broker-later)

## 07 · Observability

- [ ] **Must**: [Structured logging with Serilog](07-observability.md#1-structured-logging-with-serilog-must)
- [ ] **Must**: [Trace ID on every log line and every error](07-observability.md#2-trace-id-on-every-log-line-and-every-error-must)
- [ ] **Must**: [Request logging without bodies or secrets](07-observability.md#3-request-logging-without-bodies-or-secrets-must)
- [ ] **Must**: [No secrets or personal data in logs](07-observability.md#4-no-secrets-or-personal-data-in-logs-must)
- [ ] **Must**: [Health checks: live and ready](07-observability.md#5-health-checks-live-and-ready-must)
- [ ] **Should**: [Central log store](07-observability.md#6-central-log-store-should)
- [ ] **Should**: [OpenTelemetry tracing and metrics](07-observability.md#7-opentelemetry-tracing-and-metrics-should)
- [ ] **Should**: [Alerts](07-observability.md#8-alerts-should)
- [ ] **Later**: [Business metrics](07-observability.md#9-business-metrics-later)

## 08 · Performance

- [ ] **Must**: [Async all the way](08-performance.md#1-async-all-the-way-must)
- [ ] **Must**: [Select only what you need; avoid N+1](08-performance.md#2-select-only-what-you-need-avoid-n1-must)
- [ ] **Must**: [Response compression](08-performance.md#3-response-compression-must)
- [ ] **Should**: [Caching](08-performance.md#4-caching-should)
- [ ] **Should**: [Log slow queries](08-performance.md#5-log-slow-queries-should)
- [ ] **Should**: [Load test before go-live](08-performance.md#6-load-test-before-go-live-should)
- [ ] **Later**: [Distributed cache with Redis](08-performance.md#7-distributed-cache-with-redis-later)

## 09 · Testing

- [ ] **Must**: [Unit tests for business rules](09-testing.md#1-unit-tests-for-business-rules-must)
- [ ] **Must**: [Integration tests with `WebApplicationFactory`](09-testing.md#2-integration-tests-with-webapplicationfactory-must)
- [ ] **Must**: [A real database with Testcontainers](09-testing.md#3-a-real-database-with-testcontainers-must)
- [ ] **Must**: [Authorization tests](09-testing.md#4-authorization-tests-must)
- [ ] **Should**: [Migration test in CI](09-testing.md#5-migration-test-in-ci-should)
- [ ] **Should**: [Code coverage focused on business rules](09-testing.md#6-code-coverage-focused-on-business-rules-should)
- [ ] **Later**: [Contract tests](09-testing.md#7-contract-tests-later)

## 10 · CI/CD & deployment

- [ ] **Must**: [Pipeline on every push](10-cicd-deployment.md#1-pipeline-on-every-push-must)
- [ ] **Must**: [Build once, promote the same artifact](10-cicd-deployment.md#2-build-once-promote-the-same-artifact-must)
- [ ] **Must**: [Staging that mirrors production](10-cicd-deployment.md#3-staging-that-mirrors-production-must)
- [ ] **Must**: [Migrations in the pipeline](10-cicd-deployment.md#4-migrations-in-the-pipeline-must)
- [ ] **Must**: [Rollback plan](10-cicd-deployment.md#5-rollback-plan-must)
- [ ] **Should**: [Container image](10-cicd-deployment.md#6-container-image-should)
- [ ] **Should**: [Reverse proxy + forwarded headers](10-cicd-deployment.md#7-reverse-proxy--forwarded-headers-should)
- [ ] **Should**: [Branch protection](10-cicd-deployment.md#8-branch-protection-should)
- [ ] **Later**: [Zero-downtime deployment](10-cicd-deployment.md#9-zero-downtime-deployment-later)

## 11 · Operations

- [ ] **Must**: [Automated backups, stored off the server](11-operations.md#1-automated-backups-stored-off-the-server-must)
- [ ] **Must**: [Test a restore](11-operations.md#2-test-a-restore-must)
- [ ] **Must**: [Security audit log](11-operations.md#3-security-audit-log-must)
- [ ] **Must**: [Admin endpoints separated](11-operations.md#4-admin-endpoints-separated-must)
- [ ] **Should**: [Runbook](11-operations.md#5-runbook-should)
- [ ] **Should**: [Data retention and personal data](11-operations.md#6-data-retention-and-personal-data-should)
- [ ] **Should**: [Recovery targets: RPO and RTO](11-operations.md#7-recovery-targets-rpo-and-rto-should)
- [ ] **Later**: [Disaster-recovery drill and second site](11-operations.md#8-disaster-recovery-drill-and-second-site-later)
