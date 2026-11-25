# Plaintext secret in the ECS task definition

CWE-798 (use of hard-coded credentials) · OWASP A07:2021

**Where:** `infra/main/ecs.tf`, the `environment` list of the `app` container in `aws_ecs_task_definition.app`.

**Safe version:** `SECRET_KEY_BASE` is in the `secrets` list, with `valueFrom` pointing at its Secrets Manager secret; ECS fetches the value when the container starts, so it is never in the code, the OpenTofu state, or the task definition.

**Bug:** `SECRET_KEY_BASE` is in `environment`, with the value written out. It is in the repository, in the OpenTofu state, and in every task definition revision, where anyone allowed `ecs:DescribeTaskDefinition` can read it. Rails derives its signing and encryption keys from it, so whoever has it can forge anything Rails signs or encrypts with them, such as signed or encrypted cookies. The value here is made up and is used nowhere.

**Caught by:**
- betterleaks 1.10.1: nothing. Its generic rule looks for a secret-sounding name assigned a value (`SECRET_KEY_BASE = "…"`). Here the name and the value sit in separate fields (`name = "SECRET_KEY_BASE", value = "…"`), so the value is assigned to `value`, which is not a secret-sounding name. The same value written as `SECRET_KEY_BASE = "…"` is caught.
- `bin/ci` (RuboCop, `bundler-audit`, Brakeman, the tests): nothing; none of them reads OpenTofu files.
