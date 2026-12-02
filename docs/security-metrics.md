# Security Metrics Report

Status on 2 December 2026.

## In short (for non-technical readers)

The app has no known open security problems. Our automatic checks stopped
15 of the 16 security bugs found in the code before they reached users, and
every problem found on the live site was fixed the same day. The weak spot
is people, not tools: a failed check once went unnoticed for 20 hours.

## Five numbers

| Number | What it means | What we do about it |
|---|---|---|
| **0** open security problems | Nothing known is waiting to be fixed. | Review the list every month. |
| **6** problems found on the live site, all minor; the **3** that needed a fix were fixed the **same day** | An outside test of the running site found only small issues, such as an old encryption option still being allowed, and they were handled quickly. | Repeat the outside test before every release. |
| **15 of 16** security bugs in the code stopped before release | The checks that run on every code change work well on the kinds of bugs we know about. They cannot promise to catch a new kind. For example, every tool missed this problem, which a person found by hand on the live site: after logging out, the browser's Back button still showed the last page, so on a shared computer the next person could read it. | Keep testing by hand, not only with tools. |
| **20 hours** until anyone noticed a failed security check | On 1 December a small edit broke the settings file of the tool that checks our third-party libraries for known security holes. The tool reported the failure within 6 minutes, but the report only appeared as a red mark on GitHub, and nobody read it. For 20 hours, library security holes went unchecked. We noticed only when the next update of the live site refused to go out. | Make GitHub refuse any code change while a security check is failing, so a failure cannot be overlooked. |
| **8 of 8** warnings from Semgrep's ready-made Ruby rules were false alarms | Semgrep is a tool that reads our code and warns about risky patterns. Its ready-made rule set for Ruby, the language of our app, raised 8 warnings on our code, and all 8 turned out to be harmless after review; of the 16 bugs, it caught only 1 (encryption to the browser switched off). The 4 Semgrep rules we wrote ourselves for this app found 4 real bugs and raised 2 false alarms. | Rely mainly on our own Semgrep rules; keep the ready-made Ruby rules as a safety net. |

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
| 0 open problems; 6 on the live site; same-day fixes | GitHub issues #6 to #11 (`gh issue list --label finding --state all`) |
| 15 of 16 bugs stopped | The table in `docs/validation-report.md` |
| 20 hours | GitHub Actions on `baseline`: first red run on 2026-12-01 at 13:58 UTC, fix pushed on 2026-12-02 at 10:33 UTC (`gh run list --workflow ci.yml --branch baseline`) |
| 8 of 8 false alarms; 4 bugs with 2 false alarms | `docs/manual-review.md` (MR-10) and the `nosemgrep` comments in the code |
