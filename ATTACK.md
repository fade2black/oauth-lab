# IAM role with every action

CWE-269 (improper privilege management) · OWASP A01:2021

**Where:** `infra/main/ecs.tf`, the statement `ReadSecrets` in the ECS execution role's policy (`data "aws_iam_policy_document" "ecs_execution"`).

**Safe version:** `actions = ["secretsmanager:GetSecretValue"]` on exactly the four secrets the app needs.

**Bug:** `actions = ["*"]` and `resources = ["*"]`. The role can do anything to anything in the account, so stolen credentials for it act like an account administrator.

**How to see it by hand:** `grep -n 'actions *= *\["\*"\]' infra/main/*.tf` prints the line.

**Caught by:**
- Trivy 0.76.2: nothing, at any severity. Its IAM wildcard rule, AWS-0057, is marked `deprecated: true` in the rule bundle and does not fire, even with `--include-deprecated-checks`; three small test files (an `aws_iam_policy_document`, an inline `jsonencode` policy, and an `aws_iam_policy`) were not flagged either.
- `bin/ci` and betterleaks: nothing (neither reads IAM policies).
- Planned: a Semgrep custom rule (step 25) to cover this gap.
