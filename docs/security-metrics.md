# Security Metrics Report

Status on 2 December 2026.

## In short (for non-technical readers)

Every security problem found so far has been fixed, or accepted as a written, 
deliberate risk for the demo. Our automatic checks stopped
15 of the 16 security bugs found in the code before they reached users, and
every problem found on the live site was fixed the same day. The weak spot
is people, not tools: a failed check once went unnoticed for 20 hours.

## Key metrics

| Metric | What it measures | Our value | What we do about it |
|---|---|---|---|
| Open findings by severity | How many known security problems still wait for a fix. | **0.** Each finding was fixed or accepted with a written reason. | Review the list every month. |
| Mean time to remediate (MTTR) | How long a problem takes to fix after it is found. | **Same day.** An outside test of the live site found 6 minor problems, and the 3 that needed a fix were fixed the same day. | Repeat the outside test before every release. |
| Detection rate | How many bugs the automatic checks stop before release. | **15 of 16.** A person found the missed one by hand: after logout, the Back button still showed the last page. | Keep testing by hand, not only with tools. |
| Mean time to detect (MTTD) | How long a problem stays unnoticed. | **20 hours.** A broken settings file stopped the library vulnerability check, and nobody looked at the red mark on GitHub for 20 hours. | Make GitHub refuse any code change while a security check is failing, so a failure cannot be overlooked. |
| False positive rate | How many warnings turn out to be harmless. | **8 of 8** warnings from Semgrep's ready-made Ruby rules were harmless. Our own 4 rules found 4 real bugs and raised 2 false alarms. | Rely mainly on our own Semgrep rules. Keep the ready-made Ruby rules as a safety net. |

## What to watch every month

- The number of open security problems, by severity, and how old they are.
- Any problem past its deadline (2 days for critical, 7 for high, 30 for
  medium).
- How long problems take from being reported to being fixed.
- How often the checks fail on the main branch, and how long until someone
  acts.

## For engineers: where the numbers come from

| Number | Source |
|---|---|
| 0 open problems, 6 on the live site, same-day fixes | GitHub issues #6 to #11 (`gh issue list --label finding --state all`) |
| 15 of 16 bugs stopped | The table in `docs/validation-report.md` |
| 20 hours | GitHub Actions on `baseline`: first red run on 2026-12-01 at 13:58 UTC, fix pushed on 2026-12-02 at 10:33 UTC (`gh run list --workflow ci.yml --branch baseline`) |
| 8 of 8 false alarms, 4 bugs with 2 false alarms | `docs/manual-review.md` (MR-10) and the `nosemgrep` comments in the code |
