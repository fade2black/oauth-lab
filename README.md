# Litepress

Litepress is a small multi-user blog built with Rails 8. It is the subject of
an Application Security (AppSec) course project: the application is built
securely on the `baseline` branch, each known vulnerability is kept on its
own `vuln/*` branch, and a security pipeline must catch them. It runs at
`https://litepress.bayram.link`.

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
  client-credentials grant; the endpoints are described in
  `docs/application-overview.md` (section "JSON API for machines").

## Technology

Ruby 3.4.13, Rails 8.1, PostgreSQL, and Puma. In production the app runs as a
Docker container on Amazon ECS on Fargate, with Amazon RDS for PostgreSQL.

## Run it locally

1. Start PostgreSQL with `docker compose up -d`.
2. Run `bin/setup --skip-server` to install the gems and create the
   database.
3. Login needs a Cognito user pool, which `infra/main/` creates (see
   below); it already allows `http://localhost:3000` as a callback URL. Put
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
  1.10.1). Run it before you push; GitHub Actions runs the same scan on every
  push. Known false positives (the throwaway test-database password) are
  listed in `.betterleaksignore`.
- `trivy config --skip-check-update --severity HIGH,CRITICAL --exit-code 1 .`
  scans the OpenTofu code and the `Dockerfile` for insecure settings (install
  it with `brew install trivy`, version 0.76.2). GitHub Actions runs the same
  scan on every push and fails on a HIGH or CRITICAL finding. Accepted
  findings carry an inline `#trivy:ignore:<rule>:exp:<date>` comment, with
  the reason, directly above their resource. MEDIUM and LOW findings do not
  block this demo; the full scan at every level is kept in
  `evidence/trivy-baseline-full.txt`. In production, every finding at every
  level must be fixed or accepted with a reason, and the gate should fail on
  MEDIUM too.
- `semgrep scan --config .semgrep/ --metrics=off --error --exclude .semgrep .`
  scans the code with the rules in `.semgrep/` (install it with
  `brew install semgrep`, version 1.187.0). `.semgrep/p-ruby.yml` is a
  committed copy of the registry pack `p/ruby`, updated only on purpose so
  results are reproducible. The other files are our own rules, each with a
  test file of the same name; `semgrep test .semgrep/` checks them, and
  `--exclude .semgrep` keeps the scan from flagging those test files.
  Accepted findings carry a reason comment and then `# nosemgrep: <rule id>`
  on the line above the code.

GitHub Actions runs four separate jobs on every push: `checks` (`bin/ci`),
`secrets` (betterleaks), `trivy`, and `semgrep`. Each scanner has its own
job, so a red mark names the tool that failed. The same jobs also run every
day at 06:00 UTC on `baseline`, the default branch, so a newly published
advisory turns the run red without any push. Dependabot (`.github/dependabot.yml`) opens a pull request each week for newer gems, GitHub Actions, and the Ruby base image.

## Deploy

Everything in AWS is written as OpenTofu code. `infra/README.md` explains how
to deploy from scratch, how the two pipelines work, how to destroy
everything, and what it costs.

## Documents

`docs/toc.md` lists all project deliverables with links.

- `docs/application-overview.md` describes the application, its
  architecture, and the API.
- `docs/threat-model.md` describes the threats and attack scenarios.
- `docs/security-requirements.md` lists the security requirements and the
  permission matrix.
- `docs/manual-review.md` is the manual security review and its findings.
- `docs/tool-selection.md` explains which tool covers which risk, and why.
- `docs/pipeline.md` describes the CI checks and the two AWS pipelines.
- `docs/gate-policy.md` says what blocks a change and how a finding is accepted.
- `docs/hardening.md` describes the deployment and how it is hardened.
- `docs/validation-report.md` shows which tool catches which bug,
  and the results of testing the deployed app.
- `docs/findings-management.md` says how a finding is recorded, triaged,
  fixed or accepted, and closed.
- `docs/developer-guidance.md` gives developers the secure-coding rules for
  this codebase and the commands to run the checks locally.
- `docs/owasp-cwe-mapping.md` maps every bug and finding to its
  OWASP Top 10 category and CWE number.
- `docs/security-metrics.md` measures detection, response, and gate health.
- `docs/executive-summary.md` summarises the project for management.
- `docs/ai-assessment.md` compares an AI reviewer with the scanners and
  with human review on the same code.
- `docs/secure-development-policy.md` is the short policy for reviews,
  dependencies, secrets, testing, releases, and exceptions.
- `docs/journal.md` is the engineering journal of decisions and findings.
