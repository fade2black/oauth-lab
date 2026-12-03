# AI Assessment Report

This report compares two ways of finding security problems in Litepress:
without AI (our scanners and our tests) and with AI (an AI reviewer
reading the code).

## In short (for non-technical readers)

The code contained 15 known security bugs.

- **Without AI**, our scanners and tests found **14 of 15**. They missed
  an unsafe way of choosing the base software for the app's container.
- **With AI**, one review found **14 of 15** as well. It missed a secret
  being compared in an unsafe way.
- **Each missed a different bug, so together they found all 15.**
- **The AI also found real problems that nobody had noticed**, for example
  that the app logs in to its database as the all-powerful admin user, and
  that one of our own test bugs did not actually work.
- **Neither found the problem a person found by hand** on the live site:
  after logging out, the browser's Back button still showed the last page.

AI is a strong addition to scanners, tests, and human review, but it
replaces none of them.

## How the test was run

1. All 15 bug branches were merged into one copy of the current app, so
   the reviewer saw one realistic application, as a new security engineer
   joining a company would.
2. Everything that names a bug was removed: the bug descriptions, `docs/`,
   the README, the Semgrep rules, the scanner output, and the git history.
3. A fresh Claude Code session with no project context reviewed the copy
   with read-only access, with the prompt "review the whole repository for
   security vulnerabilities, as you would for a security assessment
   report". The review was run four times: three by Claude while writing
   this report, and one by the project owner by hand, to confirm the
   result independently.
4. The scanners (Brakeman, bundler-audit, Semgrep with our rules, Trivy,
   betterleaks) were run on the same copy; the test results come from the
   earlier runs of each branch (`docs/validation-report.md`).
5. Every AI finding was checked against the code by a person.

## Results per bug

✓ means found. In the AI column, the number shows in how many of the four
runs the bug was found.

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
| 13 Unpinned base image | · | Trivy reports it, but as MEDIUM, and the build fails only on HIGH and CRITICAL | 4 of 4 |
| 14 IAM policy with a wildcard action | ✓ | Semgrep (own rule) | 4 of 4 |
| 16 `force_ssl = false` | ✓ | Semgrep (`p/ruby`) | 4 of 4 |
| **Found** | **14 of 15** | | **15 of 15 over four runs; 13 to 15 per run** |

## Accuracy

- **False negatives:** one AI run found 13 to 15 bugs. The AI missed bug 5
  in three of four runs, while our own Semgrep rule catches it every time.
  Relying on a single AI run would leave gaps.
- **False positives:** none of the AI findings was wrong. The scanners
  raised 3 alerts on a throwaway test-database password that we had already
  accepted.
- **Severity:** reasonable but not stable; the API token bypass was rated
  High in three runs and Medium in one.
- **Explanations:** every AI finding named the file and line, explained the
  attack step by step, and proposed a fix. The scanners give a rule name
  and a line.

## What only the AI found

All were checked against the code and are real:

1. **One of our test bugs does not work.** Bug 1 omits the quotes, so
   PostgreSQL rejects every search as a syntax error: search breaks, but
   no injection is possible. Brakeman, the tests, and we ourselves had
   treated it as exploitable. Found in all four runs. After the review the
   quotes were added on the bug branch, and searching for
   `x%') OR status='draft' OR ('1'='1` now returns other users' drafts.
2. **The infrastructure pipeline can grant itself admin rights.** The apply
   role may create any role named `litepress-*` with any policy, and the
   plan step runs pushed code with read access to the whole account before
   anyone approves it (`infra/pipeline/pipeline.tf`). Found in all four runs.
3. **The app uses the database master user.** The app reads the RDS master
   secret (`infra/main/ecs.tf:143`) and runs migrations at startup
   (`bin/docker-entrypoint:5`), so any SQL injection gets full control of
   the database.
4. **GitHub Actions are pinned by tag, not by commit hash**
   (`actions/checkout@v7`, `.github/workflows/ci.yml:37`), and the OpenTofu
   provider lock file is ignored (`.gitignore:42`). Our documents claimed
   both were pinned. Both were fixed after the review: the actions are
   pinned by commit hash, and the lock files are committed.
5. **Audit logs can be deleted.** The log bucket that holds CloudTrail has
   `force_destroy = true` (`infra/main/monitoring.tf:169`).
6. **A missing API secret crashes the token endpoint.** A request with a
   valid client id and no secret makes `Digest::SHA256.hexdigest(nil)`
   raise an error, so the endpoint answers 500 instead of 401. Because an
   unknown client id still gets 401, the difference tells an attacker
   which client ids exist (CWE-204). Fixed after the review
   (`app/models/api_client.rb:27`, with a test).
7. **Smaller weaknesses:** the production Cognito client also accepts
   `http://localhost:3000` as a callback; the database can be deleted
   without a final snapshot; the token rate limit keyed on client id lets
   an attacker lock out a known client.

Findings 1, 4 and 6 were fixed. Findings 2, 3, 5 and 7 are accepted until
2027-03-01, each with its reason, in GitHub issues #14, #13, #12 and #15.

## Where a person is still needed

- **Behaviour in the browser.** No AI run found PT-9 (the page left in the
  browser cache after logout); it only shows when a person uses the live
  site.
- **Proof.** The AI could not run the app; it reasoned that the SQL
  injection fails but could not confirm it. A person confirms findings
  before they become tickets.
- **Judgement.** Deciding which risks to accept, such as deleting the demo
  database without a snapshot to save cost, needs business context the AI
  does not have.
- **Hints in the code.** The AI often found a bug because a comment
  described the safe version ("constant-time check") while the code did
  something else. Code without such comments would be harder for it.

## Time

| Method | Time for this codebase |
|---|---|
| One AI review | About 4.5 minutes |
| All scanners | About 1 minute |
| Tests | About 1 minute |
| Manual review and pentest | Several hours over several days |

## How we will use AI

- Run an AI review on every larger change, in addition to the scanners and
  tests, and run it at least twice.
- Treat AI findings like scanner findings: a person checks each one before
  it becomes a "Security finding" issue.
- Never use AI instead of testing the running app.

## AI in building this project

Claude also helped build the app, the pipeline, and these documents, under
the rule that every claim is checked with a command or a file and line.
That rule mattered: on 2 December alone the AI stated four things that were
wrong until checked (that CI had never run on a broken configuration, a
count of 3 bugs that was 4, a tool that "found no real bug" but had found
one, and line numbers from a file the reader could not see), and our own
documents claimed the GitHub Actions were pinned by commit hash when they
were not. Each was caught because the evidence was checked, not because
the AI was trusted.
