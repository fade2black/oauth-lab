# Executive Summary

## What was built

Litepress is a small multi-user blog with login through Amazon Cognito, a
machine API, and admin pages, running on AWS at
`https://litepress.bayram.link`. Around it we built an application security
program: the rules, checks, and processes that find security problems
early and handle them until they are fixed.

## Why it matters to the business

A blog holds users' unpublished drafts, their accounts, and API access for
partners. The main business risks are another user reading or changing
someone's content, an attacker taking over an account or an admin role, a
leaked secret giving access to the AWS account, and an outage or data loss
that no one notices. Each risk is named in the threat model and has a
control.

## What the program does

- **Checks on every code change and every day.** Seven automated checks,
  including the tests and a style check,
  look for insecure code, vulnerable libraries, leaked secrets, and unsafe
  infrastructure settings. A failed check blocks the change.
- **A controlled release.** The app is released only through a pipeline
  that repeats the checks. Infrastructure changes need a person's approval.
- **A hardened deployment.** Only modern encryption, a private database,
  secrets in AWS Secrets Manager, no AWS permissions for the app, and
  alarms on attacks and errors.
- **A process for findings.** Every finding is recorded, given a deadline
  by severity, fixed or formally accepted, and retested.
- **Guidance for developers.** Ten concrete rules for this codebase, each
  backed by a check.

## Results

| Question | Answer |
|---|---|
| Do the checks catch security bugs? | They stopped 15 of 16 known bugs before release. 13 of them were caught by only one tool, so no tool can be dropped. |
| Is the live site secure? | An outside test found no serious problem. The TLS grade is A+, and the 3 small problems that needed a fix were fixed the same day. |
| Are there open problems? | No known security problem is open. |
| Does AI help? | Yes, as an extra reviewer. Without AI, our tools and tests found 14 of 15 bugs. One AI review also found 14 of 15, but a different 14, so together they found all 15. The AI also found real problems nobody had noticed, such as the app using the all-powerful database user. Neither found the problem a person found by hand on the live site. |

## Main gaps and next steps

1. **A failed check can be ignored.** One failed check went unnoticed for
   20 hours. Next step: make GitHub refuse changes while a check fails
   (branch protection, which needs a paid plan for a private repository).
2. **The release pipeline runs only some of the checks.** Next step: run
   all checks before every release.
3. **The infrastructure pipeline is too powerful.** The AI found that it
   could grant itself admin rights. Next step: limit what roles it may
   create.
4. **Demo settings.** Login without required multi-factor authentication
   and a database without deletion protection are accepted for the demo
   only. Production must turn both on.

## Where to read more

The threat model and requirements explain what we protect and why. The
validation report and the metrics report show how well the checks work.
The findings-management process and the secure development policy describe
how the team works. The AI assessment compares AI with tools and people.
And the engineering journal records each decision.
