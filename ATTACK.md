# Committed secret: AWS key in `.env`

CWE-798 (use of hard-coded credentials) · OWASP A07:2021

**Where:** `.env` in the repository root, added with `git add -f` past the `/.env*` rule in `.gitignore`.

**Safe version:** no `.env` is committed; production secrets live in AWS Secrets Manager and reach the ECS task at runtime.

**Bug:** `.env` holds `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`. Anyone who can read the repository, or any clone or fork of it, can read the key, and it stays in the Git history after the file is deleted. The values here are made up and are not valid for any account.

**Caught by:**
- betterleaks 1.10.1, the "Scan for secrets" step in GitHub Actions: 1 leak, rule `aws-access-token`, which reports the key ID and the secret key as one finding. The run fails.
- `bin/ci` (RuboCop, `bundler-audit`, Brakeman, the tests): nothing; none of them reads `.env`.
