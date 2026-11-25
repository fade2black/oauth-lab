# Security Requirements - Litepress

**Sections**: Authentication, Authorization, Secrets management, Logging,
Monitoring, Dependency management, Deployment.

## Authorization (RBAC)

### Model
- **Roles:** anonymous, reader, author, editor, moderator, admin.
- **Actions:** read, create, write (edit), delete, publish.
- **Resources:** post, draft, comment, client, user.
- **Scope:** every grant carries a scope of `own` or `any`. `own` means the
  resource's owner/author id equals the authenticated principal's id.

A permission is the tuple `<role, action, resource, scope>`. Authorization is
**default-deny**: an action proceeds only if a matching grant exists.

A user holds **one or more roles** and is allowed an action if *any* of their
roles has a matching grant, so their permissions are the union of their roles'
grants. Combining roles never creates a permission that none of the roles holds.
For example, an admin who should also moderate is given both `admin` and
`moderator`. A new user starts with `reader` and `author`, so every logged-in
user can comment and write their own posts; an admin can remove either role. An
API client holds exactly
one role.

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
| author | read | draft | own | read their own draft |
| author | create | draft | - | start a new draft (the author becomes its owner) |
| author | write | draft | own | edit their own draft |
| author | delete | draft | own | delete their own draft |
| author | publish | draft | own | publish their own draft (it becomes a post) |
| author | write | post | own | edit their own published post |
| author | delete | post | own | delete their own published post |
| editor | write | post | any | edit any published post (not drafts) |
| moderator | delete | comment | any | delete any comment |
| admin | read | user | any | view users and their roles |
| admin | write | user | any | assign roles, disable/enable accounts |
| admin | read | client | any | view API clients |
| admin | create | client | any | create an API client |
| admin | write | client | any | rotate an API client secret |
| admin | delete | client | any | revoke an API client |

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
  draft. Comments can be created only on published posts, so a draft never
  has comments, not even from its author. Verified by test.
- **AUTHZ-4 (publish ownership).** Only the owning author may publish their post;
  editor may edit but may not publish or delete. Verified by test.
- **AUTHZ-5 (admin scope).** The admin role by itself grants only user and
  client management and carries no content authorship or moderation rights; an
  admin moderates only if they also hold the `moderator` role. Verified by test.
- **AUTHZ-6 (fail closed and logged).** An authorization failure returns HTTP 403
  and is written to the application log with the role, action, and resource.

## Authentication
Human login is delegated to an Amazon Cognito user pool (OIDC) but machine
access uses client credentials. These requirements address threats A4 (JWT forgery) and A8 (login CSRF / account takeover).

- **AUTHN-1 (no passwords held).** All human authentication is delegated to the
  Amazon Cognito user pool via the OIDC authorization-code flow with PKCE. The application never receives, handles,
  or stores a user password.
- **AUTHN-2 (per-login secrets).** `state`, `nonce`, and the PKCE `code_verifier`
  are generated fresh per login, stored server-side, used once, and expire within
  10 minutes.
- **AUTHN-3 (callback binding).** The callback rejects any `state` not bound to
  the requesting browser's own session (no shared-cache lookup by `state`).
- **AUTHN-4 (ID-token validation).** Before any session is created, the ID token
  is validated for signature (the user pool's JWKS), `iss`, `aud`, `exp`, and
  `nonce`. `iss` must equal our own user pool, `aud` our own app client, and
  `token_use` must be `id` (so an access token is never accepted as an ID token).
- **AUTHN-5 (stable identity).** Users are identified by `sub`+`iss` (the user
  pool's permanent user id and the pool itself), never by
  `email` or any other mutable claim.
- **AUTHN-6 (session fixation).** The session id is rotated on login
  (`reset_session`). Logout clears the app session and triggers Cognito logout.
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

## Input handling
These requirements address threats A6 (SQL injection through search), A3
(server-side request forgery through post import), and A7 (stored cross-site
scripting through Markdown).

- **INPUT-1 (search scope).** `GET /search` is open to anyone, including
  anonymous visitors, and returns only published posts; a draft never appears
  in a result, whoever searches. It shows at most 10 matches, newest first,
  each as the title (linked to the post), the author's name, and the date,
  with no excerpt of the body. Verified by test.
- **INPUT-2 (bound search query).** The search text is passed to the database
  only as a bound parameter and never concatenated into SQL. The `LIKE`
  wildcards `%` and `_` in the text are escaped, so they match only
  themselves. Text longer than 100 characters is rejected. Verified by tests
  that an injection payload such as `' OR 1=1 --` returns no extra rows and
  that `%` matches only a literal `%`.
- **INPUT-3 (import is author-only and one-time).** Importing a post body from
  a URL requires the `create draft` grant. The server fetches the URL once,
  stores the fetched text as the body of a new draft, and does not store the
  URL. Verified by test.
- **INPUT-4 (guarded fetch).** Every import goes through one guarded fetcher,
  which:
  - accepts only `https://` URLs;
  - resolves the hostname and rejects loopback, private, link-local, and other
    non-public addresses, including the ECS task metadata endpoint
    `169.254.170.2`;
  - connects to the exact address it checked, so that a hostname cannot
    resolve differently at fetch time (DNS rebinding);
  - checks every redirect target in the same way;
  - accepts only text content types (`text/plain`, `text/markdown`);
  - gives the whole fetch, redirects included, 5 seconds;
  - reads the body piece by piece and stops as soon as it passes 100 KB, so a
    huge file is never held in memory.

  A rejected or failed fetch creates no post and shows the author an error
  that does not reveal the internal response. Verified by tests for
  `localhost`, `169.254.170.2`, a private address, `http://`, a redirect to an
  internal host, a wrong content type, an oversized file, and one successful
  import.
- **INPUT-5 (no credentials behind the fetcher).** The ECS task has no IAM task
  role, so even if INPUT-4 fails, the metadata endpoint holds no AWS
  credentials (journal Entry #14). Verified by the OpenTofu code in
  `infra/main/ecs.tf`.
- **INPUT-6 (safe Markdown).** Post and comment bodies are rendered from
  Markdown by one helper, which converts the text with `redcarpet` and then
  passes the HTML through `sanitize` with an allowlist (paragraphs, line
  breaks, emphasis, strikethrough, headings, lists, block quotes, code,
  horizontal rules, and links with `http`, `https`, or `mailto` targets only,
  marked `rel="nofollow noopener"`). Raw HTML, `<script>`, event-handler attributes such
  as `onerror`, and `javascript:` links never reach the page. The Content
  Security Policy (`script-src 'self'`) remains the second layer. Verified by
  tests that these payloads render as harmless text or are removed.

## Secrets management
These requirements address threat A5 (secret exposure).

- **SEC-1 (no secrets in repo).** No secret is ever committed. Enforced by a
  betterleaks step in the GitHub Actions continuous-integration (CI) workflow that
  scans the branch and its history and fails the build on any detection;
  developers also run betterleaks by hand before pushing.
- **SEC-2 (managed secret store).** Production secrets (Cognito app client secret,
  database credentials, JWT signing key) live in AWS Secrets Manager and are
  injected into the ECS task at runtime; never baked into the image or the repository.
- **SEC-3 (hashed client secrets).** API client secrets are high-entropy random
  values stored only as SHA-256 hashes, compared in constant time; the plaintext
  is shown exactly once at creation and never again.
- **SEC-4 (signing key).** The RS256 JWT signing private key is held in AWS Secrets Manager,
  never leaves the server process, and is rotatable without code changes.
- **SEC-5 (app credentials).** Only development uses Rails encrypted credentials;
  production reads every secret from Secrets Manager and needs no master key. The
  master key is never committed (`/config/*.key` git-ignored).
- **SEC-6 (rotation & revocation).** Client secrets have an expiry and can be
  rotated; API clients can be revoked; the signing key can be rotated. All take
  effect without redeploying code.
- **SEC-7 (no secrets in logs).** `config.filter_parameters` redacts secrets,
  tokens, and `code`; secrets never appear in logs or error output.
- **SEC-8 (infrastructure state).** The OpenTofu state, which can hold
  resource attributes including secrets, lives only in a dedicated S3 bucket
  with versioning, server-side encryption, all public access blocked, and
  locking, and is also encrypted by OpenTofu before it is written. Only the
  administrator and the infrastructure pipeline's role can read it. It is
  never committed. Where AWS can generate and hold a secret itself (for
  example the RDS master password in Secrets Manager), it does, so the secret
  never enters the state. Where OpenTofu generates a secret itself (Rails'
  `secret_key_base`, the JWT signing key), it uses ephemeral resources and
  write-only arguments, so that value never enters the state either.

## Logging
These requirements cover the application log (OWASP category Security Logging
and Monitoring Failures).

- **LOG-1 (no secrets in logs).** The application never writes secrets, tokens, or
  the OAuth authorization code to any log. `config.filter_parameters` redacts
  them.
- **LOG-2 (failures are logged).** Every request is written to the application
  log with its HTTP status, so every authentication failure (401) and every
  authorization failure (403) appears there, satisfying AUTHZ-6.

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
- **MON-4 (centralized).** Logs and metrics are shipped to Amazon CloudWatch so
  they survive container restarts and support later investigation.
- **MON-5 (delivery).** Alerts reach an on-call channel through Amazon SNS within
  a defined time so a responder can act.
- **MON-6 (cloud audit trail).** AWS CloudTrail is enabled for the account and
  records every change to the cloud resources, so a change to an IAM role,
  security group, or secret can be traced to who made it and when.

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
  version, and an image scanner (Amazon ECR image scanning) checks every pushed image.

## Deployment
These requirements harden the public deployment on AWS (OWASP category Security
Misconfiguration).

- **DEPLOY-1 (HTTPS only).** The application is served only over HTTPS. Plain HTTP
  is redirected to HTTPS, and the server sets HTTP Strict Transport Security
  (HSTS) so browsers refuse plain HTTP. HTTPS ends at the Application Load
  Balancer with an AWS Certificate Manager (ACM) certificate for
  `litepress.bayram.link`.
- **DEPLOY-2 (secrets at runtime).** Production secrets are injected from AWS
  Secrets Manager at runtime. No secret is baked into the image or the repository.
- **DEPLOY-3 (least privilege container).** The container runs as a non-root user
  with a read-only filesystem wherever possible and drops Linux capabilities it
  does not need.
- **DEPLOY-4 (database isolation).** The database (Amazon RDS) sits in private
  subnets, is not reachable from the public internet, and accepts only TLS
  connections from the application using a least-privilege role.
- **DEPLOY-5 (security headers).** Every response carries a Content-Security-Policy
  and the `X-Frame-Options`, `Referrer-Policy`, and `X-Content-Type-Options`
  headers.
- **DEPLOY-6 (production config).** The production environment runs with debugging
  disabled, generic error pages, and a `config.hosts` allowlist.
- **DEPLOY-7 (reproducible releases).** Each release is built as a pinned image in
  the continuous-integration pipeline and tagged so it traces back to a single
  commit.
- **DEPLOY-8 (least-privilege cloud roles).** Every IAM (Identity and Access
  Management) role - for CodeBuild, CodePipeline, and the ECS task - grants only
  the actions and resources it needs; no role uses a wildcard `"Action": "*"`,
  and no security group opens the database to the internet.
- **DEPLOY-9 (infrastructure as code).** Every AWS resource is defined in
  OpenTofu code in the repository, with pinned OpenTofu and provider versions
  (`.terraform.lock.hcl` committed). Changes to `infra/main/` reach AWS only
  through the infrastructure pipeline: an infrastructure-as-code scan and a
  plan, a manual approval of that plan, and an apply of exactly the approved
  plan. The pipeline cannot change `infra/bootstrap/`, which holds its own
  roles, so it can never widen its own permissions. Nobody changes resources by
  hand in the console, and a scheduled plan reports any drift.
