# Developer Guidance

This page is for a developer changing Litepress. It lists the rules that
keep the app secure, the safe way to do each risky thing in this codebase,
and how to run the checks before pushing.

## Ten rules for this codebase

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

## Infrastructure

- IAM policies name their actions. A `*` in an action needs a reason in a
  comment (Semgrep `iam-wildcard-action`, bug 14).
- The container runs as a non-root user (`Dockerfile:52`) and the base image
  is pinned to a Ruby version (`Dockerfile:9-10`), never `latest` (Trivy
  DS-0002 and DS-0001, bugs 12 and 13).
- Changes under `infra/main/` deploy only through the infrastructure
  pipeline, after a person reads and approves the plan.

## Running the checks before a push

The same checks run in GitHub Actions on every push. Running them locally
finds problems sooner.

| What | Command |
|---|---|
| Style, gem audit, Brakeman, and tests | `bin/ci` |
| Secrets in the history | `betterleaks git . --redact -v --log-opts=HEAD` |
| Infrastructure and `Dockerfile` | `trivy config --skip-check-update --severity HIGH,CRITICAL --exit-code 1 .` |
| Semgrep rule tests, then the scan | `semgrep test .semgrep/` and `semgrep scan --config .semgrep/ --metrics=off --error --exclude .semgrep .` |

## When a check is red

1. Read the finding and decide whether it is real.
2. If it is real, fix it in the same change and add a test (rule 10).
3. If it is a false positive, suppress it on its own line with the reason
   directly above, as `docs/gate-policy.md` describes. Never widen a
   threshold or ignore a whole rule.
4. If it cannot be fixed now, open a "Security finding" issue, as
   `docs/findings-management.md` describes.

## Before asking for a merge

- All four GitHub Actions jobs are green.
- New actions call `authorize!`, and new grants are in the matrix in
  `docs/security-requirements.md`.
- No new `html_safe`, `raw`, outbound HTTP call, or `==` on a secret,
  unless it follows the rules above.
- No secret, key, or `.env` file is in the diff.
