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

## Known gaps

- **CSRF opt-out.** `skip_before_action :verify_authenticity_token` is caught
  by no tool, and the tests run with CSRF protection off. Rails turns the
  protection on by default, so code review must catch an explicit opt-out.
- **A random secret pasted as a store name.** A secret without a vendor
  format, written as the name in a CodeBuild `SECRETS_MANAGER` variable, is
  missed by both betterleaks and the Semgrep rules.
- **Logic bugs.** Bugs 2, 3, and 6 to 8 are caught only by tests. A missing
  test means a missed bug.
