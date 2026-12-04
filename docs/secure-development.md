# Secure Development

This document applies to everyone who changes Litepress: its code, its
dependencies, its container image, and its AWS infrastructure code. Part 1
is the policy: what the team must do. Part 2 is the developer guidance: how
to do it in this codebase. "Must" is a rule. "Should" is the expected
practice.

## Part 1: Policy

### 1. Reviews

- Every change reaches `baseline` through a pull request, approved by one
  person other than its author.
- The reviewer works through the merge checklist at the end of Part 2.
- Changes to authorization, login, the API token code, the importer, the
  Markdown helper, or `infra/` must be reviewed by someone who knows that
  area.

### 2. Dependencies

- Gems, GitHub Actions, the base image, and every downloaded tool must be
  pinned (`Gemfile.lock`, a commit SHA, a digest, a version, or a SHA-256
  checksum).
- Dependabot opens update pull requests weekly. They follow the same review
  and gate rules as any other change, and a major version also needs its
  release notes read.
- A new dependency needs a reason in the pull request, and should be
  avoided when a few lines of our own code would do.

### 3. Secrets

- No secret may ever be committed, in code, configuration, tests, or
  infrastructure code.
- Production secrets live only in AWS Secrets Manager. Development secrets
  live in the Rails encrypted credentials. API client secrets are stored
  only as hashes and shown once.
- A secret that was committed or exposed must be rotated at once, even if
  the commit is removed, and reported as a Critical finding.

### 4. Testing

- All four GitHub Actions jobs (checks and tests, secrets, Trivy, Semgrep)
  must be green before a merge.
- New code that handles permissions, user input turned into SQL or HTML,
  outbound requests, secrets, or tokens must have tests for the attack, not
  only for the normal case.
- The deployed app must be tested from outside (TLS check and manual tests
  of the main attack paths) before each release, at least once a quarter.

### 5. Releases

- The app is released only from `baseline`, through the AWS app pipeline,
  which repeats the checks and tests before it builds the image.
- Infrastructure changes are released only through the infrastructure
  pipeline, after a person has read the plan and approved it.
- No release goes out while a High or Critical finding is open, unless an
  exception has been approved (section 6).

### 6. Exceptions

- A finding that cannot be fixed by its deadline (`docs/findings-management.md`)
  needs an exception: a "Security finding" issue that states the risk, the
  reason, any compensating protection, the person who accepts it, and an
  expiry date of at most six months.
- High and Critical exceptions must be accepted by the product owner, not
  by the developer alone.
- Exceptions are reviewed in the monthly findings review, and an expired
  one is reopened.

## Part 2: Developer guidance

### Ten rules for this codebase

| # | Rule | Do this | Never this | Guarded by |
|---|---|---|---|---|
| 1 | Every controller action checks permissions. | Call `authorize!` (or `authorize_api!` in the API) with the owner check. Add the grant to `Authorization::GRANTS` (`app/services/authorization.rb:5`). | A role check such as `if current_user.admin?`. | The authorization tests, bug 6 |
| 2 | Load a record, then authorize it. | `Post.find(id)` followed by `authorize! ..., owner: ...`, as in `app/controllers/posts_controller.rb:11`. | Showing or changing a record before the check. | Semgrep `check-unscoped-find`, bug 7 |
| 3 | User input never becomes SQL text. | Bound parameters: `where("title ILIKE :p", p: pattern)`, and `sanitize_sql_like` for `LIKE` (`app/models/post.rb:17-19`). | `"... #{params[:q]} ..."` inside `where`. | Brakeman, bug 1 |
| 4 | User text becomes HTML only through the Markdown helper. | `markdown(text)` (`app/helpers/application_helper.rb:13`), which removes everything outside an allowlist. | `html_safe` or `raw` on anything a user typed. | The Markdown tests, bug 3 |
| 5 | The server fetches a URL only through `PostImporter`. | `SsrfFilter.get` with `https` only (`app/services/post_importer.rb:28`), which refuses internal addresses after resolving the name. | `Net::HTTP` or `URI.open` on a user-supplied URL. | The importer tests, bug 2 |
| 6 | Secrets are compared in constant time. | `ActiveSupport::SecurityUtils.secure_compare` (`app/models/api_client.rb:29`). | `==` on a secret, digest, token, nonce, or state. | Semgrep custom rule `timing-unsafe-compare`, bug 5 |
| 7 | A JWT is decoded with a fixed algorithm and verification on. | `JWT.decode(token, key, true, algorithms: ["RS256"], ...)` (`app/services/api_token/verifier.rb:9-18`). | `verify = false`, no `algorithms:`, or `"none"`. | Semgrep custom rule `jwt-decode-unsafe`, bug 4 |
| 8 | No secret is ever committed or written into infrastructure code. | Secrets Manager, read by ECS through `secrets` (`infra/main/secrets.tf`). Development values in Rails credentials. | A key in a file, an `.env` file, or a plain `value` in a task definition. | betterleaks. Semgrep `plaintext-secret-env`. Bugs 9 and 10 |
| 9 | Users are identified by Cognito `sub` and issuer. | `User.find_or_create_by(sub:, iss:)` (`app/controllers/sessions_controller.rb:59`). | Looking a user up by email, which the user can change. | The login tests |
| 10 | Every security fix comes with a test that fails without it. | Remove the fix once and watch the test go red, as for PT-9. | A fix with no test. | Code review |

### Infrastructure

- IAM policies name their actions. A `*` in an action needs a reason in a
  comment (Semgrep `iam-wildcard-action`, bug 14).
- The container runs as a non-root user (`Dockerfile:54`), and the base
  image is pinned to a Ruby version and its digest (`Dockerfile:11-12`),
  never `latest` (Trivy DS-0002 and DS-0001, bugs 12 and 13).

### Running the checks before a push

The same checks run in GitHub Actions on every push. Running them locally
finds problems sooner.

| What | Command |
|---|---|
| Style, gem audit, Brakeman, and tests | `bin/ci` |
| Secrets in the history | `betterleaks git . --redact -v --log-opts=HEAD` |
| Infrastructure and `Dockerfile` | `trivy config --skip-check-update --severity HIGH,CRITICAL --exit-code 1 .` |
| Semgrep rule tests, then the scan | `semgrep test .semgrep/` and `semgrep scan --config .semgrep/ --metrics=off --error --exclude .semgrep .` |

### When a check is red

1. Read the finding and decide whether it is real.
2. If it is real, fix it in the same change and add a test (rule 10).
3. If it is a false positive, suppress it on its own line with the reason
   directly above (`nosemgrep`, or `trivy:ignore` with an expiry date), as
   `docs/gate-policy.md` describes. Never widen a threshold or ignore a
   whole rule.
4. If it cannot be fixed now, open a "Security finding" issue and follow
   the exception rules in Part 1, section 6.

### Before asking for a merge

- All four GitHub Actions jobs are green.
- New actions call `authorize!`, and new grants are in the matrix in
  `docs/security-requirements.md`.
- No new `html_safe`, `raw`, outbound HTTP call, or `==` on a secret,
  unless it follows the rules above.
- No secret, key, or `.env` file is in the diff.
