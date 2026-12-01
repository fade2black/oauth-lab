# Roadmap - Litepress

This file is the working plan for finishing the application and the AppSec
program. It exists so that the plan survives a restarted session. Update it as
steps complete or the plan changes; do not let it drift out of date.

**Decision (confirmed 2026-11-17):** build the full baseline feature set
first, then deploy a basic end-to-end pipeline, then resume the course phases.
Updated 2026-11-18: the deployment target moved from Azure to AWS and the
identity provider from Entra ID to Cognito, and a stage for seeding
vulnerabilities was added before the course phases.
This supersedes the "thin skeleton first" option that CLAUDE.md section 4
used to list as undecided.

## Stage A - finish the baseline application

1. Migrate the datastore from SQLite to PostgreSQL (local docker compose). ✅
2. Add a `User` model keyed by the identity provider's stable ids (then
   Entra's `oid` + `tid`; `sub` + `iss` after step 8) with a `role` column,
   and have login look up or create that record instead of only holding
   claims in the session. ✅
3. Add `Post` and `Draft` models (author-owned) with create, edit, delete, and
   publish actions. ✅
4. Add a `Comment` model (reader-owned) with create, edit, and delete, plus
   moderator delete-any. ✅
5. Add a default-deny authorization layer enforcing
   `<role, action, resource, scope>` per requirements AUTHZ-1 through AUTHZ-6
   in `docs/security-requirements.md`. ✅
6. Add the `ApiClient` model, the `/oauth/token` client-credentials endpoint,
   and RS256 JSON Web Token issuance and verification per AUTHN-8 through
   AUTHN-11. ✅ (scoped to read-only `GET /api/posts`/`GET /api/posts/:id`,
   per the user's call to keep the API surface minimal and security-focused
   rather than building out a full CMS API)
7. Add admin views for user management and API-client management. ✅
   (users may now hold several roles)
8. Switch human login from Microsoft Entra ID to Amazon Cognito, keeping the same flow (authorization code with PKCE, `state`
   and `nonce` bound to the session):
   a. Write the infrastructure as OpenTofu code, region
      `eu-central-1`. First `infra/bootstrap/`: the S3 bucket that holds the
      OpenTofu state (versioning, encryption, public access blocked, native
      locking), applied once from the laptop. Then `infra/main/`: the
      Cognito user pool, app client (callback
      `https://litepress.bayram.link/auth/callback` plus the local
      `http://localhost:3000/auth/callback`, matching logout URLs), and
      hosted login domain, applied from the laptop for now and moved under
      the pipeline in step 16. The user adds the app client's id and secret
      to the Rails credentials (`cognito:` section).
   b. Replace the `Entra::` discovery and ID-token code with `Cognito::`
      equivalents: check `iss` equals our user pool, `aud` equals our app
      client, `token_use` is `id`, and the `nonce`; log out through
      Cognito's `/logout` endpoint; allow the Cognito domain in the Content
      Security Policy's `form_action`.
   c. Key users by `sub` + `iss` instead of `oid` + `tid` (migration), and
      reset the local development users.
   d. Rewrite the fake identity provider used in tests, get the full suite
      green, and log in by hand against the real user pool. ✅
9. Add post search (`GET /search`), open to anyone: published posts only,
   matched by title or body, with the query built from bound parameters and
   `LIKE` wildcards escaped; text over 100 characters is rejected. The page
   shows at most 10 matches, newest first, as title, author, and date, with
   no excerpt and no pagination (threat A6; requirements INPUT-1 and
   INPUT-2). ✅
10. Add "import post from URL": the new-post form gets an optional URL
    field; the server fetches the text or Markdown file at that URL once and
    stores its text as the body of a new draft (the URL itself is not
    stored). The fetch goes through a guarded fetcher: HTTPS only; the
    hostname is resolved and private, loopback, and link-local addresses are
    rejected (including the ECS task metadata endpoint `169.254.170.2`); the
    connection goes to the exact address that was checked (no DNS
    rebinding); no redirects to internal hosts; text content types only;
    size (100 KB) and time (5 seconds) limits, using the `ssrf_filter` gem
    for the address checks (threat A3; requirements INPUT-3 to INPUT-5). ✅ This replaced the featured-image URL
    on 2026-11-23, because images were too much formatting work for the
    same SSRF surface.
11. Render post and comment bodies as Markdown through `redcarpet` and
    `sanitize` with an allowlist, under the existing Content Security Policy
    (threat A7; requirement INPUT-6). Kept small: one helper method, two
    view changes, and one test file. ✅
12. Run the baseline gate (full test suite, RuboCop, Brakeman,
    `bundler-audit`), confirm everything is green, and tag `baseline-clean`.
    ✅ (gate green and tagged `baseline-clean` on 2026-11-23, commit `18b6723`)

## Stage B - basic end-to-end CI/CD and deployment on AWS

AWS services are used wherever one fits. The source code
stays on GitHub (AWS no longer offers CodeCommit to new customers), connected
to CodePipeline through AWS CodeConnections; Dependabot keeps running on
GitHub.

Every AWS resource is OpenTofu code; nothing is created by
hand in the console, except the one-time approval of the GitHub connection.
The code is split in two: `infra/bootstrap/` (the state bucket, the GitHub
connection, the pipelines, and their IAM roles), which the user applies from
the laptop and which the pipeline can never change, and `infra/main/`
(everything else), which only the pipeline applies, after a reviewed plan.

13. Write a `Dockerfile` (pinned base image, non-root user) and a
    `buildspec.yml` for AWS CodeBuild that runs the test suite, Brakeman,
    and `bundler-audit`, then builds the image and pushes it to Amazon ECR
    (Elastic Container Registry) with image scanning on. ✅ (gitleaks moved
    to step 21)
14. Provision the AWS resources: a VPC (virtual private cloud) with public
    and private subnets; Amazon RDS for PostgreSQL in the private subnets
    (TLS required, least-privilege database role); an ECS (Elastic Container
    Service) cluster running the app on Fargate; an Application Load Balancer
    with an ACM (AWS Certificate Manager) certificate for
    `litepress.bayram.link`, validated through Route 53, the domain's DNS
    service; and AWS CloudTrail for an audit record of every change made in
    the AWS account. ✅
15. Store the secrets (the Cognito client secret, the database credentials,
    and the JWT signing key) in AWS Secrets Manager and inject them into the
    ECS task at runtime; confirm none are committed or baked into the image. ✅
16. Build two pipelines in AWS CodePipeline, both defined in
    `infra/bootstrap/`. The app pipeline takes the source from GitHub, runs
    the CodeBuild stage from step 13, then deploys to ECS; a failing check
    stops it before deployment. The infrastructure pipeline runs
    `tofu plan`, stops at a manual approval (notified through SNS), and then
    applies exactly the approved plan to `infra/main/`. From here on, nobody
    applies `infra/main/` from a laptop. ✅ (the pipelines live in
    `infra/pipeline/`; the infrastructure-as-code scanner moved to step 22)
17. Send logs to Amazon
    CloudWatch Logs with basic alarms delivered through Amazon SNS (Simple
    Notification Service), deploy, and confirm login works end-to-end at
    `https://litepress.bayram.link`. ✅ (the `config.hosts` allowlist moved to step 23)

## Stage C - seed vulnerabilities and try out the pipeline

The baseline stays clean: every seeded bug lives on its own `vuln/<name>`
branch with an `ATTACK.md` (what the bug is, how to exploit it, what should
catch it). The existing `vuln/login-csrf-unbound-state` branch was built on
Entra and is redone on Cognito here. The first try-out is expected to miss
some bugs; those misses are the evidence for Stages D and E (which tools to add,
what the gates must block).

18. Build the check gate first (the two-layer flow, decided 2026-11-23), so every bug branch is checked as soon as it is
    pushed:
    a. Add a GitHub Actions workflow, `.github/workflows/ci.yml`, that runs
       `bin/ci` in the `ruby:3.4.13-slim` image, with a PostgreSQL service
       for the tests, on every push to any branch and on every pull
       request. It only checks and never deploys, so a missed bug never
       goes live, and it works while AWS is torn down. ✅ (2026-11-24: the
       first run was green; `actions/checkout@v5`, because v4 targets the
       retired Node.js 20 runtime)
    b. Protect `baseline` on GitHub: changes arrive only through a pull
       request, the workflow must be green before the merge, and direct
       pushes are blocked. Merging is then the gate to deployment. (On a
       free GitHub account this works only for a public repository.)
       Skipped for now (2026-11-24): the repository is private.
    c. The AWS app pipeline stays as the second layer: a merge to
       `baseline` starts it, it runs `bin/ci` again on the exact merged
       commit, adds the checks only AWS can do (for example the ECR image
       scan), and then deploys.
    d. Test the gate with a harmless branch: the run goes green, and a pull
       request cannot be merged until it does.
19. Seed the bugs, one `vuln/<name>` branch each, starting from the
    latest `baseline` (it has the workflow), and push each one through the gate:
    a. Application-code bugs: SQL injection in search, SSRF in post import
       (reading the ECS task metadata endpoint into a draft), stored XSS
       through Markdown, a JWT check that accepts `alg:none`, a plain `==`
       secret comparison, a missing `authorize!`, a draft readable by other
       users, and login CSRF through an unbound `state`. ✅ (2026-11-25: all 8 seeded)
    b. Bugs in the secrets, dependencies, and AWS/DevOps artifacts: a
       committed key or `.env` file, a secret written in plain text in
       `buildspec.yml` or the ECS task definition, an old vulnerable gem in
       `Gemfile.lock`, a container running as root, an unpinned or outdated
       base image, an over-broad IAM
       (Identity and Access Management) role for CodeBuild or the ECS task
       (`"Action": "*"`). The infrastructure bugs are planted in the OpenTofu code,
       where the infrastructure-as-code scanner should catch them.
20. Record the result: push each bug branch (the push run is the
    evidence; a pull request is optional and is opened once, for one
    screenshot of the merge flow) and record whether the gate caught the
    bug and by which check, with a screenshot of the failed run and of the
    finding in its log (or of the green run for a miss). Never merge a bug
    branch. This
    record is the "before" result that Stages D and E improve on.

### Bug tracker

One row per seeded bug. "Expected catcher" is our guess before the run;
"Result" records what really happened in step 20 (caught by which check, or
missed). Each branch starts from the latest `baseline`, because
`baseline-clean` does not contain the workflow, and a branch without it is
never checked.

| # | Branch | Bug | Expected catcher | Status | Result |
|---|---|---|---|---|---|
| 1 | `vuln/sqli-search` | SQL injection in search | Brakeman | done (2026-11-24) | caught: Brakeman "Possible SQL injection" (Weak confidence; the gate fails because of `--exit-on-warn`), and the search tests |
| 2 | `vuln/ssrf-import` | SSRF in post import (reads the ECS task metadata endpoint into a draft) | the importer tests | done (2026-11-24) | caught by the importer tests (4 of 18 fail); missed by Brakeman, which has no SSRF check for this |
| 3 | `vuln/stored-xss-markdown` | Stored XSS through Markdown | the Markdown tests | done (2026-11-24) | caught by the Markdown tests (6 of 7 fail); missed by Brakeman |
| 4 | `vuln/jwt-alg-none` | A JWT check that accepts `alg:none` | the JWT tests | done (2026-11-24) | caught by the token tests (5 fail); missed by Brakeman |
| 5 | `vuln/secret-equals-compare` | A plain `==` instead of a constant-time comparison of a secret | nothing in the basic gate (a Semgrep rule later) | done (2026-11-24) | missed by everything: Brakeman gives no warning, and all tests pass |
| 6 | `vuln/missing-authorize` | A controller action without `authorize!` | the authorization tests | done (2026-11-25) | caught by the authorization tests; missed by Brakeman |
| 7 | `vuln/draft-readable` | A draft readable by other users (checked as a published post) | the AUTHZ-3 tests | done (2026-11-25) | caught by the AUTHZ-3 tests (an IDOR, insecure direct object reference); missed by Brakeman |
| 8 | `vuln/login-csrf-cognito` | Login CSRF through an unbound `state` (redone on Cognito) | the login tests | done (2026-11-25) | caught by the login tests; missed by Brakeman |
| 9 | `vuln/committed-secret` | A committed key or `.env` file | betterleaks (step 21) | done (2026-11-25) | caught by betterleaks in the GitHub Actions gate (rule `aws-access-token`); missed by `bin/ci` |
| 10 | `vuln/plaintext-secret-task-def` | `SECRET_KEY_BASE` in plain text in the ECS task definition (`environment` instead of `secrets`) | the IaC scanner (step 22) | done (2026-11-25) | missed by everything: betterleaks does not flag a `name = "…", value = "…"` pair, and `bin/ci` does not read OpenTofu files. A tested custom betterleaks rule catches it; it is added only if the step 22 scanner does not. Retest on 2026-11-26 with Trivy in the gate (merged `baseline`, confirmed in GitHub Actions): still missed. Trivy has the rule (AWS-0036, CRITICAL), but it skips the whole `container_definitions` because the `jsonencode` holds a value known only after deploy (`aws_db_instance.main.address`); a test file without that value is flagged. Step 25f (2026-12-01): missed by Trivy, betterleaks, and the Semgrep rules 1 to 3, so the custom Semgrep rule `plaintext-secret-env` was added; it flags `ecs.tf:215` |
| 11 | `vuln/vulnerable-gem` | An old vulnerable gem in `Gemfile.lock` | `bundler-audit` | done (2026-11-25) | caught by `bundler-audit` (CVE-2020-26298, Medium, in redcarpet 3.5.0); missed by Brakeman and the tests, because the code is unchanged |
| 12 | `vuln/container-root` | The container runs as root | the IaC scanner (Stage D) | done (2026-11-26) | caught by Trivy in the GitHub Actions gate (DS-0002, HIGH: no non-root `USER` in the `Dockerfile`); `bin/ci` did not run after it, and would not catch it |
| 13 | `vuln/unpinned-base-image` | An unpinned base image (`ruby:latest`) | the IaC scanner, or the ECR image scan (AWS layer) | done (2026-11-26) | missed by the gate: Trivy reports it as DS-0001 (MEDIUM), but the gate fails only on HIGH and CRITICAL, so the check stays green (confirmed in GitHub Actions); `bin/ci` and betterleaks do not read the base image |
| 14 | `vuln/iam-wildcard` | An IAM role with `"Action": "*"` (the ECS execution role) | the IaC scanner (Stage D) | done (2026-11-26) | missed by everything (confirmed in GitHub Actions): Trivy 0.76.2 has no working IAM wildcard rule (AWS-0057 is deprecated and does not fire, even with `--include-deprecated-checks`); a Semgrep custom rule is planned in step 25 |
| 16 | `vuln/force-ssl-off` | `config.force_ssl = false` in production (no HTTPS redirect, no HSTS, no `Secure` session cookie) | `p/ruby` (added 2026-12-01 so that the pack catches one bug no other tool does) | done (2026-12-01) | caught by `p/ruby` (`force-ssl-false`, `production.rb:28`); missed by Brakeman (no warnings), the tests (none reads the production configuration), betterleaks, and Trivy; confirmed in GitHub Actions (only the `semgrep` job red) |

## Stage D - harden the CI/CD pipeline and the deployment

These items were left over from Stage B (moved here on 2026-11-23). The
Stage C bugs do not depend on them; a bug they would have caught counts as a
miss in the step 20 result, and running the branches again after this stage
shows what each check adds.

21. Add a secret scanner to the GitHub Actions workflow so it scans the
    branch, including its history, for secrets and fails the check on a
    finding. ✅ (2026-11-25: betterleaks 1.10.1, the maintained successor of
    gitleaks, runs as its own workflow step, `betterleaks git . --redact -v
    --log-opts=HEAD`, installed from the pinned release with a SHA-256
    check. It is not in `bin/ci`, so CodeBuild needs no change; developers
    run it by hand, as the README says. `.betterleaksignore` lists the
    throwaway test-database password, a false positive.)
22. Add an infrastructure-as-code (IaC) scanner (Trivy or KICS, run as a
    pinned binary) to the GitHub Actions workflow, so a finding in the
    OpenTofu code fails the check.
23. Set a `config.hosts` allowlist for `litepress.bayram.link`, so Rails
    rejects requests with any other `Host` header (DEPLOY-6); deploy and
    confirm login works end-to-end. The app stays at one container, so
    sessions and rate-limit counters need no shared cache.

## Stage E - resume the course phases

24. Return to Phase 3 (Manual Security Review) and proceed through Phase 4
    onward (Tool Selection, DevSecOps Pipeline, Security Gates, Hardening,
    Adversarial Validation, Findings Management, Developer Enablement,
    OWASP/CWE Mapping, Security Metrics), building the heavier pipeline and
    governance on top of the one from Stages B and D. Phase 8 (Adversarial
    Validation) re-runs the Stage C branches through the improved pipeline;
    comparing that result with step 20 shows what the program now catches.
25. Add Semgrep to the pipeline (decided 2026-11-23), as
    part of Phases 4 to 6, after Stage C has recorded what the basic
    pipeline misses without it:
    a. Run the registry rule set `p/ruby` (it includes the Rails rules;
       `p/rails` no longer exists) and compare its
       findings on the Stage C branches with Brakeman's (what each catches,
       and how many false alarms each raises).
    b. Write custom rules for this codebase, each aimed at a Stage C bug:
       `html_safe` or `raw` outside `ApplicationHelper#markdown` (XSS); an
       outbound HTTP call outside `PostImporter` (SSRF); string
       interpolation in `where`, `order`, or `find_by_sql` (SQL injection);
       `JWT.decode` without a fixed `algorithm:` or with verification off;
       `==` on a secret instead of a constant-time comparison; and, in the
       OpenTofu code, an IAM statement with `actions = ["*"]` and
       `resources = ["*"]` (bug 14, which Trivy misses).
    c. Try taint mode (from `params` to an HTTP call or SQL) and record
       what the free edition can and cannot follow.
    d. Give every custom rule its own test file and run `semgrep --test`.
    e. Run Semgrep in CodeBuild from the official Docker image, failing the
       build on a finding; comparing with step 20 shows what Semgrep adds.
    f. Re-run the uncaught bugs (5, 10, 13, and 14) against Trivy,
       betterleaks, and Semgrep together (decided 2026-11-26). Only for a bug
       that all three still miss, decide which custom rule to add (Semgrep,
       or the tested betterleaks rule held back for bug 10).
26. Pentest the deployed app (decided 2026-11-24), as part of Phase 8
    (Adversarial Validation), once the app is hardened:
    a. Deploy the final app and scan it from outside, as an attacker would:
       Nmap (only ports 80 and 443 should be open), testssl.sh (TLS 1.2
       and 1.3 only), Nikto (web-server misconfigurations), and Nessus
       Essentials (known vulnerabilities in the exposed services).
    b. Test the app by hand: the authorization rules (drafts, other users'
       content, admin pages, the API with a forged or expired token), the
       login flow, the search, the import (SSRF), and Markdown (XSS).
    c. Stay within AWS's penetration-testing policy: test only our own
       resources, never the Cognito login page (it belongs to AWS), and no
       denial-of-service or flooding tests.
    d. Record every finding with its evidence and severity in the
       Validation Report, and run each through the findings-management
       process (Phase 9).

## Accounts

The project runs in the user's own AWS account (decision 2026-11-18), in region `eu-central-1`; the Azure accounts are no longer used.
The user works as an IAM user with `AdministratorAccess` and MFA, not as root,
and the AWS CLI and OpenTofu 1.13 run from the laptop with the `default`
profile. The domain `bayram.link`
is already hosted in Amazon Route 53. The app is served at
`litepress.bayram.link`; `auth.bayram.link` may serve as a custom domain for
the Cognito login page (its certificate must be issued in `us-east-1`).

## Schedule (decided 2026-11-26, revised 2026-11-30)

The project must be finished by 2026-12-03. Each document stays short and
holds only project-specific facts.

| Day | Work |
|---|---|
| Nov 26 | Confirm that the Trivy run is green, seed bugs 12 to 14, and retest bug 10. |
| Nov 27 to 29 | Study Semgrep (tutorials, `p/ruby` on a practice file and on the app); the planned work moved to the days below. |
| Nov 30 | Add Semgrep to GitHub Actions (a committed copy of `p/ruby` and three custom rules with tests: `==` on secrets, `JWT.decode` without an algorithm, IAM wildcard), set the `config.hosts` allowlist (step 23), deploy, and verify the KMS keys. |
| Dec 1 | Re-run the bug branches through the full gate (step 25f), record which tool catches each bug in a coverage table (bugs as rows; Brakeman, bundler-audit, the tests, betterleaks, Trivy, `p/ruby`, and the custom Semgrep rules as columns) for the Validation Report, to show that no single tool is enough, and write Phases 3 to 7 briefly, reusing the journal and the READMEs. |
| Dec 2 | Run the light pentest (testssl.sh and manual tests), and write the Validation Report (Phase 8) and Phases 9 to 11. |
| Dec 3 | Write the Security Metrics Report (Phase 12), the AI Assessment Report, the Secure Development Policy, and the Executive Summary. |
| Dec 4 to 6 | Keep the morning of Dec 4 as a buffer, and in it prepare the live demo: one local branch with one bug per tool (bugs 1, 5, 7, 9, 12, and 13 as the honest miss), and a one-page demo sheet giving, for each bug, the file and line to open, the one command that catches it with its expected output, and the bug, its consequence, and its prevention in one line each. Then hold three review sessions, in which the user rehearses the demo and Claude quizzes the user on what was built, the decisions made, and why. |

Cuts made to fit the date: Semgrep taint mode (step 25c) is dropped;
Semgrep runs only in GitHub Actions, not in CodeBuild (step 25e); the
pentest uses testssl.sh and manual tests, without Nmap, Nikto, and Nessus
(step 26a); the custom Semgrep rules for `html_safe` and outbound HTTP are
dropped, because tests already guard both (step 25b); each phase document
is one or two pages.

## Status

- Stage A: done on 2026-11-23 and tagged `baseline-clean` (commit `18b6723`). Step 1 (migrate SQLite to PostgreSQL via docker
  compose) is done: `Gemfile`, `config/database.yml`, and `db/schema.rb`
  updated, `docker-compose.yml` added, and the full test suite is green
  against Postgres. Step 2 (`User` model
  keyed by `oid`+`tid`, default role `reader` on first login, `current_user`
  now backed by the database) is done: migration, `app/models/user.rb`,
  `SessionsController#callback`, `ApplicationController#current_user`, and
  tests (`test/models/user_test.rb`, `test/integration/user_provisioning_test.rb`)
  all in place and the full suite is green. Step 3 (`Post` model, author-owned,
  with create/edit/delete/publish) is done: `db/migrate/20261118000000_create_posts.rb`,
  `app/models/post.rb` (single model with a `status` column — `draft`/`published`
  — rather than a separate `Draft` model, per CLAUDE.md section 6's framing of
  drafts as a scope, not a separate resource), `app/controllers/posts_controller.rb`,
  routes, views under `app/views/posts/`, and tests
  (`test/models/post_test.rb`, `test/integration/posts_test.rb`). Step 4
  (`Comment` model, reader-owned, with create/edit/delete, plus moderator
  delete-any) is done: `db/migrate/20261118010000_create_comments.rb`,
  `app/models/comment.rb` (`belongs_to :user`, not `:author` — `author` is
  also an RBAC role name and a comment's owner is a `reader`, so reusing
  that name would have been misleading), `app/controllers/comments_controller.rb`,
  routes, views, and tests (`test/models/comment_test.rb`,
  `test/integration/comments_test.rb`). Step 5 (the default-deny
  authorization layer) is done: `app/services/authorization.rb` encodes the
  permission matrix as a static `<role, action, resource, scope>` grants
  table, with `ApplicationController#authorize!` checking it and rendering
  `403` on denial and writing the denial to the application log (AUTHZ-6). Both
  `PostsController` and `CommentsController` now call `authorize!` instead
  of their earlier ad-hoc ownership/role checks — this also *fixed* two real
  gaps: creating a post now actually requires the `author` role (previously
  any logged-in user could), and `editor` can now write (not publish/delete)
  any published post, per AUTHZ-3/AUTHZ-4. New tests cover the editor and
  admin cases (AUTHZ-3, AUTHZ-4, AUTHZ-5) plus a unit-test suite against
  `Authorization` itself (`test/services/authorization_test.rb`),
  independent of any controller. The full suite (65 runs, 224 assertions)
  is green, and `bin/rubocop` is clean across the whole repo (also fixed
  several pre-existing style offenses from steps 1-4 along the way). Step 6
  (`ApiClient`, `/oauth/token`, RS256 issuance/verification) is done, scoped
  to read-only API access (`GET /api/posts`, `GET /api/posts/:id`) rather
  than a full CMS API: `app/models/api_client.rb` (SHA-256 hashed secrets,
  constant-time compare, expiry, revocation via `active`); `app/services/
  api_token.rb` + `api_token/issuer.rb` + `api_token/verifier.rb` (a
  completely separate RS256 keypair/issuer/audience from Entra's — nothing
  shared); `OauthTokensController` (`POST /oauth/token`, rate-limited via
  Rails 8's built-in `rate_limit`, <=10/min per client id + source IP,
  AUTHN-11) and `Api::BaseController`/`Api::PostsController` (Bearer-JWT
  authenticated, reusing `Authorization::GRANTS` from step 5 so a draft is
  unreachable via the API regardless of client role, since a machine client
  can never satisfy `owner: true`). Both machine-facing controllers inherit
  `ActionController::API`, not `ApplicationController`, since the latter's
  `allow_browser` check and session/CSRF plumbing don't apply to a
  stateless JSON API. Tests at every layer, including the `alg:none` and
  RS256-to-HS256 confusion attacks from AUTHN-10. Full suite: 88 runs, 276
  assertions, 0 failures (confirmed stable across repeated runs, after the segfault fix); `bin/rubocop` and `bin/brakeman` both clean.
  Step 7 (admin views) is done, together with a change to the role model:
  a user now holds one or more roles (`users.roles`, a PostgreSQL string
  array; permissions are the union of their roles' grants), so an admin who
  should moderate is also given `moderator`. Admins can list users, set
  their roles, and disable or enable accounts (a disabled user can't log in
  and an existing session ends on the next request); an admin can't change
  their own roles or status. Admins can list, create, rotate, and revoke API
  clients; a new or rotated secret is rendered once with `Cache-Control:
  no-store`. Views now ask the same `Authorization` table (`can?`) before
  showing a control, and a denial renders a readable 403 page. New users
  start with `reader` and `author`, so every logged-in user can comment and
  write their own posts. Full suite: 111 runs, 368 assertions, 0 failures;
  `bin/rubocop` and `bin/brakeman` clean. The app was then restyled with a
  dark theme (system fonts only, so the Content Security Policy stays
  `'self'`). A first run of the baseline gate found seven `bundler-audit`
  advisories against Puma 8.0.2, fixed by upgrading Puma to 8.1.2. A review of the app against the requirements and threat model
  then found three code gaps (commenting on another user's draft, a combined
  rate-limit key on `/oauth/token`, and no 10-minute limit on login values),
  all fixed with tests, and several document mismatches, all corrected.
  It also found that search, featured-image fetching,
  and Markdown - the surfaces for threats A3, A6, and A7 - did not exist yet;
  they became steps 9 to 11 (originally 8 to 10). Full suite: 115 runs, 388
  assertions, 0 failures. Then the user moved the project from Azure to AWS
  and from Entra ID to Cognito; the login switch became
  step 8. On 2026-11-19 OpenTofu was chosen for all infrastructure. Step 8 is done: human login runs through Amazon Cognito
  (`app/services/cognito/`: discovery, ID-token checks of `iss`, `aud`,
  `token_use`, and `nonce`), users are keyed by `sub` + `iss`, no Entra code
  is left in `app/`, `config/`, or `test/`, sign-up requires a display name,
  and the Cognito settings live in one Secrets Manager secret. Step 9 (search) is done (2026-11-23): `GET /search` (`SearchController`,
  `Post.search`, `app/views/search/index.html.erb`, a "Search" link in the
  sidebar) with 9 tests in `test/integration/search_test.rb` covering
  INPUT-1 and INPUT-2. Full suite: 125 runs, 416 assertions, 0 failures;
  RuboCop and the Brakeman scan are clean. `bin/brakeman` itself exits
  non-zero because it runs with `--ensure-latest` and Brakeman 8.1.1 is out
  (we have 8.1.0); updating the gem is part of step 12. Step 10 (import post from URL) is done (2026-11-23):
  `app/services/post_importer.rb` wraps the `ssrf_filter` gem 1.6.0 and adds
  the HTTPS-only, text-only, 100 KB, and 5-second limits;
  `PostsController#create` uses it when the new-post form's URL field is
  filled, logs the reason for a rejection, and shows the author only a
  generic error; `update` ignores the field. Tests:
  `test/services/post_importer_test.rb` (13) and
  `test/integration/post_import_test.rb` (5), each rejection checked for the
  right reason. Full suite: 143 runs, 462 assertions, 0 failures; RuboCop,
  the Brakeman scan, and `bundler-audit` are clean. No infrastructure change
  was needed: the app's security group already allows outbound HTTPS.
  Step 11 (Markdown) is done (2026-11-23): `markdown` in
  `app/helpers/application_helper.rb` renders with `redcarpet` 3.6.1
  (`escape_html`, `safe_links_only`) and then `sanitize` 7.0.2 with an
  allowlist; `app/views/posts/show.html.erb` uses it for post and comment
  bodies. `test/helpers/markdown_test.rb` (7 tests) covers script elements,
  event handlers, `javascript:` and `data:` links in several spellings, and
  elements outside the allowlist, and was confirmed to fail against an
  unsafe helper. Full suite: 150 runs, 506 assertions, 0
  failures; RuboCop, the Brakeman scan, and `bundler-audit` are clean.
  Step 12 (the baseline gate) is done (2026-11-23). Updating Brakeman from
  8.1.0 to 8.1.1, which `bin/brakeman --ensure-latest` required, surfaced a
  critical remote-code-execution vulnerability in Ruby 3.4.10
  (CVE-2026-132825); Ruby was upgraded to 3.4.13 in `.ruby-version`, the
  `Dockerfile`, and `buildspec.yml` together. `bin/ci`
  then passed every step (setup, RuboCop, `bundler-audit`, Brakeman with 0
  warnings, 150 tests, seeds), and the production image was built and
  checked locally (Ruby 3.4.13, gems load, non-root user `rails`). **Next:
  Stage C, step 18: build the check gate (GitHub Actions and branch
  protection), then seed the bug branches from the latest `baseline` (step 19).
  The Stage C bugs do not depend on Stage D (gitleaks, the
  infrastructure checks, and `config.hosts`); any bug
  Stage D would have caught is recorded as a miss in the "before" result.** On 2026-11-23 step 10 changed
  from a featured-image URL to importing a post body from a URL, which keeps
  the SSRF surface without image handling. (Status re-checked against the
  code on 2026-11-23, because this section had not been updated since step 7.)
- Stage B (AWS): done; its open items moved to Stage D on 2026-11-23. It was
  mostly built early, before steps 9 to 11, while step 8 was
  being deployed (journal Entries #13 to #16). Per step, as checked in the
  repository on 2026-11-23:
  - Step 13 is done (gitleaks moved to step 21): the `Dockerfile` exists, and
    `buildspec.yml` runs `bin/ci` (RuboCop, `bundler-audit`, Brakeman, the
    tests) in the production Ruby image, then pushes the image to ECR and
    records its tag in the SSM parameter `/litepress/image-tag`.
  - Step 14 is done as code in `infra/main/` (`network.tf`, `database.tf`,
    `ecs.tf`, `alb.tf`, `dns.tf`, `monitoring.tf` with CloudTrail).
  - Step 15 is done: `infra/main/secrets.tf` holds three secrets that are
    injected into the ECS task at runtime, and the app container
    has no AWS permissions.
  - Step 16 is done. The app pipeline and the infrastructure pipeline
    with its manual approval now live in their own folder,
    `infra/pipeline/` (not in `infra/bootstrap/` as step 16 says). The
    infrastructure pipeline plans with a read-only role and
    `-refresh=false`. The scanner moved to step 22.
  - Step 17 is done. The app was deployed and served at
    `https://litepress.bayram.link`, and CloudWatch log metric
    filters and alarms exist (failed logins, 401, 403, 5xx, unhealthy
    hosts). The `config.hosts` allowlist is still commented out in
    `config/environments/production.rb`, and no shared cache store is set;
    instead, the service runs one app container (commit "Run one app
    container"), so sessions and rate-limit counters stay consistent. The
    allowlist moved to step 23; the single container stays.
  - On 2026-11-23 the user tore down `main/` and `pipeline/` after
    tagging, to save cost; `bootstrap/` and its state are kept, so the next
    deploy starts at `pipeline/`. The app is down until then.
  - On 2026-11-23 the user redeployed from scratch by following the README
    (bootstrap, pipeline, main), and the app works at
    `https://litepress.bayram.link`. The state bucket was renamed to
    `litepress-tofu-state-59376934` to avoid name collisions, and the
    README now explains why `bootstrap/` is kept and how to remove it by
    hand. Testing showed that the search and import fields were unstyled,
    because `form.css` did not style `type="search"` and `type="url"`
    inputs; both types were added. Markdown now follows the standard rule
    (a single newline joins lines; a blank line starts a paragraph), because
    `hard_wrap` was removed, and `content.css` adds spacing back for
    paragraphs, headings, lists, code blocks, and quotes in post and comment
    bodies, which the CSS reset had removed. Testing also found that an
    author could comment on their own draft; comments are now allowed only
    on published posts (AUTHZ-3).
  - On 2026-11-23 the user decided against deploying into the course
    provider's AWS account, because the domain's Route 53 zone lives in the
    user's own account.
- Stage C (seed vulnerabilities and try out): started 2026-11-24. Step 18a
  is done, and bugs 1 to 11 are seeded and recorded in the bug tracker
  (2026-11-24 and 2026-11-25); bugs 12 and 13 are done (2026-11-26; 12 caught by Trivy, 13 missed by the gate threshold), and bug 14 is done (missed by Trivy); the bug 10 retest is done (still missed). The bugs no check catches are 5, 10, 13, and 14. On 2026-11-26 the secret-in-image bug was dropped as redundant with bugs 9 and 10, and the database security group, CloudTrail, and state bucket bugs were dropped, because this is an AppSec demo that needs only one or two bugs per area (bugs 10 and 14 cover AWS): `.github/workflows/ci.yml` runs `bin/ci` on every push and pull
  request (docs-only and Markdown-only changes are skipped) and its first
  run was green. Step 18b (branch protection) is skipped for now (user
  decision, 2026-11-24): the repository is private, and a free GitHub
  account protects branches only in public repositories. Until then, the
  merge gate is a rule (never merge a red pull request), not enforced. Added
  2026-11-18 so that bugs are planted in the code, secrets, dependencies,
  Docker image, and pipeline, and the basic pipeline is tried against them,
  before the course phases build the full program.
- Stage D (CI/CD and deployment hardening): started. Created on
  2026-11-23 from Stage B's open items (steps 21 to 23). Step 21 is done
  (2026-11-25, betterleaks). Step 22 is in progress: Trivy 0.76.2 was
  chosen as the IaC scanner (run as a pinned binary with a checksum check,
  because Trivy and KICS were both hit by TeamPCP in 2026), and the first
  `trivy config .` on `baseline` found 29 findings (1 CRITICAL: egress to
  `0.0.0.0/0` on port 443; 6 HIGH: the public ALB, the unencrypted SNS topic,
  and no customer-managed key for CloudTrail and three S3 buckets). The
  triage is done (2026-11-26): the SNS topic and CloudTrail
  got their own KMS keys, and the other five findings are accepted with
  inline `#trivy:ignore:<rule>:exp:2027-06-01` comments (no `.trivyignore`,
  so a new resource is still scanned); the HIGH and CRITICAL scan is now
  clean. The two new keys are not deployed yet. The Trivy gate is added to
  `.github/workflows/ci.yml` (2026-11-26): the pinned 0.76.2 binary with a
  SHA-256 check, run with `--skip-check-update` (the rules built into the
  binary, so the scan is reproducible) and `--exit-code 1` on HIGH and
  CRITICAL; its first GitHub Actions run (commit `94004a1`) was green. Next, bugs 12
  to 14 are seeded one by one against it, and bug 10 is retested. Step 23
  follows.
- Step 25 setup (2026-11-26): Semgrep 1.187.0 is installed with Homebrew, and a hello-world rule (`$X.html_safe`) found the Markdown helper's `html_safe`. `semgrep scan` exits 0 with findings unless `--error` is given; scans use `--metrics=off`. Next: pin it in GitHub Actions, commit a copy of `p/ruby` so scans are reproducible, and write the custom rules.
- Step 25a first run (2026-11-27): `p/ruby` (44 rules) gives one finding on `app/`, `check-unscoped-find` on `comments_controller.rb:54` and `:58`. It is a false positive: each action calls `authorize!` with the owner check, and `test/integration/comments_test.rb:102` and `:126` prove it; it gets a `nosemgrep` with the reason. On a practice file the pack caught SQL interpolation in `where`, but it has no rule for `==` on secrets or for `JWT.decode` without an algorithm, so those need custom rules.
- Step 25a copy and triage (2026-11-30): `.semgrep/p-ruby.yml` is a committed copy of `p/ruby` (45 rules), so scans are reproducible. On the whole repository it gives 8 findings, all false positives: 6 `check-unscoped-find` (each `find` is followed by `authorize!` or `authorize_api!`) and 2 `avoid-redirect` (the target is a `Post` record, so Rails builds our own path). Each one has a `# nosemgrep: <rule>` comment with the reason above it; the rules stay on, so a new `find` without a check is still flagged. Brakeman has the same unscoped-find check, but it is optional and off by default (0 warnings by default, 5 with `--enable CheckUnscopedFind`). Next: the Semgrep step in GitHub Actions.
- CI split (2026-11-30): GitHub Actions now runs four separate jobs: `checks` (`bin/ci`), `secrets` (betterleaks), `trivy`, and `semgrep` (the official image pinned to 1.187.0 and its digest, `--config .semgrep/ --error`). Each scanner has its own job, so a red mark names the tool. The first run failed at `bundler-audit` on a new Critical advisory for `websocket-driver` 0.8.2 (GHSA-pf93-24xc-xgxc, published after the laptop's advisory copy of 2026-11-17); upgraded to 0.9.1. The next run was green in all four jobs.
- Daily scan (2026-11-30): `baseline` is now the default branch on GitHub, and the workflow also runs every day at 06:00 UTC (`schedule:`), so a new advisory is found without a push.
- Custom rule 1 (2026-11-30): `.semgrep/timing-unsafe-compare.yml` flags `==`, `!=`, and `eql?` when one side's name contains secret, digest, token, nonce, state, password, signature, or api_key (CWE-208); its test file has 9 must-flag and 2 must-not-flag lines. The rule has no exclusions, by choice: a false positive is cheaper than a missed bug. Its one finding, `claims["token_use"] == "id"` in `cognito/id_token.rb`, is a public label and carries a `nosemgrep` with the reason. CI now runs `semgrep test .semgrep/` before the scan, and the scan uses `--exclude .semgrep` (a `.semgrepignore` file would replace Semgrep's built-in ignore list and start scanning `test/`).
- Custom rule 2 (2026-11-30): `.semgrep/jwt-decode-unsafe.yml` flags `JWT.decode` with verification off, with no `algorithms:` or `algorithm:`, or with "none" allowed (CWE-347); its test has 6 must-flag and 3 must-not-flag lines, and the repository has 0 findings. With jwt 3.3.0 a missing algorithm raises an error (`lib/jwt/decode.rb:60`), so that case is defence in depth; verification off and "none" are dangerous in every version.
- Custom rule 3 (2026-11-30): `.semgrep/iam-wildcard-action.yml` flags any action containing `*` in a non-Deny statement of an `aws_iam_policy_document` (CWE-269), pointing at the action itself (`focus-metavariable`). Its test has 3 must-flag and 2 must-not-flag lines; the baseline has 0 findings, and bug 14's `ecs.tf` is flagged at line 138, where Trivy stayed green. Accepted gaps: `resources = ["*"]` alone (some actions only accept it) and policies written with `jsonencode` (only the two KMS key policies).
- Step 23 code (2026-11-30): `config/environments/production.rb` sets `config.hosts = [ "litepress.bayram.link" ]` and excludes `/up` for the load balancer's health check. Checked by booting the production config locally and sending requests: Host evil.example `/` gives 403, our domain `/up` 200, the container IP `/up` 200, the container IP `/` 403. Not deployed yet: the deploy, the login check, and the KMS checks (the alarm email and CloudTrail delivery) are done just before the demo.
- Stage E (course phases): not started (Phases I and II are already done;
  see CLAUDE.md section 3). Step 26 (pentest of the deployed app) was added on
  2026-11-24. Step 25 (Semgrep) was added on 2026-11-23; it
  was step 22 in Stage D before Stage D was inserted.
- Step 25f (2026-12-01): all 14 bug branches were scanned with Semgrep (`p/ruby` and the custom rules), Trivy, and betterleaks, each branch copied with `git archive` and scanned with today's rules. The custom rules catch bug 4 (`verifier.rb:9`), bug 5 (`api_client.rb:29`), and bug 14 (`ecs.tf:138`); `p/ruby` catches none of the bugs, and misses bug 1 because the input reaches `where` through a local variable, not `params` (Brakeman catches it). Bug 10 was still missed by all three, so custom rule 4, `.semgrep/plaintext-secret-env.yml`, flags a secret-like name (secret, key, password, token, credential) with a plain `value` in any block, which covers ECS `environment` entries and CodeBuild `environment_variable` blocks not read from Secrets Manager or Parameter Store, and an ECS `valueFrom` that is a plain string instead of an ARN (CWE-312). Its test has 4 must-flag and 6 must-not-flag lines; bug 10.s `ecs.tf:215` is flagged; the baseline has one false positive, `monitoring.tf:96` (`name = each.key` of a log metric), which carries a `nosemgrep` with the reason. A raw secret pasted as the store name in a `SECRETS_MANAGER` block is left to betterleaks, which catches only vendor formats; a random secret there is an accepted gap. Bug 13 stays a threshold decision (MEDIUM). Next: the coverage table.
- Bug 16 (2026-12-01): `p/ruby` caught none of bugs 1 to 14, so four Rails mistakes from its own rule list were tried on copies of `baseline`: `force_ssl = false` and MD5 are caught only by `p/ruby`, `VERIFY_NONE` by both `p/ruby` and Brakeman, and `skip_before_action :verify_authenticity_token` by neither (CSRF protection is on by default in Rails, so an explicit opt-out is left to code review). `vuln/force-ssl-off` seeds the first; Semgrep exits 1 on it and Brakeman reports no warnings. Number 15 is kept for the real `websocket-driver` advisory in the coverage table.
- Phase 3 groundwork (2026-12-01): checking the documents against the code found two controls that existed only on paper: Dependabot (DEP-3), now added as `.github/dependabot.yml`, and enforced Cognito MFA (A8), now described as optional in the demo and required in production. Next: write `docs/manual-review.md`.
- Phase 3 (2026-12-01): `docs/manual-review.md` is written: the method, six controls confirmed with file and line, ten findings (MR-1 to MR-10) with how each was found and fixed, and three lessons. Next: Phase 4, `docs/tool-selection.md`.
