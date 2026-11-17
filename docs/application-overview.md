# Application Overview - Litepress

## 1. Purpose
A small multi-user blog / content management application. Employees author,
review, and publish blog content; the public reads published posts and leaves
comments. It also exposes a machine-to-machine JSON API for integrations. The
application is intended to be publicly accessible on the internet.

## 2. Main technologies
- **Language/framework:** Ruby 3.4, Ruby on Rails 8.1 (Propshaft, Puma).
- **Datastore:** PostgreSQL (Active Record).
- **Identity provider:** Microsoft Entra ID (OpenID Connect).
- **Key libraries:** `jwt` (API token signing/verification), `redcarpet` +
  `sanitize` (Markdown rendering with HTML allowlist), `brakeman`,
  `bundler-audit`, `rubocop` (dev/security tooling), `webmock` (tests).
- **Packaging/deploy:** Docker + docker compose.

## 3. Architecture

```mermaid
flowchart LR
    Browser["Browser<br/>users and visitors<br/>HTTPS, session cookie"]
    APIClient["API client<br/>external system<br/>client credentials, JWT"]

    subgraph ACA["Azure Container Apps"]
        Rails["Rails 8 app<br/>Web UI and JSON API<br/>OIDC client for Entra ID<br/>/oauth/token issues JWTs<br/>RBAC checks, audit log"]
    end

    DB[("Azure PostgreSQL<br/>posts, users, clients, log")]
    Entra["Entra ID<br/>signs users in<br/>ID token with role"]
    Images["Image hosts<br/>https URLs from editors<br/>fetched by the server"]
    GHA["GitHub Actions<br/>build, scan, push"]
    Registry["Container registry<br/>image to deploy"]

    Browser --> Rails
    APIClient --> Rails
    Browser -. "redirect to sign in" .-> Entra
    Rails -- "code exchange" --> Entra
    Rails -- "fetch image" --> Images
    Rails --> DB
    GHA -- "push image" --> Registry
    Registry -- "deploy" --> Rails
```

Trust boundaries (detailed in the Phase II threat model): internet ↔ application,
application ↔ database, application ↔ external IdP, application ↔ external image
hosts. The IdP is trusted for human identity; the application is the sole
authority for authorization (RBAC) and for machine identity (API tokens).

## 4. Deployment model
- **Local development only:** Docker + docker compose (app container + PostgreSQL
  container) for a reproducible dev/test environment. Not used in production.
- **Production (Azure):** image published to Azure Container Registry (ACR) and
  run as a managed container (Azure Container Apps - to confirm), with
  platform-managed HTTPS/TLS. Stateless app; no secrets baked into the image.
- **Database (production):** Azure Database for PostgreSQL Flexible Server
  (managed) - least-privilege application role, TLS-required connections, not
  publicly exposed.
- **Secrets:** Azure Key Vault (or Container Apps secret store) injected as
  environment; Rails encrypted credentials for app-level config. No secrets in
  the repo or image.
- **Identity:** Microsoft Entra ID (same tenant as workforce identity).

## 5. External dependencies
- **Microsoft Entra ID** - OIDC provider for human authentication (discovery,
  authorize, token, JWKS, logout endpoints).
- **RubyGems packages** - application and tooling dependencies (tracked in
  `Gemfile.lock`, scanned for known vulnerabilities).
- **External image hosts** - arbitrary HTTPS URLs supplied by editors for post
  featured images (controlled, SSRF-guarded egress).
- **Base Docker image** - upstream Ruby image (patched/scanned).
- **Azure platform services** - Container Registry, Container Apps/App
  Service, Azure Database for PostgreSQL, Key Vault (managed infrastructure).

## 6. User types (principals)
- **Anonymous** - reads published posts; may be allowed to comment per policy.
- **Reader** - authenticated; create/edit/delete own comments.
- **Editor** - create/edit posts, manage drafts, publish, add featured images,
  create draft share links.
- **Moderator** - reader rights plus delete any comment.
- **Admin** - manage users and roles, disable accounts, manage API clients, read
  the audit log.
- **API client** - non-human machine principal authenticating via client
  credentials; carries a role resolved from the database per request.

## 7. Authentication methods
- **Humans:** OpenID Connect against Entra ID - authorization code flow with
  PKCE, `state` and `nonce` bound to the server-side session, single-use short-
  lived values, ID-token validation (signature/iss/aud/exp/nonce/tid), identity
  keyed by `oid`+`tid`. Session reset on login; logout clears app + IdP session.
- **Machines:** OAuth 2.0 client-credentials grant at `/oauth/token`; the
  application issues a short-lived RS256-signed JWT (iss/aud/sub/exp/iat/jti),
  verified with a fixed algorithm on each API request. Client secrets stored only
  as SHA-256 hashes; constant-time comparison.

## 8. Administrative functionality
- Manage users: view users and roles, disable/enable accounts.
- Manage API clients: create (secret shown once), rotate secret, revoke.
- Governance: read-only audit log of security-relevant events (logins, failed
  logins, logout, role changes, publish, delete, client create/rotate/revoke,
  token-issuance failures) with time, principal, action, target, IP, result.

## 9. Why this application is suitable for security assessment
It concentrates, in a small codebase under my control, the high-value AppSec risk
areas the course targets: authentication and session handling, authorization /
access control, machine-to-machine tokens (JWT), untrusted user input
(injection, XSS, SSRF), secrets management, dependency risk, and public
deployment. Because it is self-built, a known-good baseline can be tagged and
realistic vulnerabilities deliberately introduced, so the security program can be
demonstrated detecting regressions rather than only asserting coverage.
