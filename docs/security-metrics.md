# Security Metrics Report

Period: 16 November to 5 December 2026, the whole project. Report day:
5 December 2026.

## How this report was produced

The numbers come from the GitHub issues labelled `finding`, the scanner
results, and the commit history. The time to fix runs from the day a
finding was found to its fix commit. In production, a vulnerability
management tool such as DefectDojo or SecObserve collects these numbers
automatically.

## Summary

The project recorded 36 security findings. 22 were fixed, 14 were accepted
as written risks for the demo, and none is open. Every finding with a known
date was fixed within its deadline. Twice a failed check went unnoticed (20 and
28 hours), because a failed check sends no alert.
Next step: send an alert on every failed check.

## Findings by severity and status

A finding is any weakness that reached the release branch (`baseline`), in
code, dependencies, infrastructure, or configuration. Bugs stopped in a pull
request are not findings.

| Severity | Fixed | Accepted | Open | Total |
|---|---|---|---|---|
| Critical | 2 | 1 | 0 | 3 |
| High | 6 | 4 | 0 | 10 |
| Medium | 5 | 3 | 0 | 8 |
| Low | 9 | 3 | 0 | 12 |
| Info | 0 | 3 | 0 | 3 |
| **Total** | **22** | **14** | **0** | **36** |

The scanners also raised 11 warnings that turned out to be harmless (false
positives). They are not counted as findings.

## Response times

Severities and deadlines are defined in `docs/findings-management.md`.

| Severity | Deadline | Mean time to remediate (MTTR) | Overdue |
|---|---|---|---|
| Critical | 2 days | Same day (Ruby 3.4.10, websocket-driver 0.8.2) | 0 |
| High | 7 days | Under 1.5 days (Puma 8.0.2 and two Trivy findings the same day, rack 3.2.8 in 28 hours) | 0 |
| Medium | 30 days | Under 1 day (Puma 8.1.2, Actions pinned by tag, the client-id crash) | 0 |
| Low | Next planned change | Under 1 day (TLS-1, TLS-2, PT-9, AUTHZ-6 logging) | 0 |

The manual review findings MR-1 to MR-8 were fixed, but their discovery dates were not recorded, so
they are left out of the MTTR.

## Accepted risks

| Risk | Severity |
|---|---|
| Containers may connect to any internet address (Trivy AWS-0104) | Critical |
| Four further Trivy findings accepted inline (AWS-0053, AWS-0132 three times) | High |
| The app uses the database master user | Medium |
| The infrastructure pipeline can create a role with full access | Medium |
| Cognito multi-factor authentication is optional | Medium |
| The audit log bucket can be deleted with its contents | Low |
| Localhost callback, no final database snapshot, rate-limit lockout | Low |
| Nobody reads the ECR image scan result | Low |
| TLS: no OCSP stapling, no post-quantum key exchange, SHA-1 in TLS 1.2 | Info |

## What to watch every month

- The number of open findings, by severity, and how old they are.
- Any finding past its deadline (2 days for critical, 7 for high, 30 for
  medium).
- Accepted risks that expire within the next month.
- How often the checks fail on the main branch, and how long until someone
  acts.

## Where the numbers come from

| Numbers | Source |
|---|---|
| Fixed, accepted, and open findings | GitHub issues #17 to #26 (`gh issue list --label finding --state all`), `docs/manual-review.md`, `docs/validation-report.md`, `docs/ai-assessment.md`, `docs/hardening.md`, and the `trivy:ignore` lines in `infra/` |
| 28 hours (rack) | GitHub Actions on `baseline`: bundler-audit first red on 2026-12-04 at 11:52 UTC, rack 3.2.9 pushed on 2026-12-05 at 15:59 UTC |
| 20 hours | GitHub Actions on `baseline`: first red run on 2026-12-01 at 13:58 UTC, fix pushed on 2026-12-02 at 10:33 UTC (`gh run list --workflow ci.yml --branch baseline`) |
