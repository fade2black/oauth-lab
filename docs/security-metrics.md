# Security Metrics Report

Period: 16 November to 5 December 2026, the whole project. Report day:
5 December 2026.

## How this report was produced

This is a one-person demo over three weeks, so the findings were collected
by hand from the documents, the GitHub issues, and git. Several issues were
recorded after the fix, so the times come from the journal and the commit
dates, not from the tickets. In a team, every finding gets a ticket when it
is found, scanner results are imported automatically, and this report is a
query over the tickets for the period. Vulnerability management tools such
as DefectDojo or SecObserve do this import, remove duplicates, and produce
the numbers.

## Summary

The project recorded 36 security findings. 21 were fixed, 14 were accepted
as written risks for the demo, and 1 is open: a
library in the web stack (rack) that needs an update, found on the report
day. Every finding with a known date was fixed within one day. The weak
spot is people, not tools: a failed check once went unnoticed for 20 hours.

## Findings by severity and status

A finding is any weakness that reached the release branch (`baseline`), in
code, dependencies, infrastructure, or configuration. Bugs stopped in a pull
request are not findings. They count only in the detection rate below.

| Severity | Fixed | Accepted | Open | Total |
|---|---|---|---|---|
| Critical | 2 | 1 | 0 | 3 |
| High | 5 | 4 | 1 | 10 |
| Medium | 5 | 3 | 0 | 8 |
| Low | 9 | 3 | 0 | 12 |
| Info | 0 | 3 | 0 | 3 |
| **Total** | **21** | **14** | **1** | **36** |

The scanners also raised 11 warnings that turned out to be harmless (false
positives). They are not counted as findings.

## Response times

Severities and deadlines are defined in `docs/findings-management.md`.

| Severity | Deadline | Mean time to remediate (MTTR) | Overdue |
|---|---|---|---|
| Critical | 2 days | Same day (Ruby 3.4.10, websocket-driver 0.8.2) | 0 |
| High | 7 days | Same day (Puma 8.0.2, two Trivy findings) | 0 |
| Medium | 30 days | Under 1 day (Puma 8.1.2, Actions pinned by tag, the client-id crash) | 0 |
| Low | Next planned change | Under 1 day (TLS-1, TLS-2, PT-9, AUTHZ-6 logging) | 0 |

The open High finding (rack 3.2.8, three advisories, `Gemfile.lock:190`) was
found on 5 December and is due on 12 December. The manual review findings
MR-1 to MR-8 were fixed, but their discovery dates were not recorded, so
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
| Fixed, accepted, and open findings | GitHub issues #6 to #15 (`gh issue list --label finding --state all`), `docs/manual-review.md`, `docs/validation-report.md`, `docs/ai-assessment.md`, `docs/hardening.md`, and the `trivy:ignore` lines in `infra/` |
| The open rack finding | `bundle-audit check --update` on 5 December 2026 |
| 20 hours | GitHub Actions on `baseline`: first red run on 2026-12-01 at 13:58 UTC, fix pushed on 2026-12-02 at 10:33 UTC (`gh run list --workflow ci.yml --branch baseline`) |
