# Findings Management Process

A finding is any security problem reported by a tool, an alarm, or a person.
This process says where a finding is recorded, how fast it must be handled,
and how it is closed. The record is a GitHub issue with the `finding` label.

## Where findings come from

| Source | When it reports | How it reaches us |
|---|---|---|
| The CI gates (RuboCop, bundler-audit, Brakeman, the tests, betterleaks, Trivy, Semgrep) | Every push and pull request, and `baseline` every day at 06:00 UTC (`.github/workflows/ci.yml:9`) | A red job in GitHub Actions |
| Dependabot | Weekly, for gems, actions, and the base image (`.github/dependabot.yml`) | A pull request |
| The ECR image scan | Every pushed image (`infra/main/ecr.tf`) | Only by looking at the scan result in the ECR console. There is no alarm, and the deploy does not wait for it. |
| CloudWatch alarms | Rejected login callbacks, 401, 403, server errors, unhealthy containers (`infra/main/monitoring.tf`) | An email through the alerts topic |
| Manual testing | Code review and pentests | The tester |

A red gate that is fixed in the same pull request needs no issue: the
pull request is the record. Everything else gets an issue.

## Severity and deadlines

The tool's own severity is the starting point. The person triaging may
raise or lower it, and writes down why.

| Severity | Meaning in this app | Fix within |
|---|---|---|
| Critical | Anyone on the internet can read or change other users' data, or take over the AWS account. | 2 days |
| High | A logged-in user can break the permission rules, or a secret is exposed. | 7 days |
| Medium | An attack needs unusual conditions, or the finding weakens a defence without breaking it. | 30 days |
| Low | Hardening: no direct attack, but a better setting exists. | The next planned change |
| Info | Nothing to fix. Recorded so the decision is visible. | No deadline |

The industry standard for scoring a vulnerability is CVSS (the Common
Vulnerability Scoring System, maintained by FIRST). It rates a vulnerability
from 0 to 10, based on how it is exploited and what it affects, and groups
the scores as Low (0.1 to 3.9), Medium (4.0 to 6.9), High (7.0 to 8.9), and
Critical (9.0 to 10.0). Public advisories for gems and images, and so most
scanner results, carry a CVSS score. The table above translates these levels
into what they mean for this app, and is used for findings that have no
score, such as those from manual review.

The deadline counts from the moment the finding is reported, not from
triage.

## Lifecycle

1. **Record.** Open an issue from the "Security finding" template
   (`.github/ISSUE_TEMPLATE/finding.md`), with the `finding` label and a
   `severity:` label.
2. **Triage.** Decide whether the finding is real. A false positive is
   suppressed on its own line with the reason, as `docs/gate-policy.md`
   describes, and the issue is closed as "not planned".
3. **Fix or accept.**
   - **Fix:** the fix comes with a test or a check that fails without it.
   - **Accept:** the reason and, where the tool supports it, an expiry date
     are written in the issue and next to the code (for example
     `#trivy:ignore:<rule>:exp:2027-06-01`).
4. **Retest.** The same check that found the problem is run again and shows
   it gone.
5. **Close.** A fixed issue is closed as "completed" with the fix commit and
   the retest. An accepted one as "not planned" with the reason.

## Worked examples

| Finding | Source | Path through the process |
|---|---|---|
| PT-9, logged-in pages stay in the browser cache (issue #19, Low) | Manual pentest, 2026-12-02 | Recorded, fixed with `Cache-Control: no-store` for logged-in pages in `app/controllers/application_controller.rb` and a test that fails without it, retested after deploy, closed as completed on the same day. |
| TLS-1, CBC ciphers in TLS 1.2 (issue #17, Low) | testssl.sh, 2026-12-02 | Fixed by switching the load balancer to the policy `ELBSecurityPolicy-TLS13-1-2-Res-2021-06` in `infra/main/alb.tf`, deployed through the approved infrastructure plan, retested with testssl.sh, and closed. |
| TLS-3, no OCSP stapling (issue #20, Info) | testssl.sh, 2026-12-02 | Accepted, because the AWS load balancer cannot staple. Closed as not planned with that reason. |
| `check-unscoped-find` in `comments_controller.rb` | Semgrep `p/ruby`, 2026-11-27 | Triaged as a false positive, because each action calls `authorize!` and tests prove it. Suppressed on its line with the reason. |
| ECR-1, Debian packages with known vulnerabilities in the deployed image (issue #27, High) | ECR image scan, 2026-12-06 | The scan of the running image showed 14 HIGH findings, mostly in openssl. `apt-get upgrade -y` in the base stage of the `Dockerfile` installed the fixes Debian had released, and the rescan after deploy showed 5 HIGH. The remaining findings have no fix yet and are accepted until 2027-01-06. |
| `websocket-driver` 0.8.2 (GHSA-pf93-24xc-xgxc, Critical) | bundler-audit in CI, 2026-11-30 | The advisory appeared after the laptop's last update. The gate went red, the gem was upgraded to 0.9.1 in the same change, and the next run was green. |

## Review

Once a month, and before each release, the open `finding` issues and the
accepted findings are reviewed: an issue past its deadline is raised to
the owner, and an acceptance that has expired, or whose reason no longer
holds, is reopened. In this demo one developer owns every finding. In a
team each issue is assigned to the owner of the affected code.
