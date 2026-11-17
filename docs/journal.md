# Engineering Journal

Maintained continuously. One entry per meaningful decision, finding, or milestone.

## Entry #1 - 16 Nov, 2026 - Project framing & application selection

**Assignment.** AppSec course project: design and implement a *practical
Application Security program* around a real, publicly-accessible web application
- not merely run scanners. Management concerns to address: secrets committed to
repos, vulnerable dependencies, issues found late, inconsistent deployment, no
security standards, no findings-handling process.

**Application chosen: build my own (Rails 8 blog/CMS, "oauth-lab").**
The assignment permits building a small application of your own. I am extending
an app I already built for OAuth/OIDC study (Entra ID login with authorization
code + PKCE). Rationale for suitability:
- It exercises every surface the brief asks for: authentication (OIDC), APIs
  (client-credentials token endpoint + JSON API), user input (posts, comments,
  search, image URL), database access (PostgreSQL via Active Record), third-party
  dependencies, Docker deployment, and administrative functionality.
- I control the code, so I can tag a known-good baseline and then introduce
  realistic, *intentional* vulnerabilities to prove the program detects them.
- The domain (multi-user content with roles) produces authentic AppSec risk:
  broken access control, SSRF, JWT/auth flaws, injection, secret exposure.

**Three-phase plan.**
1. Secure baseline (branch `baseline`, tagged `baseline-clean` when green):
   build the app applying security best practices throughout.
2. Vulnerable fork: deliberately seed realistic bugs (insecure secret compare,
   broken JWT verification, broken auth flows, SSRF, injection, framework
   footguns).
3. The AppSec program: secret scanning, dependency scanning, SAST (and later
   DAST), secure-SDLC standards, a vulnerability-management process, developer
   enablement, and a hardened public deployment. The program's value is proven
   by CI failing the build when a seeded bug is introduced.

**Why secure-first.** A believable program is measured by whether it catches
regressions. A tagged clean baseline gives a diff target and lets the CI gates
demonstrate they fail on an introduced vulnerability.

**Deliverable mapping (course phases -> artifacts).**
- Phase I Application Discovery -> docs/application-overview.md
- Phase II Threat Modeling & Requirements -> docs/threat-model.md,
  docs/security-requirements.md
- Later phases -> automation (CI), governance, deployment/hardening docs.

## Entry #2 - 17 Nov, 2026 - Datastore migration: SQLite to PostgreSQL

**Decision.** Confirmed the build-full-baseline-first plan in `docs/plan.md`
and started Stage A. Step 1 is migrating the datastore from SQLite to
PostgreSQL, since the locked design decisions in `CLAUDE.md` section 6 call
for PostgreSQL and local docker compose.

**What changed.**
- `Gemfile` / `Gemfile.lock`: dropped `sqlite3`, added `pg` (~> 1.5).
- `config/database.yml`: adapter changed to `postgresql`; host, port,
  username, and password read from `DATABASE_HOST`, `DATABASE_PORT`,
  `DATABASE_USERNAME`, and `DATABASE_PASSWORD` environment variables, with
  development-only defaults (`oauth_lab` / `oauth_lab_dev_password`) so a
  fresh checkout runs without extra setup; production has no password
  default, so a missing environment variable fails loudly instead of
  connecting with a guessable one.
- `docker-compose.yml` (new, at repo root): a single `postgres:16` service
  for local development, matching the `config/database.yml` defaults.
- `db/schema.rb` regenerated against Postgres (now declares the
  `pg_catalog.plpgsql` extension instead of SQLite pragmas).
- Local `storage/development.sqlite3` and `storage/test.sqlite3` are stale
  and were left in place (they are gitignored, so this is not a committed
  change); they can be deleted locally whenever convenient.

**Verification.** `bin/rails db:create db:migrate` against the docker
compose Postgres container, then `bin/rails test`: full suite green (login,
CSRF, replay, PKCE, session fixation, ID token, notes, headers).
