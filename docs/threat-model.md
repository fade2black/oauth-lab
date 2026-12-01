# Threat Model - Litepress

## 1. Data-flow diagram & trust boundaries

```mermaid
flowchart TB
  subgraph NET[Untrusted: public internet]
    U[Browser user]
    C[API client]
  end

  subgraph TP[Third party: Amazon Cognito user pool]
    E[OIDC endpoints<br/>authorize / token / jwks / logout]
  end

  subgraph APP[Trust boundary: application - ECS on Fargate behind a load balancer]
    W[Rails app<br/>web + OIDC + RBAC]
    T[Token + JSON API<br/>RS256 issuer/verifier]
    I[Post importer<br/>SSRF-guarded egress]
  end

  subgraph DATA[Trust boundary: data plane]
    DB[(RDS PostgreSQL<br/>private subnets)]
    KV[(Secrets Manager<br/>secrets, signing key)]
  end

  U -- 1 HTTPS requests --> W
  W -- 2 OIDC redirect/code<->token --> E
  U -- 3 login at IdP --> E
  C -- 4 client_id+secret / Bearer JWT --> T
  W -- 5 SQL --> DB
  T -- 6 SQL --> DB
  W -- 7 read secrets/signing key --> KV
  T -- 7 read secrets/signing key --> KV
  SRC[External text hosts]
  W -- 8 import post from URL --> I -- 9 HTTPS GET --> SRC
  DEV[Developer] -- 10 git push --> GH[GitHub repository]
  GH -- 11 source --> CP[CodePipeline + CodeBuild<br/>test, scan, build]
  CP -- 12 image via ECR, deploy --> W
```

Boundaries, from least to most trusted: **public internet** (browser users and API clients - fully
untrusted), **third-party IdP** (Cognito - trusted for human identity only),
**application** (our code - the authority for authorization and machine
identity), **data plane** (RDS PostgreSQL and Secrets Manager - most trusted, never exposed
to the internet). The **delivery pipeline** (GitHub and CodePipeline/CodeBuild)
sits outside the running app but can change it, so it is trusted only as far as
its IAM roles allow (threat A10). Every arrow that crosses into APP or DATA is
an attack surface.

## 2. Principals
Who interacts with the application and what identity each one carries. An
authenticated human holds one or more of the roles below and may do whatever
any of them allows; an API client holds exactly one role.

- **anonymous** - a visitor who is **not logged in**: any unauthenticated request
  coming from the public internet. The application knows no identity for them (no
  session, no `sub`/`iss`). This is the default state *before* login, not an
  assigned role. An anonymous visitor is **read-only**: they can read published
  posts and nothing else - no commenting, no writing, no submitting data. To
  comment or post, a visitor must log in (becoming a `reader` and an `author`).
- **reader** - an authenticated human (logged in via Cognito) holding the reader
  role: reads posts and manages their own comments.
- **author** - an authenticated human who creates and manages their **own** posts
  and drafts.
- **editor** - an authenticated human who can read and edit **any published**
  post (editorial oversight), but cannot publish, delete, or access drafts.
- **moderator** - an authenticated human who can delete **any** comment.
- **admin** - an authenticated human who administers users and API clients.
- **API client** - a non-human machine principal that authenticates with client
  credentials and carries a role resolved from the database.


## 3. Entry points
Entery points to the application:

| # | Entry point | Who | Untrusted input |
|---|---|---|---|
| E1 | `GET /` + public post pages | anonymous | path, query |
| E2 | `POST /login` → `GET /auth/callback` | anonymous (logging in) | `code`, `state`, IdP response |
| E3 | `POST /posts/:id/comments`, comment edit/delete | reader | post id, comment body (Markdown) |
| E4 | `GET /search` | anyone | search query |
| E5 | post create/edit/publish/delete + **import body from URL** | author (own posts), editor (edit any published post) | post id, title/body, **remote URL (SSRF)** |
| E6 | `POST /oauth/token` | API client | client_id/secret |
| E7 | `/api/*` JSON endpoints | API client | **Bearer JWT**, JSON bodies |
| E8 | admin panel | admin | user/role/client management input |
| E9 | source repository and AWS CodePipeline/CodeBuild | developer (push), pipeline | code, `buildspec.yml`, `Dockerfile`, OpenTofu code in `infra/`, dependency lockfile |

## 4. Sensitive assets
What an attacker would want, and the property at risk - Confidentiality, Integrity, Availability (C/I/A):

| Asset | Risk |
|---|---|
| User sessions / `sub`+`iss` identity | C, I - session theft, impersonation |
| Cognito app client secret | C - full app-as-client compromise |
| API JWT **signing key** (RS256 private) | C, I - forge any API token |
| API client secrets | C - stored hashed, leak enables client impersonation |
| PostgreSQL credentials / Secrets Manager access | C, I, A - full data compromise |
| AWS IAM roles and credentials (CodeBuild, CodePipeline, ECS task) | C, I, A - control of the pipeline or the running app |
| OpenTofu state file (S3) | C, I - it can hold resource secrets, and tampering with it can make the next apply change or destroy real resources |
| Unpublished drafts (blog posts in `draft` state) | C - draft leaks before it is published |
| User personal data (name, email) | C - privacy / GDPR |

## 5. Authentication flows

### 5.1 Human login - OpenID Connect via Amazon Cognito
1. User clicks login; app generates `state`, `nonce`, PKCE `code_verifier`, stores
   them in the server-side session, redirects to Cognito.
2. User authenticates at Cognito (password, MFA - handled entirely by the IdP).
3. Cognito redirects back with an authorization `code`; app checks `state` against
   the session (login-CSRF defence).
4. App exchanges `code` + `code_verifier` for tokens at Cognito's token endpoint
   (back channel, with the app's client secret).
5. App validates the ID token: signature (the user pool's JWKS), `iss` (our
   user pool), `aud` (our app client), `exp`, `nonce`, and `token_use` = `id`.
6. App resets the session and stores the identity keyed by `sub` + `iss`
   (not email). Logout clears the app session and the Cognito session.

### 5.2 Machine authentication - client credentials
1. API client sends `client_id` + `client_secret` to `POST /oauth/token`.
2. App verifies the secret in constant time against its stored SHA-256 hash.
3. App issues a short-lived (15 min) RS256-signed JWT with claims
   `iss`, `aud`, `sub` (= client_id), `exp`, `iat`, `jti`; no secrets in the
   payload.
4. Each API request carries the JWT as a Bearer token; the app verifies it with a
   **fixed algorithm**, then checks signature, `exp`, `iss`, `aud`. The client's
   role is resolved from the database per request (never trusted from the token).

## 6. Privileged functionality
Actions that require elevated authorization - the highest-value targets:
- Publishing a post (author, own) and editing any post (editor).
- Deleting any comment (moderator).
- User and role management, disabling accounts (admin).
- API client create / rotate-secret / revoke (admin).
- The token endpoint `POST /oauth/token` - it mints machine credentials.
- Access to any unpublished draft - author-only confidentiality.

## 7. Attack scenarios
STRIDE categories (each the inverse of a security property): **S**poofing
(authentication), **T**ampering (integrity), **R**epudiation (auditability),
**I**nformation disclosure (confidentiality), **D**enial of service
(availability), **E**levation of privilege (authorization).


| # | Scenario | STRIDE | Where | Primary control |
|---|---|---|---|---|
| A1 | **Broken access control / IDOR** - a reader or author changes an id in a request to edit or delete another user's post or comment | E, T | E3, E5 | The application denies by default and checks ownership on the server, so a user can edit or delete only their own post or comment (AUTHZ-1, AUTHZ-2). |
| A2 | **Draft disclosure** - someone reads another user's unpublished draft by iterating ids, attaches a comment to it, or an editor oversteps into drafts | I, T | E3, E5 | The application restricts each draft to its author, so no other user or role can read it or comment on it (AUTHZ-3). |
| A3 | **SSRF via import-from-URL** - an author submits an import URL pointing at an internal address (e.g. the ECS task metadata endpoint at `169.254.170.2`, or `localhost`) so that the server fetches internal data and stores it in the attacker's own draft, where the attacker reads it | I, E | E5 | The importer accepts only HTTPS URLs, resolves the hostname and blocks private, loopback, and link-local addresses, connects to the address it checked (no DNS rebinding), follows no redirects to internal hosts, and enforces content-type, size, and time limits. As a second, independent layer, the ECS task has no task role (journal Entry #14), so the metadata endpoint holds no AWS credentials to steal even if those checks fail. |
| A4 | **API token forgery / broken JWT verification** - attacker forges or tampers a token (`alg:none`, RS256→HS256 confusion, missing `aud`/`exp`) to call the API as a privileged client | S, E | E7 | The API verifies each token with a fixed algorithm, checks the signature, `exp`, `iss`, and `aud`, and reads the client role from the database rather than from the token. |
| A5 | **Secret exposure** - the Cognito app client secret, the JWT signing key, or a client secret leaks via a secret committed to the repo or stored in plaintext | I | repo, E6 | Secrets are held in AWS Secrets Manager, client secrets are stored as hashes, and betterleaks scans every pushed branch and its history for committed secrets in the GitHub Actions continuous-integration (CI) workflow |
| A6 | **SQL injection via search** - a crafted search query is concatenated into SQL to read or alter data | T, I | E4 | The application builds every query with bound parameters through Active Record and never concatenates input into SQL. |
| A7 | **Stored XSS via Markdown** - a comment or post embeds script that runs in other users' browsers | T | E3, E5 | The application renders Markdown through an HTML sanitiser with an allowlist and sends a Content-Security-Policy, so injected scripts do not run. |
| A8 | **Login CSRF / account takeover** - attacker fixes the victim's session to the attacker's identity, or reuses breached credentials | S | E2 | The application binds `state` and `nonce` to the browser session and delegates authentication to Cognito. In this demo, multi-factor authentication is optional (`infra/main/cognito.tf:40`) and Cognito's paid threat protection (compromised-credential checks and lockout) is off; in production both must be on, with `mfa_configuration = "ON"`. |
| A9 | **Dependency compromise** - a vulnerable or malicious gem introduces remote code execution | T, E | deps | A continuous-integration job runs `bundler-audit` and Dependabot against a pinned lockfile, and new dependencies are reviewed before being added. |
| A10 | **Cloud and pipeline misconfiguration** - an over-broad IAM role, a secret written in `buildspec.yml` or the ECS task definition, a database security group open to the internet, CloudTrail turned off, a readable or unencrypted OpenTofu state bucket, or a pipeline allowed to rewrite its own IAM roles lets an attacker who gets one foothold (for example through A3) take over the pipeline, the app, or the data without a trace | E, I, R | E9 | Every IAM role is least-privilege (DEPLOY-8), secrets come only from Secrets Manager (SEC-2), the database is private (DEPLOY-4), CloudTrail records every change to the account (MON-6), the state is encrypted and locked down (SEC-8), and infrastructure changes only through a scanned, reviewed plan that cannot touch the pipeline's own roles (DEPLOY-9). |

## 8. Scope note - baseline-covered vulnerability classes
This threat model is **risk-driven and deliberately non-exhaustive**. Sections
1–7 name the application-specific, high-value risks (A1–A10). The large tail of
generic framework and web vulnerability classes is **not enumerated one by one**.
Instead, we use:

- the **secure-coding baseline** (see `docs/security-requirements.md` and the
  secure-coding standard), written against the **OWASP Top 10 (2021)** and
  verified against **OWASP ASVS**; and
- **Brakeman** (Rails-aware static analysis) in CI, which flags most of these
  classes automatically.

The table maps the common (though not exhaustive) Rails/web classes to their baseline control and OWASP
Top 10 category, so coverage is explicit without a row per concrete exploit.
(CSRF = Cross-Site Request Forgery; XSS = Cross-Site Scripting.)

| Class | Baseline control | OWASP Top 10 category |
|---|---|---|
| Mass assignment | Strong Parameters permits only safe fields, so request parameters can never set the owner or role of a record. | Broken Access Control |
| CSRF | Rails checks an authenticity token on every state-changing request, so forged cross-site requests are rejected. | Broken Access Control |
| Clickjacking | The application sends `X-Frame-Options: DENY` and a Content-Security-Policy `frame-ancestors 'none'`, so no other site can frame its pages. | Security Misconfiguration |
| Open redirect | The application redirects only to an allowlist of targets and never to a user-supplied URL. | Broken Access Control |
| Host-header injection | The application accepts only hosts listed in its `config.hosts` allowlist. | Security Misconfiguration |
| Verbose errors / debug in prod | The production configuration is reviewed, and the application shows generic error pages instead of stack traces. | Security Misconfiguration |
| Secrets/tokens in logs | The application redacts sensitive values with `config.filter_parameters` and never logs secrets or tokens. | Security Logging & Monitoring Failures |
| Unsafe deserialization (YAML/Marshal) | The application parses untrusted input only with safe parsers and never calls `Marshal.load` or `YAML.load` on it. | Software & Data Integrity Failures |
| Outdated / vulnerable gems | A continuous-integration job runs `bundler-audit` and Dependabot against a pinned lockfile. | Vulnerable & Outdated Components |
| Weak session / cookies | Session cookies are marked Secure, HttpOnly, and SameSite, and authentication is delegated to Cognito. | Identification & Authentication Failures |
