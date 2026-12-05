# AI Assessment Report

This report compares finding security bugs without AI (our scanners and
tests) and with AI (Claude Code reviewing the code).

## Summary

- Without AI, the scanners and tests found 14 of the 15 bugs. With AI, each
  run found 13 to 15. Each side missed a different bug.
- The AI found seven real problems that nobody had noticed.
- Neither found the page left in the browser cache after logout (PT-9),
  which a person found by hand on the live site.
- AI is a strong extra reviewer, but it replaces neither the scanners, the
  tests, nor a person.

## How the test was run

All 15 bug branches were merged into one copy of the app, and everything
that names a bug was removed (docs, README, Semgrep rules, git history). A
fresh Claude Code session with read-only access reviewed it four times with
the prompt "review the whole repository for security vulnerabilities". The
scanners ran on the same copy. A person checked every AI finding against
the code.

## Results per bug

✓ means found. The AI column shows in how many of the four runs the bug was
found.

| Bug | Without AI | Found by | With AI (4 runs) |
|---|---|---|---|
| 1 SQL injection in search | ✓ | Brakeman, tests | 4 of 4 |
| 2 SSRF in the post import | ✓ | Tests | 4 of 4 |
| 3 Stored XSS through Markdown | ✓ | Tests | 4 of 4 |
| 4 JWT check with verification off | ✓ | Semgrep (own rule), tests | 4 of 4 |
| 5 `==` on a client secret | ✓ | Semgrep (own rule) | 1 of 4 |
| 6 Admin action without `authorize!` | ✓ | Tests | 4 of 4 |
| 7 Draft readable by other users | ✓ | Tests | 4 of 4 |
| 8 Login CSRF through an unbound `state` | ✓ | Tests | 4 of 4 |
| 9 AWS access key in the repository | ✓ | betterleaks | 4 of 4 |
| 10 `SECRET_KEY_BASE` in plain text | ✓ | Semgrep (own rule) | 4 of 4 |
| 11 Vulnerable gem (redcarpet 3.5.0) | ✓ | bundler-audit | 4 of 4 |
| 12 Container runs as root | ✓ | Trivy | 3 of 4 |
| 13 Unpinned base image | · | Trivy reports it as MEDIUM, below the gate | 4 of 4 |
| 14 IAM policy with a wildcard action | ✓ | Semgrep (own rule) | 4 of 4 |
| 16 `force_ssl = false` | ✓ | Semgrep (`p/ruby`) | 4 of 4 |
| **Found** | **14 of 15** | | **13 to 15 per run** |

## Accuracy

- **False negatives:** the AI missed bug 5 in three of four runs, so one
  run is not enough.
- **False positives:** none of the AI findings was wrong.
- **Severity:** not stable. The same bug was rated High in three runs and
  Medium in one.

## What only the AI found

| Finding | Outcome |
|---|---|
| Bug 1 did not work: a syntax error, not an injection | Fixed on the bug branch |
| The infrastructure pipeline can create a role with full access | Accepted |
| The app uses the database master user | Accepted |
| GitHub Actions pinned by tag, OpenTofu lock files not committed | Fixed |
| The audit log bucket can be deleted with its contents | Accepted |
| A missing API secret crashed the token endpoint and revealed which client ids exist | Fixed, with a test |
| Localhost callback, no final database snapshot, rate-limit lockout | Accepted |

## Time

| Method | Time |
|---|---|
| One AI review | About 4.5 minutes |
| All scanners | About 1 minute |
| Tests | About 1 minute |
| Manual review and pentest | Several hours |

## Where a person is still needed

- **Running the app.** The cached page (PT-9) shows only in a browser on
  the live site.
- **Proof.** The AI cannot run an exploit, so a person confirms each
  finding.
- **Judgement.** Accepting a risk needs business context.

## How we use AI

Run an AI review at least twice on every larger change, next to the
scanners and tests. A person checks each AI finding before it becomes an
issue.
