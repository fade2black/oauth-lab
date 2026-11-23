# CLAUDE.md — Project context

This file orients any Claude Code session working in this repository. Read it
first.

## 1. What this project is

This is an Application Security (AppSec) course project. The assignment is to
**design and implement a practical Application Security program around a real,
publicly-accessible web application** — not to run scanners. The graded concerns
are: secrets committed to repositories, vulnerable dependencies, security issues
found late, inconsistent deployment, missing security standards, and no process
for handling findings.

The chosen application is **our own Rails 8 web app** (working name "Litepress";
repository name `oauth-lab`), a small multi-user blog / content management system
with Amazon Cognito (OpenID Connect) login. It was chosen because we control the code
and it exercises every surface the brief wants: authentication, APIs, user input,
database access, dependencies, Docker deployment, and administrative
functionality.

## 2. Overall strategy (three stages)

1. **Secure baseline.** Build the application applying security best practices
   throughout, on the `baseline` branch. Tag it `baseline-clean` when it is green.
2. **Vulnerable fork.** Branch and deliberately introduce realistic
   vulnerabilities (insecure secret comparison, broken JWT verification, broken
   auth flows, server-side request forgery, injection, framework footguns). Each
   vulnerability lives on its own `vuln/<name>` branch with an `ATTACK.md`.
3. **The AppSec program.** Build the detection, prevention, and governance around
   the app: secret scanning, dependency scanning, static analysis, secure-SDLC
   standards, a vulnerability-management process, developer enablement, and a
   hardened public deployment. The program's value is proven when the pipeline
   fails the build as soon as a seeded vulnerability is introduced.

## 3. Course phases and final deliverables

Fourteen phases. Phases I and II are complete; the rest are pending.

1. Application Discovery — **done** (`docs/application-overview.md`).
2. Threat Modeling and Security Requirements — **done**
   (`docs/threat-model.md`, `docs/security-requirements.md`).
3. Manual Security Review — pending.
4. Tool Selection and AppSec Strategy — pending.
5. DevSecOps Pipeline — pending.
6. Security Gates — pending.
7. Public Deployment and Security Hardening — pending.
8. Adversarial Validation — pending (a login-CSRF reproduction already exists on
   the `vuln/login-csrf-unbound-state` branch).
9. Findings Management — pending.
10. Developer Enablement — pending.
11. OWASP and CWE Mapping — pending.
12. Security Metrics — pending.

Final deliverables expected: Application Overview, Threat Model, Security
Requirements Document, Manual Security Review, Tool Selection Report, DevSecOps
Pipeline, Security Gate Policy, Deployment and Hardening Report, Validation
Report, Findings Management Process, Developer Guidance Package, OWASP/CWE
Mapping, Security Metrics Report, AI Assessment Report, Secure Development Policy,
Final Executive Summary, and the Engineering Journal.

The course's main rule: submit a working application, a working security pipeline,
a deployed environment, meaningful analysis, and professional documentation — not
a collection of screenshots.

## 4. Current status and immediate plan

Phases I and II (all documentation) are finished. The application has the
secure OpenID Connect login through Amazon Cognito, posts and drafts,
comments, the default-deny authorization layer, the client-credentials API,
and the admin pages, and most of the AWS deployment is built as OpenTofu code.
Search, importing a post from a URL (which replaced the featured image), and
Markdown rendering are built too. The baseline was deployed from scratch and
tagged `baseline-clean` on 2026-11-23; `docs/plan.md` has the current step.

**Decision (confirmed 2026-11-17):** build the full baseline feature set first,
then deploy a basic end-to-end pipeline on AWS (CodePipeline, CodeBuild,
ECR, ECS on Fargate, RDS PostgreSQL, Secrets Manager, CloudWatch,
CloudTrail, all defined as OpenTofu code in `infra/`), then seed vulnerabilities on `vuln/*`
branches (application code, secrets, dependencies, Docker, and the pipeline)
and try the basic pipeline against them, then resume the course phases (3
onward). The
detailed, step-by-step roadmap for this is kept in `docs/plan.md`; read that
file first in any new session before continuing the work, and keep its status
section current as steps complete.

**Decision (2026-11-18):** the project moved from Azure to AWS and from Entra
ID to Amazon Cognito, with the instructor's agreement (journal Entry #12). It
runs in the user's own AWS account, and the app is served at
`https://litepress.bayram.link` (DNS in Route 53).

## 5. Documents (all under `docs/`)

- `docs/plan.md` — the working roadmap (staged plan for finishing the baseline
  application, the basic CI/CD deployment, and resuming the course phases).
  Read this first in a new session to see what step comes next.
- `docs/journal.md` — the engineering journal. **Keep it updated continuously**
  with decisions, findings, tool choices, tuning, false positives, and lessons.
- `docs/application-overview.md` — Phase I: purpose, technologies, architecture
  diagram, deployment, dependencies, user types, authentication, admin functions.
- `docs/threat-model.md` — Phase II: data-flow diagram and trust boundaries,
  principals, entry points, sensitive assets, authentication flows, privileged
  functionality, and ten STRIDE-tagged attack scenarios (A1–A10).
- `docs/security-requirements.md` — Phase II: measurable requirements for
  authorization (with the full permission matrix), authentication, secrets,
  logging, monitoring, dependency management, and deployment.

## 6. Locked design decisions

- **Identity:** humans log in with OpenID Connect via an Amazon Cognito user
  pool (authorization code flow with PKCE); the pool and its app client are
  dedicated to this app. Users are identified by `sub` + `iss`, never by email.
- **Database:** PostgreSQL (not SQLite). Local development uses docker compose;
  production uses Amazon RDS for PostgreSQL.
- **Authorization model (RBAC):** permissions are tuples of
  `<role, action, resource, scope>`, default-deny. The full matrix is in
  `docs/security-requirements.md`. Summary:
  - Roles: anonymous, reader, author, editor, moderator, admin.
  - A user holds one or more roles and may do whatever any of their roles
    allows (the union of their grants). A new user starts with `reader` and
    `author`. An API client holds exactly one role.
  - `anonymous` is read-only (reads published posts, cannot comment).
  - `reader` manages their own comments.
  - `author` creates, edits, deletes, and publishes their own posts and drafts.
  - `editor` reads and edits any published post, but cannot publish, delete, or
    access drafts.
  - `moderator` deletes any comment.
  - `admin` manages users and API clients, and has no content powers of its
    own; an admin who should moderate also holds the `moderator` role.
  - Drafts are private to their author. Ownership is a `scope` of `own` or `any`,
    never a separate resource.
- **Machine access:** API clients use the client-credentials grant; the app
  issues short-lived RS256 JSON Web Tokens and verifies them with a fixed
  algorithm.
- **Secrets:** no secret is ever committed; production secrets live in AWS Secrets
  Manager; client secrets are stored as hashes.

## 7. Repository and branches

- `main` — the original secure base, still on Entra ID (login hardened: PKCE, state, nonce bound to the
  session, ID-token validation, `oid`+`tid` identity, security headers, tests).
- `baseline` — the branch where the secure baseline application is being built
  (current working branch; carries the `docs/`).
- `vuln/login-csrf-unbound-state` — a worked example of the seeded-vulnerability
  pattern (login CSRF), with `ATTACK.md`.

## 8. Collaboration conventions (important)

- Use only Ruby, Rust, C++, or C. Do not use or suggest Java, JavaScript,
  Python, Node, TypeScript, or Go.
- For multi-step work, give a short plan (one line per step) first, wait for
  confirmation, then do one step at a time and wait after each.
- When changing code, show only the change (what to add or replace, and where)
  so it can be reviewed and typed in; do not resend whole files.
- Start each step by saying what it does and why.
- Write in complete sentences with verbs, including in tables and lists. Do not
  use sentence fragments.
- Define every abbreviation or term before using it. Do not use unexplained
  jargon or shorthand.
- Do not start building or begin a new step until explicitly told to.
- Never write code without my aproval

## 9. Tech stack and common commands

- Ruby 3.4, Rails 8.1, PostgreSQL, Puma, Propshaft.
- Key gems: `jwt`, `redcarpet` + `sanitize` (planned), `brakeman`,
  `bundler-audit`, `rubocop`, `webmock` (tests).
- Run the test suite: `bin/rails test`.
- Run the app locally: `bin/rails server` (and, once added, docker compose for
  PostgreSQL).
