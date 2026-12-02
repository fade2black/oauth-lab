# Validation Report

This report shows how the security pipeline performs against bugs planted
on purpose. Each seeded bug lives on its own `vuln/<name>` branch with an
`ATTACK.md` that explains it. Row 15 is a real advisory that the pipeline
found on its own.

## Which tool catches which bug

✓ means the tool fails the build on the bug. · means it misses the bug or
does not read that kind of file.

| # | Bug | Brakeman | bundler-audit | Tests | betterleaks | Trivy | Semgrep `p/ruby` | Semgrep custom rules |
|---|---|---|---|---|---|---|---|---|
| 1 | SQL injection in search | ✓ | · | ✓ | · | · | · | · |
| 2 | SSRF in the post import | · | · | ✓ | · | · | · | · |
| 3 | Stored XSS through Markdown | · | · | ✓ | · | · | · | · |
| 4 | A JWT check with verification off | · | · | ✓ | · | · | · | ✓ |
| 5 | `==` on a client secret | · | · | · | · | · | · | ✓ |
| 6 | An admin action without `authorize!` | · | · | ✓ | · | · | · | · |
| 7 | A draft readable by other users (IDOR) | · | · | ✓ | · | · | · | · |
| 8 | Login CSRF through an unbound `state` | · | · | ✓ | · | · | · | · |
| 9 | A committed AWS access key | · | · | · | ✓ | · | · | · |
| 10 | `SECRET_KEY_BASE` in plain text in the ECS task definition | · | · | · | · | · | · | ✓ |
| 11 | A vulnerable gem (redcarpet 3.5.0) | · | ✓ | · | · | · | · | · |
| 12 | The container runs as root | · | · | · | · | ✓ | · | · |
| 13 | An unpinned base image (`ruby:latest`) | · | · | · | · | · | · | · |
| 14 | An IAM policy with a wildcard action | · | · | · | · | · | · | ✓ |
| 15 | `websocket-driver` 0.8.2 (GHSA-pf93-24xc-xgxc, real) | · | ✓ | · | · | · | · | · |
| 16 | `config.force_ssl = false` in production | · | · | · | · | · | ✓ | · |
| | **Bugs caught** | 1 | 2 | 7 | 1 | 1 | 1 | 4 |

The Brakeman, bundler-audit, and test results come from the first runs of
the branches (2026-11-24 to 26). The betterleaks, Trivy, and Semgrep results
come from a re-run of every branch on 2026-12-01 with the current rules.

## What the table shows

- **No tool catches more than 7 of the 16 bugs.** The tests catch the most,
  but only because a test was written for each of those risks.
- **13 of the 16 bugs are caught by exactly one tool.** Removing that one
  tool lets the bug reach production. Only bugs 1 and 4 are caught twice,
  and bug 13 by none.
- **The generic Semgrep pack catches only the textbook form.** `p/ruby` missed
  the SQL injection because the input reaches `where` through a method
  argument, not `params`, and the free edition does not follow data across
  methods. Brakeman caught it.
- **Three bugs needed custom rules.** No ready-made tool caught bugs 5, 10,
  and 14, and the Semgrep rules written for this codebase now do, each with
  a test file that proves it still fires.
- **Bug 13 is a deliberate miss.** Trivy reports it as DS-0001, but the gate
  fails only on HIGH and CRITICAL, and this finding is MEDIUM.

## Testing the deployed app

On 2026-12-02 the deployed app at `https://litepress.bayram.link` was
tested from outside, as an attacker would see it. The tests stayed within
AWS's penetration-testing policy: only our own resources, never the Cognito
login page, and no flooding.

### TLS check

testssl.sh 3.2.5 was run against both load balancer addresses, one per
availability zone, with `testssl.sh --quiet --htmlfile <file>
litepress.bayram.link`. Both addresses gave the same result, grade A+ (93):
only TLS 1.2 and 1.3 are offered, every cipher has forward secrecy, and no
known TLS attack applies. The run found five items.

| # | Finding | Severity | Cause | Status |
|---|---|---|---|---|
| TLS-1 | TLS 1.2 offers two CBC ciphers; testssl.sh marks LUCKY13 "potentially vulnerable". | Low | The AWS policy `ELBSecurityPolicy-TLS13-1-2-2021-06` keeps CBC for old clients. | Fixed: `infra/main/alb.tf:96` uses `ELBSecurityPolicy-TLS13-1-2-Res-2021-06`, and the rerun shows "Obsoleted CBC ciphers: not offered". |
| TLS-2 | The domain has no DNS CAA record, so any certificate authority may issue a certificate for it. | Low | No record was defined. | Fixed: `infra/main/dns.tf:51` allows only `amazon.com`, and `dig +short CAA litepress.bayram.link` returns `0 issue "amazon.com"`. |
| TLS-3 | The server does not staple OCSP revocation proofs. | Informational | The AWS load balancer does not support stapling. | Accepted. |
| TLS-4 | No post-quantum key exchange is offered. | Informational | The chosen AWS policy has none. | Accepted for the demo. |
| TLS-5 | TLS 1.2 allows SHA-1 in handshake signatures. | Informational | The AWS policy includes it; modern browsers never choose it. | Accepted. |

### Manual tests

The manual tests used two accounts: user A with the default roles (`reader`
and `author`), and user B with `admin` added.

| # | What was tried | Result | Enforced by |
|---|---|---|---|
| PT-1 | User B and an anonymous visitor opened user A's draft and its edit page by URL. | Every attempt was refused. | `app/controllers/posts_controller.rb:11`, `:38` |
| PT-2 | User A and an anonymous visitor opened the admin pages for users and API clients. | User A was refused, and the visitor was sent to log in. | `app/controllers/admin/users_controller.rb:2`, `:6` |
| PT-3 | User B opened the edit pages of user A's published post and comment. | Both were refused, because `admin` has no content powers. | `app/controllers/posts_controller.rb:38`, `app/controllers/comments_controller.rb:30` |
| PT-4 | The API was called with a valid token, no token, a token with a changed signature, an `alg: none` token, and the valid token after its 15 minutes. | Only the valid, unexpired token was accepted (200); every other call got 401. | `app/services/api_token/verifier.rb:9-18` |
| PT-5 | Search received `'`, `' OR '1'='1`, `%`, and `_`. | Each returned "No posts found." with no error and no drafts. | `app/models/post.rb:17-19` |
| PT-6 | A post contained `<script>`, an `<img onerror>`, and a `javascript:` link. | No script ran, and `**bold**` still rendered. | `app/helpers/application_helper.rb:17` |
| PT-7 | Import received the ECS and EC2 metadata addresses, `127.0.0.1`, and `localtest.me`, a public name that resolves to `127.0.0.1`. | All four were refused; a public Markdown file was imported. | `app/services/post_importer.rb:28` |
| PT-8 | A forged callback with a fake `state`, and a callback with `<script>` in `error`, were opened. | The first showed "Invalid state", and the second showed the script as text. | `app/controllers/sessions_controller.rb:34-37` |
| PT-9 | After logout, the browser's Back button was pressed. | **Finding (Low, CWE-525):** the last page still showed the user as logged in, because the browser kept it in its cache. | Fixed: `app/controllers/application_controller.rb:6` sends `Cache-Control: no-store` to logged-in users, a test guards it, and the retest after deploy no longer shows the page. |

### What the testing shows

- **The controls hold in production.** PT-1 to PT-8 repeat seeded bugs 1 to
  4 and 6 to 8 against the live app, and every attack was refused.
- **The one application finding came from a person.** No scanner or test
  reported PT-9, because each request on its own is correct; only clicking
  through the app showed the cached page.
- **Outside checks find configuration problems that code checks miss.**
  Trivy passed `alb.tf` and `dns.tf`, but testssl.sh found TLS-1 and TLS-2
  within minutes.

## Known gaps

- **CSRF opt-out.** `skip_before_action :verify_authenticity_token` is caught
  by no tool, and the tests run with CSRF protection off. Rails turns the
  protection on by default, so code review must catch an explicit opt-out.
- **A random secret pasted as a store name.** A secret without a vendor
  format, written as the name in a CodeBuild `SECRETS_MANAGER` variable, is
  missed by both betterleaks and the Semgrep rules.
- **Logic bugs.** Bugs 2, 3, and 6 to 8 are caught only by tests. A missing
  test means a missed bug.
