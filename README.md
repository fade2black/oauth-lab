# Litepress: an Application Security program around a real web application

This project builds a working Application Security (AppSec) program for a
web application that is deployed and publicly reachable. An AppSec program
is the set of checks, rules, and processes that find security problems in
software early and handle them until they are fixed.

The application is **Litepress**, a small multi-user blog written in Ruby
on Rails, with login through Amazon Cognito, a machine API, and admin
pages. It is deployed on AWS at `https://litepress.bayram.link` only for
test sessions. Between sessions the environment is torn down to save cost,
and `infra/README.md` deploys it again from scratch.

> **Deploying it yourself?** The code uses the author's own domain
> (`bayram.link`), Cognito login prefix, and GitHub repository. Replace them
> with your own first. [`infra/README.md`](infra/README.md#before-you-start-replace-the-authors-settings)
> lists every place.

## Purpose

The project answers a common situation in software companies: 
- developers release quickly
- the applications are public
- and security problems are found late or not at all. 

The table shows each problem the project
addresses and what in this repository addresses it.

| Problem | What addresses it |
|---|---|
| Secrets get committed to repositories. | `betterleaks` scans every push and the git history, production secrets live only in AWS Secrets Manager, API client secrets are stored as hashes. |
| Dependencies have known vulnerabilities. | `bundler-audit` checks the gems on every push and every day, `Trivy` checks the infrastructure code and the `Dockerfile`, Dependabot proposes updates weekly. |
| Security problems are found late. | `Brakeman`, `Semgrep` with project-specific rules, and the tests run on every push, so a problem fails the change before it is merged or released. |
| Deployments are inconsistent. | All `AWS` resources are `OpenTofu` code. The app is released only by a pipeline, and infrastructure changes need a person's approval. |
| There are no security standards. | The security requirements, the developer guidance, and the secure development policy state the rules, and each rule is backed by a check. |
| Findings have no clear process. | Every finding becomes a `GitHub` issue with a severity and a deadline, and is fixed and retested or accepted with a reason and an expiry date. |

## What the project involves

1. **A securely built application.** The `baseline` branch holds the
   application, built to the security requirements from the start:
   - default-deny role-based access
   - OpenID Connect login with PKCE
   - short-lived signed API tokens
   - Markdown rendered through an allowlist
   - and security headers
2. **Analysis before code.** A threat model with attack scenarios, verifiable
   security requirements, and a manual security review of the code.
3. **An automated security pipeline.** Seven checks run in GitHub Actions on
   every push and every day: 
   - the tests
   - RuboCop
   - Brakeman
   - bundler-audit
   - Semgrep
   - Trivy
   - and betterleaks. 

   A failed check fails the change (for example further deployment process).

4. **A hardened public deployment.** ECS on Fargate behind a load balancer
   that allows only TLS 1.2 and 1.3, a private PostgreSQL database, secrets
   in Secrets Manager, CloudTrail audit logs, and CloudWatch alarms.
5. **Proof that the checks work.** Sixteen realistic bugs, each on its own
   `vuln/*` branch with an `ATTACK.md` that explains the attack, show which
   check catches which bug. The deployed version of the application was also 
   tested from outside with `testssl.sh` and by hand.
6. **Processes and guidance.** Findings management, a security gate policy,
   developer guidance, a secure development policy, an `OWASP Top 10` and `CWE`
   mapping, security metrics, and a **comparison of AI review** with the
   scanners and the tests.

The results, in short: the checks stopped 15 of the 16 bugs before release,
and the findings from testing the live site were fixed and retested.
[`docs/executive-summary.md`](docs/executive-summary.md) gives the results
for management.

## Documents

[`docs/toc.md`](docs/toc.md) lists all 17 deliverables in order, from the
application overview to the engineering journal, with links.
[`docs/journal.md`](docs/journal.md) records each decision and why it was
made.

## Repository layout

| Path | What it holds |
|---|---|
| `app/`, `config/`, `db/`, `test/` | The Rails application and its tests. |
| `.github/workflows/ci.yml` | The security checks that run on every push and every day. |
| `.semgrep/` | The Semgrep rules, including the project's own rules and their tests. |
| `infra/` | The AWS infrastructure as OpenTofu code, and how to deploy it. |
| `docs/` | The deliverables. |
| `evidence/` | Saved scanner output that the documents refer to. |

## Features

- People log in with Amazon Cognito through OpenID Connect (the
  authorization code flow with PKCE). The app identifies them by the
  Cognito `sub` and issuer, never by email.
- Authors write drafts, publish them as posts, and can import a post body
  from an `https://` URL that points to a text or Markdown file.
- Logged-in users comment on published posts. Posts and comments are written
  in Markdown, which is rendered through an allowlist.
- Anyone can read and search published posts.
- Access is role-based and denied by default. The roles are reader, author,
  editor, moderator, and admin, and the full permission matrix is in
  `docs/security-requirements.md`.
- Admins manage users' roles and the API clients.
- Machines read posts through a JSON API with the OAuth 2.0
  client-credentials grant. The endpoints are described in
  `docs/application-overview.md` (section "JSON API for machines").

## Technology

Ruby 3.4.13, Rails 8.1, PostgreSQL, and Puma. In production the app runs as a
Docker container on Amazon ECS on Fargate, with Amazon RDS for PostgreSQL.

## Run it locally

1. Start PostgreSQL with `docker compose up -d`.
2. Run `bin/setup --skip-server` to install the gems and create the
   database.
3. Login needs a Cognito user pool, which `infra/main/` creates (see
   below). It already allows `http://localhost:3000` as a callback URL. Put
   the pool's settings into the development credentials with
   `bin/rails credentials:edit`:
   ```yaml
   cognito:
     issuer: https://cognito-idp.<region>.amazonaws.com/<pool id>
     client_id: <client id>
     client_secret: <client secret>
     login_domain: https://<prefix>.auth.<region>.amazoncognito.com
   ```
   `tofu output` in `infra/main/` prints these values. The credentials file
   is encrypted, and its key, `config/master.key`, is never committed.
4. Start the app with `bin/rails server` and open `http://localhost:3000`.

## Checks

- `bin/rails test` runs the test suite.
- `bin/ci` runs the full gate that the pipeline also runs: setup, RuboCop,
  `bundler-audit` (vulnerable gems), Brakeman (static analysis with no
  warnings allowed), the tests, and the seeds.
- `betterleaks git . --redact --log-opts=HEAD` scans the current branch's
  history for secrets (install it with `brew install betterleaks`, version
  1.10.1). Run it before you push. GitHub Actions runs the same scan on every
  push. Known false positives (the throwaway test-database password) are
  listed in `.betterleaksignore`.
- `trivy config --skip-check-update --severity HIGH,CRITICAL --exit-code 1 .`
  scans the OpenTofu code and the `Dockerfile` for insecure settings (install
  it with `brew install trivy`, version 0.76.2). GitHub Actions runs the same
  scan on every push and fails on a HIGH or CRITICAL finding. Accepted
  findings carry an inline `#trivy:ignore:<rule>:exp:<date>` comment, with
  the reason, directly above their resource. MEDIUM and LOW findings do not
  block this demo. In production, every finding at every level must be fixed
  or accepted with a reason, and the gate should fail on MEDIUM too.
- `semgrep scan --config .semgrep/ --metrics=off --error --exclude .semgrep .`
  scans the code with the rules in `.semgrep/` (install it with
  `brew install semgrep`, version 1.187.0). `.semgrep/p-ruby.yml` is a
  committed copy of the registry pack `p/ruby`, updated only on purpose so
  results are reproducible. The other files are our own rules, each with a
  test file of the same name. `semgrep test .semgrep/` checks them, and
  `--exclude .semgrep` keeps the scan from flagging those test files.
  Accepted findings carry a reason comment and then `# nosemgrep: <rule id>`
  on the line above the code.

GitHub Actions runs four separate jobs on every push: `checks` (`bin/ci`),
`secrets` (betterleaks), `trivy`, and `semgrep`. Each scanner has its own
job, so a red mark names the tool that failed. The same jobs also run every
day at 06:00 UTC on `baseline`, the default branch, so a newly published
advisory turns the run red without any push. Dependabot (`.github/dependabot.yml`) opens a pull request each week for newer gems, GitHub Actions, and the Ruby base image.

## Deploy

Everything in AWS is written as OpenTofu code. [`infra/README.md`](infra/README.md) explains how
to deploy from scratch, how the two pipelines work, how to destroy
everything, and what it costs.

