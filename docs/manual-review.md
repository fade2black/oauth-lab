# Manual Security Review

The review read the code and the infrastructure against the threat model
(`docs/threat-model.md`, scenarios A1 to A10) and the security requirements
(`docs/security-requirements.md`). It looked for what scanners cannot see:
missing business rules, controls that the documents promise but the code
does not have, and gaps that every test passes.

## Method

1. For each attack scenario, find the control in the code and read it.
2. For each requirement, check that a test proves it, and that the test
   checks the requirement rather than only the code as written.
3. Compare every claim in the documents with the code and the OpenTofu
   files.
4. Triage every scanner finding by hand before accepting or fixing it.

## Controls confirmed

| Scenario | Control | Where |
|---|---|---|
| A1, A2 (access control, drafts) | One grants table and one `authorize!` check. Anything not listed is denied. | `app/services/authorization.rb:5`, `app/controllers/application_controller.rb:22` |
| A3 (SSRF) | `ssrf_filter` with HTTPS only, 3 redirects, a time limit, and a 100 KB cap. The ECS task has no AWS role to steal. | `app/services/post_importer.rb:10`, `:28` |
| A4 (token forgery) | Both JWT checks accept only RS256. | `app/services/api_token/verifier.rb:13`, `app/services/cognito/id_token.rb:14` |
| A5 (secret exposure) | Client secrets are stored as SHA-256 digests and compared in constant time. | `app/models/api_client.rb:29` |
| A7 (stored XSS) | Markdown escapes typed HTML, then an allowlist sanitizer runs. | `app/helpers/application_helper.rb:14`, `:17` |
| A8 (login CSRF) | `state` and `nonce` are bound to the session and compared in constant time. | `app/controllers/sessions_controller.rb:35`, `app/services/cognito/id_token.rb:24` |

## Findings

| # | Finding | How it was found | Fix |
|---|---|---|---|
| MR-1 | Any logged-in user could create posts, and editors could not edit published posts. | Reading the old per-controller checks against the permission matrix. | Replaced by the grants table and `authorize!`, with tests. |
| MR-2 | A user could comment on another user's draft. | Reading the code against AUTHZ-3. Every test passed. | Comments only on published posts, with a test that failed first. |
| MR-3 | An author could comment on their own draft, and a test asserted it. | Manual testing in the browser. | Same rule as MR-2. The wrong test was corrected. |
| MR-4 | The rate-limit key was weak. | Reading the code against AUTHN-11. | Separate limits per IP address and per client on the token endpoint (`app/controllers/oauth_tokens_controller.rb:5`, `:8`). |
| MR-5 | Login values lived 60 minutes instead of the required 10. | Reading the code against AUTHN-2. | `LOGIN_LIFETIME = 10.minutes` (`app/controllers/sessions_controller.rb:4`). |
| MR-6 | The import checked the size only after the whole download, so a large file could exhaust memory. | Reading the importer. | The body is read piece by piece and stops at 100 KB (`app/services/post_importer.rb:32`, `:34`). |
| MR-7 | Two pipelines wrote the same ECS task definition, and an `ignore_changes` rule hid the conflict until a deploy took the app down. | Investigating the outage. | Each field has one owner: the app pipeline owns the image tag, OpenTofu owns the rest. |
| MR-8 | The documents promised Dependabot (DEP-3), but it was never configured. | Comparing the documents with `.github/`. | `.github/dependabot.yml` added (gems, actions, base image). |
| MR-9 | The threat model said Cognito enforces MFA, but `infra/main/cognito.tf:40` makes it optional. | Comparing the documents with the OpenTofu code. | Accepted for the demo. The threat model now says production must require it. |
| MR-10 | All 8 findings of the Semgrep `p/ruby` pack were false positives. | Reading each `find` and redirect. | Each `find` is followed by `authorize!`, and each redirect goes to our own record. Each line carries a `nosemgrep` with the reason, and the rules stay on. |

## Lessons

- Tests prove the code does what it was written to do, not that the
  requirement is right or complete (MR-2, MR-3).
- No scanner compares documents with code. A control that exists only on
  paper gives false confidence (MR-8, MR-9).
- Every suppressed finding needs a written reason, so the next reviewer can
  check it (MR-10).
