# Security Gate Policy

A gate is a check that stops a change. This policy says which checks stop
a change, at what threshold, how a finding may be accepted, and where the
demo falls short of production.

## The gates

Every push and pull request on every branch, and `baseline` every day at
06:00 UTC, must pass all four GitHub Actions jobs:

| Gate | Blocks when | Threshold |
|---|---|---|
| RuboCop | a style offence | any |
| bundler-audit | a gem has a known advisory | any severity |
| Brakeman | any warning | any confidence (`--exit-on-warn`) |
| Tests | a test fails or errors | any |
| betterleaks | a secret in the branch's history | any |
| Trivy | an insecure setting in OpenTofu or the `Dockerfile` | HIGH and CRITICAL |
| Semgrep | a custom rule test fails, or any rule finds something | any |

The AWS app pipeline repeats `bin/ci` (RuboCop, bundler-audit, Brakeman, the
tests) before it builds an image, and the infrastructure pipeline applies
nothing without a person approving the plan.

## Rules

1. **A red check is never merged or deployed.** A finding is fixed, or
   accepted as below; it is never worked around by changing the threshold.
2. **Dependency updates follow the same rule.** A Dependabot pull request
   is merged only when all four jobs are green; a major version also needs
   its release notes read, and a gem that tests do not exercise (such as the
   web server) needs a manual start.
3. **Custom rules have no exclusions.** A false positive is suppressed on its
   own line, so a new instance is still caught.

## Accepting a finding

A finding may be accepted only on the line it concerns, with the reason
written directly above it:

| Tool | How | In use today |
|---|---|---|
| Semgrep | `# <reason>` then `# nosemgrep: <rule id>` | 10 (8 `p/ruby` false positives, `token_use`, one log metric) |
| Trivy | `#trivy:ignore:<rule>:exp:<date>` with the reason | 5, all expiring on 2027-06-01 |
| betterleaks | a fingerprint line in `.betterleaksignore` with the reason | 1 secret: the throwaway test-database password |
| bundler-audit | an advisory ID in `config/bundler-audit.yml` | none (only Rails's placeholder) |
| Brakeman | `config/brakeman.ignore` | none (the file does not exist) |

A Trivy acceptance expires, so it is reviewed again instead of lasting
forever. A rule-wide ignore (such as `.trivyignore`) is not allowed,
because it would also hide every future instance.

## Where the demo falls short of production

| Gap | Production policy |
|---|---|
| No branch protection: a private repository on a free GitHub plan cannot enforce it, so the rule "never merge a red check" is a convention. | Branch protection on `baseline` requires all four jobs and one review before a merge. |
| The AWS app pipeline does not run betterleaks, Trivy, or Semgrep, so a push to `baseline` deploys even while they are red. | The app pipeline runs all four checks, or deploys only commits whose GitHub checks passed. |
| Trivy blocks only HIGH and CRITICAL; 21 lower findings (6 MEDIUM, 15 LOW) are recorded in `evidence/trivy-baseline-full.txt` but not blocking (seeded bug 13 passes for this reason). | Every finding is fixed or accepted with a reason, and the gate fails on MEDIUM too. |
| Cognito MFA is optional and its paid threat protection is off. | MFA is required (`mfa_configuration = "ON"`) and threat protection is on. |
| CSRF opt-outs are caught by no tool. | Code review checks for `skip_before_action :verify_authenticity_token`. |
