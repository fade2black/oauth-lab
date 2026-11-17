# Security Requirements - Litepress

**Sections**: Authentication, Authorization, Secrets management, Logging,
Monitoring, Dependency management, Deployment.

## Authorization (RBAC)

### Model
- **Roles:** anonymous, reader, author, editor, moderator, admin.
- **Actions:** read, create, write (edit), delete, publish.
- **Resources:** post, draft, comment, client, user, audit_log.
- **Scope:** every grant carries a scope of `own` or `any`. `own` means the
  resource's owner/author id equals the authenticated principal's id.

A permission is the tuple `<role, action, resource, scope>`. Authorization is
**default-deny**: an action proceeds only if a matching grant exists.

### Permission matrix

The permission matrix is the complete list of who may do what.
The application checks this table before every action and refuses anything not listed (default-deny).

Baseline: anyone - including anonymous visitors - can read published posts. The
table lists every *additional* permission, one row per grant. Anything not listed
is denied (default-deny).

Scope column: `own` = only when the principal is the owner/author of the item;
`any` = regardless of owner; `-` = ownership not applicable.

| Role | Action | Resource | Scope | Meaning |
|---|---|---|---|---|
| reader | create | comment | - | post a new comment |
| reader | write | comment | own | edit their own comment |
| reader | delete | comment | own | delete their own comment |
| author | create | draft | own | start a new draft |
| author | write | draft | own | edit their own draft |
| author | delete | draft | own | delete their own draft |
| author | publish | draft | own | publish their own draft (it becomes a post) |
| author | write | post | own | edit their own published post |
| author | delete | post | own | delete their own published post |
| editor | write | post | any | edit any published post (not drafts) |
| moderator | delete | comment | any | delete any comment |
| admin | read | user | any | view users and their roles |
| admin | write | user | any | assign roles, disable/enable accounts |
| admin | create | client | any | create an API client |
| admin | write | client | any | rotate an API client secret |
| admin | delete | client | any | revoke an API client |
| admin | read | audit_log | any | view the audit log |

### Requirements
- **AUTHZ-1 (default deny).** Every entry point enforces a server-side
  `<role, action, resource, scope>` check before acting; absent a matching grant
  the request is denied. Verified by tests that each endpoint rejects every role
  not in the matrix.
- **AUTHZ-2 (ownership).** `scope=own` is enforced by comparing the stored
  owner/author id to the authenticated principal id, never from client-supplied
  input. Verified by an attempt to act on another principal's resource returning
  denied.
- **AUTHZ-3 (draft privacy).** A draft is readable and editable only by its
  author; no other role, editor included, can read or modify another user's
  draft. Verified by test.
- **AUTHZ-4 (publish ownership).** Only the owning author may publish their post;
  editor may edit but may not publish or delete. Verified by test.
- **AUTHZ-5 (admin scope).** The admin role grants only user, client, and
  audit_log management and carries no content authorship or moderation rights.
  Verified by test.
- **AUTHZ-6 (fail closed and audited).** An authorization failure returns HTTP 403
  and is written to the audit log with principal, action, resource, and result.

## Authentication
Human login is delegated to Entra ID (OIDC) but machine access uses client
credentials. These requirements address threats A4 (JWT forgery) and A8 (login CSRF / account takeover).

- **AUTHN-1 (no passwords held).** All human authentication is delegated to Entra
  ID via the OIDC authorization-code flow with PKCE. The application never receives, handles,
  or stores a user password.
- **AUTHN-2 (per-login secrets).** `state`, `nonce`, and the PKCE `code_verifier`
  are generated fresh per login, stored server-side, used once, and expire within
  10 minutes.
- **AUTHN-3 (callback binding).** The callback rejects any `state` not bound to
  the requesting browser's own session (no shared-cache lookup by `state`).
- **AUTHN-4 (ID-token validation).** Before any session is created, the ID token
  is validated for signature (Entra JWKS), `iss`, `aud`, `exp`, and `nonce`. `tid`
  must equal the configured tenant.
- **AUTHN-5 (stable identity).** Users are identified by `oid`+`tid`, never by
  `email` or any other mutable claim.
- **AUTHN-6 (session fixation).** The session id is rotated on login
  (`reset_session`). Logout clears the app session and triggers Entra logout.
- **AUTHN-7 (session cookie).** The session cookie is `Secure`, `HttpOnly`,
  `SameSite=Lax`, with a 60-minute idle timeout.
- **AUTHN-8 (machine auth).** API clients authenticate via the client-credentials
  grant. The secret is verified in constant time against a stored SHA-256 hash.
- **AUTHN-9 (token issuance).** Issued API tokens are RS256-signed JWTs with a
  lifetime <= 15 minutes and claims `iss`, `aud`, `sub`, `exp`, `iat`, `jti`. No
  secret is placed in the payload.
- **AUTHN-10 (token verification).** API-token verification uses a **fixed
  algorithm** (RS256) and checks signature, `exp`, `iss`, `aud`; `alg:none` and
  any HMAC algorithm are rejected. The client's role is resolved from the database
  per request, never trusted from the token.
- **AUTHN-11 (brute-force resistance).** `POST /oauth/token` is rate-limited
  (<= 10 requests/minute per client id and per source IP).

## Secrets management
These requirements address threat A5 (secret exposure).

- **SEC-1 (no secrets in repo).** No secret is ever committed. Enforced by a
  gitleaks pre-commit hook and a gitleaks continuous-integration (CI) job that fails the build on any
  detection.
- **SEC-2 (managed secret store).** Production secrets (Entra client secret,
  database credentials, JWT signing key) live in Azure Key Vault and are injected
  as environment at runtime; never baked into the image or the repository.
- **SEC-3 (hashed client secrets).** API client secrets are high-entropy random
  values stored only as SHA-256 hashes, compared in constant time; the plaintext
  is shown exactly once at creation and never again.
- **SEC-4 (signing key).** The RS256 JWT signing private key is held in Key Vault,
  never leaves the server process, and is rotatable without code changes.
- **SEC-5 (app credentials).** Non-Key-Vault config uses Rails encrypted
  credentials; the master key is never committed (`/config/*.key` git-ignored).
- **SEC-6 (rotation & revocation).** Client secrets have an expiry and can be
  rotated; API clients can be revoked; the signing key can be rotated. All take
  effect without redeploying code.
- **SEC-7 (no secrets in logs).** `config.filter_parameters` redacts secrets,
  tokens, and `code`; secrets never appear in logs or error output.

## Logging
These requirements support threat A8 and the audit needs behind repudiation
(OWASP category Security Logging and Monitoring Failures).

- **LOG-1 (what is recorded).** The application records an audit event for every
  security-relevant action: a successful login, a failed login, a logout, a role
  change, a post being published, any content deletion, an API client being
  created, rotated, or revoked, and any token-issuance failure.
- **LOG-2 (event fields).** Each audit event records the timestamp, the acting
  principal, the action, the target resource, the source IP address, and the
  result (allowed or denied).
- **LOG-3 (no secrets in logs).** The application never writes secrets, tokens, or
  the OAuth authorization code to any log. `config.filter_parameters` redacts
  them.
- **LOG-4 (integrity).** Only an administrator can read the audit log, and no
  role can edit or delete audit entries through the application.
- **LOG-5 (retention).** Audit entries are retained for at least 90 days and are
  shipped to a store separate from the application so they survive a container
  restart and resist tampering.
- **LOG-6 (failures are logged).** Every authentication failure and every
  authorization failure (HTTP 403) is logged, satisfying AUTHZ-6.

## Monitoring
These requirements let the team detect attacks and outages early.

- **MON-1 (health).** The application exposes a health endpoint that a monitor
  polls to confirm the service is alive.
- **MON-2 (security signals).** The team monitors the rate of failed logins, the
  rate of HTTP 403 responses, the rate of token-issuance failures, and the
  overall error rate.
- **MON-3 (alerting).** An alert fires when a monitored signal crosses a defined
  threshold, for example when failed logins or 403 responses exceed a set number
  per minute, because that pattern suggests an attack in progress.
- **MON-4 (centralized).** Logs and metrics are shipped to a central store so
  they survive container restarts and support later investigation.
- **MON-5 (delivery).** Alerts reach an on-call channel within a defined time so a
  responder can act.

## Dependency management
These requirements address threat A9 (OWASP category Vulnerable and Outdated
Components).

- **DEP-1 (pinned).** Every dependency is pinned in `Gemfile.lock`, which is
  committed to the repository.
- **DEP-2 (scanned).** A continuous-integration job runs `bundler-audit` against
  the lockfile and fails the build when any dependency has a known vulnerability.
- **DEP-3 (updates).** Dependabot opens pull requests for vulnerable or outdated
  gems, and the team applies a high-severity security update within a defined
  service-level agreement (SLA) of seven days.
- **DEP-4 (review).** Before a new dependency is added, the team reviews its
  source, maintenance status, and licence.
- **DEP-5 (base image).** The base Docker image is pinned to a specific patched
  version, and an image scanner runs in the continuous-integration pipeline.

## Deployment
These requirements harden the public deployment on Azure (OWASP category Security
Misconfiguration).

- **DEPLOY-1 (HTTPS only).** The application is served only over HTTPS. Plain HTTP
  is redirected to HTTPS, and the server sets HTTP Strict Transport Security
  (HSTS) so browsers refuse plain HTTP.
- **DEPLOY-2 (secrets at runtime).** Production secrets are injected from Azure
  Key Vault at runtime. No secret is baked into the image or the repository.
- **DEPLOY-3 (least privilege container).** The container runs as a non-root user
  with a read-only filesystem wherever possible and drops Linux capabilities it
  does not need.
- **DEPLOY-4 (database isolation).** The database is not reachable from the public
  internet and accepts only TLS connections from the application using a
  least-privilege role.
- **DEPLOY-5 (security headers).** Every response carries a Content-Security-Policy
  and the `X-Frame-Options`, `Referrer-Policy`, and `X-Content-Type-Options`
  headers.
- **DEPLOY-6 (production config).** The production environment runs with debugging
  disabled, generic error pages, and a `config.hosts` allowlist.
- **DEPLOY-7 (reproducible releases).** Each release is built as a pinned image in
  the continuous-integration pipeline and tagged so it traces back to a single
  commit.
