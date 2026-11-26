# Container runs as root

CWE-250 (execution with unnecessary privileges) · OWASP A05:2021

**Where:** `Dockerfile`, the final stage (from `FROM base`, line 48), which is the image that runs on ECS.

**Safe version:** `USER 1000:1000` after `useradd`, so the app runs as the unprivileged user `rails`.

**Bug:** The `USER` line is removed, so the container runs as Docker's default user, root. Code execution in the app then runs as root: it can rewrite the app's files, install tools, and more easily escape the container.

**How to see it by hand:** `grep -n "^FROM" Dockerfile` shows that the final stage starts at line 48; `grep -n "^USER" Dockerfile` prints nothing, so no `USER` follows it.

**Caught by:**
- Trivy: DS-0002 (HIGH), "Specify at least 1 USER command in Dockerfile with non-root user as argument". The gate fails at "Scan infrastructure code".
- betterleaks: nothing (it looks only for secrets).
- `bin/ci` (RuboCop, `bundler-audit`, Brakeman, the tests): did not run, because the job stopped at Trivy. None of them reads the `Dockerfile`, and the app behaves the same as root, so they would not catch it.
