# Manual Security Review

The review read the code and the infrastructure against the threat model
(`docs/threat-model.md`, scenarios A1 to A10) and the security requirements
(`docs/security-requirements.md`). It looked for what scanners cannot see:
missing business rules, controls that the documents promise but the code
does not have, and gaps that every test passes.

## Protections found in the code

For each threat scenario, the review checked that its protection exists in
the code (security specialists usually call these protections "controls").

| Threat | Protection | Where |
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
| MR-7 | The app went down after we added a required "name" field to the sign-up form. Cognito cannot add a required field to an existing user pool, so OpenTofu deleted the pool and created a new one, with a new Cognito secret. Two pipelines registered versions of the ECS task definition (the description of the container: image, settings, secrets). OpenTofu registered one when the infrastructure changed, and the app pipeline registered a copy with each new image. So that OpenTofu would not undo the new image, the ECS service ignored OpenTofu's versions (`ignore_changes = [task_definition]`). As a result, OpenTofu's changes to the settings never reached the running app. So the app still pointed to the old, deleted Cognito secret, and its containers could not start. | Investigating the outage. | The app pipeline writes each new image tag to the SSM parameter `/litepress/image-tag`, and OpenTofu builds its task definition with that tag (`infra/main/ecs.tf:167`, `:187`). The ignore rule was removed (`:305`), so every OpenTofu change reaches the app, and the pipeline changes only the image. |
| MR-8 | The documents promised Dependabot (DEP-3), but it was never configured. | Comparing the documents with `.github/`. | `.github/dependabot.yml` added (gems, actions, base image). |
| MR-9 | The threat model said Cognito enforces MFA, but `infra/main/cognito.tf:40` makes it optional. | Comparing the documents with the OpenTofu code. | Accepted for the demo. The threat model now says production must require it. |
| MR-10 | All 8 findings of the Semgrep `p/ruby` pack were false positives. | Reading each `find` and redirect. | Each `find` is followed by `authorize!`, and each redirect goes to our own record. Each line carries a `nosemgrep` with the reason, and the rules stay on. |

## Lessons

- Tests prove the code does what it was written to do, not that the
  requirement is right or complete (MR-2, MR-3).
- No scanner compares documents with code. A control that exists only on
  paper gives false confidence (MR-8, MR-9).
- When a scanner warning is switched off with `nosemgrep`, the line above
  must say why the code is safe, so the next reviewer can check the reason
  (MR-10).
